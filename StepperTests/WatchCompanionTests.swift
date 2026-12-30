//
//  WatchCompanionTests.swift
//  StepperTests
//
//  Unit tests for shared Apple Watch telemetry models, heart-rate zones,
//  pace math, step-goal clamping, and Watch-priority deduplication policy.
//

import Foundation
import Testing
@testable import Stepper

@Suite("Watch Companion Models & Policy")
struct WatchCompanionTests {
    @Test("Heart rate zones map accurately across Z1-Z5 and reject invalid BPM")
    func heartRateZoneMapping() {
        #expect(WatchHeartRateZone.zone(for: 0) == nil)
        #expect(WatchHeartRateZone.zone(for: 25) == nil)
        #expect(WatchHeartRateZone.zone(for: .nan) == nil)

        #expect(WatchHeartRateZone.zone(for: 105, maxHeartRate: 190) == .zone1) // 55%
        #expect(WatchHeartRateZone.zone(for: 120, maxHeartRate: 190) == .zone2) // 63%
        #expect(WatchHeartRateZone.zone(for: 142, maxHeartRate: 190) == .zone3) // 75%
        #expect(WatchHeartRateZone.zone(for: 162, maxHeartRate: 190) == .zone4) // 85%
        #expect(WatchHeartRateZone.zone(for: 180, maxHeartRate: 190) == .zone5) // 95%
    }

    @Test("Pace math computes seconds/km and seconds/mi and formats cleanly")
    func paceCalculationAndFormatting() {
        #expect(WatchTelemetryMath.paceSecondsPerUnit(elapsedSeconds: 0, distanceMeters: 1_000, isMiles: false) == nil)
        #expect(WatchTelemetryMath.paceSecondsPerUnit(elapsedSeconds: 300, distanceMeters: 5, isMiles: false) == nil)

        let kmPace = WatchTelemetryMath.paceSecondsPerUnit(elapsedSeconds: 348, distanceMeters: 1_000, isMiles: false)
        #expect(kmPace != nil)
        #expect(WatchTelemetryMath.formattedPace(secondsPerUnit: kmPace) == "5:48")

        let miPace = WatchTelemetryMath.paceSecondsPerUnit(elapsedSeconds: 480, distanceMeters: 1_609.344, isMiles: true)
        #expect(miPace != nil)
        #expect(WatchTelemetryMath.formattedPace(secondsPerUnit: miPace) == "8:00")

        #expect(WatchTelemetryMath.formattedPace(secondsPerUnit: nil) == "--:--")
    }

    @Test("Step goal adjustment snaps to 500 and clamps to 2,000...30,000")
    func stepGoalAdjustment() {
        #expect(WatchTelemetryMath.adjustedStepGoal(current: 10_000, delta: 500) == 10_500)
        #expect(WatchTelemetryMath.adjustedStepGoal(current: 2_000, delta: -500) == 2_000)
        #expect(WatchTelemetryMath.adjustedStepGoal(current: 30_000, delta: 500) == 30_000)
        #expect(WatchTelemetryMath.adjustedStepGoal(current: 8_240, delta: 500) == 8_500)
    }

    @Test("WatchWorkoutSplit and WatchWorkoutSummary calculate average pace")
    func splitAndSummaryPace() {
        let split = WatchWorkoutSplit(
            index: 1,
            elapsedSeconds: 344,
            splitDurationSeconds: 344,
            distanceMeters: 1_000,
            splitDistanceMeters: 1_000
        )
        #expect(WatchTelemetryMath.formattedPace(secondsPerUnit: split.paceSecondsPerUnit(isMiles: false)) == "5:44")

        let end = Date()
        let summary = WatchWorkoutSummary(
            id: UUID(),
            activity: .run,
            startedAt: end.addingTimeInterval(-1_500),
            endedAt: end,
            elapsedSeconds: 1_500,
            distanceMeters: 5_000,
            activeCaloriesKcal: 340,
            averageHeartRateBPM: 152,
            steps: 5_100,
            splitsCount: 5,
            savedToHealthKit: true,
            discardedTooShort: false,
            isMiles: false
        )
        #expect(WatchTelemetryMath.formattedPace(secondsPerUnit: summary.averagePaceSecondsPerUnit) == "5:00")
    }

    @Test("WatchSessionPolicy defers iPhone HK write while Watch is active or overlaps >= 70%")
    func watchPriorityDedupPolicy() {
        let base = Date(timeIntervalSince1970: 1_767_000_000)
        let activePolicy = WatchSessionPolicy(isWatchWorkoutActive: true, activeWatchWorkoutStartedAt: base)
        #expect(
            activePolicy.shouldDeferPhoneHealthKitWrite(
                phoneWorkoutStart: base,
                phoneWorkoutEnd: base.addingTimeInterval(1_200)
            )
        )

        let idlePolicy = WatchSessionPolicy(isWatchWorkoutActive: false)
        let watchInterval = (start: base, end: base.addingTimeInterval(900))
        #expect(
            idlePolicy.shouldDeferPhoneHealthKitWrite(
                phoneWorkoutStart: base,
                phoneWorkoutEnd: base.addingTimeInterval(1_000),
                watchSessions: [watchInterval]
            )
        )
        #expect(
            !idlePolicy.shouldDeferPhoneHealthKitWrite(
                phoneWorkoutStart: base.addingTimeInterval(800),
                phoneWorkoutEnd: base.addingTimeInterval(1_800),
                watchSessions: [watchInterval]
            )
        )
    }
}
