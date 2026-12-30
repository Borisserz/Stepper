//
//  WatchSessionPolicy.swift
//  StepperWatch
//
//  Watch-priority workout deduplication policy and WatchConnectivity message
//  contract shared with iOS `PhoneWatchBridge`.
//

import Foundation

nonisolated enum WatchConnectivityKey {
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

nonisolated enum WatchWorkoutActivity: String, CaseIterable, Codable, Identifiable, Sendable {
    case walk
    case run
    case hike
    case ride

    var id: String { rawValue }

    var localizationKey: String {
        switch self {
        case .walk: return "watch.activity.walk"
        case .run: return "watch.activity.run"
        case .hike: return "watch.activity.hike"
        case .ride: return "watch.activity.ride"
        }
    }

    var displayTitle: String {
        switch self {
        case .walk: return String(localized: "watch.activity.walk", defaultValue: "Walk")
        case .run: return String(localized: "watch.activity.run", defaultValue: "Run")
        case .hike: return String(localized: "watch.activity.hike", defaultValue: "Hike")
        case .ride: return String(localized: "watch.activity.ride", defaultValue: "Ride")
        }
    }

    var sfSymbolName: String {
        switch self {
        case .walk: return "figure.walk"
        case .run: return "figure.run"
        case .hike: return "figure.hiking"
        case .ride: return "bicycle"
        }
    }
}

/// Deterministic Watch-priority deduplication policy.
/// When an Apple Watch workout session is active (or recently completed for an
/// overlapping interval), Apple Watch owns HealthKit `HKWorkout` export so
/// iPhone and Watch never double-write the same session.
nonisolated struct WatchSessionPolicy: Sendable {
    static let defaultOverlapThreshold: Double = 0.70

    let isWatchWorkoutActive: Bool
    let activeWatchWorkoutStartedAt: Date?

    init(isWatchWorkoutActive: Bool = false, activeWatchWorkoutStartedAt: Date? = nil) {
        self.isWatchWorkoutActive = isWatchWorkoutActive
        self.activeWatchWorkoutStartedAt = activeWatchWorkoutStartedAt
    }

    /// Watch always takes ownership of HealthKit workout recording while active.
    func shouldDeferPhoneHealthKitWrite(
        phoneWorkoutStart: Date,
        phoneWorkoutEnd: Date,
        watchSessions: [(start: Date, end: Date)] = [],
        overlapThreshold: Double = Self.defaultOverlapThreshold
    ) -> Bool {
        if isWatchWorkoutActive {
            return true
        }
        let duration = phoneWorkoutEnd.timeIntervalSince(phoneWorkoutStart)
        guard duration > 0 else { return false }

        for session in watchSessions {
            let overlapStart = max(phoneWorkoutStart, session.start)
            let overlapEnd = min(phoneWorkoutEnd, session.end)
            let overlap = max(0, overlapEnd.timeIntervalSince(overlapStart))
            if (overlap / duration) >= overlapThreshold {
                return true
            }
        }
        return false
    }

    /// Builds a property-list-safe WatchConnectivity application context payload.
    static func makeWorkoutStatePayload(
        isActive: Bool,
        workoutID: UUID?,
        activity: WatchWorkoutActivity?,
        startedAt: Date?
    ) -> [String: Any] {
        var payload: [String: Any] = [
            WatchConnectivityKey.messageType: "workout_state",
            WatchConnectivityKey.workoutActive: isActive,
            WatchConnectivityKey.updatedAtEpoch: Date().timeIntervalSince1970
        ]
        if let workoutID {
            payload[WatchConnectivityKey.workoutID] = workoutID.uuidString
        }
        if let activity {
            payload[WatchConnectivityKey.activityType] = activity.rawValue
        }
        if let startedAt {
            payload[WatchConnectivityKey.startedAtEpoch] = startedAt.timeIntervalSince1970
        }
        return payload
    }
}
