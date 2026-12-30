//
//  ComplianceAndLocalizationTests.swift
//  StepperTests
//
//  Validates String Catalogs (`Stepper/Localizable.xcstrings` and
//  `StepperWidgetsExtension/Localizable.xcstrings`) for valid JSON, 0 missing
//  EN/RU translations, and 0 subscription/paywall keys, plus validates
//  `PrivacyInfo.xcprivacy` (`NSPrivacyTracking == false`, `CA92.1` + `1C8F.1`).
//

import Foundation
import Testing

@Suite("Compliance & Localization")
struct ComplianceAndLocalizationTests {
    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // StepperTests/
            .deletingLastPathComponent() // repo root
    }

    private static let forbiddenPaywallTokens: [String] = [
        "paywall",
        "subscription",
        "premium",
        "storekit",
        "restore_purchase",
        "free_trial"
    ]

    @Test("String catalogs are valid JSON with 0 missing EN/RU translations and 0 paywall keys")
    func stringCatalogsCompleteAndFree() throws {
        let catalogPaths = [
            "Stepper/Localizable.xcstrings",
            "StepperWidgetsExtension/Localizable.xcstrings",
            "StepperWatch/Localizable.xcstrings",
            "StepperWatchWidgetsExtension/Localizable.xcstrings",
            "Stepper/InfoPlist.xcstrings",
            "Stepper/AppShortcuts.xcstrings"
        ]

        for relativePath in catalogPaths {
            let fileURL = Self.repositoryRoot.appendingPathComponent(relativePath)
            let data = try Data(contentsOf: fileURL)
            let rawObject = try JSONSerialization.jsonObject(with: data)
            let root = try #require(rawObject as? [String: Any], "\(relativePath) must be a JSON object")
            let strings = try #require(root["strings"] as? [String: Any], "\(relativePath) missing 'strings' dictionary")
            #expect(!strings.isEmpty, "\(relativePath) should contain localized keys")

            var missingTranslations: [String] = []
            var forbiddenKeys: [String] = []

            for (key, value) in strings {
                let lowerKey = key.lowercased()
                if Self.forbiddenPaywallTokens.contains(where: { lowerKey.contains($0) }) {
                    forbiddenKeys.append(key)
                }

                let entry = value as? [String: Any]
                let localizations = entry?["localizations"] as? [String: Any]

                for lang in ["en", "ru"] {
                    let langDict = localizations?[lang] as? [String: Any]
                    if !Self.hasValidLocalization(langDict, language: lang) {
                        missingTranslations.append("\(key)[\(lang)]")
                    }
                }
            }

            #expect(missingTranslations.isEmpty, "\(relativePath) missing EN/RU translations: \(missingTranslations.prefix(10))")
            #expect(forbiddenKeys.isEmpty, "\(relativePath) contains forbidden paywall/subscription keys: \(forbiddenKeys)")
        }
    }

    private static func hasValidLocalization(_ langDict: [String: Any]?, language: String) -> Bool {
        guard let langDict else { return false }

        if let unit = langDict["stringUnit"] as? [String: Any],
           let text = unit["value"] as? String,
           !text.isEmpty {
            if let substitutions = langDict["substitutions"] as? [String: Any] {
                for (_, subValue) in substitutions {
                    guard let subDict = subValue as? [String: Any],
                          Self.hasValidPluralVariations(subDict["variations"] as? [String: Any], language: language) else {
                        return false
                    }
                }
            }
            return true
        }

        if let stringSet = langDict["stringSet"] as? [String: Any],
           let values = stringSet["values"] as? [String],
           !values.isEmpty,
           values.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            return true
        }

        return Self.hasValidPluralVariations(langDict["variations"] as? [String: Any], language: language)
    }

    private static func hasValidPluralVariations(_ variations: [String: Any]?, language: String) -> Bool {
        guard let plural = variations?["plural"] as? [String: Any] else { return false }
        let requiredForms = language == "ru" ? ["one", "few", "many", "other"] : ["one", "other"]
        for form in requiredForms {
            guard let formDict = plural[form] as? [String: Any],
                  let unit = formDict["stringUnit"] as? [String: Any],
                  let text = unit["value"] as? String,
                  !text.isEmpty else {
                return false
            }
        }
        return true
    }

    @Test("Privacy manifests declare NSPrivacyTracking == false and required UserDefaults reasons (CA92.1 + 1C8F.1)")
    func privacyManifestsValid() throws {
        let appPrivacyURL = Self.repositoryRoot.appendingPathComponent("Stepper/PrivacyInfo.xcprivacy")
        let appData = try Data(contentsOf: appPrivacyURL)
        let appPlist = try #require(
            try PropertyListSerialization.propertyList(from: appData, format: nil) as? [String: Any]
        )

        #expect((appPlist["NSPrivacyTracking"] as? Bool) == false)

        let apiTypes = try #require(appPlist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let userDefaultsEntry = try #require(
            apiTypes.first { ($0["NSPrivacyAccessedAPIType"] as? String) == "NSPrivacyAccessedAPICategoryUserDefaults" }
        )
        let reasons = Set(userDefaultsEntry["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? [])
        #expect(reasons.contains("CA92.1"))
        #expect(reasons.contains("1C8F.1"))

        // Widget extension privacy manifest must also declare NSPrivacyTracking == false & 1C8F.1.
        let widgetPrivacyURL = Self.repositoryRoot.appendingPathComponent("StepperWidgetsExtension/PrivacyInfo.xcprivacy")
        let widgetData = try Data(contentsOf: widgetPrivacyURL)
        let widgetPlist = try #require(
            try PropertyListSerialization.propertyList(from: widgetData, format: nil) as? [String: Any]
        )

        #expect((widgetPlist["NSPrivacyTracking"] as? Bool) == false)
        let widgetAPIs = try #require(widgetPlist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let widgetDefaultsEntry = try #require(
            widgetAPIs.first { ($0["NSPrivacyAccessedAPIType"] as? String) == "NSPrivacyAccessedAPICategoryUserDefaults" }
        )
        let widgetReasons = Set(widgetDefaultsEntry["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? [])
        #expect(widgetReasons.contains("1C8F.1"))

        // App manifest should only declare actively used Required Reason API categories.
        let appAPINames = Set(apiTypes.compactMap { $0["NSPrivacyAccessedAPIType"] as? String })
        #expect(appAPINames == ["NSPrivacyAccessedAPICategoryUserDefaults"])

        // Watch companion privacy manifest must also declare NSPrivacyTracking == false & 1C8F.1.
        let watchPrivacyURL = Self.repositoryRoot.appendingPathComponent("StepperWatch/PrivacyInfo.xcprivacy")
        let watchData = try Data(contentsOf: watchPrivacyURL)
        let watchPlist = try #require(
            try PropertyListSerialization.propertyList(from: watchData, format: nil) as? [String: Any]
        )

        #expect((watchPlist["NSPrivacyTracking"] as? Bool) == false)
        let watchAPIs = try #require(watchPlist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let watchDefaultsEntry = try #require(
            watchAPIs.first { ($0["NSPrivacyAccessedAPIType"] as? String) == "NSPrivacyAccessedAPICategoryUserDefaults" }
        )
        let watchReasons = Set(watchDefaultsEntry["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? [])
        #expect(watchReasons.contains("1C8F.1"))

        let watchWidgetsPrivacyURL = Self.repositoryRoot.appendingPathComponent("StepperWatchWidgetsExtension/PrivacyInfo.xcprivacy")
        let watchWidgetsData = try Data(contentsOf: watchWidgetsPrivacyURL)
        let watchWidgetsPlist = try #require(
            try PropertyListSerialization.propertyList(from: watchWidgetsData, format: nil) as? [String: Any]
        )

        #expect((watchWidgetsPlist["NSPrivacyTracking"] as? Bool) == false)
        let watchWidgetsAPIs = try #require(watchWidgetsPlist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let watchWidgetsDefaultsEntry = try #require(
            watchWidgetsAPIs.first { ($0["NSPrivacyAccessedAPIType"] as? String) == "NSPrivacyAccessedAPICategoryUserDefaults" }
        )
        let watchWidgetsReasons = Set(watchWidgetsDefaultsEntry["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? [])
        #expect(watchWidgetsReasons.contains("1C8F.1"))
    }
}
