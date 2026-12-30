//
//  HealthKitManager.swift
//  Stepper
//
//  Observable HealthKit facade backed by an injected `HealthStoreProviding`
//  (single `HKHealthStore` owner across the app). Handles midnight rollover,
//  lifetime distance for Expeditions, background step observation, and
//  additive ecosystem snapshots.
//

import Foundation
import HealthKit
import Observation
import os
import SwiftData
import SwiftUI

@MainActor
@Observable
final class HealthKitManager {
    /// Total steps taken today (midnight -> now), or `nil` if unknown.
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
    /// Daily step totals keyed by start-of-day Date over up to 365 days (cached daily).
    private(set) var recentDailySteps: [Date: Double] = [:]
    /// Cumulative lifetime walking + running distance (metres) for Expeditions.
    private(set) var lifetimeDistanceMeters: Double = 0
    /// Latest walking step length in centimetres from iPhone motion sensors.
    private(set) var walkingStepLengthCm: Double?
    /// Latest walking asymmetry percentage (0...100) from Apple Health.
    private(set) var walkingAsymmetryPercent: Double?
    /// Last error message surfaced to the UI.
    var lastError: String?
    /// True once `requestAuthorization()` returned without throwing.
    private(set) var hasRequestedAuthorization: Bool = false
    /// True once at least one full refresh cycle has completed.
    private(set) var hasCompletedInitialRefresh: Bool = false

    /// Optional provider supplying the active `ModelContext` for midnight rollover recomputation.
    @ObservationIgnored var modelContextProvider: (@MainActor () -> ModelContext?)?
    /// Optional provider supplying live CoreMotion steps so snapshots never regress below foreground pedometer counts.
    @ObservationIgnored var liveStepsProvider: (@MainActor () -> Int)?

    private static let recentDailyStepsHistoryDays = 365
    private static let lifetimeDistanceTTL: TimeInterval = 3600.0

    /// Safety invariant: `HKHealthStore.stop(_:)` and `Task.cancel()` are thread-safe;
    /// this box stores references purely so `nonisolated deinit` can tear them down cleanly.
    private nonisolated struct CleanupBox: @unchecked Sendable {
        var stepObserverQuery: HKObserverQuery?
        var dayChangeTask: Task<Void, Never>?
    }

    @ObservationIgnored let storeProvider: any HealthStoreProviding
    @ObservationIgnored private let ecosystemSync: (any EcosystemSyncing)?
    @ObservationIgnored private let userProfile: UserProfileStore?
    @ObservationIgnored private let notificationCenter: NotificationCenter
    @ObservationIgnored private let cleanupLock = OSAllocatedUnfairLock<CleanupBox>(initialState: CleanupBox())
    @ObservationIgnored private var stepObserverQuery: HKObserverQuery? {
        didSet {
            let query = stepObserverQuery
            cleanupLock.withLock { $0.stepObserverQuery = query }
        }
    }
    @ObservationIgnored private var backgroundDeliveryEnabled: Bool = false
    @ObservationIgnored private var lastFullStreakQueryDay: Date?
    @ObservationIgnored private var lastLifetimeDistanceFetchAt: Date = .distantPast
    @ObservationIgnored private var dayChangeTask: Task<Void, Never>? {
        didSet {
            let task = dayChangeTask
            cleanupLock.withLock { $0.dayChangeTask = task }
        }
    }

    init(
        storeProvider: any HealthStoreProviding = LiveHealthStoreProvider(),
        ecosystemSync: (any EcosystemSyncing)? = nil,
        userProfile: UserProfileStore? = nil,
        notificationCenter: NotificationCenter = .default
    ) {
        self.storeProvider = storeProvider
        self.ecosystemSync = ecosystemSync
        self.userProfile = userProfile
        self.notificationCenter = notificationCenter
        observeMidnightRollover()
    }

    deinit {
        let state = cleanupLock.withLock { box in
            let snapshot = box
            box.stepObserverQuery = nil
            box.dayChangeTask = nil
            return snapshot
        }
        state.dayChangeTask?.cancel()
        if let query = state.stepObserverQuery {
            storeProvider.stopQuery(query)
        }
    }

    var isAvailable: Bool { storeProvider.isHealthDataAvailable() }

