//
//  ServiceProtocols.swift
//  Stepper
//
//  Protocol boundaries for HealthKit, CoreMotion Pedometer, App Group Ecosystem Sync,
//  Cloud Workout Sync, and AI Coach services — enabling clean DI with zero singletons.
//

import CoreLocation
import CoreMotion
import Foundation
@preconcurrency import HealthKit
import os
import SwiftData

// MARK: - Shared Value Types

nonisolated struct WorkoutLocationSample: Sendable, Codable, Equatable {
    let latitude: Double
    let longitude: Double
    let altitudeMeters: Double
    let horizontalAccuracy: Double
    let verticalAccuracy: Double
    let speed: Double
    let timestamp: Date

    init(location: CLLocation) {
        self.latitude = location.coordinate.latitude
        self.longitude = location.coordinate.longitude
        self.altitudeMeters = location.altitude
        self.horizontalAccuracy = location.horizontalAccuracy
        self.verticalAccuracy = location.verticalAccuracy
        self.speed = max(0, location.speed)
        self.timestamp = location.timestamp
    }

    var clLocation: CLLocation {
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            altitude: altitudeMeters,
            horizontalAccuracy: horizontalAccuracy,
            verticalAccuracy: verticalAccuracy,
            course: -1,
            speed: speed,
            timestamp: timestamp
        )
    }
}

nonisolated struct WorkoutPauseResumeEvent: Sendable, Codable, Equatable {
    enum Kind: String, Sendable, Codable {
        case pause
        case resume
    }

    let kind: Kind
    let date: Date
}

nonisolated struct WorkoutSaveRequest: Sendable {
    let sessionID: UUID
    let activity: ActivityType
    let startedAt: Date
    let endedAt: Date
    let distanceMeters: Double
    let elapsedSeconds: Double
    let caloriesKcal: Double
    let samples: [WorkoutLocationSample]
    let pauseResumeEvents: [WorkoutPauseResumeEvent]

    init(
        sessionID: UUID,
        activity: ActivityType,
        startedAt: Date,
        endedAt: Date,
        distanceMeters: Double,
        elapsedSeconds: Double,
        caloriesKcal: Double,
        samples: [WorkoutLocationSample],
        pauseResumeEvents: [WorkoutPauseResumeEvent] = []
    ) {
        self.sessionID = sessionID
        self.activity = activity
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.distanceMeters = distanceMeters
        self.elapsedSeconds = elapsedSeconds
        self.caloriesKcal = caloriesKcal
        self.samples = samples
        self.pauseResumeEvents = pauseResumeEvents
    }
}

nonisolated struct HealthKitWriteOutcome: Sendable, Equatable {
    let workoutUUID: String?
    let energySampleUUID: String?
    let distanceSampleUUID: String?
    let skippedReason: String?
    let errorMessage: String?

    static func skipped(_ reason: String) -> HealthKitWriteOutcome {
        HealthKitWriteOutcome(
            workoutUUID: nil,
            energySampleUUID: nil,
            distanceSampleUUID: nil,
            skippedReason: reason,
            errorMessage: nil
        )
    }
}

nonisolated struct PedometerSample: Sendable, Equatable {
    let steps: Int
    let distanceMeters: Double?
    let currentCadence: Double?
    let floorsAscended: Int?
    let timestamp: Date
}

// MARK: - HealthStoreProviding (Single HKHealthStore Owner)

nonisolated protocol HealthStoreProviding: Sendable {
    func isHealthDataAvailable() -> Bool
    func requestAuthorization(toShare: Set<HKSampleType>, read: Set<HKObjectType>) async throws
    func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus
    func statisticsSum(type: HKQuantityType, unit: HKUnit, start: Date, end: Date) async -> Double?
    func statisticsSumResult(type: HKQuantityType, unit: HKUnit, start: Date, end: Date) async -> Result<Double?, any Error>
    func dailyStatisticsCollection(type: HKQuantityType, unit: HKUnit, days: Int) async -> [Date: Double]
    func hourlyStatisticsCollection(type: HKQuantityType, unit: HKUnit, date: Date) async -> [Double]
    func mostRecentQuantity(type: HKQuantityType, unit: HKUnit, lookbackDays: Int?) async -> Double?
    func lifetimeDistanceMeters() async -> Double
    func hasOverlappingExternalWorkout(start: Date, end: Date, overlapThreshold: Double) async -> Bool
    func saveWorkout(_ request: WorkoutSaveRequest) async -> HealthKitWriteOutcome
    func deleteWorkoutAndSamples(
        workoutUUID: String?,
        energySampleUUID: String?,
        distanceSampleUUID: String?,
        activity: ActivityType
    ) async
    func executeObserver(
        type: HKQuantityType,
        handler: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void
    ) -> HKObserverQuery
    func stopQuery(_ query: HKQuery)
    func enableBackgroundDelivery(type: HKObjectType, frequency: HKUpdateFrequency) async throws
}

