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
        flowState = .auth
    }
}