    /// Only flags metrics unavailable after authorization was requested AND an initial refresh
    /// returned zero historical/today data while write access is also not granted — avoiding
    /// false-positive banners at midnight or before the first steps of the day.
    var allMetricsUnavailable: Bool {
        guard hasRequestedAuthorization, hasCompletedInitialRefresh else { return false }
        let todayAllNil = todaySteps == nil
            && todayDistanceMeters == nil
            && todayActiveKilocalories == nil
            && todayExerciseMinutes == nil
        let noRecentHistory = recentDailySteps.values.allSatisfy { $0 <= 0 }
        let noLifetimeDistance = lifetimeDistanceMeters <= 0
        let workoutAuthorized = storeProvider.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
        return todayAllNil && noRecentHistory && noLifetimeDistance && !workoutAuthorized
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

    func requestAuthorization() async {
        guard isAvailable else {
            lastError = LocalizedUnits.localized(
                "health.error.unavailable",
                locale: LocalizedUnits.resolvedAppLocale(),
                defaultValue: "Apple Health is not available on this device."
            )
            return
        }
        do {
            try await storeProvider.requestAuthorization(toShare: writeTypes, read: readTypes)
            hasRequestedAuthorization = true
            await refreshAll()
            await setupBackgroundDelivery()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func refreshAll(context: ModelContext? = nil, forceFullRefresh: Bool = false, includeLiveSteps: Bool = true) async {
        guard isAvailable else { return }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.refreshSteps() }
            group.addTask { await self.refreshDistance() }
            group.addTask { await self.refreshHeartRate() }
            group.addTask { await self.refreshActiveEnergy() }
            group.addTask { await self.refreshExerciseTime() }
            group.addTask { await self.refreshRecentDailySteps(force: forceFullRefresh) }
            group.addTask { await self.refreshLifetimeDistance(force: forceFullRefresh) }
            group.addTask { await self.refreshGaitMetrics() }
            group.addTask { await self.refreshBodyMass() }
        }
        hasCompletedInitialRefresh = true
        if let todayTotal = todaySteps {
            let todayStart = Calendar.current.startOfDay(for: Date())
            recentDailySteps[todayStart] = todayTotal
        }
        publishEcosystemSnapshot(context: context, includeLiveSteps: includeLiveSteps)
    }

    func setupBackgroundDelivery() async {
        guard isAvailable,
              let stepType = HKObjectType.quantityType(forIdentifier: .stepCount) else { return }

        if stepObserverQuery == nil {
            stepObserverQuery = storeProvider.executeObserver(type: stepType) { [weak self] completionHandler in
                Task { @MainActor [weak self] in
                    defer { completionHandler() }
                    guard let self else { return }
                    await self.refreshSteps()
                    await self.refreshDistance()
                    await self.refreshActiveEnergy()
                    self.publishEcosystemSnapshot(context: nil)
                }
            }
        }

        guard !backgroundDeliveryEnabled else { return }
        do {
            try await storeProvider.enableBackgroundDelivery(type: stepType, frequency: .hourly)
            backgroundDeliveryEnabled = true
        } catch {
            #if DEBUG
            print("[HealthKit] Background delivery unavailable: \(error.localizedDescription)")
            #endif
        }
    }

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

    func fetchHourlySteps(for date: Date) async -> [Double] {
        guard isAvailable,
              let type = HKObjectType.quantityType(forIdentifier: .stepCount) else {
            return Array(repeating: 0, count: 24)
        }
        return await storeProvider.hourlyStatisticsCollection(type: type, unit: .count(), date: date)
    }

    func saveWorkout(_ request: WorkoutSaveRequest) async -> HealthKitWriteOutcome {
        let outcome = await storeProvider.saveWorkout(request)
        if outcome.workoutUUID != nil {
            lastLifetimeDistanceFetchAt = .distantPast
        }
        return outcome
    }

    func deleteWorkoutAndSamples(
        workoutUUID: String?,
        energySampleUUID: String?,
        distanceSampleUUID: String?,
        activity: ActivityType
    ) async {
        await storeProvider.deleteWorkoutAndSamples(
            workoutUUID: workoutUUID,
            energySampleUUID: energySampleUUID,
            distanceSampleUUID: distanceSampleUUID,
            activity: activity
        )
        lastLifetimeDistanceFetchAt = .distantPast
    }

    // MARK: - Midnight Rollover

    private func observeMidnightRollover() {
        dayChangeTask?.cancel()
        let center = notificationCenter
        dayChangeTask = Task { @MainActor [weak self] in
            for await _ in center.notifications(named: .NSCalendarDayChanged) {
                guard let self, !Task.isCancelled else { break }
                self.todaySteps = 0
                self.todayDistanceMeters = 0
                self.todayActiveKilocalories = 0
                self.todayExerciseMinutes = 0
                self.recentDailySteps = [:]
                self.lastFullStreakQueryDay = nil
                self.lastLifetimeDistanceFetchAt = .distantPast
                let context = self.modelContextProvider?()
                await self.refreshAll(context: context, forceFullRefresh: true, includeLiveSteps: false)
            }
        }
    }

    // MARK: - Ecosystem Snapshot Publishing

    private func publishEcosystemSnapshot(context: ModelContext?, includeLiveSteps: Bool = true) {
        let goal = userProfile?.dailyStepGoal ?? {
            let raw = UserDefaults.standard.double(forKey: "dailyStepGoal")
            return raw >= 1_000 ? raw : 10_000
        }()
        let streak = currentStreakDays(goal: goal)
        let hkSteps = Int((todaySteps ?? 0).rounded())
        let liveSteps = includeLiveSteps ? max(0, liveStepsProvider?() ?? 0) : 0

        ecosystemSync?.publishDailySnapshot(
            for: Date(),
            steps: max(hkSteps, liveSteps),
            stepGoal: Int(goal.rounded()),
            distanceMeters: todayDistanceMeters ?? 0,
            activeCaloriesBurned: Int((todayActiveKilocalories ?? 0).rounded()),
            streakDays: streak,
            recentDailySteps: recentDailySteps,
            context: context
        )
        ecosystemSync?.refreshEcosystemReadState(for: Date())
    }

    // MARK: - Queries

    private func todayWindow() -> (Date, Date)? {
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return nil }
        return (start, end)
    }

