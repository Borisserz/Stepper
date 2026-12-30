//
//  StepperWorkoutActivityAttributes.swift
//  StepperShared
//
//  ActivityKit attributes shared between `Stepper` and `StepperWidgetsExtension`
//  for Lock Screen, StandBy, and Dynamic Island live GPS workouts.
//

#if canImport(ActivityKit)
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

        func formattedDistance(unitRaw: String, locale: Locale = .current) -> String {
            StepperSharedUnits.formattedDistance(
                meters: distanceMeters,
                unitRaw: unitRaw,
                fractionDigits: 2,
                locale: locale
            )
        }

        func formattedPace(unitRaw: String, locale: Locale = .current) -> String {
            StepperSharedUnits.formattedPace(
                secondsPerKm: paceSecondsPerKm,
                unitRaw: unitRaw,
                locale: locale
            )
        }

        func formattedEnergy(locale: Locale = .current) -> String {
            StepperSharedUnits.formattedEnergy(kcal: activeCalories, locale: locale)
        }

        var formattedStaticElapsed: String {
            StepperSharedUnits.formattedElapsedClock(seconds: accumulatedSeconds)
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
#endif
