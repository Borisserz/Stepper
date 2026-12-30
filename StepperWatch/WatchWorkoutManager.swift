//
//  WatchWorkoutManager.swift
//  StepperWatch
//
//  Independent watchOS workout engine backed by `HKWorkoutSession` +
//  `HKLiveWorkoutBuilder`, WatchConnectivity broadcast for Watch-priority dedup,
//  and live heart rate / distance / active energy telemetry.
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
    private(set) var activeCaloriesKcal: Double = 0
    private(set) var distanceMeters: Double = 0
    private(set) var elapsedSeconds: TimeInterval = 0
    private(set) var isPhoneReachable: Bool = false
    private(set) var todaySteps: Int = 0
    private(set) var stepGoal: Int = 10_000
    private(set) var distanceUnitRaw: String = "kilometres"
    var lastError: String?

    var isMiles: Bool {
        distanceUnitRaw == "miles"
    }

    @ObservationIgnored private let healthStore = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var wcSession: WCSession?
    @ObservationIgnored private var elapsedTimer: Timer?

    override init() {
        super.init()
        loadCachedSnapshot()
        activateConnectivity()
    }

    // MARK: - Authorization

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
        } catch {
            lastError = error.localizedDescription
        }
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
            activeCaloriesKcal = 0
            distanceMeters = 0
            elapsedSeconds = 0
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

    func endWorkout() async {
        guard workoutState != .idle, let activeSession = session, let activeBuilder = builder else {
            return
        }

        let endDate = Date()
        let finishedWorkoutID = activeWorkoutID
        let finishedActivity = selectedActivity
        let finishedStartedAt = startedAt
        stopElapsedTimer()
        activeSession.end()

        var finishedDuration: TimeInterval = elapsedSeconds
        do {
            try await activeBuilder.endCollection(at: endDate)
            finishedDuration = activeBuilder.elapsedTime
            elapsedSeconds = finishedDuration
            if finishedDuration >= 60 {
                var metadata: [String: Any] = [
                    HKMetadataKeyWorkoutBrandName: StepperSharedConstants.healthKitBrandName,
                    HKMetadataKeyIndoorWorkout: false
                ]
                if let workoutID = finishedWorkoutID {
                    metadata[HKMetadataKeySyncIdentifier] = "com.borisdev.Stepper.watch.\(workoutID.uuidString)"
                    metadata[HKMetadataKeySyncVersion] = 1
                }
                try await activeBuilder.addMetadata(metadata)
                _ = try await activeBuilder.finishWorkout()
            } else {
                activeBuilder.discardWorkout()
            }
            WKInterfaceDevice.current().play(.success)
        } catch {
            lastError = error.localizedDescription
            WKInterfaceDevice.current().play(.failure)
        }

        resetSessionState()
        broadcastWorkoutState(
            isActive: false,
            workoutID: finishedWorkoutID,
            activity: finishedActivity,
            startedAt: finishedStartedAt
        )
        reloadComplications()
    }

    // MARK: - Internals

    private func loadCachedSnapshot() {
        if let snapshot = StepperWidgetSnapshot.load() {
            todaySteps = snapshot.todaySteps
            stepGoal = snapshot.stepGoal
            distanceUnitRaw = snapshot.distanceUnitRaw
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
        session = nil
        builder = nil
        activeWorkoutID = nil
        startedAt = nil
        workoutState = .idle
    }

    private func reloadComplications() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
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

    private func persistSnapshot(_ payload: DailySnapshotPayload) {
        let existing = StepperWidgetSnapshot.load(for: payload.updatedAt)
        let todayKey = EcosystemReadHelper.dateKey(for: payload.updatedAt)
        var points = existing?.last7Days ?? StepperWidgetSnapshot.empty(
            for: payload.updatedAt,
            stepGoal: stepGoal,
            distanceUnitRaw: distanceUnitRaw
        ).last7Days
        if let idx = points.firstIndex(where: { $0.dateKey == todayKey }) {
            points[idx] = StepperWidgetSnapshot.DailyStepPoint(dateKey: todayKey, steps: todaySteps)
        }
        let snapshot = StepperWidgetSnapshot(
            dateKey: todayKey,
            updatedAt: payload.updatedAt,
            todaySteps: todaySteps,
            stepGoal: stepGoal,
            todayDistanceMeters: payload.distanceMeters ?? existing?.todayDistanceMeters ?? 0,
            todayActiveCalories: payload.activeCalories ?? existing?.todayActiveCalories ?? 0,
            streakDays: payload.streakDays ?? existing?.streakDays ?? 0,
            last7Days: points,
            activeIslandID: existing?.activeIslandID ?? "kyoto",
            distanceUnitRaw: distanceUnitRaw
        )
        if let defaults = UserDefaults(suiteName: StepperSharedConstants.stepperSuiteName),
           let encoded = try? JSONEncoder().encode(snapshot) {
            defaults.set(encoded, forKey: StepperSharedConstants.widgetSnapshotKey)
        }
    }

    private func applyMetricSample(identifier: String, value: Double) {
        switch identifier {
        case HKQuantityTypeIdentifier.heartRate.rawValue:
            heartRateBPM = value
        case HKQuantityTypeIdentifier.activeEnergyBurned.rawValue:
            activeCaloriesKcal = value
        case HKQuantityTypeIdentifier.distanceWalkingRunning.rawValue,
             HKQuantityTypeIdentifier.distanceCycling.rawValue:
            distanceMeters = value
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
                self.todaySteps = max(0, steps)
            }
            if let goal = payload.stepGoal {
                self.stepGoal = max(1_000, goal)
            }
            if let unitRaw = payload.distanceUnitRaw {
                self.distanceUnitRaw = unitRaw
            } else if let snapshot = StepperWidgetSnapshot.load() {
                self.distanceUnitRaw = snapshot.distanceUnitRaw
            }
            self.persistSnapshot(payload)
            self.reloadComplications()
        }
    }
}
