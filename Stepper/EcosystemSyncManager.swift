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

@MainActor
@Observable
final class EcosystemSyncManager: EcosystemSyncing {
    nonisolated static let ecosystemSuiteName = StepperSharedConstants.ecosystemSuiteName
    nonisolated static let stepperSuiteName = StepperSharedConstants.stepperSuiteName
    nonisolated static let healthKitBrandName = StepperSharedConstants.healthKitBrandName
    nonisolated static let sourceBundleID = StepperSharedConstants.sourceBundleID
    nonisolated static let stepsWidgetKind = StepperSharedConstants.stepsWidgetKind

    nonisolated static let stepperNamespacePrefix = "stepper_"
    nonisolated static let activityKeyPrefix = StepperDailyActivityPayload.keyPrefix
    nonisolated static let widgetSnapshotKey = StepperSharedConstants.widgetSnapshotKey
    nonisolated static let retentionDays = 35

    /// Cached read-only ecosystem telemetry for today.
    private(set) var workoutTrackerCaloriesToday: Int = 0
    private(set) var sharedWaterLitersToday: Double?
    private(set) var workoutTrackerWidgetSummary: WorkoutTrackerWidgetSummary?
    private(set) var widgetReloadCount: Int = 0

    /// Optional hook invoked whenever `stepper_widget_snapshot_v1` updates (e.g. Watch sync).
    @ObservationIgnored var onWidgetSnapshotUpdated: ((StepperWidgetSnapshot) -> Void)?

    @ObservationIgnored private let injectedEcosystemDefaults: UserDefaults?
    @ObservationIgnored private let injectedStepperDefaults: UserDefaults?
    @ObservationIgnored private let standardDefaults: UserDefaults
    @ObservationIgnored private let minWidgetReloadInterval: TimeInterval
    @ObservationIgnored private var lastReloadedWidgetSignature: WidgetReloadSignature?
    @ObservationIgnored private var lastWidgetReloadAt: Date = .distantPast

    private struct WidgetReloadSignature: Equatable {
        let dateKey: String
        let todaySteps: Int
        let stepGoal: Int
        let todayDistanceMetersRounded: Int
        let todayActiveCalories: Int
        let streakDays: Int
        let last7Days: [StepperWidgetSnapshot.DailyStepPoint]
        let activeIslandID: String
        let distanceUnitRaw: String

        init(_ snapshot: StepperWidgetSnapshot) {
            self.dateKey = snapshot.dateKey
            self.todaySteps = snapshot.todaySteps
            self.stepGoal = snapshot.stepGoal
            self.todayDistanceMetersRounded = Int(snapshot.todayDistanceMeters.rounded())
            self.todayActiveCalories = snapshot.todayActiveCalories
            self.streakDays = snapshot.streakDays
            self.last7Days = snapshot.last7Days
            self.activeIslandID = snapshot.activeIslandID
            self.distanceUnitRaw = snapshot.distanceUnitRaw
        }

        func hasConfigChange(from previous: WidgetReloadSignature) -> Bool {
            stepGoal != previous.stepGoal
                || distanceUnitRaw != previous.distanceUnitRaw
                || activeIslandID != previous.activeIslandID
                || dateKey != previous.dateKey
        }
    }

    init(
        ecosystemDefaults: UserDefaults? = UserDefaults(suiteName: EcosystemSyncManager.ecosystemSuiteName),
        stepperDefaults: UserDefaults? = UserDefaults(suiteName: EcosystemSyncManager.stepperSuiteName),
        standardDefaults: UserDefaults = .standard,
        minWidgetReloadInterval: TimeInterval = 60.0
    ) {
        self.injectedEcosystemDefaults = ecosystemDefaults
        self.injectedStepperDefaults = stepperDefaults
        self.standardDefaults = standardDefaults
        self.minWidgetReloadInterval = minWidgetReloadInterval
    }

    // MARK: - Date Key Formatting (delegated to shared EcosystemReadHelper)

    nonisolated static func dateKey(for date: Date, timeZone: TimeZone = .current) -> String {
        EcosystemReadHelper.dateKey(for: date, timeZone: timeZone)
    }

    nonisolated static func date(fromDateKey suffix: String, timeZone: TimeZone = .current) -> Date? {
        EcosystemReadHelper.date(fromDateKey: suffix, timeZone: timeZone)
    }

    nonisolated static func stepperActivityKey(for date: Date) -> String {
        "\(activityKeyPrefix)\(dateKey(for: date))"
    }

    nonisolated static func workoutCaloriesKey(for date: Date) -> String {
        EcosystemReadHelper.workoutCaloriesKey(for: date)
    }

