//
//  ReviewPromptManager.swift
//  Stepper
//
//  Tracks completed GPS workouts and streak milestones to request an App Store
//  review via SwiftUI `@Environment(\.requestReview)` after the 3rd completed
//  workout or a 7-day streak, capped at most once per `CFBundleShortVersionString`.
//

import Foundation
import Observation

@MainActor
@Observable
final class ReviewPromptManager {
    private static let completedWorkoutsKey = "stepper.review.completedWorkoutsCount"
    private static let lastPromptedVersionKey = "stepper.review.lastPromptedVersion"
    static let workoutThreshold = 3
    static let streakThreshold = 7

    private(set) var completedWorkoutsCount: Int
    private(set) var pendingReviewRequestID: UUID?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let bundle: Bundle

    init(defaults: UserDefaults = .standard, bundle: Bundle = .main) {
        self.defaults = defaults
        self.bundle = bundle
        self.completedWorkoutsCount = max(0, defaults.integer(forKey: Self.completedWorkoutsKey))
    }

    var currentAppVersion: String {
        bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    var hasPromptedForCurrentVersion: Bool {
        defaults.string(forKey: Self.lastPromptedVersionKey) == currentAppVersion
    }

    func recordCompletedWorkout(streakDays: Int) {
        completedWorkoutsCount += 1
        defaults.set(completedWorkoutsCount, forKey: Self.completedWorkoutsKey)
        evaluateEligibility(streakDays: streakDays)
    }

    func evaluateStreakMilestone(_ streakDays: Int) {
        evaluateEligibility(streakDays: streakDays)
    }

    func markReviewPromptConsumed() {
        defaults.set(currentAppVersion, forKey: Self.lastPromptedVersionKey)
        pendingReviewRequestID = nil
    }

    func reset() {
        completedWorkoutsCount = 0
        pendingReviewRequestID = nil
        defaults.removeObject(forKey: Self.completedWorkoutsKey)
        defaults.removeObject(forKey: Self.lastPromptedVersionKey)
    }

    private func evaluateEligibility(streakDays: Int) {
        guard !hasPromptedForCurrentVersion, pendingReviewRequestID == nil else { return }
        if completedWorkoutsCount >= Self.workoutThreshold || streakDays >= Self.streakThreshold {
            pendingReviewRequestID = UUID()
        }
    }
}
