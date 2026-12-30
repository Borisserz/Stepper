//
//  WatchWorkoutManager.swift
//  StepperWatch
//
//  Independent watchOS workout engine backed by `HKWorkoutSession` +
//  `HKLiveWorkoutBuilder`, standalone Watch HealthKit daily step queries,
//  split/lap tracking, Water Lock, step goal sync, and WatchConnectivity
//  Watch-priority deduplication.
//

import Foundation
import HealthKit
import Observation
import WatchConnectivity
import WatchKit
#if canImport(WidgetKit)
import WidgetKit
#endif

@MainActor
@Observable
final class WatchWorkoutManager: NSObject {
    enum WorkoutState: Equatable {
        case idle
        case running
        case paused
    }

    private(set) var workoutState: WorkoutState = .idle
    private(set) var selectedActivity: WatchWorkoutActivity = .walk
    private(set) var activeWorkoutID: UUID?
    private(set) var startedAt: Date?
    private(set) var heartRateBPM: Double = 0
    private(set) var averageHeartRateBPM: Double = 0
    private(set) var activeCaloriesKcal: Double = 0
    private(set) var distanceMeters: Double = 0
    private(set) var workoutSteps: Int = 0
    private(set) var elapsedSeconds: TimeInterval = 0
    private(set) var splits: [WatchWorkoutSplit] = []
    private(set) var lastSplitToast: WatchWorkoutSplit?
    private(set) var lastCompletedSummary: WatchWorkoutSummary?
    private(set) var isWaterLocked: Bool = false

    private(set) var isPhoneReachable: Bool = false
    private(set) var todaySteps: Int = 0
    private(set) var stepGoal: Int = 10_000
    private(set) var todayDistanceMeters: Double = 0
    private(set) var todayActiveCalories: Int = 0
    private(set) var streakDays: Int = 0
    private(set) var last7Days: [StepperWidgetSnapshot.DailyStepPoint] = []
    private(set) var distanceUnitRaw: String = "kilometres"
    var lastError: String?

    var isMiles: Bool {
        distanceUnitRaw == "miles"
    }

    var displayState: WatchDisplayState {
        let mode: WatchDisplayState.Mode = {
            switch workoutState {
            case .idle: return .idle
            case .running: return .running
            case .paused: return .paused
            }
        }()
        return WatchDisplayState(
            mode: mode,
            todaySteps: todaySteps,
            stepGoal: stepGoal,
            todayDistanceMeters: todayDistanceMeters,
            todayActiveCalories: todayActiveCalories,
            streakDays: streakDays,
            last7Days: last7Days,
            isMiles: isMiles,
            isPhoneReachable: isPhoneReachable,
            selectedActivity: selectedActivity,
            elapsedSeconds: elapsedSeconds,
            distanceMeters: distanceMeters,
            activeCaloriesKcal: activeCaloriesKcal,
            heartRateBPM: heartRateBPM,
            workoutSteps: workoutSteps,
            splits: splits,
            lastSplitToast: lastSplitToast,
            isWaterLocked: isWaterLocked
        )
    }

    @ObservationIgnored private let healthStore = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var wcSession: WCSession?
    @ObservationIgnored private var elapsedTimer: Timer?
    @ObservationIgnored private var splitToastTask: Task<Void, Never>?
    @ObservationIgnored private var hrSampleSum: Double = 0
    @ObservationIgnored private var hrSampleCount: Int = 0

    override init() {
        super.init()
        loadCachedSnapshot()
        activateConnectivity()
    }

    // MARK: - Authorization & Standalone Daily Health Refresh

    func requestHealthAuthorization() async {
        guard HKHealthStore.isHealthDataAvailable() else {
            lastError = String(
                localized: "watch.error.healthUnavailable",
                defaultValue: "Health data is unavailable on this watch."
            )
            return
        }

        let shareTypes: Set<HKSampleType> = Set(
            [
                HKObjectType.workoutType(),
                HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
                HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning),
                HKQuantityType.quantityType(forIdentifier: .distanceCycling)
            ].compactMap { $0 }
        )

