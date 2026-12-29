//
//  WorkoutRecorder.swift
//  Stepper
//
//  Owns the lifecycle of a single in-progress GPS workout: collects location
//  samples, accumulates distance/duration, supports pause/resume, persists to
//  SwiftData, writes deduplicated `HKWorkout` + `HKWorkoutRoute` via the
//  shared `HKHealthStore`, and updates `EcosystemSyncManager`.
//

import CoreLocation
import Foundation
import HealthKit
import SwiftData
import SwiftUI

@MainActor
@Observable
final class WorkoutRecorder {
    enum State: Equatable {
        case idle
        case recording
        case paused
    }

    /// Minimum moving duration required before exporting a workout to Apple Health.
    nonisolated static let minimumHealthKitDurationSeconds: Double = 60.0
    /// Default fallback body mass (kg) when neither Apple Health nor local onboarding weight exists.
    nonisolated static let defaultFallbackWeightKg: Double = 75.0

    // MARK: - Public state (observed by UI)

    private(set) var state: State = .idle
    private(set) var activity: ActivityType = .walk
    private(set) var startedAt: Date?
    private(set) var distanceMeters: Double = 0
    /// Moving time excluding paused intervals.
    private(set) var elapsedSeconds: Double = 0
    /// Most recent instantaneous speed in m/s (smoothed via location.speed).
    private(set) var currentSpeedMps: Double = 0
    /// Last surfaced error.
    var lastError: String?

    // MARK: - Internals

    private var locations: [CLLocation] = []
    private var lastTickAt: Date?
    private var clock: Timer?

    private weak var healthManager: HealthKitManager?
    private nonisolated let store: HKHealthStore

    init(healthManager: HealthKitManager? = nil) {
        self.healthManager = healthManager
        self.store = healthManager?.store ?? HKHealthStore()
    }

    // MARK: - Convenience getters for the UI

    var paceSecPerKm: Double? {
        guard distanceMeters > 0 else { return nil }
        return elapsedSeconds / (distanceMeters / 1000.0)
    }

    /// Resolves real body weight (Apple Health `.bodyMass` → persisted `userWeight` → 75 kg fallback).
    var effectiveBodyWeightKg: Double {
        if let hkKg = healthManager?.latestBodyMassKg, hkKg > 20 {
            return hkKg
        }
        let storedWeight = UserDefaults.standard.double(forKey: "userWeight")
        if storedWeight > 20 {
            return storedWeight
        }
        return Self.defaultFallbackWeightKg
    }

    /// Standard ACSM MET calorie rate: `(MET * 3.5 * weightKg) / (200 * 60)` kcal/sec.
    private var kcalPerSecond: Double {
        let met: Double
        switch activity {
        case .walk: met = 3.5
        case .run: met = 9.0
        case .hike: met = 5.5
        case .ride: met = 6.8
        }
        return (met * 3.5 * effectiveBodyWeightKg) / (200.0 * 60.0)
    }

    var caloriesKcal: Double { kcalPerSecond * elapsedSeconds }

    // MARK: - Lifecycle

    func start(activity: ActivityType) {
        guard state == .idle else { return }
        self.activity = activity
        self.startedAt = Date()
        self.distanceMeters = 0
        self.elapsedSeconds = 0
        self.currentSpeedMps = 0
        self.locations.removeAll()
        self.lastTickAt = Date()
        self.state = .recording
        startClock()
    }

    func pause() {
        guard state == .recording else { return }
        state = .paused
        stopClock()
    }

    func resume() {
        guard state == .paused else { return }
        lastTickAt = Date()
        state = .recording
        startClock()
    }

    /// Stops the recorder, persists to SwiftData, exports to HealthKit with overlap & sync dedup,
    /// updates `EcosystemSyncManager`, and pushes to Firestore.
    @discardableResult
    func stop(savingTo context: ModelContext?) async -> WorkoutSession? {
        guard state != .idle else { return nil }
        let endedAt = Date()
        stopClock()

        let started = startedAt ?? endedAt
        let sessionID = UUID()
        let summary = SummarySnapshot(
            sessionID: sessionID,
            activity: activity,
            startedAt: started,
            endedAt: endedAt,
            distanceMeters: distanceMeters,
            elapsedSeconds: elapsedSeconds,
            caloriesKcal: caloriesKcal,
            paceSecPerKm: paceSecPerKm,
            locations: locations
        )

        // Reset live state so the UI flips back to idle immediately.
        state = .idle
        startedAt = nil

        var saved: WorkoutSession?
        if let context {
            saved = persistLocally(summary, in: context)
        }

        let hkOutcome = await writeToHealth(summary)
        if let errorMessage = hkOutcome.errorMessage {
            lastError = errorMessage
        }

        if let saved {
            saved.healthKitWorkoutUUID = hkOutcome.workoutUUID
            saved.healthKitEnergySampleUUID = hkOutcome.energySampleUUID
            saved.healthKitDistanceSampleUUID = hkOutcome.distanceSampleUUID
            saved.healthKitSyncSkippedReason = hkOutcome.skippedReason
            if let context {
                do {
                    try context.save()
                } catch {
                    lastError = error.localizedDescription
                }
                EcosystemSyncManager.shared.recomputeStepperDailyWorkouts(for: summary.startedAt, in: context)
            }
        }

        await pushToFirestore(saved)
        return saved
    }

