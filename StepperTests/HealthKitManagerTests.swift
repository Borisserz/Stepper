//
//  HealthKitManagerTests.swift
//  StepperTests
//
//  Verifies mocked HealthStoreProviding behavior: >= 60s workout save guard,
//  >= 70% external workout overlap deduplication math, `allMetricsUnavailable`
//  gating, and midnight rollover notification trigger.
//

import Foundation
import HealthKit
@testable import Stepper
import Testing

@Suite("HealthKitManager")
@MainActor
struct HealthKitManagerTests {
    private nonisolated final class MockHealthStoreProvider: HealthStoreProviding, @unchecked Sendable {
        var available: Bool = true
        var workoutAuthStatus: HKAuthorizationStatus = .notDetermined
        var todayStepsValue: Double?
        var todayDistanceValue: Double?
        var todayEnergyValue: Double?
        var todayExerciseValue: Double?
        var recentSteps: [Date: Double] = [:]
        var lifetimeMeters: Double = 0
        var existingWorkouts: [ExternalWorkoutRecord] = []
        var statisticsSumCallCount = 0
        var savedRequests: [WorkoutSaveRequest] = []

        func isHealthDataAvailable() -> Bool { available }

        func requestAuthorization(toShare: Set<HKSampleType>, read: Set<HKObjectType>) async throws {}

        func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus {
            if type == HKObjectType.workoutType() {
                return workoutAuthStatus
            }
            return .notDetermined
        }

        func statisticsSum(type: HKQuantityType, unit: HKUnit, start: Date, end: Date) async -> Double? {
            statisticsSumCallCount += 1
            switch type.identifier {
            case HKQuantityTypeIdentifier.stepCount.rawValue:
                return todayStepsValue
            case HKQuantityTypeIdentifier.distanceWalkingRunning.rawValue:
                return todayDistanceValue
            case HKQuantityTypeIdentifier.activeEnergyBurned.rawValue:
                return todayEnergyValue
            case HKQuantityTypeIdentifier.appleExerciseTime.rawValue:
                return todayExerciseValue
            default:
                return nil
            }
        }

        func dailyStatisticsCollection(type: HKQuantityType, unit: HKUnit, days: Int) async -> [Date: Double] {
            recentSteps
        }

        func hourlyStatisticsCollection(type: HKQuantityType, unit: HKUnit, date: Date) async -> [Double] {
            Array(repeating: 0, count: 24)
        }

        func mostRecentQuantity(type: HKQuantityType, unit: HKUnit, lookbackDays: Int?) async -> Double? {
            nil
        }

        func lifetimeDistanceMeters() async -> Double {
            lifetimeMeters
        }

        func hasOverlappingExternalWorkout(start: Date, end: Date, overlapThreshold: Double) async -> Bool {
            LiveHealthStoreProvider.hasExternalWorkoutOverlap(
                targetStart: start,
                targetEnd: end,
                existingWorkouts: existingWorkouts,
                overlapThreshold: overlapThreshold
            )
        }

        func saveWorkout(_ request: WorkoutSaveRequest) async -> HealthKitWriteOutcome {
            guard request.elapsedSeconds >= LiveHealthStoreProvider.minimumWorkoutDurationSeconds else {
                return .skipped("duration_under_60s")
            }
            if await hasOverlappingExternalWorkout(
                start: request.startedAt,
                end: request.endedAt,
                overlapThreshold: 0.70
            ) {
                return .skipped("overlapping_external_workout")
            }
            savedRequests.append(request)
            return HealthKitWriteOutcome(
                workoutUUID: UUID().uuidString,
                energySampleUUID: UUID().uuidString,
                distanceSampleUUID: UUID().uuidString,
                skippedReason: nil,
                errorMessage: nil
            )
        }

        func deleteWorkoutAndSamples(
            workoutUUID: String?,
            energySampleUUID: String?,
            distanceSampleUUID: String?,
            activity: ActivityType
        ) async {}

        func executeObserver(
            type: HKQuantityType,
            handler: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void
        ) -> HKObserverQuery {
            HKObserverQuery(sampleType: type, predicate: nil) { _, done, _ in done() }
        }

        func stopQuery(_ query: HKQuery) {}

        func enableBackgroundDelivery(type: HKObjectType, frequency: HKUpdateFrequency) async throws {}
    }