        let readTypes: Set<HKObjectType> = Set(
            [
                HKObjectType.workoutType(),
                HKQuantityType.quantityType(forIdentifier: .heartRate),
                HKQuantityType.quantityType(forIdentifier: .activeEnergyBurned),
                HKQuantityType.quantityType(forIdentifier: .distanceWalkingRunning),
                HKQuantityType.quantityType(forIdentifier: .distanceCycling),
                HKQuantityType.quantityType(forIdentifier: .stepCount)
            ].compactMap { $0 }
        )

        do {
            try await healthStore.requestAuthorization(toShare: shareTypes, read: readTypes)
            await refreshTodayHealthMetrics()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func refreshTodayHealthMetrics() async {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let now = Date()
        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: now)

        async let stepsOpt = fetchCumulativeSum(.stepCount, unit: .count(), start: startOfToday, end: now)
        async let kcalOpt = fetchCumulativeSum(.activeEnergyBurned, unit: .kilocalorie(), start: startOfToday, end: now)
        async let distOpt = fetchCumulativeSum(.distanceWalkingRunning, unit: .meter(), start: startOfToday, end: now)
        async let weekPoints = fetchLast7DaysSteps(endingAt: now)

        let (hkSteps, hkKcal, hkDist, hkWeek) = await (stepsOpt, kcalOpt, distOpt, weekPoints)

        if let hkSteps {
            todaySteps = max(todaySteps, Int(hkSteps.rounded()))
        }
        if let hkKcal {
            todayActiveCalories = max(todayActiveCalories, Int(hkKcal.rounded()))
        }
        if let hkDist {
            todayDistanceMeters = max(todayDistanceMeters, hkDist)
        }
        if !hkWeek.isEmpty {
            last7Days = hkWeek
            streakDays = computeStreak(from: hkWeek, goal: stepGoal)
        }
        persistCurrentSnapshot(updatedAt: now)
        reloadComplications()
    }

    // MARK: - Workout Lifecycle

    func startWorkout(activity: WatchWorkoutActivity) async {
        guard workoutState == .idle else { return }
        guard HKHealthStore.isHealthDataAvailable() else {
            lastError = String(
                localized: "watch.error.healthKitUnavailable",
                defaultValue: "HealthKit is unavailable."
            )
            return
        }

        let config = HKWorkoutConfiguration()
        config.activityType = Self.healthKitActivityType(for: activity)
        config.locationType = .outdoor

        do {
            let newSession = try HKWorkoutSession(healthStore: healthStore, configuration: config)
            let newBuilder = newSession.associatedWorkoutBuilder()
            newBuilder.dataSource = HKLiveWorkoutDataSource(
                healthStore: healthStore,
                workoutConfiguration: config
            )

            newSession.delegate = self
            newBuilder.delegate = self

            let now = Date()
            let workoutID = UUID()
            session = newSession
            builder = newBuilder
            selectedActivity = activity
            activeWorkoutID = workoutID
            startedAt = now
            heartRateBPM = 0
            averageHeartRateBPM = 0
            hrSampleSum = 0
            hrSampleCount = 0
            activeCaloriesKcal = 0
            distanceMeters = 0
            workoutSteps = 0
            elapsedSeconds = 0
            splits = []
            lastSplitToast = nil
            isWaterLocked = false
            lastError = nil

            newSession.startActivity(with: now)
            try await newBuilder.beginCollection(at: now)
            workoutState = .running
            startElapsedTimer()
            WKInterfaceDevice.current().play(.start)
            broadcastWorkoutState(isActive: true)
        } catch {
            lastError = error.localizedDescription
            resetSessionState()
        }
    }

    func togglePause() {
        switch workoutState {
        case .running:
            session?.pause()
            workoutState = .paused
            stopElapsedTimer()
            WKInterfaceDevice.current().play(.click)
        case .paused:
            session?.resume()
            workoutState = .running
            startElapsedTimer()
            WKInterfaceDevice.current().play(.click)
        case .idle:
            break
        }
    }

