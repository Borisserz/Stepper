//
//  EcosystemSyncManagerTests.swift
//  StepperTests
//
//  Verifies Gregorian/en_US_POSIX date key formatting, 35-day pruning, strict
//  non-mutation of sibling ecosystem keys, scoped cleanup, and widget snapshot
//  encode/decode & midnight rollover.
//

import Foundation
@testable import Stepper
import Testing

@Suite("EcosystemSyncManager")
@MainActor
struct EcosystemSyncManagerTests {
    private func makeIsolatedDefaults(_ label: String) -> (suite: String, defaults: UserDefaults) {
        let suite = "com.borisdev.StepperTests.\(label).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (suite, defaults)
    }

    private func makeUTCDate(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let comps = DateComponents(year: year, month: month, day: day, hour: hour)
        return cal.date(from: comps)!
    }

    @Test("Formats and parses Gregorian en_US_POSIX yyyy-MM-dd keys deterministically")
    func dateKeyFormattingAndParsing() {
        let utc = TimeZone(secondsFromGMT: 0)!
        let date = makeUTCDate(year: 2026, month: 4, day: 9)

        let key = EcosystemSyncManager.dateKey(for: date, timeZone: utc)
        #expect(key == "2026-04-09")

        let parsed = EcosystemSyncManager.date(fromDateKey: "2026-04-09", timeZone: utc)
        #expect(parsed != nil)
        #expect(EcosystemSyncManager.dateKey(for: parsed!, timeZone: utc) == "2026-04-09")

        // Invalid calendar dates and malformed strings are rejected.
        #expect(EcosystemSyncManager.date(fromDateKey: "2026-02-30", timeZone: utc) == nil)
        #expect(EcosystemSyncManager.date(fromDateKey: "2026-4-9", timeZone: utc) == nil)
        #expect(EcosystemSyncManager.date(fromDateKey: "invalid", timeZone: utc) == nil)
    }

    @Test("Prunes stepper_activity_* keys older than 35 days while keeping recent ones")
    func prunesOldActivityKeysBeyond35Days() throws {
        let eco = makeIsolatedDefaults("eco-prune")
        let own = makeIsolatedDefaults("own-prune")
        let std = makeIsolatedDefaults("std-prune")
        defer {
            eco.defaults.removePersistentDomain(forName: eco.suite)
            own.defaults.removePersistentDomain(forName: own.suite)
            std.defaults.removePersistentDomain(forName: std.suite)
        }

        let manager = EcosystemSyncManager(
            ecosystemDefaults: eco.defaults,
            stepperDefaults: own.defaults,
            standardDefaults: std.defaults
        )

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let oldDate40 = cal.date(byAdding: .day, value: -40, to: today)!
        let oldDate36 = cal.date(byAdding: .day, value: -36, to: today)!
        let boundaryDate35 = cal.date(byAdding: .day, value: -35, to: today)!
        let recentDate10 = cal.date(byAdding: .day, value: -10, to: today)!

        for seedDate in [oldDate40, oldDate36, boundaryDate35, recentDate10] {
            let payload = StepperDailyActivityPayload(
                dateKey: EcosystemSyncManager.dateKey(for: seedDate),
                steps: 4_000,
                stepGoal: 10_000,
                distanceMeters: 3_000,
                activeCaloriesBurned: 180,
                stepperWorkoutCalories: 0,
                stepperWorkoutCount: 0,
                stepperWorkoutDistanceMeters: 0,
                stepperWorkoutIDs: [],
                streakDays: 2
            )
            let data = try JSONEncoder().encode(payload)
            eco.defaults.set(data, forKey: EcosystemSyncManager.stepperActivityKey(for: seedDate))
        }

        manager.publishDailySnapshot(
            for: today,
            steps: 8_500,
            stepGoal: 10_000,
            distanceMeters: 6_200,
            activeCaloriesBurned: 340,
            streakDays: 5
        )

        #expect(eco.defaults.data(forKey: EcosystemSyncManager.stepperActivityKey(for: oldDate40)) == nil)
        #expect(eco.defaults.data(forKey: EcosystemSyncManager.stepperActivityKey(for: oldDate36)) == nil)
        #expect(eco.defaults.data(forKey: EcosystemSyncManager.stepperActivityKey(for: boundaryDate35)) != nil)
        #expect(eco.defaults.data(forKey: EcosystemSyncManager.stepperActivityKey(for: recentDate10)) != nil)
        #expect(eco.defaults.data(forKey: EcosystemSyncManager.stepperActivityKey(for: today)) != nil)
    }

