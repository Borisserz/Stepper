//
//  FirestoreSyncService.swift
//  Stepper
//
//  Two-way offline-first Firestore sync for `users/{uid}/stepper_workouts/{sessionId}`.
//  - Encodes GPS routes via `PolylineCodec` bounded <= 65,536 chars so even 20k+ point
//    workouts stay well under Firestore's 1 MB document limit and rules schema.
//  - Persists an offline outbox (`pendingUpserts` + `pendingDeletes`) in Application Support
//    JSON so edits made offline sync reliably when connectivity returns.
//  - Reconciles local SwiftData and remote Firestore by `updatedAt` without bailing out
//    when local records exist.
//  - Strictly isolated to `users/{uid}/stepper_workouts/*` (never touches root `users/{uid}`
//    or any sibling app collection).
//

import CoreLocation
import Foundation
import Observation
import os
import SwiftData

#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

nonisolated enum FirestoreSyncError: Error, LocalizedError {
    case notConfigured
    case notAuthenticated

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Cloud sync is not configured."
        case .notAuthenticated:
            return "Sign in with Apple to sync workouts."
        }
    }
}

private nonisolated struct SyncOutboxState: Codable, Sendable {
    var pendingUpserts: [String: WorkoutSessionDTO] = [:]
    var pendingDeletes: Set<String> = []
}