    func recordSplit() {
        guard workoutState == .running || workoutState == .paused else { return }
        let prevElapsed = splits.last?.elapsedSeconds ?? 0
        let prevDistance = splits.last?.distanceMeters ?? 0
        let splitDuration = max(0, elapsedSeconds - prevElapsed)
        let splitDistance = max(0, distanceMeters - prevDistance)
        let split = WatchWorkoutSplit(
            index: splits.count + 1,
            elapsedSeconds: elapsedSeconds,
            splitDurationSeconds: splitDuration,
            distanceMeters: distanceMeters,
            splitDistanceMeters: splitDistance
        )
        splits.append(split)
        lastSplitToast = split
        WKInterfaceDevice.current().play(.notification)

        splitToastTask?.cancel()
        splitToastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            if self?.lastSplitToast?.index == split.index {
                self?.lastSplitToast = nil
            }
        }
    }

    func enableWaterLock() {
        isWaterLocked = true
        WKInterfaceDevice.current().enableWaterLock()
    }

    func adjustStepGoal(delta: Int) {
        let updated = WatchTelemetryMath.adjustedStepGoal(current: stepGoal, delta: delta)
        guard updated != stepGoal else { return }
        stepGoal = updated
        streakDays = computeStreak(from: last7Days, goal: updated)
        WKInterfaceDevice.current().play(.click)
        persistCurrentSnapshot(updatedAt: Date())
        reloadComplications()
        if let wcSession, wcSession.activationState == .activated {
            let payload: [String: Any] = [
                WatchConnectivityKey.messageType: "step_goal_update",
                WatchConnectivityKey.stepGoal: updated,
                WatchConnectivityKey.updatedAtEpoch: Date().timeIntervalSince1970
            ]
            try? wcSession.updateApplicationContext(payload)
        }
    }

    func dismissSummary() {
        lastCompletedSummary = nil
    }

    func endWorkout() async {
        guard workoutState != .idle, let activeSession = session, let activeBuilder = builder else {
            return
        }

        let endDate = Date()
        let finishedWorkoutID = activeWorkoutID ?? UUID()
        let finishedActivity = selectedActivity
        let finishedStartedAt = startedAt ?? endDate
        let finishedDistance = distanceMeters
        let finishedCalories = activeCaloriesKcal
        let finishedAvgHR = averageHeartRateBPM
        let finishedSteps = workoutSteps
        let finishedSplitsCount = splits.count
        let finishedIsMiles = isMiles

        stopElapsedTimer()
        activeSession.end()

        var finishedDuration: TimeInterval = elapsedSeconds
        var savedToHK = false
        do {
            try await activeBuilder.endCollection(at: endDate)
            finishedDuration = activeBuilder.elapsedTime
            elapsedSeconds = finishedDuration
            if finishedDuration >= 60 {
                let metadata: [String: Any] = [
                    HKMetadataKeyWorkoutBrandName: StepperSharedConstants.healthKitBrandName,
                    HKMetadataKeyIndoorWorkout: false,
                    HKMetadataKeySyncIdentifier: "com.borisdev.Stepper.watch.\(finishedWorkoutID.uuidString)",
                    HKMetadataKeySyncVersion: 1
                ]
                try await activeBuilder.addMetadata(metadata)
                _ = try await activeBuilder.finishWorkout()
                savedToHK = true
            } else {
                activeBuilder.discardWorkout()
            }
            WKInterfaceDevice.current().play(.success)
        } catch {
            lastError = error.localizedDescription
            WKInterfaceDevice.current().play(.failure)
        }

        lastCompletedSummary = WatchWorkoutSummary(
            id: finishedWorkoutID,
            activity: finishedActivity,
            startedAt: finishedStartedAt,
            endedAt: endDate,
            elapsedSeconds: finishedDuration,
            distanceMeters: finishedDistance,
            activeCaloriesKcal: finishedCalories,
            averageHeartRateBPM: finishedAvgHR,
            steps: finishedSteps,
            splitsCount: finishedSplitsCount,
            savedToHealthKit: savedToHK,
            discardedTooShort: finishedDuration < 60,
            isMiles: finishedIsMiles
        )

        resetSessionState()
        broadcastWorkoutState(
            isActive: false,
            workoutID: finishedWorkoutID,
            activity: finishedActivity,
            startedAt: finishedStartedAt
        )
        await refreshTodayHealthMetrics()
    }

    // MARK: - Internals

    private func loadCachedSnapshot() {
        let now = Date()
        if let snapshot = StepperWidgetSnapshot.load(for: now) {
            todaySteps = snapshot.todaySteps
            stepGoal = snapshot.stepGoal
            todayDistanceMeters = snapshot.todayDistanceMeters
            todayActiveCalories = snapshot.todayActiveCalories
            streakDays = snapshot.streakDays
            last7Days = snapshot.last7Days
            distanceUnitRaw = snapshot.distanceUnitRaw
        } else {
            last7Days = StepperWidgetSnapshot.empty(for: now, stepGoal: stepGoal, distanceUnitRaw: distanceUnitRaw).last7Days
        }
    }

    private func activateConnectivity() {
        guard WCSession.isSupported() else { return }
        let defaultSession = WCSession.default
        defaultSession.delegate = self
        defaultSession.activate()
        wcSession = defaultSession
    }

    private func broadcastWorkoutState(
        isActive: Bool,
        workoutID: UUID? = nil,
        activity: WatchWorkoutActivity? = nil,
        startedAt: Date? = nil
    ) {
        guard let wcSession, wcSession.activationState == .activated else { return }
        let payload = WatchSessionPolicy.makeWorkoutStatePayload(
            isActive: isActive,
            workoutID: workoutID ?? activeWorkoutID,
            activity: activity ?? selectedActivity,
            startedAt: startedAt ?? self.startedAt
        )
        try? wcSession.updateApplicationContext(payload)
        if wcSession.isReachable {
            wcSession.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        }
    }

    private func startElapsedTimer() {
        stopElapsedTimer()
        elapsedTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let builder = self.builder else { return }
                self.elapsedSeconds = builder.elapsedTime
            }
        }
    }

    private func stopElapsedTimer() {
        elapsedTimer?.invalidate()
        elapsedTimer = nil
    }

    private func resetSessionState() {
        stopElapsedTimer()
        splitToastTask?.cancel()
        splitToastTask = nil
        session = nil
        builder = nil
        activeWorkoutID = nil
        startedAt = nil
        lastSplitToast = nil
        isWaterLocked = false
        workoutState = .idle
    }

    private func reloadComplications() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    private func persistCurrentSnapshot(updatedAt: Date) {
        let todayKey = EcosystemReadHelper.dateKey(for: updatedAt)
        var points = last7Days.isEmpty
            ? StepperWidgetSnapshot.empty(for: updatedAt, stepGoal: stepGoal, distanceUnitRaw: distanceUnitRaw).last7Days
            : last7Days
        if let idx = points.firstIndex(where: { $0.dateKey == todayKey }) {
            points[idx] = StepperWidgetSnapshot.DailyStepPoint(dateKey: todayKey, steps: todaySteps)
        }
        let existing = StepperWidgetSnapshot.load(for: updatedAt)
        let snapshot = StepperWidgetSnapshot(
            dateKey: todayKey,
            updatedAt: updatedAt,
            todaySteps: todaySteps,
            stepGoal: stepGoal,
            todayDistanceMeters: todayDistanceMeters,
            todayActiveCalories: todayActiveCalories,
            streakDays: streakDays,
            last7Days: points,
            activeIslandID: existing?.activeIslandID ?? "kyoto",
            distanceUnitRaw: distanceUnitRaw
        )
        if let defaults = UserDefaults(suiteName: StepperSharedConstants.stepperSuiteName),
           let encoded = try? JSONEncoder().encode(snapshot) {
            defaults.set(encoded, forKey: StepperSharedConstants.widgetSnapshotKey)
        }
    }

    private func computeStreak(from points: [StepperWidgetSnapshot.DailyStepPoint], goal: Int) -> Int {
        guard goal > 0, !points.isEmpty else { return 0 }
        var count = 0
        for point in points.reversed() {
            if point.steps >= goal {
                count += 1
            } else if count == 0 {
                // Allow today to still be in progress while counting yesterday's active streak.
                continue
            } else {
                break
            }
        }
        return count
    }

    private func fetchCumulativeSum(
        _ identifier: HKQuantityTypeIdentifier,
        unit: HKUnit,
        start: Date,
        end: Date
    ) async -> Double? {
        guard let quantityType = HKQuantityType.quantityType(forIdentifier: identifier) else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: quantityType, predicate: predicate),
            options: .cumulativeSum
        )
        return try? await descriptor.result(for: healthStore)?.sumQuantity()?.doubleValue(for: unit)
    }

    private func fetchLast7DaysSteps(endingAt now: Date) async -> [StepperWidgetSnapshot.DailyStepPoint] {
        guard let stepType = HKQuantityType.quantityType(forIdentifier: .stepCount) else { return [] }
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)
        guard let startDay = cal.date(byAdding: .day, value: -6, to: todayStart) else { return [] }
        let predicate = HKQuery.predicateForSamples(withStart: startDay, end: now, options: .strictStartDate)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: stepType, predicate: predicate),
            options: .cumulativeSum,
            anchorDate: startDay,
            intervalComponents: DateComponents(day: 1)
        )
        guard let collection = try? await descriptor.result(for: healthStore) else { return [] }

        var result: [StepperWidgetSnapshot.DailyStepPoint] = []
        for offset in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: offset, to: startDay) else { continue }
            let count = Int((collection.statistics(for: day)?.sumQuantity()?.doubleValue(for: .count()) ?? 0).rounded())
            result.append(StepperWidgetSnapshot.DailyStepPoint(dateKey: EcosystemReadHelper.dateKey(for: day), steps: max(0, count)))
        }
        return result
    }

    private nonisolated struct DailySnapshotPayload: Sendable {
        let todaySteps: Int?
        let stepGoal: Int?
        let distanceMeters: Double?
        let activeCalories: Int?
        let streakDays: Int?
        let distanceUnitRaw: String?
        let updatedAt: Date
    }

    private func applyMetricSample(identifier: String, value: Double) {
        switch identifier {
        case HKQuantityTypeIdentifier.heartRate.rawValue:
            heartRateBPM = value
            if value > 30 {
                hrSampleSum += value
                hrSampleCount += 1
                averageHeartRateBPM = hrSampleSum / Double(hrSampleCount)
            }
        case HKQuantityTypeIdentifier.activeEnergyBurned.rawValue:
            activeCaloriesKcal = value
        case HKQuantityTypeIdentifier.distanceWalkingRunning.rawValue,
             HKQuantityTypeIdentifier.distanceCycling.rawValue:
            distanceMeters = value
        case HKQuantityTypeIdentifier.stepCount.rawValue:
            workoutSteps = max(workoutSteps, Int(value.rounded()))
        default:
            break
        }
    }

    private static func healthKitActivityType(for activity: WatchWorkoutActivity) -> HKWorkoutActivityType {
        switch activity {
        case .walk: return .walking
        case .run: return .running
        case .hike: return .hiking
        case .ride: return .cycling
        }
    }
}