    @Test("Never mutates sibling keys and clearStepperEcosystemState wipes only stepper_*")
    func siblingKeysStrictlyPreserved() throws {
        let eco = makeIsolatedDefaults("eco-sibling")
        let own = makeIsolatedDefaults("own-sibling")
        let std = makeIsolatedDefaults("std-sibling")
        defer {
            eco.defaults.removePersistentDomain(forName: eco.suite)
            own.defaults.removePersistentDomain(forName: own.suite)
            std.defaults.removePersistentDomain(forName: std.suite)
        }

        let today = Date()
        let workoutCalKey = EcosystemSyncManager.workoutCaloriesKey(for: today)
        let waterKey = EcosystemSyncManager.waterLitersKey(for: today)
        let widgetData = try JSONEncoder().encode(
            WorkoutTrackerWidgetSummary(streak: 7, weeklyTarget: 4, totalVolumeTons: 12.5)
        )

        eco.defaults.set(420, forKey: workoutCalKey)
        eco.defaults.set(2.3, forKey: waterKey)
        eco.defaults.set(widgetData, forKey: "widget_data")
        eco.defaults.set("keep_me", forKey: "foodtracker_last_meal")
        own.defaults.set("keep_non_stepper", forKey: "other_unrelated_key")

        let manager = EcosystemSyncManager(
            ecosystemDefaults: eco.defaults,
            stepperDefaults: own.defaults,
            standardDefaults: std.defaults
        )

        manager.publishDailySnapshot(
            for: today,
            steps: 9_100,
            stepGoal: 10_000,
            distanceMeters: 6_800,
            activeCaloriesBurned: 360,
            streakDays: 4
        )
        manager.refreshEcosystemReadState(for: today)

        #expect(manager.workoutTrackerCaloriesToday == 420)
        #expect(manager.sharedWaterLitersToday == 2.3)
        #expect(manager.workoutTrackerWidgetSummary?.streak == 7)
        #expect(manager.readStepperActivityPayload(for: today)?.steps == 9_100)
        #expect(own.defaults.data(forKey: EcosystemSyncManager.widgetSnapshotKey) != nil)

        // Wipe Stepper state — ONLY `stepper_*` keys should disappear.
        manager.clearStepperEcosystemState()

        #expect(eco.defaults.data(forKey: EcosystemSyncManager.stepperActivityKey(for: today)) == nil)
        #expect(own.defaults.data(forKey: EcosystemSyncManager.widgetSnapshotKey) == nil)
        #expect(eco.defaults.integer(forKey: workoutCalKey) == 420)
        #expect(eco.defaults.double(forKey: waterKey) == 2.3)
        #expect(eco.defaults.data(forKey: "widget_data") == widgetData)
        #expect(eco.defaults.string(forKey: "foodtracker_last_meal") == "keep_me")
        #expect(own.defaults.string(forKey: "other_unrelated_key") == "keep_non_stepper")
    }

    @Test("StepperWidgetSnapshot round-trips JSON and rolls over cleanly at midnight")
    func widgetSnapshotRoundTripAndMidnightRollover() throws {
        let own = makeIsolatedDefaults("own-snapshot")
        defer { own.defaults.removePersistentDomain(forName: own.suite) }

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let yesterday = cal.date(byAdding: .day, value: -1, to: today)!
        let yesterdayKey = EcosystemReadHelper.dateKey(for: yesterday)
        let todayKey = EcosystemReadHelper.dateKey(for: today)

        let original = StepperWidgetSnapshot(
            dateKey: yesterdayKey,
            updatedAt: yesterday.addingTimeInterval(3600 * 18),
            todaySteps: 11_250,
            stepGoal: 10_000,
            todayDistanceMeters: 8_100,
            todayActiveCalories: 455,
            streakDays: 9,
            last7Days: [
                .init(dateKey: yesterdayKey, steps: 11_250)
            ],
            activeIslandID: "alps",
            distanceUnitRaw: "miles"
        )

        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(StepperWidgetSnapshot.self, from: encoded)
        #expect(decoded == original)
        #expect(decoded.progress == 1.0)
        #expect(decoded.completionPercent == 113)
        #expect(decoded.isMiles)

        own.defaults.set(encoded, forKey: StepperSharedConstants.widgetSnapshotKey)

        // Loading on the next calendar day automatically rolls over to zeroed today metrics.
        let rolled = StepperWidgetSnapshot.load(for: today, defaults: own.defaults)
        #expect(rolled != nil)
        #expect(rolled?.dateKey == todayKey)
        #expect(rolled?.todaySteps == 0)
        #expect(rolled?.todayDistanceMeters == 0)
        #expect(rolled?.todayActiveCalories == 0)
        #expect(rolled?.stepGoal == 10_000)
        #expect(rolled?.streakDays == 9)
        #expect(rolled?.activeIslandID == "alps")
        #expect(rolled?.distanceUnitRaw == "miles")
        #expect(rolled?.last7Days.count == 7)
        #expect(rolled?.last7Days.last?.dateKey == todayKey)
        #expect(rolled?.last7Days.last?.steps == 0)
        #expect(rolled?.last7Days.first(where: { $0.dateKey == yesterdayKey })?.steps == 11_250)
    }
}