extension HealthStoreProviding {
    func statisticsSumResult(
        type: HKQuantityType,
        unit: HKUnit,
        start: Date,
        end: Date
    ) async -> Result<Double?, any Error> {
        .success(await statisticsSum(type: type, unit: unit, start: start, end: end))
    }
}

nonisolated struct ExternalWorkoutRecord: Sendable, Equatable {
    let startDate: Date
    let endDate: Date
    let sourceBundleID: String
    let brandName: String?
}

/// Safety invariant: `HKHealthStore` is documented thread-safe by Apple and is immutable
/// after initialization; all queries and writes go through thread-safe HealthKit APIs.
nonisolated final class LiveHealthStoreProvider: HealthStoreProviding, @unchecked Sendable {
    static let minimumWorkoutDurationSeconds: Double = 60.0
    static let lifetimeDistanceCacheTTL: TimeInterval = 3600.0

    /// The single `HKHealthStore` instance owned by the entire app.
    private let store = HKHealthStore()
    private let lifetimeDistanceCacheLock = OSAllocatedUnfairLock<(value: Double, fetchedAt: Date)?>(initialState: nil)

    init() {}

    func invalidateLifetimeDistanceCache() {
        lifetimeDistanceCacheLock.withLock { $0 = nil }
    }

    func isHealthDataAvailable() -> Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    func requestAuthorization(toShare: Set<HKSampleType>, read: Set<HKObjectType>) async throws {
        try await store.requestAuthorization(toShare: toShare, read: read)
    }

    func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus {
        store.authorizationStatus(for: type)
    }

    func statisticsSum(type: HKQuantityType, unit: HKUnit, start: Date, end: Date) async -> Double? {
        guard case .success(let value) = await statisticsSumResult(type: type, unit: unit, start: start, end: end) else {
            return nil
        }
        return value
    }

    func statisticsSumResult(
        type: HKQuantityType,
        unit: HKUnit,
        start: Date,
        end: Date
    ) async -> Result<Double?, any Error> {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: .cumulativeSum
        )
        do {
            let statistics = try await descriptor.result(for: store)
            return .success(statistics?.sumQuantity()?.doubleValue(for: unit))
        } catch {
            return .failure(error)
        }
    }

    func dailyStatisticsCollection(type: HKQuantityType, unit: HKUnit, days: Int) async -> [Date: Double] {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        guard let start = cal.date(byAdding: .day, value: -(days - 1), to: todayStart),
              let endOfToday = cal.date(byAdding: .day, value: 1, to: todayStart) else {
            return [:]
        }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: endOfToday, options: .strictStartDate)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: .cumulativeSum,
            anchorDate: todayStart,
            intervalComponents: DateComponents(day: 1)
        )
        guard let collection = try? await descriptor.result(for: store) else { return [:] }
        var result: [Date: Double] = [:]
        collection.enumerateStatistics(from: start, to: Date()) { stats, _ in
            let day = cal.startOfDay(for: stats.startDate)
            result[day] = stats.sumQuantity()?.doubleValue(for: unit) ?? 0
        }
        return result
    }

    func hourlyStatisticsCollection(type: HKQuantityType, unit: HKUnit, date: Date) async -> [Double] {
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: date)
        guard let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) else {
            return Array(repeating: 0, count: 24)
        }
        let predicate = HKQuery.predicateForSamples(withStart: dayStart, end: dayEnd, options: .strictStartDate)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: .cumulativeSum,
            anchorDate: dayStart,
            intervalComponents: DateComponents(hour: 1)
        )
        guard let collection = try? await descriptor.result(for: store) else {
            return Array(repeating: 0, count: 24)
        }
        var buckets = Array(repeating: 0.0, count: 24)
        collection.enumerateStatistics(from: dayStart, to: dayEnd) { stats, _ in
            let hr = cal.component(.hour, from: stats.startDate)
            if (0..<24).contains(hr) {
                buckets[hr] = stats.sumQuantity()?.doubleValue(for: unit) ?? 0
            }
        }
        return buckets
    }

    func mostRecentQuantity(type: HKQuantityType, unit: HKUnit, lookbackDays: Int?) async -> Double? {
        let predicate: NSPredicate?
        if let lookbackDays,
           let start = Calendar.current.date(byAdding: .day, value: -lookbackDays, to: Date()) {
            predicate = HKQuery.predicateForSamples(withStart: start, end: nil, options: .strictStartDate)
        } else {
            predicate = nil
        }

        let descriptor = HKSampleQueryDescriptor<HKQuantitySample>(
            predicates: [.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1
        )
        return (try? await descriptor.result(for: store).first)?.quantity.doubleValue(for: unit)
    }

    func lifetimeDistanceMeters() async -> Double {
        let now = Date()
        if let cached = lifetimeDistanceCacheLock.withLock({ $0 }),
           now.timeIntervalSince(cached.fetchedAt) < Self.lifetimeDistanceCacheTTL {
            return cached.value
        }
        guard let type = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning) else { return 0 }
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: type),
            options: .cumulativeSum
        )
        let stats = try? await descriptor.result(for: store)
        let value = max(0, stats?.sumQuantity()?.doubleValue(for: .meter()) ?? 0)
        lifetimeDistanceCacheLock.withLock { $0 = (value: value, fetchedAt: now) }
        return value
    }

    nonisolated static func hasExternalWorkoutOverlap(
        targetStart: Date,
        targetEnd: Date,
        existingWorkouts: [ExternalWorkoutRecord],
        overlapThreshold: Double = 0.70
    ) -> Bool {
        let targetDuration = targetEnd.timeIntervalSince(targetStart)
        guard targetDuration > 0 else { return false }

        let ownPrefix = EcosystemSyncManager.sourceBundleID + "."
        for workout in existingWorkouts {
            if workout.sourceBundleID == EcosystemSyncManager.sourceBundleID
                || workout.sourceBundleID.hasPrefix(ownPrefix)
                || workout.brandName == EcosystemSyncManager.healthKitBrandName {
                continue
            }
            let overlapStart = max(targetStart, workout.startDate)
            let overlapEnd = min(targetEnd, workout.endDate)
            let overlapSeconds = max(0, overlapEnd.timeIntervalSince(overlapStart))
            if (overlapSeconds / targetDuration) >= overlapThreshold {
                return true
            }
        }
        return false
    }

    func hasOverlappingExternalWorkout(start: Date, end: Date, overlapThreshold: Double) async -> Bool {
        guard isHealthDataAvailable() else { return false }
        let targetDuration = end.timeIntervalSince(start)
        guard targetDuration > 0 else { return false }

        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let descriptor = HKSampleQueryDescriptor<HKWorkout>(
            predicates: [.workout(predicate)],
            sortDescriptors: []
        )

        guard let workouts = try? await descriptor.result(for: store) else { return false }
        let records = workouts.map { workout in
            ExternalWorkoutRecord(
                startDate: workout.startDate,
                endDate: workout.endDate,
                sourceBundleID: workout.sourceRevision.source.bundleIdentifier,
                brandName: workout.metadata?[HKMetadataKeyWorkoutBrandName] as? String
            )
        }
        return Self.hasExternalWorkoutOverlap(
            targetStart: start,
            targetEnd: end,
            existingWorkouts: records,
            overlapThreshold: overlapThreshold
        )
    }

    func saveWorkout(_ request: WorkoutSaveRequest) async -> HealthKitWriteOutcome {
        guard isHealthDataAvailable() else {
            return .skipped("healthkit_unavailable")
        }
        guard request.elapsedSeconds >= Self.minimumWorkoutDurationSeconds else {
            return .skipped("duration_under_60s")
        }

        let workoutType = HKObjectType.workoutType()
        guard store.authorizationStatus(for: workoutType) == .sharingAuthorized else {
            return .skipped("workout_write_unauthorized")
        }

        let overlapsExternal = await hasOverlappingExternalWorkout(
            start: request.startedAt,
            end: request.endedAt,
            overlapThreshold: 0.70
        )
        if overlapsExternal {
            return .skipped("overlapping_external_workout")
        }

        let config = HKWorkoutConfiguration()
        config.activityType = request.activity.healthKitActivityType
        config.locationType = .outdoor

        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        let routeBuilder: HKWorkoutRouteBuilder?
        if store.authorizationStatus(for: HKSeriesType.workoutRoute()) == .sharingAuthorized {
            routeBuilder = HKWorkoutRouteBuilder(healthStore: store, device: .local())
        } else {
            routeBuilder = nil
        }

        let baseSyncID = "com.borisdev.Stepper.workout.\(request.sessionID.uuidString)"

        do {
            try await builder.beginCollection(at: request.startedAt)

            var samples: [HKSample] = []
            var distanceSampleUUID: String?
            var energySampleUUID: String?

            if request.distanceMeters > 0,
               let distanceType = HKQuantityType.quantityType(forIdentifier: request.activity.distanceQuantityIdentifier),
               store.authorizationStatus(for: distanceType) == .sharingAuthorized {
                let quantity = HKQuantity(unit: .meter(), doubleValue: request.distanceMeters)
                let sample = HKQuantitySample(
                    type: distanceType,
                    quantity: quantity,
                    start: request.startedAt,
                    end: request.endedAt,
                    metadata: [
                        HKMetadataKeySyncIdentifier: "\(baseSyncID).distance",
                        HKMetadataKeySyncVersion: 1
                    ]
                )
                samples.append(sample)
                distanceSampleUUID = sample.uuid.uuidString
            }

            if request.caloriesKcal > 0,
               let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
               store.authorizationStatus(for: energyType) == .sharingAuthorized {
                let quantity = HKQuantity(unit: .kilocalorie(), doubleValue: request.caloriesKcal)
                let sample = HKQuantitySample(
                    type: energyType,
                    quantity: quantity,
                    start: request.startedAt,
                    end: request.endedAt,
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

            let hkEvents: [HKWorkoutEvent] = request.pauseResumeEvents
                .sorted { $0.date < $1.date }
                .compactMap { event in
                    guard event.date >= request.startedAt && event.date <= request.endedAt else {
                        return nil
                    }
                    let type: HKWorkoutEventType = event.kind == .pause ? .pause : .resume
                    return HKWorkoutEvent(type: type, dateInterval: DateInterval(start: event.date, duration: 0), metadata: nil)
                }
            if !hkEvents.isEmpty {
                try await builder.addWorkoutEvents(hkEvents)
            }

            try await builder.addMetadata([
                HKMetadataKeyWorkoutBrandName: EcosystemSyncManager.healthKitBrandName,
                HKMetadataKeySyncIdentifier: baseSyncID,
                HKMetadataKeySyncVersion: 1,
                HKMetadataKeyIndoorWorkout: false
            ])

            try await builder.endCollection(at: request.endedAt)
            let workout = try await builder.finishWorkout()
            invalidateLifetimeDistanceCache()

            if let routeBuilder, !request.samples.isEmpty, let workout {
                do {
                    try await routeBuilder.insertRouteData(request.samples.map(\.clLocation))
                    _ = try await routeBuilder.finishRoute(with: workout, metadata: nil)
                } catch {
                    #if DEBUG
                    print("[LiveHealthStoreProvider] Route export warning: \(error.localizedDescription)")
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

    func deleteWorkoutAndSamples(
        workoutUUID: String?,
        energySampleUUID: String?,
        distanceSampleUUID: String?,
        activity: ActivityType
    ) async {
        guard isHealthDataAvailable() else { return }

        if let energySampleUUID, let uuid = UUID(uuidString: energySampleUUID),
           let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
           store.authorizationStatus(for: energyType) == .sharingAuthorized {
            await deleteQuantitySample(type: energyType, uuid: uuid)
        }

        if let distanceSampleUUID, let uuid = UUID(uuidString: distanceSampleUUID) {
            if let distType = HKQuantityType.quantityType(forIdentifier: activity.distanceQuantityIdentifier),
               store.authorizationStatus(for: distType) == .sharingAuthorized {
                await deleteQuantitySample(type: distType, uuid: uuid)
            }
        }

        if let workoutUUID, let uuid = UUID(uuidString: workoutUUID),
           store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized {
            let predicate = HKQuery.predicateForObject(with: uuid)
            let descriptor = HKSampleQueryDescriptor<HKWorkout>(
                predicates: [.workout(predicate)],
                sortDescriptors: []
            )
            if let workout = try? await descriptor.result(for: store).first {
                if store.authorizationStatus(for: HKSeriesType.workoutRoute()) == .sharingAuthorized {
                    let routePredicate = HKQuery.predicateForObjects(from: workout)
                    let routeDescriptor = HKSampleQueryDescriptor<HKWorkoutRoute>(
                        predicates: [.workoutRoute(routePredicate)],
                        sortDescriptors: []
                    )
                    if let routes = try? await routeDescriptor.result(for: store) {
                        for route in routes {
                            try? await store.delete(route)
                        }
                    }
                }
                try? await store.delete(workout)
            }
        }
        invalidateLifetimeDistanceCache()
    }

    func executeObserver(
        type: HKQuantityType,
        handler: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void
    ) -> HKObserverQuery {
        let observer = HKObserverQuery(sampleType: type, predicate: nil) { _, completionHandler, error in
            guard error == nil else {
                completionHandler()
                return
            }
            // Safety invariant: Apple HealthKit permits invoking HKObserverQueryCompletionHandler
            // from any queue once background work finishes.
            nonisolated(unsafe) let done = completionHandler
            handler {
                done()
            }
        }
        store.execute(observer)
        return observer
    }

    func stopQuery(_ query: HKQuery) {
        store.stop(query)
    }

    func enableBackgroundDelivery(type: HKObjectType, frequency: HKUpdateFrequency) async throws {
        try await store.enableBackgroundDelivery(for: type, frequency: frequency)
    }

    private func deleteQuantitySample(type: HKQuantityType, uuid: UUID) async {
        let predicate = HKQuery.predicateForObject(with: uuid)
        let descriptor = HKSampleQueryDescriptor<HKQuantitySample>(
            predicates: [.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: []
        )
        if let sample = try? await descriptor.result(for: store).first {
            try? await store.delete(sample)
        }
    }
}

// MARK: - PedometerProviding

nonisolated protocol PedometerProviding: Sendable {
    var isStepCountingAvailable: Bool { get }
    var isCadenceAvailable: Bool { get }
    var isFloorCountingAvailable: Bool { get }
    var authorizationStatus: CMAuthorizationStatus { get }
    func startUpdates(from start: Date) -> AsyncStream<PedometerSample>
    func stopUpdates()
}

/// Safety invariant: `CMPedometer` lifecycle calls (`startUpdates` / `stopUpdates`) are
/// serialized through `pedometerLock` so `AsyncStream.onTermination` (arbitrary executor)
/// never races against MainActor-initiated restarts.
nonisolated final class LivePedometerProvider: PedometerProviding, @unchecked Sendable {
    private let pedometer = CMPedometer()
    private let pedometerLock = OSAllocatedUnfairLock()
    private let activeTokenLock = OSAllocatedUnfairLock<UUID?>(initialState: nil)

    init() {}

    var isStepCountingAvailable: Bool { CMPedometer.isStepCountingAvailable() }
    var isCadenceAvailable: Bool { CMPedometer.isCadenceAvailable() }
    var isFloorCountingAvailable: Bool { CMPedometer.isFloorCountingAvailable() }
    var authorizationStatus: CMAuthorizationStatus { CMPedometer.authorizationStatus() }

    func startUpdates(from start: Date) -> AsyncStream<PedometerSample> {
        let token = UUID()
        return AsyncStream { continuation in
            guard CMPedometer.isStepCountingAvailable() else {
                continuation.finish()
                return
            }

            activeTokenLock.withLock { $0 = token }
            pedometerLock.withLock {
                pedometer.startUpdates(from: start) { data, error in
                    guard error == nil, let data else { return }
                    let sample = PedometerSample(
                        steps: max(0, data.numberOfSteps.intValue),
                        distanceMeters: data.distance?.doubleValue,
                        currentCadence: data.currentCadence?.doubleValue,
                        floorsAscended: data.floorsAscended?.intValue,
                        timestamp: data.endDate
                    )
                    continuation.yield(sample)
                }
            }

            continuation.onTermination = { [weak self] _ in
                guard let self else { return }
                let shouldStop = self.activeTokenLock.withLock { current -> Bool in
                    guard current == token else { return false }
                    current = nil
                    return true
                }
                if shouldStop {
                    self.stopUpdates()
                }
            }
        }
    }

    func stopUpdates() {
        activeTokenLock.withLock { $0 = nil }
        pedometerLock.withLock {
            pedometer.stopUpdates()
        }
    }
}

// MARK: - EcosystemSyncing

@MainActor
protocol EcosystemSyncing: AnyObject {
    var workoutTrackerCaloriesToday: Int { get }
    var sharedWaterLitersToday: Double? { get }
    var workoutTrackerWidgetSummary: WorkoutTrackerWidgetSummary? { get }

    // swiftlint:disable:next function_parameter_count
    func publishDailySnapshot(
        for date: Date,
        steps: Int,
        stepGoal: Int,
        distanceMeters: Double,
        activeCaloriesBurned: Int,
        streakDays: Int,
        recentDailySteps: [Date: Double],
        context: ModelContext?,
        activeIslandID: String?,
        distanceUnitRaw: String?,
        ecosystemDefaults: UserDefaults?,
        stepperDefaults: UserDefaults?
    )

    func recomputeStepperDailyWorkouts(
        for date: Date,
        in context: ModelContext,
        ecosystemDefaults: UserDefaults?
    )

    func readStepperActivityPayload(
        for date: Date,
        ecosystemDefaults: UserDefaults?
    ) -> StepperDailyActivityPayload?

    func refreshEcosystemReadState(for date: Date, ecosystemDefaults: UserDefaults?)
    func clearStepperEcosystemState(ecosystemDefaults: UserDefaults?, stepperDefaults: UserDefaults?)
}

extension EcosystemSyncing {
    func publishDailySnapshot(
        for date: Date = Date(),
        steps: Int,
        stepGoal: Int,
        distanceMeters: Double,
        activeCaloriesBurned: Int,
        streakDays: Int,
        recentDailySteps: [Date: Double] = [:],
        context: ModelContext? = nil
    ) {
        publishDailySnapshot(
            for: date,
            steps: steps,
            stepGoal: stepGoal,
            distanceMeters: distanceMeters,
            activeCaloriesBurned: activeCaloriesBurned,
            streakDays: streakDays,
            recentDailySteps: recentDailySteps,
            context: context,
            activeIslandID: nil,
            distanceUnitRaw: nil,
            ecosystemDefaults: nil,
            stepperDefaults: nil
        )
    }

    func recomputeStepperDailyWorkouts(for date: Date, in context: ModelContext) {
        recomputeStepperDailyWorkouts(for: date, in: context, ecosystemDefaults: nil)
    }

    /// Recomputes both `startedAt` and `endedAt` calendar days when a workout spans midnight.
    func recomputeStepperDailyWorkouts(from startedAt: Date, to endedAt: Date, in context: ModelContext) {
        let cal = Calendar.current
        let startDay = cal.startOfDay(for: startedAt)
        let endDay = cal.startOfDay(for: endedAt)
        recomputeStepperDailyWorkouts(for: startDay, in: context, ecosystemDefaults: nil)
        if endDay != startDay {
            recomputeStepperDailyWorkouts(for: endDay, in: context, ecosystemDefaults: nil)
        }
    }

    func refreshEcosystemReadState(for date: Date = Date()) {
        refreshEcosystemReadState(for: date, ecosystemDefaults: nil)
    }

    func clearStepperEcosystemState() {
        clearStepperEcosystemState(ecosystemDefaults: nil, stepperDefaults: nil)
    }
}

// MARK: - WorkoutCloudSyncing (Strictly Sendable DTO Boundary)

nonisolated protocol WorkoutCloudSyncing: Sendable {
    func push(_ dto: WorkoutSessionDTO) async
    func fetchAll() async -> [WorkoutSessionDTO]
    func delete(sessionID: UUID) async
    func deleteAllForCurrentUser() async
}

// MARK: - AICoachServing

@MainActor
protocol AICoachServing: AnyObject {
    var transcript: [AICoachService.Turn] { get }
    var isThinking: Bool { get }
    var lastError: String? { get set }

    @discardableResult
    func ask(_ prompt: String) async -> String
    func resetConversation()
}
