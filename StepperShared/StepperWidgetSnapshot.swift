//
//  StepperWidgetSnapshot.swift
//  StepperShared
//
//  Shared lightweight snapshot & read-only ecosystem helper compiled into both
//  `Stepper` and `StepperWidgetsExtension` (zero SwiftData/Firebase imports).
//  NEVER writes to sibling keys (`workout_calories_*`, `water_liters_*`, `widget_data`).
//

import Foundation

nonisolated enum StepperSharedConstants {
    static let ecosystemSuiteName = "group.com.borisdev.WorkoutTracker"
    static let stepperSuiteName = "group.com.borisdev.FootStepper"
    static let sourceBundleID = "com.borisdev.Stepper"
    static let healthKitBrandName = "Stepper"
    static let widgetSnapshotKey = "stepper_widget_snapshot_v1"
    static let stepsWidgetKind = "StepsRingWidget"
    static let pendingDeepLinkKey = "stepper_pending_deep_link_url"

    static let darwinStepperUpdated = "com.borisdev.ecosystem.stepper.updated"
    static let darwinWorkoutUpdated = "com.borisdev.ecosystem.workout.updated"
    static let darwinFoodUpdated = "com.borisdev.ecosystem.food.updated"
}

/// Zero-dependency, `nonisolated` Sendable locale-aware unit and speech formatting
/// helpers shared by Widgets, Live Activities, App Intents, and watchOS Companion.
nonisolated enum StepperSharedUnits: Sendable {
    static func isRussian(_ locale: Locale = .current) -> Bool {
        if let code = locale.language.languageCode?.identifier.lowercased() {
            return code == "ru"
        }
        return locale.identifier.lowercased().hasPrefix("ru")
    }

    static func distanceUnitSymbol(isMiles: Bool, locale: Locale = .current) -> String {
        if isRussian(locale) {
            return isMiles ? "ми" : "км"
        }
        return isMiles ? "mi" : "km"
    }

    static func distanceUnitSymbol(unitRaw: String, locale: Locale = .current) -> String {
        distanceUnitSymbol(isMiles: unitRaw == "miles", locale: locale)
    }

    static func paceUnitSymbol(isMiles: Bool, locale: Locale = .current) -> String {
        if isRussian(locale) {
            return isMiles ? "/ми" : "/км"
        }
        return isMiles ? "/mi" : "/km"
    }

    static func paceUnitSymbol(unitRaw: String, locale: Locale = .current) -> String {
        paceUnitSymbol(isMiles: unitRaw == "miles", locale: locale)
    }

    static func energyUnitSymbol(locale: Locale = .current) -> String {
        isRussian(locale) ? "ккал" : "kcal"
    }

    static func waterUnitSymbol(locale: Locale = .current) -> String {
        isRussian(locale) ? "л" : "L"
    }

    static func minutesUnitSymbol(locale: Locale = .current) -> String {
        isRussian(locale) ? "мин" : "min"
    }

    static func heartRateUnitSymbol(locale: Locale = .current) -> String {
        isRussian(locale) ? "уд/мин" : "BPM"
    }

    static func formattedDistanceValue(
        meters: Double,
        isMiles: Bool,
        fractionDigits: Int = 1,
        locale: Locale = .current
    ) -> String {
        let clampedMeters = max(0, meters)
        let value = isMiles ? (clampedMeters / 1609.344) : (clampedMeters / 1000.0)
        return value.formatted(
            .number
                .precision(.fractionLength(fractionDigits))
                .locale(locale)
        )
    }

    static func formattedDistance(
        meters: Double,
        isMiles: Bool,
        fractionDigits: Int = 1,
        locale: Locale = .current
    ) -> String {
        let valueText = formattedDistanceValue(
            meters: meters,
            isMiles: isMiles,
            fractionDigits: fractionDigits,
            locale: locale
        )
        let symbol = distanceUnitSymbol(isMiles: isMiles, locale: locale)
        return "\(valueText) \(symbol)"
    }

    static func formattedDistance(
        meters: Double,
        unitRaw: String,
        fractionDigits: Int = 2,
        locale: Locale = .current
    ) -> String {
        formattedDistance(
            meters: meters,
            isMiles: unitRaw == "miles",
            fractionDigits: fractionDigits,
            locale: locale
        )
    }

    static func formattedPace(
        secondsPerKm: Double?,
        isMiles: Bool,
        locale: Locale = .current
    ) -> String {
        guard let pace = secondsPerKm, pace.isFinite, pace > 0, pace < 3600 else {
            return "--:--"
        }
        let secondsPerUnit = isMiles ? pace * 1.609344 : pace
        let mins = Int(secondsPerUnit) / 60
        let secs = Int(secondsPerUnit) % 60
        let unit = paceUnitSymbol(isMiles: isMiles, locale: locale)
        return String(format: "%d:%02d%@", mins, secs, unit)
    }

    static func formattedPace(
        secondsPerKm: Double?,
        unitRaw: String,
        locale: Locale = .current
    ) -> String {
        formattedPace(
            secondsPerKm: secondsPerKm,
            isMiles: unitRaw == "miles",
            locale: locale
        )
    }

    static func formattedEnergy(kcal: Int, locale: Locale = .current) -> String {
        let value = max(0, kcal).formatted(.number.grouping(.automatic).locale(locale))
        return "\(value) \(energyUnitSymbol(locale: locale))"
    }

    static func formattedWater(liters: Double, locale: Locale = .current) -> String {
        let value = max(0, liters).formatted(
            .number
                .precision(.fractionLength(1))
                .locale(locale)
        )
        return "\(value) \(waterUnitSymbol(locale: locale))"
    }

    static func formattedElapsedClock(seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let hours = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }

    static func shortWeekdaySymbol(for date: Date, locale: Locale = .autoupdatingCurrent) -> String {
        date.formatted(
            Date.FormatStyle(date: .omitted, time: .omitted, locale: locale)
                .weekday(.narrow)
        ).uppercased(with: locale)
    }

    static func stepsWord(for count: Int, locale: Locale = .current) -> String {
        let n = abs(count)
        if isRussian(locale) {
            let mod10 = n % 10
            let mod100 = n % 100
            if mod10 == 1 && mod100 != 11 {
                return "шаг"
            }
            if (2...4).contains(mod10) && !(12...14).contains(mod100) {
                return "шага"
            }
            return "шагов"
        }
        return n == 1 ? "step" : "steps"
    }

    static func startWorkoutDialog(activityRaw: String, locale: Locale = .current) -> String {
        if isRussian(locale) {
            switch activityRaw.lowercased() {
            case "run": return "Начинаю пробежку в Stepper."
            case "hike": return "Начинаю поход в Stepper."
            case "ride": return "Начинаю велопрогулку в Stepper."
            default: return "Начинаю прогулку в Stepper."
            }
        }
        switch activityRaw.lowercased() {
        case "run": return "Starting your run in Stepper."
        case "hike": return "Starting your hike in Stepper."
        case "ride": return "Starting your ride in Stepper."
        default: return "Starting your walk in Stepper."
        }
    }

    static func syncStepsPromptDialog(locale: Locale = .current) -> String {
        if isRussian(locale) {
            return "Откройте Stepper один раз, чтобы синхронизировать шаги за день."
        }
        return "Open Stepper once to sync your daily steps."
    }

    static func todayStepsDialog(
        steps: Int,
        goal: Int,
        completionPercent: Int,
        locale: Locale = .current
    ) -> String {
        let stepsText = max(0, steps).formatted(.number.grouping(.automatic).locale(locale))
        let goalText = max(1, goal).formatted(.number.grouping(.automatic).locale(locale))
        let word = stepsWord(for: steps, locale: locale)
        if isRussian(locale) {
            return "Сегодня у вас \(stepsText) \(word), это \(completionPercent)% от цели в \(goalText)."
        }
        return "You have \(stepsText) \(word) today, \(completionPercent)% of your \(goalText) step goal."
    }
}

