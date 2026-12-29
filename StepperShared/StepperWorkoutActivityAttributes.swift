//
//  StepperWorkoutActivityAttributes.swift
//  StepperShared
//
//  ActivityKit attributes shared between `Stepper` and `StepperWidgetsExtension`
//  for Lock Screen, StandBy, and Dynamic Island live GPS workouts.
//

import ActivityKit
import Foundation

nonisolated struct StepperWorkoutActivityAttributes: ActivityAttributes, Sendable {
    nonisolated struct ContentState: Codable, Hashable, Sendable {
        let distanceMeters: Double
        let paceSecondsPerKm: Double?
        let activeCalories: Int
        let steps: Int
        let isPaused: Bool
        let timerStartDate: Date
        let accumulatedSeconds: Double
        let lastUpdatedAt: Date

        init(
            distanceMeters: Double,
            paceSecondsPerKm: Double?,
            activeCalories: Int,
            steps: Int,
            isPaused: Bool,
            timerStartDate: Date,
            accumulatedSeconds: Double,
            lastUpdatedAt: Date = Date()
        ) {
            self.distanceMeters = max(0, distanceMeters)
            self.paceSecondsPerKm = paceSecondsPerKm
            self.activeCalories = max(0, activeCalories)
            self.steps = max(0, steps)
            self.isPaused = isPaused
            self.timerStartDate = timerStartDate
            self.accumulatedSeconds = max(0, accumulatedSeconds)
            self.lastUpdatedAt = lastUpdatedAt
        }

        func formattedDistance(unitRaw: String) -> String {
            let isMiles = (unitRaw == "miles")
            let value = isMiles ? (distanceMeters / 1609.344) : (distanceMeters / 1000.0)
            let symbol = isMiles ? "mi" : "km"
            return String(format: "%.2f %@", value, symbol)
        }

        func formattedPace(unitRaw: String) -> String {
            guard let pace = paceSecondsPerKm, pace.isFinite, pace > 0, pace < 3600 else {
                return "--:--"
            }
            let isMiles = (unitRaw == "miles")
            let secondsPerUnit = isMiles ? pace * 1.609344 : pace
            let mins = Int(secondsPerUnit) / 60
            let secs = Int(secondsPerUnit) % 60
            let unit = isMiles ? "/mi" : "/km"
            return String(format: "%d:%02d%@", mins, secs, unit)
        }

        var formattedStaticElapsed: String {
            let total = Int(max(0, accumulatedSeconds))
            let h = total / 3600
            let m = (total % 3600) / 60
            let s = total % 60
            if h > 0 {
                return String(format: "%d:%02d:%02d", h, m, s)
            }
            return String(format: "%02d:%02d", m, s)
        }
    }

    let workoutID: String
    let activityTypeRaw: String
    let activityTitle: String
    let startedAt: Date
    let distanceUnitRaw: String

    var sfSymbolName: String {
        switch activityTypeRaw.lowercased() {
        case "run": return "figure.run"
        case "hike": return "figure.hiking"
        case "ride": return "bicycle"
        default: return "figure.walk"
        }
    }
}