@Observable
nonisolated final class FirestoreSyncService: WorkoutCloudSyncing, @unchecked Sendable {
    static let collectionName = "stepper_workouts"
    static let maxEncodedPolylineChars = 65_536
    static let maxSegmentBreaksJSONChars = 4_096
    static let schemaVersion = 2

    private static let allowedActivityRaws: Set<String> = ["walk", "run", "hike", "ride"]
    private static let deleteBatchLimit = 450

    @ObservationIgnored private let outboxURL: URL
    @ObservationIgnored private let outboxLock: OSAllocatedUnfairLock<SyncOutboxState>

    init(outboxURL: URL? = nil) {
        let resolvedURL = outboxURL ?? Self.defaultOutboxURL()
        self.outboxURL = resolvedURL
        let initial = Self.loadOutbox(from: resolvedURL)
        self.outboxLock = OSAllocatedUnfairLock(initialState: initial)
    }

    // MARK: - Outbox Inspection

    var pendingUpsertCount: Int {
        outboxLock.withLock { $0.pendingUpserts.count }
    }

    var pendingDeleteCount: Int {
        outboxLock.withLock { $0.pendingDeletes.count }
    }

    func clearPendingOutbox() {
        outboxLock.withLock {
            $0 = SyncOutboxState()
        }
        try? FileManager.default.removeItem(at: outboxURL)
    }

    // MARK: - WorkoutCloudSyncing

    /// Enqueues a workout DTO into the persistent offline outbox and attempts immediate upload.
    func push(_ dto: WorkoutSessionDTO) async {
        let key = dto.id.uuidString
        let snapshot = outboxLock.withLock { state -> SyncOutboxState in
            state.pendingDeletes.remove(key)
            state.pendingUpserts[key] = dto
            return state
        }
        persistOutbox(snapshot)

        guard let uid = await activeUID() else { return }
        do {
            try await upload(dto: dto, uid: uid)
            let updated = outboxLock.withLock { state -> SyncOutboxState in
                if state.pendingUpserts[key]?.updatedAt == dto.updatedAt {
                    state.pendingUpserts.removeValue(forKey: key)
                }
                return state
            }
            persistOutbox(updated)
        } catch {
            #if DEBUG
            print("[FirestoreSync] push queued in offline outbox: \(error.localizedDescription)")
            #endif
        }
    }

    /// Fetches all cloud workout DTOs for the current user (returns `[]` when offline or signed out).
    func fetchAll() async -> [WorkoutSessionDTO] {
        (try? await fetchAllStrict()) ?? []
    }

    /// Fetches all cloud workout DTOs, throwing on Firestore errors so callers distinguish
    /// an offline failure from an empty cloud collection.
    func fetchAllStrict() async throws -> [WorkoutSessionDTO] {
        #if canImport(FirebaseFirestore)
        guard FirebaseBootstrap.isConfigured else {
            throw FirestoreSyncError.notConfigured
        }
        guard let uid = await activeUID() else {
            throw FirestoreSyncError.notAuthenticated
        }
        let db = Firestore.firestore()
        let snapshot = try await db.collection("users").document(uid)
            .collection(Self.collectionName).getDocuments()
        return snapshot.documents.compactMap { doc in
            Self.decode(documentID: doc.documentID, data: doc.data())
        }
        #else
        return []
        #endif
    }

    /// Enqueues a workout deletion into the persistent outbox and attempts immediate remote delete.
    func delete(sessionID: UUID) async {
        let key = sessionID.uuidString
        let snapshot = outboxLock.withLock { state -> SyncOutboxState in
            state.pendingUpserts.removeValue(forKey: key)
            state.pendingDeletes.insert(key)
            return state
        }
        persistOutbox(snapshot)

        guard let uid = await activeUID() else { return }
        do {
            try await deleteRemoteDocument(sessionID: key, uid: uid)
            let updated = outboxLock.withLock { state -> SyncOutboxState in
                state.pendingDeletes.remove(key)
                return state
            }
            persistOutbox(updated)
        } catch {
            #if DEBUG
            print("[FirestoreSync] delete queued in offline outbox: \(error.localizedDescription)")
            #endif
        }
    }

    /// Flushes pending deletes and upserts from the offline outbox.
    func flushOutbox() async {
        guard let uid = await activeUID() else { return }

        let (deletes, upserts) = outboxLock.withLock { state in
            (Array(state.pendingDeletes), Array(state.pendingUpserts.values))
        }

        for id in deletes {
            do {
                try await deleteRemoteDocument(sessionID: id, uid: uid)
                let updated = outboxLock.withLock { state -> SyncOutboxState in
                    state.pendingDeletes.remove(id)
                    return state
                }
                persistOutbox(updated)
            } catch {
                #if DEBUG
                print("[FirestoreSync] outbox delete retry failed for \(id): \(error.localizedDescription)")
                #endif
            }
        }

        for dto in upserts {
            let key = dto.id.uuidString
            do {
                try await upload(dto: dto, uid: uid)
                let updated = outboxLock.withLock { state -> SyncOutboxState in
                    if state.pendingUpserts[key]?.updatedAt == dto.updatedAt {
                        state.pendingUpserts.removeValue(forKey: key)
                    }
                    return state
                }
                persistOutbox(updated)
            } catch {
                #if DEBUG
                print("[FirestoreSync] outbox upsert retry failed for \(key): \(error.localizedDescription)")
                #endif
            }
        }
    }

    /// Full two-way reconciliation between SwiftData and Firestore `users/{uid}/stepper_workouts`:
    /// 1. Flushes offline outbox deletes & upserts.
    /// 2. Pulls remote documents and merges with local completed sessions by `updatedAt`.
    /// 3. Pushes local sessions that are newer than remote or missing remotely.
    @MainActor
    func reconcile(in context: ModelContext) async {
        guard await activeUID() != nil else { return }

        await flushOutbox()

        let remoteDTOs: [WorkoutSessionDTO]
        do {
            remoteDTOs = try await fetchAllStrict()
        } catch {
            #if DEBUG
            print("[FirestoreSync] reconcile skipped (remote unavailable): \(error.localizedDescription)")
            #endif
            return
        }

        let pendingDeleteIDs = outboxLock.withLock { $0.pendingDeletes }
        let localDescriptor = FetchDescriptor<WorkoutSession>()
        let localSessions = (try? context.fetch(localDescriptor)) ?? []

        var localByID: [UUID: WorkoutSession] = [:]
        localByID.reserveCapacity(localSessions.count)
        for session in localSessions {
            localByID[session.id] = session
        }

        var remoteByID: [UUID: WorkoutSessionDTO] = [:]
        remoteByID.reserveCapacity(remoteDTOs.count)
        for dto in remoteDTOs {
            remoteByID[dto.id] = dto
        }

        var mutatedLocal = false
        var dtosToPush: [WorkoutSessionDTO] = []

        // 1. Merge remote -> local (or queue push if local is newer).
        for dto in remoteDTOs {
            let key = dto.id.uuidString
            if pendingDeleteIDs.contains(key) {
                continue
            }

            if let local = localByID[dto.id] {
                if local.isInProgress {
                    continue
                }
                if dto.updatedAt > local.updatedAt.addingTimeInterval(1.0) {
                    applyRemote(dto, to: local)
                    mutatedLocal = true
                } else if local.updatedAt > dto.updatedAt.addingTimeInterval(1.0) {
                    dtosToPush.append(local.toDTO())
                }
            } else {
                let inserted = WorkoutSession.fromDTO(dto)
                context.insert(inserted)
                localByID[dto.id] = inserted
                mutatedLocal = true
            }
        }

        // 2. Push completed local sessions missing remotely (and not queued for delete).
        for session in localSessions where !session.isInProgress {
            let key = session.id.uuidString
            if pendingDeleteIDs.contains(key) {
                continue
            }
            if remoteByID[session.id] == nil {
                dtosToPush.append(session.toDTO())
            }
        }

        if mutatedLocal {
            try? context.save()
        }

        for dto in dtosToPush {
            await push(dto)
        }
    }

    /// Backwards-compatible entry point invoked at app launch; delegates to full two-way `reconcile(in:)`.
    @MainActor
    func pullIfNeeded(into context: ModelContext) async {
        await reconcile(in: context)
    }

    /// Protocol conformance helper (`WorkoutCloudSyncing`). For strict error propagation
    /// during account deletion, call `deleteAllForCurrentUserStrict()`.
    func deleteAllForCurrentUser() async {
        try? await deleteAllForCurrentUserStrict()
    }

    /// Deletes ONLY `users/{uid}/stepper_workouts/*` for the current user, throwing on any error.
    /// NEVER deletes root `users/{uid}` or any sibling app collections.
    func deleteAllForCurrentUserStrict() async throws {
        try await Self.deleteAllStepperWorkoutsForCurrentUser()
        clearPendingOutbox()
    }

    static func deleteAllStepperWorkoutsForCurrentUser() async throws {
        #if canImport(FirebaseFirestore)
        guard FirebaseBootstrap.isConfigured else { return }
        guard let uid = await MainActor.run(body: { FirebaseAuthBridge.currentUID }) else {
            return
        }
        let db = Firestore.firestore()
        let collectionRef = db.collection("users").document(uid)
            .collection(Self.collectionName)

        while true {
            let snapshot = try await collectionRef.limit(to: deleteBatchLimit).getDocuments()
            if snapshot.documents.isEmpty {
                break
            }
            let batch = db.batch()
            for doc in snapshot.documents {
                batch.deleteDocument(doc.reference)
            }
            try await batch.commit()
            if snapshot.documents.count < deleteBatchLimit {
                break
            }
        }
        #endif
    }

    // MARK: - Codec (strictly matches `docs/firestore-master-merge-snippet.rules`)

    #if canImport(FirebaseFirestore)
    static func encode(dto: WorkoutSessionDTO) -> [String: Any] {
        let activity = allowedActivityRaws.contains(dto.activityRaw) ? dto.activityRaw : "walk"
        let trimmedTitle = dto.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeTitle = trimmedTitle.isEmpty ? "Workout" : String(trimmedTitle.prefix(120))
        let safeStartedAt = dto.startedAt
        let safeEndedAt = max(dto.endedAt, safeStartedAt)
        let safeUpdatedAt = max(dto.updatedAt, safeStartedAt)

        var payload: [String: Any] = [
            "id": dto.id.uuidString,
            "activityRaw": activity,
            "title": safeTitle,
            "startedAt": Timestamp(date: safeStartedAt),
            "endedAt": Timestamp(date: safeEndedAt),
            "createdAt": Timestamp(date: safeStartedAt),
            "updatedAt": Timestamp(date: safeUpdatedAt),
            "distanceMeters": min(max(dto.distanceMeters, 0), 500_000),
            "elapsedSeconds": min(max(dto.elapsedSeconds, 0), 259_200),
            "caloriesKcal": min(max(dto.caloriesKcal, 0), 25_000),
            "elevationGainMeters": min(max(dto.elevationGainMeters, 0), 20_000),
            "schemaVersion": schemaVersion
        ]

        if let pace = dto.avgPaceSecPerKm, pace >= 1, pace <= 7_200 {
            payload["avgPaceSecPerKm"] = pace
        }

        if let (polyline, pointCount) = boundedPolyline(from: dto.encodedPolyline) {
            payload["encodedPolyline"] = polyline
            payload["pointCount"] = min(max(pointCount, 0), 100_000)
        }

        if let breaksJSON = WorkoutSession.encodeSegmentBreaks(dto.segmentBreaks),
           breaksJSON.count <= maxSegmentBreaksJSONChars {
            payload["segmentBreaksJSON"] = breaksJSON
        }

        return payload
    }

    static func decode(documentID: String, data: [String: Any]) -> WorkoutSessionDTO? {
        guard let activityRaw = data["activityRaw"] as? String,
              let startedAt = (data["startedAt"] as? Timestamp)?.dateValue(),
              let endedAt = (data["endedAt"] as? Timestamp)?.dateValue(),
              let distance = data["distanceMeters"] as? Double,
              let elapsed = data["elapsedSeconds"] as? Double,
              let calories = data["caloriesKcal"] as? Double,
              let title = data["title"] as? String else {
            return nil
        }

        let id = UUID(uuidString: documentID)
            ?? (data["id"] as? String).flatMap(UUID.init(uuidString:))
            ?? UUID()
        let updatedAt = (data["updatedAt"] as? Timestamp)?.dateValue() ?? endedAt
        let elevation = data["elevationGainMeters"] as? Double ?? 0

        let breaks: [Int]
        if let breaksJSON = data["segmentBreaksJSON"] as? String {
            breaks = WorkoutSession.decodeSegmentBreaks(breaksJSON)
        } else if let legacyBreaks = data["segmentBreaks"] as? [Int] {
            breaks = legacyBreaks
        } else {
            breaks = []
        }

        var polyline = data["encodedPolyline"] as? String

        // Backward compatibility with legacy raw `locations` array if present.
        if (polyline == nil || polyline?.isEmpty == true),
           let locArr = data["locations"] as? [[String: Any]] {
            let coords: [CLLocationCoordinate2D] = locArr.compactMap { dict in
                guard let lat = dict["lat"] as? Double,
                      let lon = dict["lon"] as? Double else { return nil }
                return CLLocationCoordinate2D(latitude: lat, longitude: lon)
            }
            if !coords.isEmpty {
                polyline = PolylineCodec.encode(coords)
            }
        }

        return WorkoutSessionDTO(
            id: id,
            activityRaw: activityRaw,
            startedAt: startedAt,
            endedAt: endedAt,
            updatedAt: updatedAt,
            distanceMeters: distance,
            elapsedSeconds: elapsed,
            caloriesKcal: calories,
            elevationGainMeters: elevation,
            avgPaceSecPerKm: data["avgPaceSecPerKm"] as? Double,
            title: title,
            encodedPolyline: polyline,
            segmentBreaks: breaks,
            healthKitWorkoutUUID: nil
        )
    }
    #endif

    /// Ensures encoded polylines stay strictly within `maxEncodedPolylineChars` (65,536 chars),
    /// uniformly downsampling extremely long routes (e.g. 20k+ GPS points) before re-encoding.
    static func boundedPolyline(from encoded: String?) -> (String, Int)? {
        guard let encoded, !encoded.isEmpty else { return nil }
        let coords = PolylineCodec.decode(encoded)
        if encoded.count <= maxEncodedPolylineChars {
            return (encoded, coords.count)
        }
        guard !coords.isEmpty else { return nil }

        var targetCount = max(2, Int(Double(coords.count) * (Double(maxEncodedPolylineChars - 2048) / Double(encoded.count))))
        while targetCount >= 2 {
            let sampled = downsample(coords, maxPoints: targetCount)
            let reencoded = PolylineCodec.encode(sampled)
            if reencoded.count <= maxEncodedPolylineChars {
                return (reencoded, sampled.count)
            }
            targetCount = max(2, (targetCount * 3) / 4)
        }
        return nil
    }

    private static func downsample(_ coords: [CLLocationCoordinate2D], maxPoints: Int) -> [CLLocationCoordinate2D] {
        guard coords.count > maxPoints, maxPoints >= 2 else { return coords }
        var result: [CLLocationCoordinate2D] = []
        result.reserveCapacity(maxPoints)
        let step = Double(coords.count - 1) / Double(maxPoints - 1)
        for index in 0..<maxPoints {
            let sourceIndex = min(coords.count - 1, Int((Double(index) * step).rounded()))
            result.append(coords[sourceIndex])
        }
        return result
    }

    // MARK: - Internals

    private func activeUID() async -> String? {
        guard FirebaseBootstrap.isConfigured else { return nil }
        return await MainActor.run { FirebaseAuthBridge.currentUID }
    }

    private func upload(dto: WorkoutSessionDTO, uid: String) async throws {
        #if canImport(FirebaseFirestore)
        let db = Firestore.firestore()
        let docRef = db.collection("users").document(uid)
            .collection(Self.collectionName).document(dto.id.uuidString)
        try await docRef.setData(Self.encode(dto: dto), merge: true)
        #else
        _ = (dto, uid)
        #endif
    }

    private func deleteRemoteDocument(sessionID: String, uid: String) async throws {
        #if canImport(FirebaseFirestore)
        let db = Firestore.firestore()
        try await db.collection("users").document(uid)
            .collection(Self.collectionName).document(sessionID).delete()
        #else
        _ = (sessionID, uid)
        #endif
    }

    @MainActor
    private func applyRemote(_ dto: WorkoutSessionDTO, to local: WorkoutSession) {
        local.activityRaw = dto.activityRaw
        local.startedAt = dto.startedAt
        local.endedAt = dto.endedAt
        local.updatedAt = dto.updatedAt
        local.distanceMeters = dto.distanceMeters
        local.elapsedSeconds = dto.elapsedSeconds
        local.caloriesKcal = dto.caloriesKcal
        local.elevationGainMeters = dto.elevationGainMeters
        local.avgPaceSecPerKm = dto.avgPaceSecPerKm
        local.title = dto.title
        local.encodedPolyline = dto.encodedPolyline
        local.segmentBreaksJSON = WorkoutSession.encodeSegmentBreaks(dto.segmentBreaks)
    }

    private func persistOutbox(_ state: SyncOutboxState) {
        do {
            let dir = outboxURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(state)
            try data.write(to: outboxURL, options: .atomic)
        } catch {
            #if DEBUG
            print("[FirestoreSync] outbox persist failed: \(error.localizedDescription)")
            #endif
        }
    }

    private static func loadOutbox(from url: URL) -> SyncOutboxState {
        guard let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(SyncOutboxState.self, from: data) else {
            return SyncOutboxState()
        }
        return state
    }

    private static func defaultOutboxURL(fileManager: FileManager = .default) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return base
            .appendingPathComponent("StepperSync", isDirectory: true)
            .appendingPathComponent("firestore-outbox.json")
    }
}
