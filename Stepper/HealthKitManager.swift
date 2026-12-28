//
//  HealthKitManager.swift
//  Stepper
//
//  Reads daily steps, distance and heart rate from HealthKit. Writes nothing
//  yet — workout writes are added in PR #3 once the GPS session ends.
//
//  HealthKit is unavailable on iPad and on the iOS simulator's "iPad"
//  destination, so all callers must tolerate `isAvailable == false`. The
//  manager exposes simple `Double` outputs so existing UI can drop the
//  hardcoded `steps = 6432` placeholder without restructuring views.
//

import Foundation
import HealthKit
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
    /// Apple Exercise minutes today, or `nil` if unknown. iOS counts a
    /// minute when the user moves at brisk-walk intensity or above.
    private(set) var todayExerciseMinutes: Double?
    /// Most recent heart-rate sample (BPM), or `nil` if unknown.
    private(set) var latestHeartRate: Double?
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

    /// `HKHealthStore` conforms to `Sendable` and is thread-safe per Apple's
    /// docs. Holding a single retained instance keeps the underlying object
    /// alive for the lifetime of the manager — creating a throwaway store
    /// per query (the previous implementation) risked ARC deallocating it
    /// before the completion handler fired, which would suspend
    /// `withCheckedContinuation` forever.
    private nonisolated let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// True only when **every** metric we queried came back nil. HealthKit
    /// hides read-authorization status by design, so this is the strongest
    /// proxy we have for "the user denied access" — a single non-nil value
    /// proves that at least one read succeeded and the rest are simply
    /// genuinely zero today (e.g. early morning).
    var allMetricsUnavailable: Bool {
        todaySteps == nil &&
        todayDistanceMeters == nil &&
        todayActiveKilocalories == nil &&
        todayExerciseMinutes == nil
    }

    private var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = []
        if let steps = HKObjectType.quantityType(forIdentifier: .stepCount) { types.insert(steps) }
        if let distance = HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning) { types.insert(distance) }
        if let hr = HKObjectType.quantityType(forIdentifier: .heartRate) { types.insert(hr) }
        if let energy = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) { types.insert(energy) }
        if let exercise = HKObjectType.quantityType(forIdentifier: .appleExerciseTime) { types.insert(exercise) }
        if let stepLen = HKObjectType.quantityType(forIdentifier: .walkingStepLength) { types.insert(stepLen) }
        if let asym = HKObjectType.quantityType(forIdentifier: .walkingAsymmetryPercentage) { types.insert(asym) }
        return types
    }

    private var writeTypes: Set<HKSampleType> {
        var types: Set<HKSampleType> = []
        types.insert(HKObjectType.workoutType())
        if let route = HKSeriesType.workoutRoute() as HKSampleType? {
            types.insert(route)
        }
        return types
    }

    /// Asks the user for HealthKit permission. iOS will only show the system
    /// sheet the first time; subsequent calls are no-ops.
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
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Pulls today's totals + latest HR. Call after authorization, on app
    /// foregrounding, or on a pull-to-refresh gesture.
    func refreshAll() async {
        guard isAvailable else { return }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.refreshSteps() }
            group.addTask { await self.refreshDistance() }
            group.addTask { await self.refreshHeartRate() }
            group.addTask { await self.refreshActiveEnergy() }
            group.addTask { await self.refreshExerciseTime() }
            group.addTask { await self.refreshRecentDailySteps() }
            group.addTask { await self.refreshGaitMetrics() }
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

    // MARK: - Queries

    private func refreshSteps() async {
        guard let type = HKObjectType.quantityType(forIdentifier: .stepCount) else { return }
        if let total = await sumQuantityToday(type: type, unit: .count()) {
            self.todaySteps = total
        }
    }

    private func refreshDistance() async {
        guard let type = HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning) else { return }
        if let total = await sumQuantityToday(type: type, unit: HKUnit.meter()) {
            self.todayDistanceMeters = total
        }
    }

    private func refreshHeartRate() async {
        guard let type = HKObjectType.quantityType(forIdentifier: .heartRate) else { return }
        if let bpm = await mostRecentHeartRate(type: type) {
            self.latestHeartRate = bpm
        }
    }

    private func refreshActiveEnergy() async {
        guard let type = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) else { return }
        if let total = await sumQuantityToday(type: type, unit: .kilocalorie()) {
            self.todayActiveKilocalories = total
        }
    }

    private func refreshExerciseTime() async {
        guard let type = HKObjectType.quantityType(forIdentifier: .appleExerciseTime) else { return }
        if let total = await sumQuantityToday(type: type, unit: .minute()) {
            self.todayExerciseMinutes = total
        }
    }

    private func refreshRecentDailySteps() async {
        guard let type = HKObjectType.quantityType(forIdentifier: .stepCount) else { return }
        let map = await queryDailyStepCollection(type: type, days: 35)
        if !map.isEmpty {
            self.recentDailySteps = map
        }
    }

    private func refreshGaitMetrics() async {
        if let lenType = HKObjectType.quantityType(forIdentifier: .walkingStepLength),
           let cm = await mostRecentQuantity(type: lenType, unit: HKUnit.meterUnit(with: .centi)) {
            self.walkingStepLengthCm = cm
        }
        if let asymType = HKObjectType.quantityType(forIdentifier: .walkingAsymmetryPercentage),
           let frac = await mostRecentQuantity(type: asymType, unit: .percent()) {
            self.walkingAsymmetryPercent = frac * 100.0
        }
    }

    // MARK: - Lower-level helpers (nonisolated to run off the main actor)

    private nonisolated func mostRecentQuantity(type: HKQuantityType, unit: HKUnit) async -> Double? {
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: nil,
                limit: 1,
                sortDescriptors: [sort]
            ) { _, samples, _ in
                let val = (samples?.first as? HKQuantitySample)?.quantity.doubleValue(for: unit)
                continuation.resume(returning: val)
            }
            store.execute(query)
        }
    }

    private nonisolated func queryDailyStepCollection(type: HKQuantityType, days: Int) async -> [Date: Double] {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        guard let start = cal.date(byAdding: .day, value: -(days - 1), to: todayStart) else { return [:] }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)
        let interval = DateComponents(day: 1)
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum,
                anchorDate: todayStart,
                intervalComponents: interval
            )
            query.initialResultsHandler = { _, collection, _ in
                var result: [Date: Double] = [:]
                collection?.enumerateStatistics(from: start, to: Date()) { stats, _ in
                    let day = cal.startOfDay(for: stats.startDate)
                    result[day] = stats.sumQuantity()?.doubleValue(for: .count()) ?? 0
                }
                continuation.resume(returning: result)
            }
            store.execute(query)
        }
    }

    private nonisolated func queryHourlySteps(type: HKQuantityType, for date: Date) async -> [Double] {
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: date)
        guard let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) else {
            return Array(repeating: 0, count: 24)
        }
        let predicate = HKQuery.predicateForSamples(withStart: dayStart, end: dayEnd, options: .strictStartDate)
        let interval = DateComponents(hour: 1)
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum,
                anchorDate: dayStart,
                intervalComponents: interval
            )
            query.initialResultsHandler = { _, collection, _ in
                var buckets = Array(repeating: 0.0, count: 24)
                collection?.enumerateStatistics(from: dayStart, to: dayEnd) { stats, _ in
                    let hr = cal.component(.hour, from: stats.startDate)
                    if (0..<24).contains(hr) {
                        buckets[hr] = stats.sumQuantity()?.doubleValue(for: .count()) ?? 0
                    }
                }
                continuation.resume(returning: buckets)
            }
            store.execute(query)
        }
    }

    private nonisolated func sumQuantityToday(type: HKQuantityType, unit: HKUnit) async -> Double? {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let end = Date()
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(
                quantityType: type,
                quantitySamplePredicate: predicate,
                options: .cumulativeSum
            ) { _, statistics, _ in
                continuation.resume(returning: statistics?.sumQuantity()?.doubleValue(for: unit))
            }
            store.execute(query)
        }
    }

    private nonisolated func mostRecentHeartRate(type: HKQuantityType) async -> Double? {
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(
                sampleType: type,
                predicate: nil,
                limit: 1,
                sortDescriptors: [sort]
            ) { _, samples, _ in
                let bpm = (samples?.first as? HKQuantitySample)?
                    .quantity.doubleValue(for: HKUnit(from: "count/min"))
                continuation.resume(returning: bpm)
            }
            store.execute(query)
        }
    }
}
