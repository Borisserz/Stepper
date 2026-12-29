//
//  HealthKitManager.swift
//  Stepper
//
//  Single HealthKit store owner for Stepper:
//  - Reads daily steps, distance, active energy, exercise time, heart rate,
//    gait metrics, body mass (for MET calories), and external workouts (for
//    overlap deduplication).
//  - Requests full write permissions needed by `WorkoutRecorder` (workouts,
//    routes, activeEnergyBurned, distanceWalkingRunning, distanceCycling).
//  - Never writes `.stepCount` or ambient active energy so steps & calories
//    are never double-counted across Apple Health, FoodTracker, and WorkoutTracker.
//

import Foundation
import HealthKit
import SwiftData
import SwiftUI

@MainActor
@Observable
final class HealthKitManager {
    /// Total steps taken today (midnight → now), or `nil` if unknown.
    private(set) var todaySteps: Double?
    /// Total walking + running distance today (metres), or `nil` if unknown.
    private(set) var todayDistanceMeters: Double?
    /// Active energy burned today (kcal), or `nil` if unknown.
    private(set) var todayActiveKilocalories: Double?
    /// Apple Exercise minutes today, or `nil` if unknown.
    private(set) var todayExerciseMinutes: Double?
    /// Most recent heart-rate sample (BPM), or `nil` if unknown.
    private(set) var latestHeartRate: Double?
    /// Most recent body mass in kilograms (90-day lookback) for accurate MET calorie calc.
    private(set) var latestBodyMassKg: Double?
    /// Daily step totals keyed by start-of-day Date over the last 35 days.
    private(set) var recentDailySteps: [Date: Double] = [:]
    /// Latest walking step length in centimetres from iPhone motion sensors.
    private(set) var walkingStepLengthCm: Double?
    /// Latest walking asymmetry percentage (0...100) from Apple Health.
    private(set) var walkingAsymmetryPercent: Double?
    /// Last error message surfaced to the UI.
    var lastError: String?
    /// True once `requestAuthorization()` returned without throwing.
    private(set) var hasRequestedAuthorization: Bool = false

    /// Single shared thread-safe `HKHealthStore` reused across `HealthKitManager` and `WorkoutRecorder`.
    nonisolated let store = HKHealthStore()
    private var stepObserverQuery: HKObserverQuery?

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    var allMetricsUnavailable: Bool {
        todaySteps == nil &&
        todayDistanceMeters == nil &&
        todayActiveKilocalories == nil &&
        todayExerciseMinutes == nil
    }

