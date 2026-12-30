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

#if DEBUG
enum DebugLaunchRoute: String, CaseIterable, Identifiable {
    case auth
    case guestSheet = "guest-sheet"
    case metrics1 = "metrics-1"
    case metrics2 = "metrics-2"
    case today
    case walk
    case record
    case progress
    case profile
    case history
    case personalHub = "personal-hub"
    case coach
    case calendar
    case dayDetail = "day-detail"
    case expeditions
    case widgets
    case bodyMetrics = "body-metrics"
    case legalPrivacy = "legal-privacy"
    case recovery
    case watchPreview = "watch-preview"

    var id: String { rawValue }

    var initialFlowState: AppFlowState {
        switch self {
        case .auth, .guestSheet:
            return .auth
        case .metrics1, .metrics2:
            return .metrics
        default:
            return .main
        }
    }

    var initialTab: Int {
        switch self {
        case .walk, .record, .personalHub:
            return 1
        case .progress:
            return 2
        case .profile, .history, .widgets, .bodyMetrics, .legalPrivacy:
            return 3
        default:
            return 0
        }
    }
}
#endif

@MainActor
@Observable
final class AppRouter {
    private static let onboardingCompletedKey = "stepper.hasCompletedOnboarding"

    #if DEBUG
    static let debugLaunchRoute: DebugLaunchRoute? = {
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "-stepperDebugRoute"),
              args.indices.contains(idx + 1) else {
            return nil
        }
        return DebugLaunchRoute(rawValue: args[idx + 1])
    }()

    static let debugSeedDataEnabled: Bool = {
        ProcessInfo.processInfo.arguments.contains("-stepperDebugSeedData")
    }()

    static let debugWatchScreen: String = {
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of: "-stepperWatchScreen"),
              args.indices.contains(idx + 1) else {
            return "today"
        }
        return args[idx + 1]
    }()
    #endif

    var flowState: AppFlowState
    var selectedTab: Int = 0
    var pendingWorkoutLaunch: ActivityType?
    var shouldPresentActiveWorkout: Bool = false
    var shouldPresentExpeditions: Bool = false
    var stepsRefreshTrigger: Int = 0
    var stepsHighlightTrigger: Int = 0
    private(set) var pendingDeepLink: StepperDeepLink?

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

        #if DEBUG
        if let route = Self.debugLaunchRoute {
            self.flowState = route.initialFlowState
            self.selectedTab = route.initialTab
        }
        #endif
    }

    func completeAuth() {
        flowState = hasCompletedOnboarding ? .main : .metrics
        replayPendingDeepLinkIfReady()
    }

    func completeMetrics() {
        hasCompletedOnboarding = true
        flowState = .main
        replayPendingDeepLinkIfReady()
    }

    func handleSignOut() {
        hasCompletedOnboarding = false
        selectedTab = 0
        pendingWorkoutLaunch = nil
        shouldPresentActiveWorkout = false
        shouldPresentExpeditions = false
        stepsRefreshTrigger = 0
        stepsHighlightTrigger = 0
        pendingDeepLink = nil
        flowState = .auth
    }

    func handle(_ deepLink: StepperDeepLink) {
        guard flowState == .main else {
            pendingDeepLink = deepLink
            return
        }
        dispatchDeepLink(deepLink)
    }

    private func replayPendingDeepLinkIfReady() {
        guard flowState == .main, let queued = pendingDeepLink else { return }
        pendingDeepLink = nil
        dispatchDeepLink(queued)
    }

    private func dispatchDeepLink(_ deepLink: StepperDeepLink) {
        switch deepLink {
        case .today:
            selectedTab = 0
            stepsRefreshTrigger += 1
        case .steps:
            selectedTab = 0
            stepsRefreshTrigger += 1
            stepsHighlightTrigger += 1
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