    private func refreshSteps() async {
        guard let type = HKQuantityType.quantityType(forIdentifier: .stepCount),
              let (start, end) = todayWindow() else { return }
        switch await storeProvider.statisticsSumResult(type: type, unit: .count(), start: start, end: end) {
        case .success(let total?):
            self.todaySteps = total
        case .success(nil):
            if self.todaySteps != nil {
                self.todaySteps = 0
            }
        case .failure:
            break
        }
    }

    private func refreshDistance() async {
        guard let type = HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning),
              let (start, end) = todayWindow() else { return }
        switch await storeProvider.statisticsSumResult(type: type, unit: .meter(), start: start, end: end) {
        case .success(let total?):
            self.todayDistanceMeters = total
        case .success(nil):
            if self.todayDistanceMeters != nil {
                self.todayDistanceMeters = 0
            }
        case .failure:
            break
        }
    }

    private func refreshHeartRate() async {
        guard let type = HKQuantityType.quantityType(forIdentifier: .heartRate) else { return }
        if let bpm = await storeProvider.mostRecentQuantity(
            type: type,
            unit: HKUnit.count().unitDivided(by: .minute()),
            lookbackDays: nil
        ) {
            self.latestHeartRate = bpm
        }
    }

    private func refreshActiveEnergy() async {
        guard let type = HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
              let (start, end) = todayWindow() else { return }
        switch await storeProvider.statisticsSumResult(type: type, unit: .kilocalorie(), start: start, end: end) {
        case .success(let total?):
            self.todayActiveKilocalories = total
        case .success(nil):
            if self.todayActiveKilocalories != nil {
                self.todayActiveKilocalories = 0
            }
        case .failure:
            break
        }
    }

    private func refreshExerciseTime() async {
        guard let type = HKQuantityType.quantityType(forIdentifier: .appleExerciseTime),
              let (start, end) = todayWindow() else { return }
        switch await storeProvider.statisticsSumResult(type: type, unit: .minute(), start: start, end: end) {
        case .success(let total?):
            self.todayExerciseMinutes = total
        case .success(nil):
            if self.todayExerciseMinutes != nil {
                self.todayExerciseMinutes = 0
            }
        case .failure:
            break
        }
    }

    private func refreshRecentDailySteps(force: Bool = false) async {
        guard let type = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return }
        let todayStart = Calendar.current.startOfDay(for: Date())
        let needsFullScan = force || lastFullStreakQueryDay != todayStart || recentDailySteps.isEmpty
        if needsFullScan {
            let map = await storeProvider.dailyStatisticsCollection(
                type: type,
                unit: .count(),
                days: Self.recentDailyStepsHistoryDays
            )
            self.recentDailySteps = map
            self.lastFullStreakQueryDay = todayStart
        } else if let todayTotal = self.todaySteps {
            self.recentDailySteps[todayStart] = todayTotal
        }
    }

    private func refreshLifetimeDistance(force: Bool = false) async {
        let now = Date()
        guard force || now.timeIntervalSince(lastLifetimeDistanceFetchAt) >= Self.lifetimeDistanceTTL else {
            return
        }
        let meters = await storeProvider.lifetimeDistanceMeters()
        self.lifetimeDistanceMeters = max(0, meters)
        self.lastLifetimeDistanceFetchAt = now
    }

    private func refreshGaitMetrics() async {
        if let lenType = HKQuantityType.quantityType(forIdentifier: .walkingStepLength),
           let cm = await storeProvider.mostRecentQuantity(
            type: lenType,
            unit: HKUnit.meterUnit(with: .centi),
            lookbackDays: nil
           ) {
            self.walkingStepLengthCm = cm
        }
        if let asymType = HKQuantityType.quantityType(forIdentifier: .walkingAsymmetryPercentage),
           let frac = await storeProvider.mostRecentQuantity(
            type: asymType,
            unit: .percent(),
            lookbackDays: nil
           ) {
            self.walkingAsymmetryPercent = frac * 100.0
        }
    }

    private func refreshBodyMass() async {
        guard let massType = HKQuantityType.quantityType(forIdentifier: .bodyMass) else { return }
        if let kg = await storeProvider.mostRecentQuantity(
            type: massType,
            unit: .gramUnit(with: .kilo),
            lookbackDays: 90
        ), kg > 10 {
            self.latestBodyMassKg = kg
        }
    }
}
