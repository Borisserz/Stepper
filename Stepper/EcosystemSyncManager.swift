//
//  EcosystemSyncManager.swift
//  Stepper
//
//  Non-breaking App Group bridge across Boris's fitness ecosystem:
//  - `group.com.borisdev.WorkoutTracker`: shared ecosystem bus already mounted
//    by WorkoutTracker and FoodTracker. Stepper ONLY writes its own additive
//    `stepper_activity_yyyy-MM-dd` keys here and treats `workout_calories_*`,
//    `water_liters_*`, and `widget_data` strictly as READ-ONLY.
//  - `group.com.borisdev.FootStepper`: Stepper's private container for
//    `StepperDatabase.sqlite` and `stepper_widget_snapshot_v1`.
//

import Foundation
import Observation
import SwiftData
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Additive daily activity payload published by Stepper to `group.com.borisdev.WorkoutTracker`
/// under key `stepper_activity_yyyy-MM-dd`.
nonisolated struct StepperDailyActivityPayload: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 1
    static let keyPrefix = "stepper_activity_"

    let schemaVersion: Int
    let dateKey: String
    let updatedAt: Date
    let steps: Int
    let stepGoal: Int
    let distanceMeters: Double
    let activeCaloriesBurned: Int
    let stepperWorkoutCalories: Int
    let stepperWorkoutCount: Int
    let stepperWorkoutDistanceMeters: Double
    let stepperWorkoutIDs: [String]
    let streakDays: Int
    let sourceBundleID: String

    init(
        schemaVersion: Int = Self.currentSchemaVersion,
        dateKey: String,
        updatedAt: Date = Date(),
        steps: Int,
        stepGoal: Int,
        distanceMeters: Double,
        activeCaloriesBurned: Int,
        stepperWorkoutCalories: Int,
        stepperWorkoutCount: Int,
        stepperWorkoutDistanceMeters: Double,
        stepperWorkoutIDs: [String],
        streakDays: Int,
        sourceBundleID: String = EcosystemSyncManager.sourceBundleID
    ) {
        self.schemaVersion = schemaVersion
        self.dateKey = dateKey
        self.updatedAt = updatedAt
        self.steps = max(0, steps)
        self.stepGoal = max(1, stepGoal)
        self.distanceMeters = max(0, distanceMeters)
        self.activeCaloriesBurned = max(0, activeCaloriesBurned)
        self.stepperWorkoutCalories = max(0, stepperWorkoutCalories)
        self.stepperWorkoutCount = max(0, stepperWorkoutCount)
        self.stepperWorkoutDistanceMeters = max(0, stepperWorkoutDistanceMeters)
        self.stepperWorkoutIDs = stepperWorkoutIDs
        self.streakDays = max(0, streakDays)
        self.sourceBundleID = sourceBundleID
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        dateKey = try container.decodeIfPresent(String.self, forKey: .dateKey) ?? ""
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast
        steps = max(0, try container.decodeIfPresent(Int.self, forKey: .steps) ?? 0)
        stepGoal = max(1, try container.decodeIfPresent(Int.self, forKey: .stepGoal) ?? 10_000)
        distanceMeters = max(0, try container.decodeIfPresent(Double.self, forKey: .distanceMeters) ?? 0)
        activeCaloriesBurned = max(0, try container.decodeIfPresent(Int.self, forKey: .activeCaloriesBurned) ?? 0)
        stepperWorkoutCalories = max(0, try container.decodeIfPresent(Int.self, forKey: .stepperWorkoutCalories) ?? 0)
        stepperWorkoutCount = max(0, try container.decodeIfPresent(Int.self, forKey: .stepperWorkoutCount) ?? 0)
        stepperWorkoutDistanceMeters = max(0, try container.decodeIfPresent(Double.self, forKey: .stepperWorkoutDistanceMeters) ?? 0)
        stepperWorkoutIDs = try container.decodeIfPresent([String].self, forKey: .stepperWorkoutIDs) ?? []
        streakDays = max(0, try container.decodeIfPresent(Int.self, forKey: .streakDays) ?? 0)
        sourceBundleID = try container.decodeIfPresent(String.self, forKey: .sourceBundleID) ?? EcosystemSyncManager.sourceBundleID
    }
}