// MARK: - HKWorkoutSessionDelegate

extension WatchWorkoutManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            switch toState {
            case .running:
                self.workoutState = .running
                self.startElapsedTimer()
                self.broadcastWorkoutState(isActive: true)
            case .paused:
                self.workoutState = .paused
                self.stopElapsedTimer()
                self.broadcastWorkoutState(isActive: true)
            case .ended, .stopped:
                self.workoutState = .idle
                self.stopElapsedTimer()
                self.broadcastWorkoutState(isActive: false)
            default:
                break
            }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor [weak self] in
            self?.lastError = message
        }
    }
}

// MARK: - HKLiveWorkoutBuilderDelegate

extension WatchWorkoutManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(
        _ workoutBuilder: HKLiveWorkoutBuilder,
        didCollectDataOf collectedTypes: Set<HKSampleType>
    ) {
        var samples: [(identifier: String, value: Double)] = []
        let bpmUnit = HKUnit.count().unitDivided(by: .minute())

        for sampleType in collectedTypes {
            guard let quantityType = sampleType as? HKQuantityType,
                  let statistics = workoutBuilder.statistics(for: quantityType) else {
                continue
            }
            switch quantityType.identifier {
            case HKQuantityTypeIdentifier.heartRate.rawValue:
                if let value = statistics.mostRecentQuantity()?.doubleValue(for: bpmUnit) {
                    samples.append((quantityType.identifier, value))
                }
            case HKQuantityTypeIdentifier.activeEnergyBurned.rawValue:
                if let value = statistics.sumQuantity()?.doubleValue(for: .kilocalorie()) {
                    samples.append((quantityType.identifier, value))
                }
            case HKQuantityTypeIdentifier.distanceWalkingRunning.rawValue,
                 HKQuantityTypeIdentifier.distanceCycling.rawValue:
                if let value = statistics.sumQuantity()?.doubleValue(for: .meter()) {
                    samples.append((quantityType.identifier, value))
                }
            case HKQuantityTypeIdentifier.stepCount.rawValue:
                if let value = statistics.sumQuantity()?.doubleValue(for: .count()) {
                    samples.append((quantityType.identifier, value))
                }
            default:
                break
            }
        }

        guard !samples.isEmpty else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            for sample in samples {
                self.applyMetricSample(identifier: sample.identifier, value: sample.value)
            }
        }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}