    nonisolated static func waterLitersKey(for date: Date) -> String {
        EcosystemReadHelper.waterLitersKey(for: date)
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

        onWidgetSnapshotUpdated?(widgetSnapshot)
        reloadWidgetsIfNeeded(for: widgetSnapshot, now: Date())
    }

    /// Recomputes Stepper's GPS workout aggregates for `date` from SwiftData and updates
    /// `stepper_activity_yyyy-MM-dd` cleanly on both workout save and workout deletion.
    /// Avoids fabricating a `steps: 0` payload when no existing daily snapshot exists yet.
    func recomputeStepperDailyWorkouts(
        for date: Date,
        in context: ModelContext,
        ecosystemDefaults: UserDefaults? = nil
    ) {
        let ecoDefaults = ecosystemDefaults ?? injectedEcosystemDefaults
        let dayKey = Self.dateKey(for: date)
        let stats = computeStepperWorkouts(for: date, in: context)
        guard let existing = readStepperActivityPayload(for: date, ecosystemDefaults: ecoDefaults) else {
            return
        }

        let payload = StepperDailyActivityPayload(
            dateKey: dayKey,
            updatedAt: Date(),
            steps: existing.steps,
            stepGoal: existing.stepGoal,
            distanceMeters: existing.distanceMeters,
            activeCaloriesBurned: existing.activeCaloriesBurned,
            stepperWorkoutCalories: stats.calories,
            stepperWorkoutCount: stats.count,
            stepperWorkoutDistanceMeters: stats.distanceMeters,
            stepperWorkoutIDs: stats.workoutIDs,
            streakDays: existing.streakDays
        )

        writePayload(payload, to: ecoDefaults, referenceDate: Date())

        // Refresh today's widget snapshot metadata without clobbering known step metrics.
        if let ownDefaults = injectedStepperDefaults,
           dayKey == Self.dateKey(for: Date()),
           let data = ownDefaults.data(forKey: Self.widgetSnapshotKey),
           let current = try? JSONDecoder().decode(StepperWidgetSnapshot.self, from: data) {
            let refreshed = StepperWidgetSnapshot(
                dateKey: current.dateKey,
                updatedAt: Date(),
                todaySteps: current.todaySteps,
                stepGoal: current.stepGoal,
                todayDistanceMeters: current.todayDistanceMeters,
                todayActiveCalories: current.todayActiveCalories,
                streakDays: current.streakDays,
                last7Days: current.last7Days,
                activeIslandID: current.activeIslandID,
                distanceUnitRaw: current.distanceUnitRaw
            )
            if let encoded = try? JSONEncoder().encode(refreshed) {
                ownDefaults.set(encoded, forKey: Self.widgetSnapshotKey)
            }
            onWidgetSnapshotUpdated?(refreshed)
            reloadWidgetsIfNeeded(for: refreshed, now: Date())
        }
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
        EcosystemReadHelper.fetchWorkoutTrackerCalories(
            for: date,
            defaults: ecosystemDefaults ?? injectedEcosystemDefaults
        )
    }

    /// Reads shared daily hydration in liters (`water_liters_yyyy-MM-dd`). Read-only.
    func fetchSharedWaterLiters(
        for date: Date = Date(),
        ecosystemDefaults: UserDefaults? = nil
    ) -> Double? {
        EcosystemReadHelper.fetchSharedWaterLiters(
            for: date,
            defaults: ecosystemDefaults ?? injectedEcosystemDefaults
        )
    }

    /// Reads WorkoutTracker's `widget_data` snapshot defensively. Read-only.
    func fetchWorkoutTrackerWidgetSummary(
        ecosystemDefaults: UserDefaults? = nil
    ) -> WorkoutTrackerWidgetSummary? {
        EcosystemReadHelper.fetchWorkoutTrackerSummary(
            defaults: ecosystemDefaults ?? injectedEcosystemDefaults
        )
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
        lastReloadedWidgetSignature = nil
        lastWidgetReloadAt = .distantPast
        reloadWidgets(force: true)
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

    private func reloadWidgetsIfNeeded(for snapshot: StepperWidgetSnapshot, now: Date) {
        let signature = WidgetReloadSignature(snapshot)
        guard signature != lastReloadedWidgetSignature else { return }
        let isConfigChange = lastReloadedWidgetSignature.map { signature.hasConfigChange(from: $0) } ?? true
        guard isConfigChange || now.timeIntervalSince(lastWidgetReloadAt) >= minWidgetReloadInterval else {
            return
        }
        lastReloadedWidgetSignature = signature
        lastWidgetReloadAt = now
        reloadWidgets(force: true)
    }

    private func reloadWidgets(force: Bool = false) {
        guard force else { return }
        widgetReloadCount += 1
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadTimelines(ofKind: Self.stepsWidgetKind)
        #endif
    }
}
