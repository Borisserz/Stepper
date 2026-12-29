//
//  FirestoreSyncService.swift
//  Stepper
//
//  Pushes strictly `Sendable` `WorkoutSessionDTO` snapshots to Firestore at
//  `users/{uid}/stepper_workouts/{sessionId}` and pulls them on fresh installs.
//  SwiftData remains the offline source of truth; Firestore is the cloud backup.
//
//  Wrapped in `#if canImport(FirebaseFirestore)` so Wave 1 compiles cleanly
//  before Firebase SPM linking in Wave B2.
//

import CoreLocation
import Foundation
import Observation
import SwiftData

#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

@Observable
nonisolated final class FirestoreSyncService: WorkoutCloudSyncing, @unchecked Sendable {
    private static let collectionName = "stepper_workouts"

    init() {}

    /// Pushes a single workout DTO to Firestore.
    func push(_ dto: WorkoutSessionDTO) async {
        #if canImport(FirebaseFirestore)
        guard FirebaseBootstrap.isConfigured,
              let uid = await MainActor.run(body: { FirebaseAuthBridge.currentUID }) else { return }
        let db = Firestore.firestore()
        let docRef = db.collection("users").document(uid)
            .collection(Self.collectionName).document(dto.id.uuidString)

        do {
            try await docRef.setData(Self.encode(dto: dto), merge: true)
        } catch {
            #if DEBUG
            print("[FirestoreSync] push failed: \(error)")
            #endif
        }
        #else
        _ = dto
        #endif
    }

    /// Fetches all cloud workout DTOs for the current user.
    func fetchAll() async -> [WorkoutSessionDTO] {
        #if canImport(FirebaseFirestore)
        guard FirebaseBootstrap.isConfigured,
              let uid = await MainActor.run(body: { FirebaseAuthBridge.currentUID }) else { return [] }
        let db = Firestore.firestore()
        do {
            let snapshot = try await db.collection("users").document(uid)
                .collection(Self.collectionName).getDocuments()
            return snapshot.documents.compactMap { doc in
                Self.decode(documentID: doc.documentID, data: doc.data())
            }
        } catch {
            #if DEBUG
            print("[FirestoreSync] fetchAll failed: \(error)")
            #endif
            return []
        }
        #else
        return []
        #endif
    }

    /// Pulls workouts on fresh installs / restored devices when local SwiftData is empty.
    @MainActor
    func pullIfNeeded(into context: ModelContext) async {
        let descriptor = FetchDescriptor<WorkoutSession>()
        if let existing = try? context.fetch(descriptor), !existing.isEmpty {
            return
        }

        let dtos = await fetchAll()
        guard !dtos.isEmpty else { return }

        for dto in dtos {
            let session = WorkoutSession.fromDTO(dto)
            context.insert(session)
        }
        try? context.save()
    }

    /// Deletes a single cloud workout document when removed locally.
    func delete(sessionID: UUID) async {
        #if canImport(FirebaseFirestore)
        guard FirebaseBootstrap.isConfigured,
              let uid = await MainActor.run(body: { FirebaseAuthBridge.currentUID }) else { return }
        let db = Firestore.firestore()
        do {
            try await db.collection("users").document(uid)
                .collection(Self.collectionName).document(sessionID.uuidString).delete()
        } catch {
            #if DEBUG
            print("[FirestoreSync] delete session failed: \(error)")
            #endif
        }
        #else
        _ = sessionID
        #endif
    }

    /// Wipes every Stepper cloud workout for the current user without touching sibling collections.
    func deleteAllForCurrentUser() async {
        #if canImport(FirebaseFirestore)
        guard FirebaseBootstrap.isConfigured,
              let uid = await MainActor.run(body: { FirebaseAuthBridge.currentUID }) else { return }
        let db = Firestore.firestore()
        do {
            let snapshot = try await db.collection("users").document(uid)
                .collection(Self.collectionName).getDocuments()
            for doc in snapshot.documents {
                try? await doc.reference.delete()
            }
        } catch {
            #if DEBUG
            print("[FirestoreSync] deleteAll failed: \(error)")
            #endif
        }
        #endif
    }

    // MARK: - Codec

    #if canImport(FirebaseFirestore)
    static func encode(dto: WorkoutSessionDTO) -> [String: Any] {
        var payload: [String: Any] = [
            "id": dto.id.uuidString,
            "activityRaw": dto.activityRaw,
            "startedAt": Timestamp(date: dto.startedAt),
            "endedAt": Timestamp(date: dto.endedAt),
            "updatedAt": Timestamp(date: dto.updatedAt),
            "distanceMeters": dto.distanceMeters,
            "elapsedSeconds": dto.elapsedSeconds,
            "caloriesKcal": dto.caloriesKcal,
            "elevationGainMeters": dto.elevationGainMeters,
            "title": dto.title,
            "segmentBreaks": dto.segmentBreaks
        ]
        if let pace = dto.avgPaceSecPerKm {
            payload["avgPaceSecPerKm"] = pace
        }
        if let polyline = dto.encodedPolyline {
            payload["encodedPolyline"] = polyline
        }
        if let hkWorkout = dto.healthKitWorkoutUUID {
            payload["healthKitWorkoutUUID"] = hkWorkout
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

        let id = UUID(uuidString: documentID) ?? UUID()
        let updatedAt = (data["updatedAt"] as? Timestamp)?.dateValue() ?? endedAt
        let elevation = data["elevationGainMeters"] as? Double ?? 0
        let breaks = data["segmentBreaks"] as? [Int] ?? []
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
            healthKitWorkoutUUID: data["healthKitWorkoutUUID"] as? String
        )
    }
    #endif
}
