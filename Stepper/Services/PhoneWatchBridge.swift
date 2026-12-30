//
//  PhoneWatchBridge.swift
//  Stepper
//
//  iOS WatchConnectivity bridge (`WCSession`) + Watch-priority workout
//  deduplication policy. Ensures Apple Watch owns HealthKit `HKWorkout` export
//  whenever a companion Watch session is active or overlaps >= 70%.
//

import Foundation
import Observation
#if canImport(WatchConnectivity)
import WatchConnectivity
#endif

/// Pure, Sendable Watch-priority deduplication policy evaluated on iOS before
/// exporting a phone-recorded workout to HealthKit.
nonisolated struct PhoneWatchDedupPolicy: Sendable {
    static let defaultOverlapThreshold: Double = 0.70
    static let maxActiveWorkoutAge: TimeInterval = 8 * 3600

    let isWatchWorkoutActive: Bool
    let activeWatchWorkoutStartedAt: Date?
    let recentWatchIntervals: [DateInterval]

    init(
        isWatchWorkoutActive: Bool = false,
        activeWatchWorkoutStartedAt: Date? = nil,
        recentWatchIntervals: [DateInterval] = []
    ) {
        self.isWatchWorkoutActive = isWatchWorkoutActive
        self.activeWatchWorkoutStartedAt = activeWatchWorkoutStartedAt
        self.recentWatchIntervals = recentWatchIntervals
    }

    /// Returns `true` when Apple Watch owns HealthKit export for the workout window,
    /// so iPhone should defer writing a duplicate `HKWorkout`.
    /// Active Watch flags older than `maxActiveWorkoutAge` (8h) are treated as stale
    /// so a crashed Watch session never permanently suppresses iPhone HealthKit writes.
    func shouldDeferPhoneHealthKitWrite(
        start: Date,
        end: Date,
        overlapThreshold: Double = Self.defaultOverlapThreshold,
        now: Date = Date()
    ) -> Bool {
        if isWatchWorkoutActive {
            if let startedAt = activeWatchWorkoutStartedAt {
                if now.timeIntervalSince(startedAt) < Self.maxActiveWorkoutAge {
                    return true
                }
            } else {
                return true
            }
        }
        let duration = end.timeIntervalSince(start)
        guard duration > 0 else { return false }

        let target = DateInterval(start: start, end: end)
        for interval in recentWatchIntervals {
            guard let intersection = target.intersection(with: interval) else { continue }
            if (intersection.duration / duration) >= overlapThreshold {
                return true
            }
        }
        return false
    }
}

@MainActor
@Observable
final class PhoneWatchBridge: NSObject {
    nonisolated enum PayloadKey {
        static let messageType = "stepper_watch_message_type"
        static let workoutActive = "stepper_watch_workout_active"
        static let workoutID = "stepper_watch_workout_id"
        static let activityType = "stepper_watch_activity_type"
        static let startedAtEpoch = "stepper_watch_started_at"
        static let todaySteps = "stepper_watch_today_steps"
        static let stepGoal = "stepper_watch_step_goal"
        static let distanceMeters = "stepper_watch_distance_meters"
        static let activeCalories = "stepper_watch_active_calories"
        static let streakDays = "stepper_watch_streak_days"
        static let distanceUnitRaw = "stepper_watch_distance_unit"
        static let updatedAtEpoch = "stepper_watch_updated_at"
    }

    private(set) var isSupported: Bool = false
    private(set) var isPaired: Bool = false
    private(set) var isWatchAppInstalled: Bool = false
    private(set) var isReachable: Bool = false
    private(set) var isWatchWorkoutActive: Bool = false
    private(set) var activeWatchWorkoutID: String?
    private(set) var activeWatchWorkoutStartedAt: Date?
    private(set) var recentWatchIntervals: [DateInterval] = []

    @ObservationIgnored private let maxRetainedWatchIntervals = 16
    #if canImport(WatchConnectivity)
    @ObservationIgnored private var session: WCSession?
    #endif

    override init() {
        super.init()
        #if canImport(WatchConnectivity)
        isSupported = WCSession.isSupported()
        #endif
    }

    /// Activates the default `WCSession` on supported iOS devices (safe no-op on iPad/unsupported).
    func activate() {
        #if canImport(WatchConnectivity) && os(iOS)
        guard WCSession.isSupported() else { return }
        let defaultSession = WCSession.default
        if session == nil {
            defaultSession.delegate = self
            session = defaultSession
        }
        if defaultSession.activationState != .activated {
            defaultSession.activate()
        } else {
            refreshSessionFlags(from: defaultSession)
        }
        #endif
    }

    /// Current Watch-priority deduplication policy snapshot.
    var dedupPolicy: PhoneWatchDedupPolicy {
        PhoneWatchDedupPolicy(
            isWatchWorkoutActive: isWatchWorkoutActive,
            activeWatchWorkoutStartedAt: activeWatchWorkoutStartedAt,
            recentWatchIntervals: recentWatchIntervals
        )
    }