/// Snapshot persisted to `group.com.borisdev.FootStepper` under `stepper_widget_snapshot_v1`
/// for Stepper Home/Lock Screen widgets, Siri intents, and the setup guide preview.
nonisolated struct StepperWidgetSnapshot: Codable, Equatable, Sendable {
    nonisolated struct DailyStepPoint: Codable, Equatable, Sendable, Identifiable {
        let dateKey: String
        let steps: Int

        var id: String { dateKey }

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
        distanceUnitRaw = try container.decodeIfPresent(String.self, forKey: .distanceUnitRaw) ?? "kilometres"
    }

    var progress: Double {
        guard stepGoal > 0 else { return 0 }
        return min(1.0, max(0.0, Double(todaySteps) / Double(stepGoal)))
    }

    var completionPercent: Int {
        guard stepGoal > 0 else { return 0 }
        return Int((Double(todaySteps) / Double(stepGoal) * 100.0).rounded())
    }

    var isMiles: Bool {
        distanceUnitRaw == "miles"
    }

    var distanceUnitSymbol: String {
        StepperSharedUnits.distanceUnitSymbol(isMiles: isMiles)
    }

    func distanceUnitSymbol(locale: Locale) -> String {
        StepperSharedUnits.distanceUnitSymbol(isMiles: isMiles, locale: locale)
    }

    var formattedDistanceValue: String {
        StepperSharedUnits.formattedDistanceValue(
            meters: todayDistanceMeters,
            isMiles: isMiles,
            fractionDigits: 1
        )
    }

    func formattedDistance(locale: Locale = .current) -> String {
        StepperSharedUnits.formattedDistance(
            meters: todayDistanceMeters,
            isMiles: isMiles,
            fractionDigits: 1,
            locale: locale
        )
    }

    func formattedActiveCalories(locale: Locale = .current) -> String {
        StepperSharedUnits.formattedEnergy(kcal: todayActiveCalories, locale: locale)
    }

    var compactStepsLabel: String {
        compactStepsLabel(locale: .current)
    }

    func compactStepsLabel(locale: Locale) -> String {
        if todaySteps >= 10_000 {
            let value = (Double(todaySteps) / 1000.0).formatted(
                .number
                    .precision(.fractionLength(1))
                    .locale(locale)
            )
            return StepperSharedUnits.isRussian(locale) ? "\(value) тыс." : "\(value)k"
        }
        return todaySteps.formatted(.number.grouping(.automatic).locale(locale))
    }

    /// Loads the latest persisted snapshot from `group.com.borisdev.FootStepper`.
    /// Returns a midnight-rolled snapshot if the stored dateKey belongs to a previous calendar day.
    static func load(
        for referenceDate: Date = Date(),
        defaults: UserDefaults? = UserDefaults(suiteName: StepperSharedConstants.stepperSuiteName)
    ) -> StepperWidgetSnapshot? {
        guard let defaults,
              let data = defaults.data(forKey: StepperSharedConstants.widgetSnapshotKey),
              let decoded = try? JSONDecoder().decode(StepperWidgetSnapshot.self, from: data) else {
            return nil
        }
        let todayKey = EcosystemReadHelper.dateKey(for: referenceDate)
        if !decoded.dateKey.isEmpty, decoded.dateKey != todayKey {
            return decoded.rolledOver(to: referenceDate)
        }
        return decoded
    }

    /// Produces a clean zeroed snapshot for a new calendar day (midnight rollover entry).
    func rolledOver(to newDate: Date) -> StepperWidgetSnapshot {
        let newKey = EcosystemReadHelper.dateKey(for: newDate)
        let cal = Calendar.current
        let newDayStart = cal.startOfDay(for: newDate)
        let existingByKey = Dictionary(uniqueKeysWithValues: last7Days.map { ($0.dateKey, $0.steps) })
        let shiftedPoints: [DailyStepPoint] = (0..<7).compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: offset - 6, to: newDayStart) else { return nil }
            let key = EcosystemReadHelper.dateKey(for: day)
            let steps = (key == newKey) ? 0 : (existingByKey[key] ?? 0)
            return DailyStepPoint(dateKey: key, steps: steps)
        }

        return StepperWidgetSnapshot(
            schemaVersion: schemaVersion,
            dateKey: newKey,
            updatedAt: newDate,
            todaySteps: 0,
            stepGoal: stepGoal,
            todayDistanceMeters: 0,
            todayActiveCalories: 0,
            streakDays: streakDays,
            last7Days: shiftedPoints,
            activeIslandID: activeIslandID,
            distanceUnitRaw: distanceUnitRaw
        )
    }

    /// Honest zeroed snapshot when no persisted data exists yet (never displays sample counts).
    static func empty(
        for date: Date = Date(),
        stepGoal: Int = 10_000,
        distanceUnitRaw: String = "kilometres"
    ) -> StepperWidgetSnapshot {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: date)
        let points: [DailyStepPoint] = (0..<7).compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: offset - 6, to: todayStart) else { return nil }
            return DailyStepPoint(dateKey: EcosystemReadHelper.dateKey(for: day), steps: 0)
        }
        return StepperWidgetSnapshot(
            dateKey: EcosystemReadHelper.dateKey(for: date),
            updatedAt: date,
            todaySteps: 0,
            stepGoal: stepGoal,
            todayDistanceMeters: 0,
            todayActiveCalories: 0,
            streakDays: 0,
            last7Days: points,
            activeIslandID: "kyoto",
            distanceUnitRaw: distanceUnitRaw
        )
    }

    /// Placeholder snapshot for WidgetKit gallery previews only.
    static func placeholder(for date: Date = Date()) -> StepperWidgetSnapshot {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: date)
        let sampleCounts = [6_800, 10_400, 8_200, 11_150, 9_500, 10_200, 7_420]
        let points: [DailyStepPoint] = (0..<7).compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: offset - 6, to: todayStart) else { return nil }
            return DailyStepPoint(dateKey: EcosystemReadHelper.dateKey(for: day), steps: sampleCounts[offset])
        }
        return StepperWidgetSnapshot(
            dateKey: EcosystemReadHelper.dateKey(for: date),
            updatedAt: date,
            todaySteps: 7_420,
            stepGoal: 10_000,
            todayDistanceMeters: 5_490,
            todayActiveCalories: 318,
            streakDays: 5,
            last7Days: points,
            activeIslandID: "kyoto",
            distanceUnitRaw: "kilometres"
        )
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

