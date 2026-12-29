//
//  UserProfileStore.swift
//  Stepper
//
//  Observable store persisting user physical metrics and daily step goal
//  (age, height, weight, activity level, dailyStepGoal).
//

import Foundation
import Observation

@MainActor
@Observable
final class UserProfileStore {
    var age: Int {
        didSet { defaults.set(age, forKey: Keys.age) }
    }

    var heightCm: Int {
        didSet { defaults.set(heightCm, forKey: Keys.heightCm) }
    }

    var weightKg: Double {
        didSet { defaults.set(weightKg, forKey: Keys.weightKg) }
    }

    var activityLevel: UserActivityLevel {
        didSet { defaults.set(activityLevel.rawValue, forKey: Keys.activityLevel) }
    }

    var dailyStepGoal: Double {
        didSet {
            let clamped = max(1_000, dailyStepGoal)
            if clamped != dailyStepGoal {
                dailyStepGoal = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.dailyStepGoal)
        }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        let storedAge = defaults.integer(forKey: Keys.age)
        self.age = (14...100).contains(storedAge) ? storedAge : 25

        let storedHeight = defaults.integer(forKey: Keys.heightCm)
        self.heightCm = (120...230).contains(storedHeight) ? storedHeight : 175

        let storedWeight = defaults.double(forKey: Keys.weightKg)
        self.weightKg = storedWeight > 20 ? storedWeight : 75.0

        let rawLevel = defaults.string(forKey: Keys.activityLevel) ?? UserActivityLevel.none.rawValue
        self.activityLevel = UserActivityLevel(rawValue: rawLevel) ?? .none

        let storedGoal = defaults.double(forKey: Keys.dailyStepGoal)
        self.dailyStepGoal = storedGoal >= 1_000 ? storedGoal : 10_000
    }

    func apply(metrics: UserMetrics) {
        age = max(14, min(100, metrics.age))
        heightCm = max(120, min(230, metrics.height))
        weightKg = max(30, min(250, Double(metrics.weight)))
        activityLevel = metrics.activityLevel
    }

    func reset() {
        for key in Keys.all {
            defaults.removeObject(forKey: key)
        }
        age = 25
        heightCm = 175
        weightKg = 75.0
        activityLevel = .none
        dailyStepGoal = 10_000
    }

    private enum Keys {
        static let age = "userAge"
        static let heightCm = "userHeight"
        static let weightKg = "userWeight"
        static let activityLevel = "userActivityLevel"
        static let dailyStepGoal = "dailyStepGoal"
        static let all = [age, heightCm, weightKg, activityLevel, dailyStepGoal]
    }
}
