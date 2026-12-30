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
import SwiftData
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

    @Test("Excludes overlapping and watch-priority skipped workouts from App Group totals and aligns session IDs")
    func excludesOverlapAndWatchPriorityWorkouts() throws {
        let eco = makeIsolatedDefaults("eco-dedup")
        let own = makeIsolatedDefaults("own-dedup")
        let std = makeIsolatedDefaults("std-dedup")
        defer {
            eco.defaults.removePersistentDomain(forName: eco.suite)
            own.defaults.removePersistentDomain(forName: own.suite)
            std.defaults.removePersistentDomain(forName: std.suite)
        }

        let schema = Schema(versionedSchema: StepperSchemaV2.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date()).addingTimeInterval(10 * 3600)

        let exportedID = UUID()
        let exported = WorkoutSession(
            id: exportedID,
            activityRaw: ActivityType.run.rawValue,
            startedAt: today,
            endedAt: today.addingTimeInterval(1800),
            distanceMeters: 5_000,
            elapsedSeconds: 1800,
            caloriesKcal: 350,
            avgPaceSecPerKm: 360,
            title: "Exported Run",
            healthKitWorkoutUUID: UUID().uuidString
        )
        let overlapped = WorkoutSession(
            activityRaw: ActivityType.walk.rawValue,
            startedAt: today.addingTimeInterval(3600),
            endedAt: today.addingTimeInterval(5400),
            distanceMeters: 2_000,
            elapsedSeconds: 1800,
            caloriesKcal: 300,
            avgPaceSecPerKm: 900,
            title: "Overlapped Walk",
            healthKitSyncSkippedReason: "overlapping_external_workout"
        )
        let watchPriority = WorkoutSession(
            activityRaw: ActivityType.hike.rawValue,
            startedAt: today.addingTimeInterval(7200),
            endedAt: today.addingTimeInterval(9000),
            distanceMeters: 3_000,
            elapsedSeconds: 1800,
            caloriesKcal: 400,
            avgPaceSecPerKm: 600,
            title: "Watch Priority Hike",
            healthKitSyncSkippedReason: "watch_workout_priority"
        )
        let localOnlyWhenDenied = WorkoutSession(
            id: UUID(),
            activityRaw: ActivityType.ride.rawValue,
            startedAt: today.addingTimeInterval(10_800),
            endedAt: today.addingTimeInterval(12_600),
            distanceMeters: 8_000,
            elapsedSeconds: 1800,
            caloriesKcal: 250,
            avgPaceSecPerKm: 225,
            title: "Local Ride",
            healthKitSyncSkippedReason: "workout_write_unauthorized"
        )

        context.insert(exported)
        context.insert(overlapped)
        context.insert(watchPriority)
        context.insert(localOnlyWhenDenied)
        try context.save()

        let manager = EcosystemSyncManager(
            ecosystemDefaults: eco.defaults,
            stepperDefaults: own.defaults,
            standardDefaults: std.defaults
        )
        manager.recomputeStepperDailyWorkouts(for: today, in: context)

        let payload = try #require(manager.readStepperActivityPayload(for: today))
        #expect(payload.stepperWorkoutCount == 2)
        #expect(payload.stepperWorkoutCalories == 600)
        #expect(abs(payload.stepperWorkoutDistanceMeters - 13_000) < 0.01)
        #expect(Set(payload.stepperWorkoutIDs) == Set([exportedID.uuidString, localOnlyWhenDenied.id.uuidString]))
        #expect(Set(payload.stepperSessionIDs ?? []) == Set([exportedID.uuidString, localOnlyWhenDenied.id.uuidString]))
        #expect(payload.stepperHealthKitWorkoutUUIDs == [exported.healthKitWorkoutUUID!])
    }

    @Test("Recomputes both calendar days for a midnight-spanning workout without double-counting")
    func midnightSpanningWorkoutRecomputeSplitsAcrossDays() throws {
        let eco = makeIsolatedDefaults("eco-midnight")
        let own = makeIsolatedDefaults("own-midnight")
        let std = makeIsolatedDefaults("std-midnight")
        defer {
            eco.defaults.removePersistentDomain(forName: eco.suite)
            own.defaults.removePersistentDomain(forName: own.suite)
            std.defaults.removePersistentDomain(forName: std.suite)
        }

        let schema = Schema(versionedSchema: StepperSchemaV2.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)

        let cal = Calendar.current
        let day2 = cal.startOfDay(for: Date())
        let day1 = cal.date(byAdding: .day, value: -1, to: day2)!
        let startedAt = day2.addingTimeInterval(-600) // 23:50 on day 1
        let endedAt = day2.addingTimeInterval(1200)   // 00:20 on day 2 (30 min total)

        let session = WorkoutSession(
            activityRaw: ActivityType.run.rawValue,
            startedAt: startedAt,
            endedAt: endedAt,
            distanceMeters: 3_000,
            elapsedSeconds: 1800,
            caloriesKcal: 300,
            avgPaceSecPerKm: 600,
            title: "Midnight Run"
        )
        context.insert(session)
        try context.save()

        let manager = EcosystemSyncManager(
            ecosystemDefaults: eco.defaults,
            stepperDefaults: own.defaults,
            standardDefaults: std.defaults
        )
        manager.recomputeStepperDailyWorkouts(from: startedAt, to: endedAt, in: context)

        let day1Payload = try #require(manager.readStepperActivityPayload(for: day1))
        let day2Payload = try #require(manager.readStepperActivityPayload(for: day2))
        #expect(day1Payload.stepperWorkoutCalories == 100)
        #expect(day2Payload.stepperWorkoutCalories == 200)
        #expect(day1Payload.stepperWorkoutCalories + day2Payload.stepperWorkoutCalories == 300)
        #expect(abs(day1Payload.stepperWorkoutDistanceMeters - 1_000) < 0.1)
        #expect(abs(day2Payload.stepperWorkoutDistanceMeters - 2_000) < 0.1)
    }

    @Test("Posts exact Darwin notification after writing payload and matches cross-app constants")
    func darwinNotificationsAndConstants() {
        #expect(EcosystemSyncManager.darwinStepperUpdated == "com.borisdev.ecosystem.stepper.updated")
        #expect(EcosystemSyncManager.darwinWorkoutUpdated == "com.borisdev.ecosystem.workout.updated")
        #expect(EcosystemSyncManager.darwinFoodUpdated == "com.borisdev.ecosystem.food.updated")

        let eco = makeIsolatedDefaults("eco-darwin")
        let own = makeIsolatedDefaults("own-darwin")
        let std = makeIsolatedDefaults("std-darwin")
        defer {
            eco.defaults.removePersistentDomain(forName: eco.suite)
            own.defaults.removePersistentDomain(forName: own.suite)
            std.defaults.removePersistentDomain(forName: std.suite)
        }

        var posted: [String] = []
        let manager = EcosystemSyncManager(
            ecosystemDefaults: eco.defaults,
            stepperDefaults: own.defaults,
            standardDefaults: std.defaults,
            darwinNotificationPoster: { posted.append($0) }
        )

        let today = Date()
        manager.publishDailySnapshot(
            for: today,
            steps: 4_200,
            stepGoal: 10_000,
            distanceMeters: 3_100,
            activeCaloriesBurned: 190,
            streakDays: 3
        )
        #expect(posted == ["com.borisdev.ecosystem.stepper.updated"])

        // Incoming sibling notifications trigger immediate read-only refresh.
        eco.defaults.set(350, forKey: EcosystemSyncManager.workoutCaloriesKey(for: today))
        #expect(!manager.handleIncomingDarwinNotification("com.borisdev.ecosystem.unknown", for: today))
        #expect(manager.workoutTrackerCaloriesToday == 0)

        #expect(manager.handleIncomingDarwinNotification(EcosystemSyncManager.darwinWorkoutUpdated, for: today))
        #expect(manager.workoutTrackerCaloriesToday == 350)
        #expect(manager.lastEcosystemRefreshAt != nil)

        eco.defaults.set(1.8, forKey: EcosystemSyncManager.waterLitersKey(for: today))
        #expect(manager.handleIncomingDarwinNotification(EcosystemSyncManager.darwinFoodUpdated, for: today))
        #expect(manager.sharedWaterLitersToday == 1.8)

        // Clearing Stepper state posts Darwin notification when an activity key is removed.
        posted.removeAll()
        manager.clearStepperEcosystemState()
        #expect(posted == ["com.borisdev.ecosystem.stepper.updated"])
        #expect(manager.lastEcosystemRefreshAt == nil)
    }

    @Test("Does not post Darwin notification when ecosystem defaults are nil")
    func skipsDarwinPostWithoutEcosystemDefaults() {
        let std = makeIsolatedDefaults("std-nil-eco")
        defer { std.defaults.removePersistentDomain(forName: std.suite) }

        var posted: [String] = []
        let manager = EcosystemSyncManager(
            ecosystemDefaults: nil,
            stepperDefaults: nil,
            standardDefaults: std.defaults,
            darwinNotificationPoster: { posted.append($0) }
        )
        manager.publishDailySnapshot(
            steps: 1_000,
            stepGoal: 10_000,
            distanceMeters: 750,
            activeCaloriesBurned: 45,
            streakDays: 1
        )
        #expect(posted.isEmpty)
    }

    @Test("Throttles live pedometer updates by >= 2s or >= 5 steps while flushing goal changes and background force")
    func liveStepPublishSmartThrottling() {
        let eco = makeIsolatedDefaults("eco-throttle")
        let own = makeIsolatedDefaults("own-throttle")
        let std = makeIsolatedDefaults("std-throttle")
        defer {
            eco.defaults.removePersistentDomain(forName: eco.suite)
            own.defaults.removePersistentDomain(forName: own.suite)
            std.defaults.removePersistentDomain(forName: std.suite)
        }

        var posted: [String] = []
        let manager = EcosystemSyncManager(
            ecosystemDefaults: eco.defaults,
            stepperDefaults: own.defaults,
            standardDefaults: std.defaults,
            darwinNotificationPoster: { posted.append($0) }
        )

        let baseTime = Date(timeIntervalSince1970: 1_767_100_000)

        // First publish always writes.
        #expect(manager.publishLiveStepsIfNeeded(steps: 1_000, stepGoal: 10_000, distanceMeters: 700, activeCaloriesBurned: 40, streakDays: 2, now: baseTime))
        #expect(posted.count == 1)

        // Small delta (< 5) within < 2s is throttled.
        #expect(!manager.publishLiveStepsIfNeeded(steps: 1_003, stepGoal: 10_000, distanceMeters: 702, activeCaloriesBurned: 40, streakDays: 2, now: baseTime.addingTimeInterval(0.8)))
        #expect(posted.count == 1)

        // Delta >= 5 within < 2s publishes immediately.
        #expect(manager.publishLiveStepsIfNeeded(steps: 1_005, stepGoal: 10_000, distanceMeters: 704, activeCaloriesBurned: 41, streakDays: 2, now: baseTime.addingTimeInterval(1.0)))
        #expect(posted.count == 2)

        // Small delta after >= 2s publishes.
        #expect(manager.publishLiveStepsIfNeeded(steps: 1_006, stepGoal: 10_000, distanceMeters: 705, activeCaloriesBurned: 41, streakDays: 2, now: baseTime.addingTimeInterval(3.1)))
        #expect(posted.count == 3)

        // Goal change publishes immediately even with 0 step delta.
        #expect(manager.publishLiveStepsIfNeeded(steps: 1_006, stepGoal: 12_000, distanceMeters: 705, activeCaloriesBurned: 41, streakDays: 2, now: baseTime.addingTimeInterval(3.2)))
        #expect(posted.count == 4)
        #expect(manager.readStepperActivityPayload(for: Date())?.stepGoal == 12_000)

        // Forced flush (e.g. background transition) always publishes.
        #expect(manager.publishLiveStepsIfNeeded(steps: 1_006, stepGoal: 12_000, distanceMeters: 705, activeCaloriesBurned: 41, streakDays: 2, force: true, now: baseTime.addingTimeInterval(3.3)))
        #expect(posted.count == 5)
    }
}