/// Combined read-only snapshot from sibling ecosystem apps (`WorkoutTracker` & `FoodTracker`).
nonisolated struct EcosystemReadSnapshot: Equatable, Sendable {
    let workoutTrackerCaloriesToday: Int
    let sharedWaterLitersToday: Double?
    let workoutTrackerSummary: WorkoutTrackerWidgetSummary?

    static let empty = EcosystemReadSnapshot(
        workoutTrackerCaloriesToday: 0,
        sharedWaterLitersToday: nil,
        workoutTrackerSummary: nil
    )

    var hasAnyData: Bool {
        workoutTrackerCaloriesToday > 0
            || (sharedWaterLitersToday ?? 0) > 0
            || (workoutTrackerSummary?.streak ?? 0) > 0
    }
}

/// Lightweight, strictly READ-ONLY helper for sibling keys in `group.com.borisdev.WorkoutTracker`.
/// Uses Gregorian calendar + `en_US_POSIX` + `TimeZone.current` to match WorkoutTracker & FoodTracker.
nonisolated enum EcosystemReadHelper {
    private static let workoutCaloriesPrefix = "workout_calories_"
    private static let waterLitersPrefix = "water_liters_"
    private static let workoutTrackerWidgetDataKey = "widget_data"

    private static let gregorianCalendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "en_US_POSIX")
        return cal
    }()

    static func dateKey(for date: Date, timeZone: TimeZone = .current) -> String {
        var cal = gregorianCalendar
        cal.timeZone = timeZone
        let comps = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    static func date(fromDateKey suffix: String, timeZone: TimeZone = .current) -> Date? {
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

    static func workoutCaloriesKey(for date: Date, timeZone: TimeZone = .current) -> String {
        "\(workoutCaloriesPrefix)\(dateKey(for: date, timeZone: timeZone))"
    }

    static func waterLitersKey(for date: Date, timeZone: TimeZone = .current) -> String {
        "\(waterLitersPrefix)\(dateKey(for: date, timeZone: timeZone))"
    }

    /// Reads WorkoutTracker's daily burned calories (`workout_calories_yyyy-MM-dd`). Read-only.
    static func fetchWorkoutTrackerCalories(
        for date: Date = Date(),
        defaults: UserDefaults? = UserDefaults(suiteName: StepperSharedConstants.ecosystemSuiteName)
    ) -> Int {
        guard let defaults else { return 0 }
        return max(0, defaults.integer(forKey: workoutCaloriesKey(for: date)))
    }

    /// Reads shared daily hydration in liters (`water_liters_yyyy-MM-dd`). Read-only.
    static func fetchSharedWaterLiters(
        for date: Date = Date(),
        defaults: UserDefaults? = UserDefaults(suiteName: StepperSharedConstants.ecosystemSuiteName)
    ) -> Double? {
        guard let defaults else { return nil }
        let key = waterLitersKey(for: date)
        guard defaults.object(forKey: key) != nil else { return nil }
        return max(0, defaults.double(forKey: key))
    }

    /// Reads WorkoutTracker's `widget_data` JSON payload defensively. Read-only.
    static func fetchWorkoutTrackerSummary(
        defaults: UserDefaults? = UserDefaults(suiteName: StepperSharedConstants.ecosystemSuiteName)
    ) -> WorkoutTrackerWidgetSummary? {
        guard let defaults,
              let data = defaults.data(forKey: workoutTrackerWidgetDataKey) else {
            return nil
        }
        return try? JSONDecoder().decode(WorkoutTrackerWidgetSummary.self, from: data)
    }

    /// Convenience bundle for widgets and UI cards. Strictly read-only.
    static func readTodaySummary(
        for date: Date = Date(),
        defaults: UserDefaults? = UserDefaults(suiteName: StepperSharedConstants.ecosystemSuiteName)
    ) -> EcosystemReadSnapshot {
        EcosystemReadSnapshot(
            workoutTrackerCaloriesToday: fetchWorkoutTrackerCalories(for: date, defaults: defaults),
            sharedWaterLitersToday: fetchSharedWaterLiters(for: date, defaults: defaults),
            workoutTrackerSummary: fetchWorkoutTrackerSummary(defaults: defaults)
        )
    }
}