    private func pushToFirestore(_ session: WorkoutSession?) async {
        guard let session else { return }
        await FirestoreSyncService.shared.push(session)
    }

    /// Discards the in-progress recording without writing anything.
    func discard() {
        stopClock()
        state = .idle
        startedAt = nil
        locations.removeAll()
        distanceMeters = 0
        elapsedSeconds = 0
    }

    // MARK: - Sample ingestion

    func ingest(_ location: CLLocation) {
        guard state == .recording else { return }
        guard location.horizontalAccuracy > 0,
              location.horizontalAccuracy < 50,
              abs(location.timestamp.timeIntervalSinceNow) < 10 else { return }

        if let last = locations.last {
            let delta = location.distance(from: last)
            // Reject teleports and parked-GPS jitter under 1 m.
            if delta > 1 && delta < 200 {
                distanceMeters += delta
            }
        }
        locations.append(location)
        currentSpeedMps = max(0, location.speed)
    }

    // MARK: - Internals

    private func startClock() {
        stopClock()
        clock = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            let recorder = self
            Task { @MainActor in recorder?.tick() }
        }
    }

    private func stopClock() {
        clock?.invalidate()
        clock = nil
    }

    private func tick() {
        guard state == .recording else { return }
        let now = Date()
        if let last = lastTickAt {
            elapsedSeconds += now.timeIntervalSince(last)
        }
        lastTickAt = now
    }

    // MARK: - Persistence

    private struct SummarySnapshot: @unchecked Sendable {
        let sessionID: UUID
        let activity: ActivityType
        let startedAt: Date
        let endedAt: Date
        let distanceMeters: Double
        let elapsedSeconds: Double
        let caloriesKcal: Double
        let paceSecPerKm: Double?
        let locations: [CLLocation]
    }

    private struct HealthKitWriteOutcome: Sendable {
        let workoutUUID: String?
        let energySampleUUID: String?
        let distanceSampleUUID: String?
        let skippedReason: String?
        let errorMessage: String?

        nonisolated static func skipped(_ reason: String) -> HealthKitWriteOutcome {
            HealthKitWriteOutcome(
                workoutUUID: nil,
                energySampleUUID: nil,
                distanceSampleUUID: nil,
                skippedReason: reason,
                errorMessage: nil
            )
        }
    }

    private func persistLocally(_ s: SummarySnapshot, in context: ModelContext) -> WorkoutSession {
        let session = WorkoutSession(
            id: s.sessionID,
            activityRaw: s.activity.rawValue,
            startedAt: s.startedAt,
            endedAt: s.endedAt,
            distanceMeters: s.distanceMeters,
            elapsedSeconds: s.elapsedSeconds,
            caloriesKcal: s.caloriesKcal,
            avgPaceSecPerKm: s.paceSecPerKm,
            title: Self.defaultTitle(for: s.activity, at: s.startedAt)
        )
        context.insert(session)
        for loc in s.locations {
            let sample = WorkoutLocation(
                latitude: loc.coordinate.latitude,
                longitude: loc.coordinate.longitude,
                altitudeMeters: loc.altitude,
                horizontalAccuracy: loc.horizontalAccuracy,
                speed: max(0, loc.speed),
                timestamp: loc.timestamp
            )
            sample.session = session
            session.locations.append(sample)
            context.insert(sample)
        }
        do {
            try context.save()
        } catch {
            lastError = error.localizedDescription
        }
        return session
    }

    private static func defaultTitle(for activity: ActivityType, at start: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return "\(activity.rawValue) · \(formatter.string(from: start))"
    }

    // MARK: - HealthKit write

    private nonisolated func writeToHealth(_ s: SummarySnapshot) async -> HealthKitWriteOutcome {
        guard HKHealthStore.isHealthDataAvailable() else {
            return .skipped("healthkit_unavailable")
        }
        guard s.elapsedSeconds >= Self.minimumHealthKitDurationSeconds else {
            return .skipped("duration_under_60s")
        }

        let workoutType = HKObjectType.workoutType()
        guard store.authorizationStatus(for: workoutType) == .sharingAuthorized else {
            return .skipped("workout_write_unauthorized")
        }

        // Prevent double-counting when Apple Watch or WorkoutTracker already recorded an overlapping session.
        let overlapsExternal = await HealthKitManager.hasOverlappingExternalWorkout(
            in: store,
            start: s.startedAt,
            end: s.endedAt,
            overlapThreshold: 0.70
        )
        if overlapsExternal {
            return .skipped("overlapping_external_workout")
        }

        let config = HKWorkoutConfiguration()
        config.activityType = s.activity.healthKitActivityType
        config.locationType = .outdoor

        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        let routeBuilder: HKWorkoutRouteBuilder?
        if store.authorizationStatus(for: HKSeriesType.workoutRoute()) == .sharingAuthorized {
            routeBuilder = HKWorkoutRouteBuilder(healthStore: store, device: .local())
        } else {
            routeBuilder = nil
        }

        let baseSyncID = "com.borisdev.Stepper.workout.\(s.sessionID.uuidString)"

        do {
            try await builder.beginCollection(at: s.startedAt)

            // Filter every quantity sample by its own `.sharingAuthorized` status so partial grants never fail the workout.
            var samples: [HKSample] = []
            var distanceSampleUUID: String?
            var energySampleUUID: String?

            if s.distanceMeters > 0,
               let distanceType = HKQuantityType.quantityType(forIdentifier: distanceIdentifier(for: s.activity)),
               store.authorizationStatus(for: distanceType) == .sharingAuthorized {
                let quantity = HKQuantity(unit: .meter(), doubleValue: s.distanceMeters)
                let sample = HKQuantitySample(
                    type: distanceType,
                    quantity: quantity,
                    start: s.startedAt,
                    end: s.endedAt,
                    metadata: [
                        HKMetadataKeySyncIdentifier: "\(baseSyncID).distance",
                        HKMetadataKeySyncVersion: 1
                    ]
                )
                samples.append(sample)
                distanceSampleUUID = sample.uuid.uuidString
            }

            if s.caloriesKcal > 0,
               let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
               store.authorizationStatus(for: energyType) == .sharingAuthorized {
                let quantity = HKQuantity(unit: .kilocalorie(), doubleValue: s.caloriesKcal)
                let sample = HKQuantitySample(
                    type: energyType,
                    quantity: quantity,
                    start: s.startedAt,
                    end: s.endedAt,
                    metadata: [
                        HKMetadataKeySyncIdentifier: "\(baseSyncID).energy",
                        HKMetadataKeySyncVersion: 1
                    ]
                )
                samples.append(sample)
                energySampleUUID = sample.uuid.uuidString
            }

            if !samples.isEmpty {
                try await builder.addSamples(samples)
            }

            try await builder.addMetadata([
                HKMetadataKeyWorkoutBrandName: EcosystemSyncManager.healthKitBrandName,
                HKMetadataKeySyncIdentifier: baseSyncID,
                HKMetadataKeySyncVersion: 1,
                HKMetadataKeyIndoorWorkout: false
            ])

            try await builder.endCollection(at: s.endedAt)
            let workout = try await builder.finishWorkout()

            // Route is optional — failures here shouldn't lose the saved workout.
            if let routeBuilder, !s.locations.isEmpty, let workout {
                do {
                    try await routeBuilder.insertRouteData(s.locations)
                    _ = try await routeBuilder.finishRoute(with: workout, metadata: nil)
                } catch {
                    #if DEBUG
                    print("[WorkoutRecorder] Route export warning: \(error.localizedDescription)")
                    #endif
                }
            }

            return HealthKitWriteOutcome(
                workoutUUID: workout?.uuid.uuidString,
                energySampleUUID: energySampleUUID,
                distanceSampleUUID: distanceSampleUUID,
                skippedReason: nil,
                errorMessage: nil
            )
        } catch {
            return HealthKitWriteOutcome(
                workoutUUID: nil,
                energySampleUUID: nil,
                distanceSampleUUID: nil,
                skippedReason: nil,
                errorMessage: error.localizedDescription
            )
        }
    }

    private nonisolated func distanceIdentifier(for activity: ActivityType) -> HKQuantityTypeIdentifier {
        switch activity {
        case .ride: return .distanceCycling
        default: return .distanceWalkingRunning
        }
    }
}

extension ActivityType {
    /// Maps the activity enum onto Apple's `HKWorkoutActivityType`.
    nonisolated var healthKitActivityType: HKWorkoutActivityType {
        switch self {
        case .walk: return .walking
        case .run: return .running
        case .hike: return .hiking
        case .ride: return .cycling
        }
    }
}