    private var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [HKObjectType.workoutType()]
        let identifiers: [HKQuantityTypeIdentifier] = [
            .stepCount,
            .distanceWalkingRunning,
            .heartRate,
            .activeEnergyBurned,
            .appleExerciseTime,
            .walkingStepLength,
            .walkingAsymmetryPercentage,
            .bodyMass
        ]
        for id in identifiers {
            if let type = HKObjectType.quantityType(forIdentifier: id) {
                types.insert(type)
            }
        }
        return types
    }

    private var writeTypes: Set<HKSampleType> {
        var types: Set<HKSampleType> = [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute()
        ]
        let identifiers: [HKQuantityTypeIdentifier] = [
            .activeEnergyBurned,
            .distanceWalkingRunning,
            .distanceCycling
        ]
        for id in identifiers {
            if let type = HKObjectType.quantityType(forIdentifier: id) {
                types.insert(type)
            }
        }
        return types
    }

    /// Asks the user for HealthKit permission. iOS only presents the sheet when undetermined types exist.
    func requestAuthorization() async {
        guard isAvailable else {
            lastError = NSLocalizedString("health.error.unavailable",
                                          value: "Apple Health is not available on this device.",
                                          comment: "")
            return
        }
        do {
            try await store.requestAuthorization(toShare: writeTypes, read: readTypes)
            hasRequestedAuthorization = true
            await refreshAll()
            await setupBackgroundDelivery()
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Pulls today's totals + latest HR + body mass, then publishes Stepper's additive App Group snapshot.
    func refreshAll(context: ModelContext? = nil) async {
        guard isAvailable else { return }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.refreshSteps() }
            group.addTask { await self.refreshDistance() }
            group.addTask { await self.refreshHeartRate() }
            group.addTask { await self.refreshActiveEnergy() }
            group.addTask { await self.refreshExerciseTime() }
            group.addTask { await self.refreshRecentDailySteps() }
            group.addTask { await self.refreshGaitMetrics() }
            group.addTask { await self.refreshBodyMass() }
        }
        publishEcosystemSnapshot(context: context)
    }

    /// Registers a single `HKObserverQuery` + hourly background delivery for `.stepCount`
    /// so widgets and ecosystem snapshots stay fresh in the background.
    func setupBackgroundDelivery() async {
        guard isAvailable,
              stepObserverQuery == nil,
              let stepType = HKObjectType.quantityType(forIdentifier: .stepCount) else { return }

        let observer = HKObserverQuery(sampleType: stepType, predicate: nil) { [weak self] _, completionHandler, error in
            guard error == nil else {
                completionHandler()
                return
            }
            Task { @MainActor [weak self] in
                defer { completionHandler() }
                guard let self else { return }
                await self.refreshSteps()
                await self.refreshDistance()
                await self.refreshActiveEnergy()
                self.publishEcosystemSnapshot(context: nil)
            }
        }
        stepObserverQuery = observer
        store.execute(observer)

        do {
            try await store.enableBackgroundDelivery(for: stepType, frequency: .hourly)
        } catch {
            // Simulator does not support background delivery; fail silently without disrupting UI.
            #if DEBUG
            print("[HealthKit] Background delivery unavailable: \(error.localizedDescription)")
            #endif
        }
    }

    /// Consecutive days meeting `goal` steps (ending today or yesterday).
    func currentStreakDays(goal: Double) -> Int {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var streak = 0
        var cursor = today
        let todayTotal = todaySteps ?? recentDailySteps[today] ?? 0
        if todayTotal >= goal {
            streak = 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: cursor) else { return streak }
            cursor = prev
        } else {
            guard let prev = cal.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = prev
        }
        while (recentDailySteps[cursor] ?? 0) >= goal && streak < 365 {
            streak += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = prev
        }
        return streak
    }

    /// Fetches 24 hourly step buckets for a given calendar day.
    func fetchHourlySteps(for date: Date) async -> [Double] {
        guard isAvailable,
              let type = HKObjectType.quantityType(forIdentifier: .stepCount) else {
            return Array(repeating: 0, count: 24)
        }
        return await queryHourlySteps(type: type, for: date)
    }

    // MARK: - Cross-App Deduplication & Deletion Helpers

    /// Returns `true` if any external (non-Stepper) `HKWorkout` overlaps at least `overlapThreshold`
    /// (default 70%) of `[start, end]`, preventing duplicate Apple Watch / WorkoutTracker sessions.
    nonisolated static func hasOverlappingExternalWorkout(
        in store: HKHealthStore,
        start: Date,
        end: Date,
        overlapThreshold: Double = 0.70
    ) async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        let targetDuration = end.timeIntervalSince(start)
        guard targetDuration > 0 else { return false }

        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        let descriptor = HKSampleQueryDescriptor<HKWorkout>(
            predicates: [.workout(predicate)],
            sortDescriptors: []
        )

        guard let workouts = try? await descriptor.result(for: store) else { return false }
        for workout in workouts {
            let bundleID = workout.sourceRevision.source.bundleIdentifier
            let brand = workout.metadata?[HKMetadataKeyWorkoutBrandName] as? String
            if bundleID == EcosystemSyncManager.sourceBundleID
                || brand == EcosystemSyncManager.healthKitBrandName {
                continue
            }
            let overlapStart = max(start, workout.startDate)
            let overlapEnd = min(end, workout.endDate)
            let overlapSeconds = max(0, overlapEnd.timeIntervalSince(overlapStart))
            if (overlapSeconds / targetDuration) >= overlapThreshold {
                return true
            }
        }
        return false
    }

    /// Deletes Stepper-owned HealthKit workout + associated energy/distance samples by exact UUID.
    nonisolated func deleteWorkoutAndSamples(
        workoutUUID: String?,
        energySampleUUID: String?,
        distanceSampleUUID: String?,
        activity: ActivityType
    ) async {
        guard HKHealthStore.isHealthDataAvailable() else { return }

        if let energySampleUUID, let uuid = UUID(uuidString: energySampleUUID),
           let energyType = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
           store.authorizationStatus(for: energyType) == .sharingAuthorized {
            await deleteQuantitySample(type: energyType, uuid: uuid)
        }

        if let distanceSampleUUID, let uuid = UUID(uuidString: distanceSampleUUID) {
            let distID: HKQuantityTypeIdentifier = (activity == .ride) ? .distanceCycling : .distanceWalkingRunning
            if let distType = HKQuantityType.quantityType(forIdentifier: distID),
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
                try? await store.delete(workout)
            }
        }
    }

    // MARK: - Ecosystem Snapshot Publishing

    private func publishEcosystemSnapshot(context: ModelContext?) {
        let rawGoal = UserDefaults.standard.double(forKey: "dailyStepGoal")
        let goal = rawGoal >= 1_000 ? rawGoal : 10_000
        let streak = currentStreakDays(goal: goal)

        EcosystemSyncManager.shared.publishDailySnapshot(
            for: Date(),
            steps: Int((todaySteps ?? 0).rounded()),
            stepGoal: Int(goal.rounded()),
            distanceMeters: todayDistanceMeters ?? 0,
            activeCaloriesBurned: Int((todayActiveKilocalories ?? 0).rounded()),
            streakDays: streak,
            recentDailySteps: recentDailySteps,
            context: context
        )
        EcosystemSyncManager.shared.refreshEcosystemReadState()
    }

    // MARK: - Queries

    private func refreshSteps() async {
        guard let type = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return }
        if let total = await sumQuantityToday(type: type, unit: .count()) {
            self.todaySteps = total
        }
    }

    private func refreshDistance() async {
        guard let type = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning) else { return }
        if let total = await sumQuantityToday(type: type, unit: .meter()) {
            self.todayDistanceMeters = total
        }
    }

    private func refreshHeartRate() async {
        guard let type = HKQuantityType.quantityType(forIdentifier: .heartRate) else { return }
        if let bpm = await mostRecentQuantity(type: type, unit: HKUnit.count().unitDivided(by: .minute()), lookbackDays: nil) {
            self.latestHeartRate = bpm
        }
    }

    private func refreshActiveEnergy() async {
        guard let type = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned) else { return }
        if let total = await sumQuantityToday(type: type, unit: .kilocalorie()) {
            self.todayActiveKilocalories = total
        }
    }

    private func refreshExerciseTime() async {
        guard let type = HKQuantityType.quantityType(forIdentifier: .appleExerciseTime) else { return }
        if let total = await sumQuantityToday(type: type, unit: .minute()) {
            self.todayExerciseMinutes = total
        }
    }

    private func refreshRecentDailySteps() async {
        guard let type = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return }
        let map = await queryDailyStepCollection(type: type, days: 35)
        if !map.isEmpty {
            self.recentDailySteps = map
        }
    }

    private func refreshGaitMetrics() async {
        if let lenType = HKQuantityType.quantityType(forIdentifier: .walkingStepLength),
           let cm = await mostRecentQuantity(type: lenType, unit: HKUnit.meterUnit(with: .centi), lookbackDays: nil) {
            self.walkingStepLengthCm = cm
        }
        if let asymType = HKQuantityType.quantityType(forIdentifier: .walkingAsymmetryPercentage),
           let frac = await mostRecentQuantity(type: asymType, unit: .percent(), lookbackDays: nil) {
            self.walkingAsymmetryPercent = frac * 100.0
        }
    }

    private func refreshBodyMass() async {
        guard let massType = HKQuantityType.quantityType(forIdentifier: .bodyMass) else { return }
        if let kg = await mostRecentQuantity(type: massType, unit: .gramUnit(with: .kilo), lookbackDays: 90), kg > 10 {
            self.latestBodyMassKg = kg
        }
    }

    // MARK: - Modern Async Descriptor Helpers (nonisolated off main actor)

    private nonisolated func deleteQuantitySample(type: HKQuantityType, uuid: UUID) async {
        let predicate = HKQuery.predicateForObject(with: uuid)
        let descriptor = HKSampleQueryDescriptor<HKQuantitySample>(
            predicates: [.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: []
        )
        if let sample = try? await descriptor.result(for: store).first {
            try? await store.delete(sample)
        }
    }

    private nonisolated func mostRecentQuantity(type: HKQuantityType, unit: HKUnit, lookbackDays: Int?) async -> Double? {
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

    private nonisolated func queryDailyStepCollection(type: HKQuantityType, days: Int) async -> [Date: Double] {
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
            result[day] = stats.sumQuantity()?.doubleValue(for: .count()) ?? 0
        }
        return result
    }

    private nonisolated func queryHourlySteps(type: HKQuantityType, for date: Date) async -> [Double] {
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
                buckets[hr] = stats.sumQuantity()?.doubleValue(for: .count()) ?? 0
            }
        }
        return buckets
    }

    private nonisolated func sumQuantityToday(type: HKQuantityType, unit: HKUnit) async -> Double? {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: .cumulativeSum
        )
        let statistics = try? await descriptor.result(for: store)
        return statistics?.sumQuantity()?.doubleValue(for: unit)
    }
}