/// Snapshot persisted to `group.com.borisdev.FootStepper` under `stepper_widget_snapshot_v1`
/// for Stepper Home/Lock Screen widgets and Live Activities.
nonisolated struct StepperWidgetSnapshot: Codable, Equatable, Sendable {
    struct DailyStepPoint: Codable, Equatable, Sendable {
        let dateKey: String
        let steps: Int

        init(dateKey: String, steps: Int) {
            self.dateKey = dateKey
            self.steps = max(0, steps)
        }
    }

    static let currentSchemaVersion = 1

    let schemaVersion: Int
    let dateKey: String
    let updatedAt: Date
    let todaySteps: Int
    let stepGoal: Int
    let todayDistanceMeters: Double
    let todayActiveCalories: Int
    let streakDays: Int
    let last7Days: [DailyStepPoint]
    let activeIslandID: String
    let distanceUnitRaw: String

    init(
        schemaVersion: Int = Self.currentSchemaVersion,
        dateKey: String,
        updatedAt: Date = Date(),
        todaySteps: Int,
        stepGoal: Int,
        todayDistanceMeters: Double,
        todayActiveCalories: Int,
        streakDays: Int,
        last7Days: [DailyStepPoint],
        activeIslandID: String,
        distanceUnitRaw: String
    ) {
        self.schemaVersion = schemaVersion
        self.dateKey = dateKey
        self.updatedAt = updatedAt
        self.todaySteps = max(0, todaySteps)
        self.stepGoal = max(1, stepGoal)
        self.todayDistanceMeters = max(0, todayDistanceMeters)
        self.todayActiveCalories = max(0, todayActiveCalories)
        self.streakDays = max(0, streakDays)
        self.last7Days = last7Days
        self.activeIslandID = activeIslandID
        self.distanceUnitRaw = distanceUnitRaw
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        dateKey = try container.decodeIfPresent(String.self, forKey: .dateKey) ?? ""
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast
        todaySteps = max(0, try container.decodeIfPresent(Int.self, forKey: .todaySteps) ?? 0)
        stepGoal = max(1, try container.decodeIfPresent(Int.self, forKey: .stepGoal) ?? 10_000)
        todayDistanceMeters = max(0, try container.decodeIfPresent(Double.self, forKey: .todayDistanceMeters) ?? 0)
        todayActiveCalories = max(0, try container.decodeIfPresent(Int.self, forKey: .todayActiveCalories) ?? 0)
        streakDays = max(0, try container.decodeIfPresent(Int.self, forKey: .streakDays) ?? 0)
        last7Days = try container.decodeIfPresent([DailyStepPoint].self, forKey: .last7Days) ?? []
        activeIslandID = try container.decodeIfPresent(String.self, forKey: .activeIslandID) ?? "kyoto"
        distanceUnitRaw = try container.decodeIfPresent(String.self, forKey: .distanceUnitRaw) ?? DistanceUnit.kilometres.rawValue
    }
}

/// Read-only projection of WorkoutTracker's `widget_data` JSON payload (`WidgetDataShared.swift`).
nonisolated struct WorkoutTrackerWidgetSummary: Codable, Equatable, Sendable {
    let streak: Int
    let weeklyTarget: Int
    let totalVolumeTons: Double

    init(streak: Int, weeklyTarget: Int, totalVolumeTons: Double) {
        self.streak = max(0, streak)
        self.weeklyTarget = max(1, weeklyTarget)
        self.totalVolumeTons = max(0, totalVolumeTons)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        streak = max(0, try container.decodeIfPresent(Int.self, forKey: .streak) ?? 0)
        weeklyTarget = max(1, try container.decodeIfPresent(Int.self, forKey: .weeklyTarget) ?? 3)
        totalVolumeTons = max(0, try container.decodeIfPresent(Double.self, forKey: .totalVolumeTons) ?? 0)
    }
}