    @Test("Enforces >= 60s minimum duration guard before writing workouts to HealthKit")
    func minimumDurationGuard() async {
        let mock = MockHealthStoreProvider()
        mock.workoutAuthStatus = .sharingAuthorized
        let manager = HealthKitManager(storeProvider: mock)

        let now = Date()
        let shortRequest = WorkoutSaveRequest(
            sessionID: UUID(),
            activity: .walk,
            startedAt: now.addingTimeInterval(-59),
            endedAt: now,
            distanceMeters: 120,
            elapsedSeconds: 59,
            caloriesKcal: 4,
            samples: []
        )
        let shortOutcome = await manager.saveWorkout(shortRequest)
        #expect(shortOutcome.skippedReason == "duration_under_60s")
        #expect(shortOutcome.workoutUUID == nil)
        #expect(mock.savedRequests.isEmpty)

        let validRequest = WorkoutSaveRequest(
            sessionID: UUID(),
            activity: .walk,
            startedAt: now.addingTimeInterval(-60),
            endedAt: now,
            distanceMeters: 150,
            elapsedSeconds: 60,
            caloriesKcal: 5,
            samples: []
        )
        let validOutcome = await manager.saveWorkout(validRequest)
        #expect(validOutcome.skippedReason == nil)
        #expect(validOutcome.workoutUUID != nil)
        #expect(mock.savedRequests.count == 1)
    }

