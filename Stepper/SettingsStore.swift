//
//  SettingsStore.swift
//  Stepper
//
//  Centralised, observable preferences. Backed by `UserDefaults` so values
//  survive app restarts; exposed as `@Observable` so SwiftUI views in iOS
//  17+ refresh automatically without `@AppStorage` ceremony.
//

import Foundation
import SwiftUI

nonisolated enum DistanceUnit: String, Codable, CaseIterable, Identifiable, Sendable {
    case kilometres
    case miles

    var id: String { rawValue }

    var symbol: String {
        symbol(locale: LocalizedUnits.resolvedAppLocale())
    }

    func symbol(locale: Locale) -> String {
        LocalizedUnits.distanceSymbol(for: self, locale: locale)
    }

    /// Convert metres → user's preferred unit with locale-aware decimal separator.
    func format(meters: Double, locale: Locale = LocalizedUnits.resolvedAppLocale()) -> String {
        let value: Double
        switch self {
        case .kilometres:
            value = meters / 1000.0
        case .miles:
            value = meters / 1609.344
        }
        return value.formatted(
            .number
                .precision(.fractionLength(2))
                .locale(locale)
        )
    }
}

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case system
    case english
    case russian

    var id: String { rawValue }

    var localeID: String? {
        switch self {
        case .system: return nil
        case .english: return "en"
        case .russian: return "ru"
        }
    }

    var displayName: String {
        displayName(locale: LocalizedUnits.resolvedAppLocale())
    }

    func displayName(locale: Locale) -> String {
        switch self {
        case .system: return LocalizedUnits.localized("settings.language.system", locale: locale, defaultValue: "System")
        case .english: return "English"
        case .russian: return "Русский"
        }
    }

    var localizedTitleKey: LocalizedStringKey {
        switch self {
        case .system: return "settings.language.system"
        case .english: return LocalizedStringKey("English")
        case .russian: return LocalizedStringKey("Русский")
        }
    }
}

@MainActor
@Observable
final class SettingsStore {
    var distanceUnit: DistanceUnit {
        didSet { defaults.set(distanceUnit.rawValue, forKey: Keys.unit) }
    }

    var language: AppLanguage {
        didSet { defaults.set(language.rawValue, forKey: Keys.language) }
    }

    var hapticsEnabled: Bool {
        didSet { defaults.set(hapticsEnabled, forKey: Keys.haptics) }
    }

    var notificationsEnabled: Bool {
        didSet { defaults.set(notificationsEnabled, forKey: Keys.notifications) }
    }

    var resolvedLocale: Locale {
        if let id = language.localeID {
            return Locale(identifier: id)
        }
        return .current
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let unitRaw = defaults.string(forKey: Keys.unit) ?? DistanceUnit.kilometres.rawValue
        self.distanceUnit = DistanceUnit(rawValue: unitRaw) ?? .kilometres
        let langRaw = defaults.string(forKey: Keys.language) ?? AppLanguage.system.rawValue
        self.language = AppLanguage(rawValue: langRaw) ?? .system
        self.hapticsEnabled = (defaults.object(forKey: Keys.haptics) as? Bool) ?? true
        self.notificationsEnabled = (defaults.object(forKey: Keys.notifications) as? Bool) ?? false
    }

    private enum Keys {
        static let unit = "settings.distanceUnit"
        static let language = "settings.language"
        static let haptics = "settings.haptics"
        static let notifications = "settings.notifications"
    }
}