@MainActor
@Observable
final class EcosystemSyncManager: EcosystemSyncing {
    nonisolated static let ecosystemSuiteName = "group.com.borisdev.WorkoutTracker"
    nonisolated static let stepperSuiteName = "group.com.borisdev.FootStepper"
    nonisolated static let healthKitBrandName = "Stepper"
    nonisolated static let sourceBundleID = "com.borisdev.Stepper"
    nonisolated static let stepsWidgetKind = "StepsRingWidget"

    nonisolated static let stepperNamespacePrefix = "stepper_"
    nonisolated static let activityKeyPrefix = StepperDailyActivityPayload.keyPrefix
    nonisolated static let widgetSnapshotKey = "stepper_widget_snapshot_v1"
    nonisolated static let retentionDays = 35

    // Read-only sibling keys on `group.com.borisdev.WorkoutTracker` (NEVER written by Stepper).
    private nonisolated static let workoutCaloriesPrefix = "workout_calories_"
    private nonisolated static let waterLitersPrefix = "water_liters_"
    private nonisolated static let workoutTrackerWidgetDataKey = "widget_data"

    private nonisolated static let gregorianCalendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "en_US_POSIX")
        return cal
    }()

    /// Cached read-only ecosystem telemetry for today.
    private(set) var workoutTrackerCaloriesToday: Int = 0
    private(set) var sharedWaterLitersToday: Double?
    private(set) var workoutTrackerWidgetSummary: WorkoutTrackerWidgetSummary?

    @ObservationIgnored private let injectedEcosystemDefaults: UserDefaults?
    @ObservationIgnored private let injectedStepperDefaults: UserDefaults?
    @ObservationIgnored private let standardDefaults: UserDefaults

    init(
        ecosystemDefaults: UserDefaults? = UserDefaults(suiteName: EcosystemSyncManager.ecosystemSuiteName),
        stepperDefaults: UserDefaults? = UserDefaults(suiteName: EcosystemSyncManager.stepperSuiteName),
        standardDefaults: UserDefaults = .standard
    ) {
        self.injectedEcosystemDefaults = ecosystemDefaults
        self.injectedStepperDefaults = stepperDefaults
        self.standardDefaults = standardDefaults
    }

    // MARK: - Date Key Formatting (matches FoodTracker & WorkoutTracker exact format)

    nonisolated static func dateKey(for date: Date, timeZone: TimeZone = .current) -> String {
        var cal = gregorianCalendar
        cal.timeZone = timeZone
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    nonisolated static func date(fromDateKey suffix: String, timeZone: TimeZone = .current) -> Date? {
        let parts = suffix.split(separator: "-")
        guard parts.count == 3,
              parts[0].count == 4,
              parts[1].count == 2,
              parts[2].count == 2,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]) else {
            return nil
        }
        var cal = gregorianCalendar
        cal.timeZone = timeZone
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 0
        comps.minute = 0
        comps.second = 0
        guard let date = cal.date(from: comps) else { return nil }
        let roundTrip = cal.dateComponents([.year, .month, .day], from: date)
        guard roundTrip.year == year, roundTrip.month == month, roundTrip.day == day else {
            return nil
        }
        return date
    }

    nonisolated static func stepperActivityKey(for date: Date) -> String {
        "\(activityKeyPrefix)\(dateKey(for: date))"
    }

    nonisolated static func workoutCaloriesKey(for date: Date) -> String {
        "\(workoutCaloriesPrefix)\(dateKey(for: date))"
    }

    nonisolated static func waterLitersKey(for date: Date) -> String {
        "\(waterLitersPrefix)\(dateKey(for: date))"
    }

    // MARK: - Stepper Write Surface (strictly `stepper_*` namespace only)

    /// Publishes today's Stepper activity summary to the shared ecosystem group
    /// (`stepper_activity_yyyy-MM-dd`) and Stepper's widget snapshot (`stepper_widget_snapshot_v1`).
    func publishDailySnapshot(
        for date: Date = Date(),
        steps: Int,
        stepGoal: Int,
        distanceMeters: Double,
        activeCaloriesBurned: Int,
        streakDays: Int,
        recentDailySteps: [Date: Double] = [:],
        context: ModelContext? = nil,
        activeIslandID: String? = nil,
        distanceUnitRaw: String? = nil,
        ecosystemDefaults: UserDefaults? = nil,
        stepperDefaults: UserDefaults? = nil
    ) {
        let dayKey = Self.dateKey(for: date)
        let ecoDefaults = ecosystemDefaults ?? injectedEcosystemDefaults
        let ownDefaults = stepperDefaults ?? injectedStepperDefaults

        let workoutStats: DailyWorkoutAggregate
        if let context {
            workoutStats = computeStepperWorkouts(for: date, in: context)
        } else if let existing = readStepperActivityPayload(for: date, ecosystemDefaults: ecoDefaults) {
            workoutStats = DailyWorkoutAggregate(
                calories: existing.stepperWorkoutCalories,
                count: existing.stepperWorkoutCount,
                distanceMeters: existing.stepperWorkoutDistanceMeters,
                workoutIDs: existing.stepperWorkoutIDs
            )
        } else {
            workoutStats = DailyWorkoutAggregate(calories: 0, count: 0, distanceMeters: 0, workoutIDs: [])
        }

        let payload = StepperDailyActivityPayload(
            dateKey: dayKey,
            updatedAt: Date(),
            steps: steps,
            stepGoal: stepGoal,
            distanceMeters: distanceMeters,
            activeCaloriesBurned: activeCaloriesBurned,
            stepperWorkoutCalories: workoutStats.calories,
            stepperWorkoutCount: workoutStats.count,
            stepperWorkoutDistanceMeters: workoutStats.distanceMeters,
            stepperWorkoutIDs: workoutStats.workoutIDs,
            streakDays: streakDays
        )

        writePayload(payload, to: ecoDefaults, referenceDate: date)

        let island = activeIslandID ?? standardDefaults.string(forKey: "stepper.activeIslandID") ?? "kyoto"
        let unitRaw = distanceUnitRaw ?? standardDefaults.string(forKey: "settings.distanceUnit") ?? DistanceUnit.kilometres.rawValue
        let last7 = buildLast7StepPoints(for: date, todaySteps: steps, recentDailySteps: recentDailySteps)
        let widgetSnapshot = StepperWidgetSnapshot(
            dateKey: dayKey,
            updatedAt: Date(),
            todaySteps: steps,
            stepGoal: stepGoal,
            todayDistanceMeters: distanceMeters,
            todayActiveCalories: activeCaloriesBurned,
            streakDays: streakDays,
            last7Days: last7,
            activeIslandID: island,
            distanceUnitRaw: unitRaw
        )

        if let ownDefaults, let encoded = try? JSONEncoder().encode(widgetSnapshot) {
            ownDefaults.set(encoded, forKey: Self.widgetSnapshotKey)
        }

        reloadWidgets()
    }

    /// Recomputes Stepper's GPS workout aggregates for `date` from SwiftData and updates
    /// `stepper_activity_yyyy-MM-dd` cleanly on both workout save and workout deletion.
    func recomputeStepperDailyWorkouts(
        for date: Date,
        in context: ModelContext,
        ecosystemDefaults: UserDefaults? = nil
    ) {
        let ecoDefaults = ecosystemDefaults ?? injectedEcosystemDefaults
        let dayKey = Self.dateKey(for: date)
        let stats = computeStepperWorkouts(for: date, in: context)
        let existing = readStepperActivityPayload(for: date, ecosystemDefaults: ecoDefaults)

        let rawGoal = standardDefaults.double(forKey: "dailyStepGoal")
        let defaultGoal = rawGoal >= 1_000 ? Int(rawGoal.rounded()) : 10_000
        let resolvedGoal = existing?.stepGoal ?? defaultGoal

        let payload = StepperDailyActivityPayload(
            dateKey: dayKey,
            updatedAt: Date(),
            steps: existing?.steps ?? 0,
            stepGoal: resolvedGoal,
            distanceMeters: existing?.distanceMeters ?? 0,
            activeCaloriesBurned: existing?.activeCaloriesBurned ?? stats.calories,
            stepperWorkoutCalories: stats.calories,
            stepperWorkoutCount: stats.count,
            stepperWorkoutDistanceMeters: stats.distanceMeters,
            stepperWorkoutIDs: stats.workoutIDs,
            streakDays: existing?.streakDays ?? 0
        )

        writePayload(payload, to: ecoDefaults, referenceDate: Date())
        reloadWidgets()
    }

    func readStepperActivityPayload(
        for date: Date,
        ecosystemDefaults: UserDefaults? = nil
    ) -> StepperDailyActivityPayload? {
        guard let defaults = ecosystemDefaults ?? injectedEcosystemDefaults else { return nil }
        let key = Self.stepperActivityKey(for: date)
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(StepperDailyActivityPayload.self, from: data)
    }

    // MARK: - Read-Only Ecosystem Accessors (NEVER mutate sibling keys)

    /// Reads WorkoutTracker's daily burned calories (`workout_calories_yyyy-MM-dd`). Read-only.
    func fetchWorkoutTrackerCalories(
        for date: Date = Date(),
        ecosystemDefaults: UserDefaults? = nil
    ) -> Int {
        guard let defaults = ecosystemDefaults ?? injectedEcosystemDefaults else { return 0 }
        return max(0, defaults.integer(forKey: Self.workoutCaloriesKey(for: date)))
    }

    /// Reads shared daily hydration in liters (`water_liters_yyyy-MM-dd`). Read-only.
    func fetchSharedWaterLiters(
        for date: Date = Date(),
        ecosystemDefaults: UserDefaults? = nil
    ) -> Double? {
        guard let defaults = ecosystemDefaults ?? injectedEcosystemDefaults else { return nil }
        let key = Self.waterLitersKey(for: date)
        guard defaults.object(forKey: key) != nil else { return nil }
        return max(0, defaults.double(forKey: key))
    }

    /// Reads WorkoutTracker's `widget_data` snapshot defensively. Read-only.
    func fetchWorkoutTrackerWidgetSummary(
        ecosystemDefaults: UserDefaults? = nil
    ) -> WorkoutTrackerWidgetSummary? {
        guard let defaults = ecosystemDefaults ?? injectedEcosystemDefaults,
              let data = defaults.data(forKey: Self.workoutTrackerWidgetDataKey) else {
            return nil
        }
        return try? JSONDecoder().decode(WorkoutTrackerWidgetSummary.self, from: data)
    }

    /// Refreshes observable read-only ecosystem metrics for UI display.
    func refreshEcosystemReadState(for date: Date = Date(), ecosystemDefaults: UserDefaults? = nil) {
        workoutTrackerCaloriesToday = fetchWorkoutTrackerCalories(for: date, ecosystemDefaults: ecosystemDefaults)
        sharedWaterLitersToday = fetchSharedWaterLiters(for: date, ecosystemDefaults: ecosystemDefaults)
        workoutTrackerWidgetSummary = fetchWorkoutTrackerWidgetSummary(ecosystemDefaults: ecosystemDefaults)
    }

    // MARK: - Cleanup (strictly scoped to `stepper_*` keys only)

    /// Clears ONLY Stepper-owned keys (`stepper_*`) from both App Groups on sign-out or account deletion.
    /// Never touches `workout_calories_*`, `water_liters_*`, `widget_data`, or any sibling keys.
    func clearStepperEcosystemState(
        ecosystemDefaults: UserDefaults? = nil,
        stepperDefaults: UserDefaults? = nil
    ) {
        if let ecoDefaults = ecosystemDefaults ?? injectedEcosystemDefaults {
            for key in ecoDefaults.dictionaryRepresentation().keys
                where key.hasPrefix(Self.stepperNamespacePrefix) {
                ecoDefaults.removeObject(forKey: key)
            }
        }

        if let ownDefaults = stepperDefaults ?? injectedStepperDefaults {
            for key in ownDefaults.dictionaryRepresentation().keys
                where key.hasPrefix(Self.stepperNamespacePrefix) {
                ownDefaults.removeObject(forKey: key)
            }
        }

        workoutTrackerCaloriesToday = 0
        sharedWaterLitersToday = nil
        workoutTrackerWidgetSummary = nil
        reloadWidgets()
    }

    // MARK: - Internals

    private struct DailyWorkoutAggregate {
        let calories: Int
        let count: Int
        let distanceMeters: Double
        let workoutIDs: [String]
    }

    private func computeStepperWorkouts(for date: Date, in context: ModelContext) -> DailyWorkoutAggregate {
        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: date)
        guard let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) else {
            return DailyWorkoutAggregate(calories: 0, count: 0, distanceMeters: 0, workoutIDs: [])
        }
        let descriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate<WorkoutSession> {
                $0.startedAt >= dayStart && $0.startedAt < dayEnd && !$0.isInProgress
            }
        )
        let sessions = (try? context.fetch(descriptor)) ?? []
        let totalCalories = Int(sessions.reduce(0.0) { $0 + max(0, $1.caloriesKcal) }.rounded())
        let totalDistance = sessions.reduce(0.0) { $0 + max(0, $1.distanceMeters) }
        let hkIDs = sessions.compactMap { $0.healthKitWorkoutUUID }.filter { !$0.isEmpty }
        return DailyWorkoutAggregate(
            calories: totalCalories,
            count: sessions.count,
            distanceMeters: totalDistance,
            workoutIDs: hkIDs
        )
    }

    private func writePayload(
        _ payload: StepperDailyActivityPayload,
        to defaults: UserDefaults?,
        referenceDate: Date
    ) {
        guard let defaults, let encoded = try? JSONEncoder().encode(payload) else { return }
        defaults.set(encoded, forKey: "\(Self.activityKeyPrefix)\(payload.dateKey)")
        pruneOldStepperActivityKeys(in: defaults, referenceDate: referenceDate)
    }

    private func pruneOldStepperActivityKeys(in defaults: UserDefaults, referenceDate: Date) {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: referenceDate)
        guard let cutoff = cal.date(byAdding: .day, value: -Self.retentionDays, to: todayStart) else {
            return
        }
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(Self.activityKeyPrefix) {
            let suffix = String(key.dropFirst(Self.activityKeyPrefix.count))
            if let parsedDate = Self.date(fromDateKey: suffix), parsedDate < cutoff {
                defaults.removeObject(forKey: key)
            }
        }
    }

    private func buildLast7StepPoints(
        for date: Date,
        todaySteps: Int,
        recentDailySteps: [Date: Double]
    ) -> [StepperWidgetSnapshot.DailyStepPoint] {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: date)
        return (0..<7).compactMap { offset -> StepperWidgetSnapshot.DailyStepPoint? in
            guard let day = cal.date(byAdding: .day, value: offset - 6, to: todayStart) else { return nil }
            let daySteps = (day == todayStart) ? todaySteps : Int((recentDailySteps[day] ?? 0).rounded())
            return StepperWidgetSnapshot.DailyStepPoint(
                dateKey: Self.dateKey(for: day),
                steps: daySteps
            )
        }
    }

    private func reloadWidgets() {
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadTimelines(ofKind: Self.stepsWidgetKind)
        #endif
    }
}