    @Test("External workout overlap dedup triggers at >= 70% and ignores Stepper's own workouts")
    func externalWorkoutOverlapDedupMath() async {
        let base = Date(timeIntervalSince1970: 1_760_000_000)
        let targetStart = base
        let targetEnd = base.addingTimeInterval(1_000) // 1000s workout

        // 690s overlap (69%) -> below 70% threshold -> NOT deduplicated.
        let overlap69 = ExternalWorkoutRecord(
            startDate: base,
            endDate: base.addingTimeInterval(690),
            sourceBundleID: "com.apple.health",
            brandName: "Apple Watch"
        )
        #expect(!LiveHealthStoreProvider.hasExternalWorkoutOverlap(
            targetStart: targetStart,
            targetEnd: targetEnd,
            existingWorkouts: [overlap69],
            overlapThreshold: 0.70
        ))

        // 700s overlap (70%) -> at threshold -> deduplicated.
        let overlap70 = ExternalWorkoutRecord(
            startDate: base,
            endDate: base.addingTimeInterval(700),
            sourceBundleID: "com.apple.health",
            brandName: "Apple Watch"
        )
        #expect(LiveHealthStoreProvider.hasExternalWorkoutOverlap(
            targetStart: targetStart,
            targetEnd: targetEnd,
            existingWorkouts: [overlap70],
            overlapThreshold: 0.70
        ))

        // Stepper's own workout (same bundleID or brandName) is never treated as external.
        let ownWorkout = ExternalWorkoutRecord(
            startDate: targetStart,
            endDate: targetEnd,
            sourceBundleID: EcosystemSyncManager.sourceBundleID,
            brandName: EcosystemSyncManager.healthKitBrandName
        )
        #expect(!LiveHealthStoreProvider.hasExternalWorkoutOverlap(
            targetStart: targetStart,
            targetEnd: targetEnd,
            existingWorkouts: [ownWorkout],
            overlapThreshold: 0.70
        ))

        // End-to-end saveWorkout through HealthKitManager skips on >= 70% overlap.
        let mock = MockHealthStoreProvider()
        mock.existingWorkouts = [overlap70]
        let manager = HealthKitManager(storeProvider: mock)
        let outcome = await manager.saveWorkout(
            WorkoutSaveRequest(
                sessionID: UUID(),
                activity: .run,
                startedAt: targetStart,
                endedAt: targetEnd,
                distanceMeters: 2_500,
                elapsedSeconds: 1_000,
                caloriesKcal: 210,
                samples: []
            )
        )
        #expect(outcome.skippedReason == "overlapping_external_workout")
        #expect(mock.savedRequests.isEmpty)
    }

    @Test("allMetricsUnavailable avoids false positives before auth or when any data/permission exists")
    func allMetricsUnavailableBehavior() async {
        let mock = MockHealthStoreProvider()
        let manager = HealthKitManager(storeProvider: mock)

        // Before authorization request: must be false.
        #expect(!manager.allMetricsUnavailable)

        // After auth + refresh with ALL nil/zero and unauthorized write -> true.
        await manager.requestAuthorization()
        #expect(manager.hasRequestedAuthorization)
        #expect(manager.hasCompletedInitialRefresh)
        #expect(manager.allMetricsUnavailable)

        // If today has 0 steps at midnight (non-nil 0.0) -> must NOT claim unavailable.
        mock.todayStepsValue = 0
        await manager.refreshAll()
        #expect(!manager.allMetricsUnavailable)

        // Reset today nil, but grant workout write auth -> must NOT claim unavailable.
        let mockWithWrite = MockHealthStoreProvider()
        mockWithWrite.workoutAuthStatus = .sharingAuthorized
        let authManager = HealthKitManager(storeProvider: mockWithWrite)
        await authManager.requestAuthorization()
        #expect(!authManager.allMetricsUnavailable)
    }

    @Test("Midnight rollover notification resets today metrics and triggers a fresh HealthKit refresh")
    func midnightRolloverResetsAndRefreshes() async {
        let mock = MockHealthStoreProvider()
        mock.todayStepsValue = 8_420
        mock.todayDistanceValue = 6_100
        mock.todayEnergyValue = 320
        mock.todayExerciseValue = 42

        let isolatedCenter = NotificationCenter()
        let manager = HealthKitManager(storeProvider: mock, notificationCenter: isolatedCenter)
        await manager.refreshAll()
        #expect(manager.todaySteps == 8_420)
        #expect(manager.todayDistanceMeters == 6_100)

        let callsBeforeRollover = mock.statisticsSumCallCount

        // Simulate new calendar day with nil/fresh zero queries.
        mock.todayStepsValue = 0
        mock.todayDistanceValue = 0
        mock.todayEnergyValue = 0
        mock.todayExerciseValue = 0

        isolatedCenter.post(name: .NSCalendarDayChanged, object: nil)

        // Poll briefly on MainActor for the async notification task to complete.
        for _ in 0..<40 {
            if mock.statisticsSumCallCount > callsBeforeRollover && manager.todaySteps == 0 {
                break
            }
            try? await Task.sleep(for: .milliseconds(15))
        }

        #expect(mock.statisticsSumCallCount > callsBeforeRollover)
        #expect(manager.todaySteps == 0)
        #expect(manager.todayDistanceMeters == 0)
        #expect(manager.todayActiveKilocalories == 0)
        #expect(manager.todayExerciseMinutes == 0)
    }

    @Test("Successful nil statisticsSum clears stale non-nil metrics while preserving initial nil")
    func nilStatisticsClearsStaleMetricsOnlyAfterInitialValue() async {
        let mock = MockHealthStoreProvider()
        let manager = HealthKitManager(storeProvider: mock)

        // Initial nil stays nil (preserves allMetricsUnavailable detection).
        await manager.refreshAll()
        #expect(manager.todayActiveKilocalories == nil)

        // Populate non-nil value, then simulate user deleting last sample of the day (nil result).
        mock.todayEnergyValue = 250
        await manager.refreshAll()
        #expect(manager.todayActiveKilocalories == 250)

        mock.todayEnergyValue = nil
        await manager.refreshAll()
        #expect(manager.todayActiveKilocalories == 0)
    }

    @Test("hasExternalWorkoutOverlap prefix-matches Stepper watchOS bundle IDs")
    func overlapPrefixMatchesWatchBundleID() {
        let start = Date().addingTimeInterval(-1800)
        let end = Date()
        let watchWorkout = ExternalWorkoutRecord(
            startDate: start,
            endDate: end,
            sourceBundleID: "com.borisdev.Stepper.watchkitapp",
            brandName: nil
        )
        #expect(
            !LiveHealthStoreProvider.hasExternalWorkoutOverlap(
                targetStart: start,
                targetEnd: end,
                existingWorkouts: [watchWorkout],
                overlapThreshold: 0.70
            )
        )
    }

    @Test("currentStreakDays supports streaks longer than 35 days")
    func streakBeyond35Days() async {
        let mock = MockHealthStoreProvider()
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var history: [Date: Double] = [:]
        for offset in 0..<50 {
            if let day = cal.date(byAdding: .day, value: -offset, to: today) {
                history[day] = 12_000
            }
        }
        mock.todayStepsValue = 12_000
        mock.recentSteps = history

        let manager = HealthKitManager(storeProvider: mock)
        await manager.refreshAll()
        #expect(manager.currentStreakDays(goal: 10_000) == 50)
    }
}
