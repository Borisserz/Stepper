//
//  AppRouter.swift
//  Stepper
//
//  Observable root navigation state with persisted onboarding completion.
//  Full-free app flow: .auth -> .metrics -> .main (no paywall step).
//

import Foundation
import Observation

enum AppFlowState: Equatable {
    case auth
    case metrics
    case main
}

@MainActor
@Observable
final class AppRouter {
    private static let onboardingCompletedKey = "stepper.hasCompletedOnboarding"

    var flowState: AppFlowState
    var selectedTab: Int = 0
    var pendingWorkoutLaunch: ActivityType?
    var shouldPresentActiveWorkout: Bool = false
    var shouldPresentExpeditions: Bool = false

    private(set) var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Self.onboardingCompletedKey) }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, isSignedIn: Bool) {
        self.defaults = defaults
        let completed = defaults.bool(forKey: Self.onboardingCompletedKey)
        self.hasCompletedOnboarding = completed

        if completed && isSignedIn {
            self.flowState = .main
        } else if isSignedIn {
            self.flowState = .metrics
        } else {
            self.flowState = .auth
        }
    }

    func completeAuth() {
        flowState = hasCompletedOnboarding ? .main : .metrics
    }

    func completeMetrics() {
        hasCompletedOnboarding = true
        flowState = .main
    }

    func handleSignOut() {
        hasCompletedOnboarding = false
        selectedTab = 0
        pendingWorkoutLaunch = nil
        shouldPresentActiveWorkout = false
        shouldPresentExpeditions = false
        flowState = .auth
    }

    func handle(_ deepLink: StepperDeepLink) {
        guard flowState == .main else { return }
        switch deepLink {
        case .today:
            selectedTab = 0
        case .progress:
            selectedTab = 2
        case .expeditions:
            selectedTab = 0
            shouldPresentExpeditions = true
        case .activeWorkout:
            selectedTab = 1
            shouldPresentActiveWorkout = true
        case .startWorkout(let kind):
            selectedTab = 1
            pendingWorkoutLaunch = Self.activityType(for: kind)
        }
    }

    private static func activityType(for kind: StepperWorkoutKind) -> ActivityType {
        switch kind {
        case .walk: return .walk
        case .run: return .run
        case .hike: return .hike
        case .ride: return .ride
        }
    }
}
