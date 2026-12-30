//
//  AppRouterAndDeepLinkTests.swift
//  StepperTests
//
//  Verifies persisted `stepper.hasCompletedOnboarding` launch routing (new user
//  `.auth` vs returning user `.main`) and `StepperDeepLink` URL parsing &
//  handling across all canonical routes.
//

import Foundation
@testable import Stepper
import Testing

@Suite("AppRouter & StepperDeepLink")
@MainActor
struct AppRouterAndDeepLinkTests {
    private func makeIsolatedDefaults(_ label: String) -> (suite: String, defaults: UserDefaults) {
        let suite = "com.borisdev.StepperTests.\(label).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (suite, defaults)
    }

    @Test("Persists stepper.hasCompletedOnboarding for new vs returning users")
    func persistedOnboardingFlow() {
        let isolated = makeIsolatedDefaults("router-onboarding")
        defer { isolated.defaults.removePersistentDomain(forName: isolated.suite) }

        // Brand-new signed-out user starts at `.auth`.
        let newUserRouter = AppRouter(defaults: isolated.defaults, isSignedIn: false)
        #expect(newUserRouter.flowState == .auth)
        #expect(!newUserRouter.hasCompletedOnboarding)

        // Completing auth transitions to `.metrics` when onboarding is not yet finished.
        newUserRouter.completeAuth()
        #expect(newUserRouter.flowState == .metrics)

        // Completing metrics persists `stepper.hasCompletedOnboarding` and enters `.main`.
        newUserRouter.completeMetrics()
        #expect(newUserRouter.flowState == .main)
        #expect(newUserRouter.hasCompletedOnboarding)
        #expect(isolated.defaults.bool(forKey: "stepper.hasCompletedOnboarding"))

        // Cold restart for returning signed-in user lands directly on `.main`.
        let returningRouter = AppRouter(defaults: isolated.defaults, isSignedIn: true)
        #expect(returningRouter.flowState == .main)
        #expect(returningRouter.hasCompletedOnboarding)

        // Sign-out clears onboarding persistence and returns to `.auth`.
        returningRouter.handleSignOut()
        #expect(returningRouter.flowState == .auth)
        #expect(!returningRouter.hasCompletedOnboarding)
        #expect(!isolated.defaults.bool(forKey: "stepper.hasCompletedOnboarding"))
    }

    @Test("Parses and round-trips all StepperDeepLink routes")
    func deepLinkParsingAllRoutes() {
        let cases: [(String, StepperDeepLink)] = [
            ("stepper://start-workout?type=walk", .startWorkout(.walk)),
            ("stepper://start-workout?type=run", .startWorkout(.run)),
            ("stepper://start-workout?type=hike", .startWorkout(.hike)),
            ("stepper://start-workout?type=ride", .startWorkout(.ride)),
            ("stepper://active-workout", .activeWorkout),
            ("stepper://today", .today),
            ("stepper://steps", .steps),
            ("stepper://progress", .progress),
            ("stepper://expeditions", .expeditions)
        ]

        for (rawURL, expected) in cases {
            let url = URL(string: rawURL)!
            let parsed = StepperDeepLink(url: url)
            #expect(parsed == expected)
            #expect(StepperDeepLink(url: expected.url) == expected)
        }

        // Missing or unknown `type` defaults safely to `.walk`.
        #expect(StepperDeepLink(url: URL(string: "stepper://start-workout")!) == .startWorkout(.walk))
        #expect(StepperDeepLink(url: URL(string: "stepper://start-workout?type=RUN")!) == .startWorkout(.run))

        // Invalid schemes or unknown hosts return nil.
        #expect(StepperDeepLink(url: URL(string: "https://stepper.app/today")!) == nil)
        #expect(StepperDeepLink(url: URL(string: "stepper://unknown-route")!) == nil)
    }

    @Test("AppRouter routes deep links only when in .main flowState")
    func routerDeepLinkDispatch() {
        let isolated = makeIsolatedDefaults("router-deeplinks")
        defer { isolated.defaults.removePersistentDomain(forName: isolated.suite) }

        // Queued while signed out in `.auth` until `.main` is entered.
        let signedOutRouter = AppRouter(defaults: isolated.defaults, isSignedIn: false)
        signedOutRouter.handle(.startWorkout(.run))
        #expect(signedOutRouter.pendingWorkoutLaunch == nil)
        #expect(signedOutRouter.selectedTab == 0)
        #expect(signedOutRouter.pendingDeepLink == .startWorkout(.run))

        // Replays automatically once onboarding completes and `.main` is entered.
        signedOutRouter.completeAuth()
        #expect(signedOutRouter.pendingWorkoutLaunch == nil)
        signedOutRouter.completeMetrics()
        #expect(signedOutRouter.flowState == .main)
        #expect(signedOutRouter.selectedTab == 1)
        #expect(signedOutRouter.pendingWorkoutLaunch == .run)
        #expect(signedOutRouter.pendingDeepLink == nil)

        // Transition to `.main` and verify every route.
        isolated.defaults.set(true, forKey: "stepper.hasCompletedOnboarding")
        let router = AppRouter(defaults: isolated.defaults, isSignedIn: true)
        #expect(router.flowState == .main)

        router.handle(.progress)
        #expect(router.selectedTab == 2)

        router.handle(.today)
        #expect(router.selectedTab == 0)
        #expect(router.stepsRefreshTrigger == 1)
        #expect(router.stepsHighlightTrigger == 0)

        router.handle(.steps)
        #expect(router.selectedTab == 0)
        #expect(router.stepsRefreshTrigger == 2)
        #expect(router.stepsHighlightTrigger == 1)

        router.handle(.expeditions)
        #expect(router.selectedTab == 0)
        #expect(router.shouldPresentExpeditions)

        router.handle(.activeWorkout)
        #expect(router.selectedTab == 1)
        #expect(router.shouldPresentActiveWorkout)

        router.handle(.startWorkout(.ride))
        #expect(router.selectedTab == 1)
        #expect(router.pendingWorkoutLaunch == .ride)

        router.handle(.startWorkout(.hike))
        #expect(router.pendingWorkoutLaunch == .hike)

        router.handleSignOut()
        #expect(router.stepsRefreshTrigger == 0)
        #expect(router.stepsHighlightTrigger == 0)

        // Queued `.steps` replays on entering `.main` and triggers refresh + highlight.
        router.handle(.steps)
        #expect(router.pendingDeepLink == .steps)
        router.completeAuth()
        router.completeMetrics()
        #expect(router.selectedTab == 0)
        #expect(router.stepsRefreshTrigger == 1)
        #expect(router.stepsHighlightTrigger == 1)
        #expect(router.pendingDeepLink == nil)
    }
}