// MARK: - WCSessionDelegate

extension WatchWorkoutManager: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            self?.isPhoneReachable = reachable
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            self?.isPhoneReachable = reachable
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let updatedAtEpoch = applicationContext[WatchConnectivityKey.updatedAtEpoch] as? Double
        let payload = DailySnapshotPayload(
            todaySteps: applicationContext[WatchConnectivityKey.todaySteps] as? Int,
            stepGoal: applicationContext[WatchConnectivityKey.stepGoal] as? Int,
            distanceMeters: applicationContext[WatchConnectivityKey.distanceMeters] as? Double,
            activeCalories: applicationContext[WatchConnectivityKey.activeCalories] as? Int,
            streakDays: applicationContext[WatchConnectivityKey.streakDays] as? Int,
            distanceUnitRaw: applicationContext[WatchConnectivityKey.distanceUnitRaw] as? String,
            updatedAt: updatedAtEpoch.map(Date.init(timeIntervalSince1970:)) ?? Date()
        )
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let steps = payload.todaySteps {
                self.todaySteps = max(self.todaySteps, max(0, steps))
            }
            if let goal = payload.stepGoal {
                self.stepGoal = max(1_000, goal)
            }
            if let distance = payload.distanceMeters {
                self.todayDistanceMeters = max(self.todayDistanceMeters, max(0, distance))
            }
            if let kcal = payload.activeCalories {
                self.todayActiveCalories = max(self.todayActiveCalories, max(0, kcal))
            }
            if let streak = payload.streakDays {
                self.streakDays = max(self.streakDays, max(0, streak))
            }
            if let unitRaw = payload.distanceUnitRaw {
                self.distanceUnitRaw = unitRaw
            }
            self.persistCurrentSnapshot(updatedAt: payload.updatedAt)
            self.reloadComplications()
        }
    }
}
