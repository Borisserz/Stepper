//
//  LocalizedUnits.swift
//  Stepper
//
//  `nonisolated` Sendable locale-aware unit, duration, goal, and string formatting
//  helper. Ensures in-app EN <-> RU language switches immediately update 100% of
//  units, plurals, titles, and service messages using explicit `Locale` lookup.
//

import Foundation

nonisolated enum LocalizedUnits: Sendable {
    /// Reads the persisted in-app `AppLanguage` preference so non-View services
    /// resolve the exact same locale as `@Environment(\.locale)`.
    static func resolvedAppLocale(defaults: UserDefaults = .standard) -> Locale {
        if let raw = defaults.string(forKey: "settings.language") {
            switch raw {
            case "english", "en": return Locale(identifier: "en")
            case "russian", "ru": return Locale(identifier: "ru")
            default: break
            }
        }
        return .current
    }

    static func isRussian(_ locale: Locale) -> Bool {
        if let code = locale.language.languageCode?.identifier.lowercased() {
            return code == "ru"
        }
        return locale.identifier.lowercased().hasPrefix("ru")
    }

    /// Resolves a String Catalog key dynamically for an explicit `Locale` by
    /// loading the matching `.lproj` bundle (since `String(localized:bundle:locale:)`
    /// only formats interpolated values and still picks the process's preferred language).
    static func localized(
        _ key: String,
        locale: Locale,
        defaultValue: String? = nil
    ) -> String {
        let targetBundle = localizedBundle(for: locale)
        let resolved = targetBundle.localizedString(forKey: key, value: key, table: nil)
        if resolved == key, let defaultValue {
            return defaultValue
        }
        return resolved
    }

    /// Resolves and formats a String Catalog key (including plural `.stringsdict`
    /// variations/substitutions) using the matching `.lproj` bundle for `locale`.
    static func localizedFormat(
        _ key: String,
        locale: Locale,
        arguments: [any CVarArg]
    ) -> String {
        let targetBundle = localizedBundle(for: locale)
        let format = targetBundle.localizedString(forKey: key, value: key, table: nil)
        return String(format: format, locale: locale, arguments: arguments)
    }

    /// Convenience overload matching `localizedString(key:locale:)` naming.
    static func localizedString(
        key: String,
        locale: Locale,
        defaultValue: String? = nil
    ) -> String {
        localized(key, locale: locale, defaultValue: defaultValue)
    }

    private static func localizedBundle(for locale: Locale) -> Bundle {
        let langCode = locale.language.languageCode?.identifier.lowercased()
        let candidates = [
            locale.identifier,
            langCode
        ].compactMap { $0 }
        for code in candidates {
            if let path = Bundle.main.path(forResource: code, ofType: "lproj"),
               let bundle = Bundle(path: path) {
                return bundle
            }
        }
        return .main
    }

    // MARK: - Distance & Pace

    static func distanceSymbol(for unit: DistanceUnit, locale: Locale) -> String {
        switch unit {
        case .kilometres:
            return localized("unit.km", locale: locale, defaultValue: isRussian(locale) ? "км" : "km")
        case .miles:
            return localized("unit.mi", locale: locale, defaultValue: isRussian(locale) ? "ми" : "mi")
        }
    }

    static func distance(meters: Double, unit: DistanceUnit, locale: Locale) -> String {
        "\(unit.format(meters: meters, locale: locale)) \(distanceSymbol(for: unit, locale: locale))"
    }

    static func paceUnit(for unit: DistanceUnit, locale: Locale) -> String {
        switch unit {
        case .kilometres:
            return localized("unit.minPerKm", locale: locale, defaultValue: isRussian(locale) ? "/км" : "/km")
        case .miles:
            return localized("unit.minPerMi", locale: locale, defaultValue: isRussian(locale) ? "/ми" : "/mi")
        }
    }

    static func pace(secondsPerKm: Double?, unit: DistanceUnit, locale: Locale) -> String {
        guard let pace = secondsPerKm, pace.isFinite, pace > 0 else { return "—" }
        let secondsPerUnit = unit == .miles ? pace * 1.609344 : pace
        let minutes = Int(secondsPerUnit) / 60
        let seconds = Int(secondsPerUnit) % 60
        let suffix = paceUnit(for: unit, locale: locale)
        return String(format: "%d:%02d %@", minutes, seconds, suffix)
    }

    // MARK: - Energy, Time, Heart Rate, Water, Body Units

    static func energySymbol(locale: Locale) -> String {
        localized("unit.kcal", locale: locale, defaultValue: isRussian(locale) ? "ккал" : "kcal")
    }

    static func energy(kcal: Int, locale: Locale) -> String {
        "\(kcal) \(energySymbol(locale: locale))"
    }

    static func minutesSymbol(locale: Locale) -> String {
        localized("unit.min", locale: locale, defaultValue: isRussian(locale) ? "мин" : "min")
    }

    static func minutes(_ value: Int, locale: Locale) -> String {
        "\(value) \(minutesSymbol(locale: locale))"
    }

    /// Formats a workout duration cleanly (`1 ч 05 мин` / `1h 05m` or `45 мин` / `45 min`).
    /// Never renders ambiguous `"1:05"` or hardcoded English `"%d min"`.
    static func duration(seconds: Double, locale: Locale, minimumOneMinute: Bool = true) -> String {
        let total = Int(max(0, seconds))
        let hours = total / 3600
        let mins = (total % 3600) / 60
        if hours > 0 {
            if isRussian(locale) {
                return String(format: "%d ч %02d мин", hours, mins)
            }
            return String(format: "%dh %02dm", hours, mins)
        }
        let displayMinutes = minimumOneMinute ? max(1, mins) : mins
        return "\(displayMinutes) \(minutesSymbol(locale: locale))"
    }

    static func heartRateSymbol(locale: Locale) -> String {
        localized("unit.bpm", locale: locale, defaultValue: isRussian(locale) ? "уд/мин" : "BPM")
    }

    static func heartRate(_ bpm: Double, locale: Locale) -> String {
        "\(Int(bpm.rounded())) \(heartRateSymbol(locale: locale))"
    }

    static func waterSymbol(locale: Locale) -> String {
        localized("unit.liters", locale: locale, defaultValue: isRussian(locale) ? "л" : "L")
    }

    static func water(liters: Double, locale: Locale) -> String {
        let formatted = liters.formatted(
            .number
                .precision(.fractionLength(1))
                .locale(locale)
        )
        return "\(formatted) \(waterSymbol(locale: locale))"
    }

    static func lengthSymbol(locale: Locale) -> String {
        localized("unit.cm", locale: locale, defaultValue: isRussian(locale) ? "см" : "cm")
    }

    static func elevation(meters: Double, unit: DistanceUnit, locale: Locale) -> String {
        guard meters.isFinite, meters > 0.5 else { return "—" }
        switch unit {
        case .kilometres:
            let val = Int(meters.rounded())
            let suffix = localized("unit.m", locale: locale, defaultValue: isRussian(locale) ? "м" : "m")
            return "\(val) \(suffix)"
        case .miles:
            let feet = Int((meters * 3.28084).rounded())
            let suffix = localized("unit.ft", locale: locale, defaultValue: isRussian(locale) ? "фт" : "ft")
            return "\(feet) \(suffix)"
        }
    }

    /// Formats a reset timestamp (or next UTC midnight when nil) into the user's local device time.
    static func localResetTime(from resetAt: Date?, locale: Locale, now: Date = Date()) -> String {
        let targetDate: Date
        if let resetAt {
            targetDate = resetAt
        } else {
            var utc = Calendar(identifier: .gregorian)
            utc.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
            let startOfTodayUTC = utc.startOfDay(for: now)
            targetDate = utc.date(byAdding: .day, value: 1, to: startOfTodayUTC) ?? now
        }
        return targetDate.formatted(
            Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        )
    }

    static func weightSymbol(locale: Locale) -> String {
        localized("unit.kg", locale: locale, defaultValue: isRussian(locale) ? "кг" : "kg")
    }

    static func yearsSymbol(locale: Locale) -> String {
        localized("unit.years", locale: locale, defaultValue: isRussian(locale) ? "лет" : "yr")
    }

    static func shortDays(_ days: Int, locale: Locale) -> String {
        if isRussian(locale) {
            return "\(days) дн."
        }
        return "\(days)d"
    }

    // MARK: - Step Goals, Activities & Hours

    /// Compact goal label that never truncates `7500` to `"7k"`:
    /// RU -> `"7 500"`, EN -> `"7.5k"` / `"10k"` / `"7,250"`.
    static func compactStepGoal(_ goal: Double, locale: Locale) -> String {
        let goalInt = max(0, Int(goal.rounded()))
        if isRussian(locale) {
            return goalInt.formatted(.number.grouping(.automatic).locale(locale))
        }
        if goalInt >= 1_000 {
            if goalInt % 1_000 == 0 {
                return "\(goalInt / 1_000)k"
            }
            if goalInt % 100 == 0 {
                return String(format: "%.1fk", Double(goalInt) / 1_000.0)
            }
        }
        return goalInt.formatted(.number.grouping(.automatic).locale(locale))
    }

    static func activityTitle(_ activity: ActivityType, locale: Locale) -> String {
        switch activity {
        case .walk:
            return localized("activity.walk", locale: locale, defaultValue: isRussian(locale) ? "Ходьба" : "Walk")
        case .run:
            return localized("activity.run", locale: locale, defaultValue: isRussian(locale) ? "Бег" : "Run")
        case .hike:
            return localized("activity.hike", locale: locale, defaultValue: isRussian(locale) ? "Поход" : "Hike")
        case .ride:
            return localized("activity.ride", locale: locale, defaultValue: isRussian(locale) ? "Вело" : "Ride")
        }
    }

    /// Localized default workout title (`Ходьба · 29 дек.` / `Walk · Dec 29`).
    static func workoutDefaultTitle(for activity: ActivityType, at date: Date, locale: Locale) -> String {
        let activityName = activityTitle(activity, locale: locale)
        let dateText = date.formatted(
            Date.FormatStyle(date: .omitted, time: .omitted, locale: locale)
                .month(.abbreviated)
                .day()
        )
        return "\(activityName) · \(dateText)"
    }

    /// Locale-aware hour axis label (`12 AM` / `6 PM` in `en_US`, `00:00` / `18:00` in `ru`).
    static func hourAxisLabel(hour: Int, locale: Locale) -> String {
        let clamped = max(0, min(23, hour))
        if isRussian(locale) {
            return String(format: "%02d:00", clamped)
        }
        var cal = Calendar(identifier: .gregorian)
        cal.locale = locale
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 1
        comps.day = 1
        comps.hour = clamped
        comps.minute = 0
        if let sampleDate = cal.date(from: comps) {
            return sampleDate.formatted(
                Date.FormatStyle(date: .omitted, time: .omitted, locale: locale)
                    .hour(.defaultDigits(amPM: .abbreviated))
            )
        }
        return String(format: "%02d:00", clamped)
    }
}
