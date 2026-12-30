//
//  WatchTelemetryModels.swift
//  StepperShared
//
//  Cross-platform watchOS + iOS + Tests models, heart-rate zone math,
//  pace formatting, split tracking, workout summary, and WatchConnectivity
//  contracts so StepperWatch and StepperTests share a single source of truth.
//

import Foundation
import SwiftUI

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

    var accentColor: Color {
        switch self {
        case .walk: return WatchPalette.coral
        case .run: return WatchPalette.emerald
        case .hike: return WatchPalette.amber
        case .ride: return WatchPalette.wayfinderBlue
        }
    }
}

nonisolated enum WatchPalette {
    static let coral = Color(red: 1.0, green: 0.353, blue: 0.212)       // #FF5A36
    static let coralDeep = Color(red: 0.878, green: 0.216, blue: 0.118) // #E0371E
    static let amber = Color(red: 0.961, green: 0.620, blue: 0.043)     // #F59E0B
    static let emerald = Color(red: 0.063, green: 0.725, blue: 0.506)   // #10B981
    static let wayfinderBlue = Color(red: 0.231, green: 0.510, blue: 0.965) // #3B82F6
    static let cyan = Color(red: 0.133, green: 0.827, blue: 0.933)      // #22D3EE
    static let heartRed = Color(red: 0.980, green: 0.255, blue: 0.349)  // #FA4159
    static let surface = Color(white: 0.12)
    static let surfaceElevated = Color(white: 0.17)
    static let surfaceBorder = Color(white: 0.22)
    static let track = Color(white: 0.20)
}

nonisolated enum WatchHeartRateZone: Int, CaseIterable, Identifiable, Sendable {
    case zone1 = 1
    case zone2 = 2
    case zone3 = 3
    case zone4 = 4
    case zone5 = 5

    var id: Int { rawValue }

    var shortLabel: String { "Z\(rawValue)" }

    var localizationKey: String {
        switch self {
        case .zone1: return "watch.zone.1"
        case .zone2: return "watch.zone.2"
        case .zone3: return "watch.zone.3"
        case .zone4: return "watch.zone.4"
        case .zone5: return "watch.zone.5"
        }
    }

    var color: Color {
        switch self {
        case .zone1: return WatchPalette.wayfinderBlue
        case .zone2: return WatchPalette.emerald
        case .zone3: return Color(red: 0.980, green: 0.800, blue: 0.082) // #FACC15
        case .zone4: return WatchPalette.amber
        case .zone5: return WatchPalette.heartRed
        }
    }

    /// Maps a live heart rate (BPM) to a 5-zone aerobic model using `maxHeartRate`.
    static func zone(for bpm: Double, maxHeartRate: Double = 190) -> WatchHeartRateZone? {
        guard bpm > 30, bpm.isFinite, maxHeartRate > 100 else { return nil }
        let ratio = bpm / maxHeartRate
        switch ratio {
        case ..<0.60: return .zone1
        case 0.60..<0.70: return .zone2
        case 0.70..<0.80: return .zone3
        case 0.80..<0.90: return .zone4
        default: return .zone5
        }
    }
}

nonisolated struct WatchWorkoutSplit: Identifiable, Equatable, Codable, Sendable {
    let index: Int
    let elapsedSeconds: TimeInterval
    let splitDurationSeconds: TimeInterval
    let distanceMeters: Double
    let splitDistanceMeters: Double

    var id: Int { index }

    func paceSecondsPerUnit(isMiles: Bool) -> Double? {
        WatchTelemetryMath.paceSecondsPerUnit(
            elapsedSeconds: splitDurationSeconds,
            distanceMeters: splitDistanceMeters,
            isMiles: isMiles
        )
    }
}

nonisolated struct WatchWorkoutSummary: Identifiable, Equatable, Sendable {
    let id: UUID
    let activity: WatchWorkoutActivity
    let startedAt: Date
    let endedAt: Date
    let elapsedSeconds: TimeInterval
    let distanceMeters: Double
    let activeCaloriesKcal: Double
    let averageHeartRateBPM: Double
    let steps: Int
    let splitsCount: Int
    let savedToHealthKit: Bool
    let discardedTooShort: Bool
    let isMiles: Bool

    var averagePaceSecondsPerUnit: Double? {
        WatchTelemetryMath.paceSecondsPerUnit(
            elapsedSeconds: elapsedSeconds,
            distanceMeters: distanceMeters,
            isMiles: isMiles
        )
    }
}

nonisolated enum WatchTelemetryMath {
    static let metersPerKilometer: Double = 1_000.0
    static let metersPerMile: Double = 1_609.344

    /// Returns pace in seconds per km (or per mile). Returns `nil` for negligible distance or invalid inputs.
    static func paceSecondsPerUnit(
        elapsedSeconds: TimeInterval,
        distanceMeters: Double,
        isMiles: Bool
    ) -> Double? {
        guard elapsedSeconds > 0, distanceMeters >= 10, elapsedSeconds.isFinite, distanceMeters.isFinite else {
            return nil
        }
        let unitMeters = isMiles ? metersPerMile : metersPerKilometer
        let units = distanceMeters / unitMeters
        guard units > 0 else { return nil }
        let pace = elapsedSeconds / units
        guard pace.isFinite, pace >= 60, pace <= 3_600 else { return nil }
        return pace
    }

    /// Formats a pace value as `M:SS`, or `--:--` when unavailable.
    static func formattedPace(secondsPerUnit: Double?) -> String {
        guard let secondsPerUnit, secondsPerUnit.isFinite, secondsPerUnit > 0 else {
            return "--:--"
        }
        let total = Int(secondsPerUnit.rounded())
        let minutes = total / 60
        let seconds = total % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    /// Clamps daily step goal changes inside the supported Stepper range (`2,000...30,000`, step `500`).
    static func adjustedStepGoal(current: Int, delta: Int) -> Int {
        let raw = current + delta
        let snapped = (Double(raw) / 500.0).rounded() * 500.0
        return min(30_000, max(2_000, Int(snapped)))
    }
}

/// Deterministic Watch-priority deduplication policy shared between Watch and Tests.
nonisolated struct WatchSessionPolicy: Sendable {
    static let defaultOverlapThreshold: Double = 0.70

    let isWatchWorkoutActive: Bool
    let activeWatchWorkoutStartedAt: Date?

    init(isWatchWorkoutActive: Bool = false, activeWatchWorkoutStartedAt: Date? = nil) {
        self.isWatchWorkoutActive = isWatchWorkoutActive
        self.activeWatchWorkoutStartedAt = activeWatchWorkoutStartedAt
    }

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