    /// Returns `true` if Apple Watch should own HealthKit workout export for this window.
    func shouldDeferPhoneHealthKitWrite(
        start: Date,
        end: Date,
        overlapThreshold: Double = PhoneWatchDedupPolicy.defaultOverlapThreshold,
        now: Date = Date()
    ) -> Bool {
        if isWatchWorkoutActive,
           let startedAt = activeWatchWorkoutStartedAt,
           now.timeIntervalSince(startedAt) >= PhoneWatchDedupPolicy.maxActiveWorkoutAge {
            isWatchWorkoutActive = false
            activeWatchWorkoutID = nil
            activeWatchWorkoutStartedAt = nil
        }
        return dedupPolicy.shouldDeferPhoneHealthKitWrite(
            start: start,
            end: end,
            overlapThreshold: overlapThreshold,
            now: now
        )
    }

    /// Pushes the latest daily activity snapshot to Apple Watch via `updateApplicationContext`.
    func pushDailySnapshot(_ snapshot: StepperWidgetSnapshot) {
        #if canImport(WatchConnectivity) && os(iOS)
        guard let session,
              session.activationState == .activated,
              session.isPaired,
              session.isWatchAppInstalled else {
            return
        }
        let context: [String: Any] = [
            PayloadKey.messageType: "daily_snapshot",
            PayloadKey.todaySteps: snapshot.todaySteps,
            PayloadKey.stepGoal: snapshot.stepGoal,
            PayloadKey.distanceMeters: snapshot.todayDistanceMeters,
            PayloadKey.activeCalories: snapshot.todayActiveCalories,
            PayloadKey.streakDays: snapshot.streakDays,
            PayloadKey.distanceUnitRaw: snapshot.distanceUnitRaw,
            PayloadKey.updatedAtEpoch: snapshot.updatedAt.timeIntervalSince1970
        ]
        try? session.updateApplicationContext(context)
        #else
        _ = snapshot
        #endif
    }

    /// Applies an incoming Watch workout state update (exposed internally for unit testing).
    func applyWatchWorkoutState(
        isActive: Bool,
        workoutID: String?,
        startedAt: Date?,
        now: Date = Date()
    ) {
        if isActive {
            isWatchWorkoutActive = true
            activeWatchWorkoutID = workoutID
            activeWatchWorkoutStartedAt = startedAt ?? now
        } else {
            if let priorStart = activeWatchWorkoutStartedAt ?? startedAt, now > priorStart {
                recordCompletedWatchInterval(DateInterval(start: priorStart, end: now))
            }
            isWatchWorkoutActive = false
            activeWatchWorkoutID = nil
            activeWatchWorkoutStartedAt = nil
        }
    }

    // MARK: - Internals

    private func recordCompletedWatchInterval(_ interval: DateInterval) {
        recentWatchIntervals.append(interval)
        if recentWatchIntervals.count > maxRetainedWatchIntervals {
            recentWatchIntervals.removeFirst(recentWatchIntervals.count - maxRetainedWatchIntervals)
        }
    }

    #if canImport(WatchConnectivity) && os(iOS)
    private func refreshSessionFlags(from session: WCSession) {
        isPaired = session.isPaired
        isWatchAppInstalled = session.isWatchAppInstalled
        isReachable = session.isReachable
    }

    private func handleIncomingPayload(
        workoutActive: Bool?,
        workoutID: String?,
        startedAtEpoch: Double?,
        updatedAtEpoch: Double?
    ) {
        guard let workoutActive else { return }
        let startedAt = startedAtEpoch.map(Date.init(timeIntervalSince1970:))
        let eventDate = updatedAtEpoch.map(Date.init(timeIntervalSince1970:)) ?? Date()
        applyWatchWorkoutState(
            isActive: workoutActive,
            workoutID: workoutID,
            startedAt: startedAt,
            now: eventDate
        )
    }
    #endif
}

#if canImport(WatchConnectivity) && os(iOS)
extension PhoneWatchBridge: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isPaired = paired
            self.isWatchAppInstalled = installed
            self.isReachable = reachable
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        let paired = session.isPaired
        let installed = session.isWatchAppInstalled
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isPaired = paired
            self.isWatchAppInstalled = installed
            self.isReachable = reachable
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor [weak self] in
            self?.isReachable = reachable
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let workoutActive = applicationContext[PayloadKey.workoutActive] as? Bool
        let workoutID = applicationContext[PayloadKey.workoutID] as? String
        let startedAtEpoch = applicationContext[PayloadKey.startedAtEpoch] as? Double
        let updatedAtEpoch = applicationContext[PayloadKey.updatedAtEpoch] as? Double
        Task { @MainActor [weak self] in
            self?.handleIncomingPayload(
                workoutActive: workoutActive,
                workoutID: workoutID,
                startedAtEpoch: startedAtEpoch,
                updatedAtEpoch: updatedAtEpoch
            )
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let workoutActive = message[PayloadKey.workoutActive] as? Bool
        let workoutID = message[PayloadKey.workoutID] as? String
        let startedAtEpoch = message[PayloadKey.startedAtEpoch] as? Double
        let updatedAtEpoch = message[PayloadKey.updatedAtEpoch] as? Double
        Task { @MainActor [weak self] in
            self?.handleIncomingPayload(
                workoutActive: workoutActive,
                workoutID: workoutID,
                startedAtEpoch: startedAtEpoch,
                updatedAtEpoch: updatedAtEpoch
            )
        }
    }
}
#endif
