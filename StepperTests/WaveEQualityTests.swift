//
//  WaveEQualityTests.swift
//  StepperTests
//
//  Wave E4 automated quality regression suite covering:
//  - `LocalizedUnits` EN/RU formatting (distance, energy, duration, compact step goal, elevation, local reset time)
//  - `MarkdownBlocksParser` YAML front-matter stripping & block parsing
//  - Programmatic WCAG AA (>= 4.5:1) sRGB contrast verification on Asset Catalog color tokens
//  - `StepperWidgetSnapshot.empty(for:)` honest zero state & `AccountManager` initial re-auth state
//  - Host-app Siri Shortcuts (`intent.*`) localization mirror & zero UTC jargon
//

import Foundation
import Security
@testable import Stepper
import Testing

@Suite("Wave E Quality")
struct WaveEQualityTests {
    private static var repositoryRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // StepperTests/
            .deletingLastPathComponent() // repo root
    }

    // MARK: - 1. LocalizedUnits EN & RU

    @Test("LocalizedUnits formats distance, energy, duration, goal, elevation, and local reset time in EN and RU")
    func localizedUnitsEnglishAndRussian() {
        let en = Locale(identifier: "en_US")
        let ru = Locale(identifier: "ru_RU")

        // Distance (km / км, mi / ми)
        #expect(LocalizedUnits.distanceSymbol(for: .kilometres, locale: en) == "km")
        #expect(LocalizedUnits.distanceSymbol(for: .kilometres, locale: ru) == "км")
        #expect(LocalizedUnits.distanceSymbol(for: .miles, locale: en) == "mi")
        #expect(LocalizedUnits.distanceSymbol(for: .miles, locale: ru) == "ми")
        #expect(LocalizedUnits.distance(meters: 5_000, unit: .kilometres, locale: en).hasSuffix(" km"))
        #expect(LocalizedUnits.distance(meters: 5_000, unit: .kilometres, locale: ru).hasSuffix(" км"))
        #expect(LocalizedUnits.distance(meters: 1_609.344, unit: .miles, locale: en).hasSuffix(" mi"))
        #expect(LocalizedUnits.distance(meters: 1_609.344, unit: .miles, locale: ru).hasSuffix(" ми"))

        // Energy (kcal / ккал)
        #expect(LocalizedUnits.energy(kcal: 420, locale: en) == "420 kcal")
        #expect(LocalizedUnits.energy(kcal: 420, locale: ru) == "420 ккал")

        // Duration (1h 05m / 1 ч 05 мин, 45 min / 45 мин)
        #expect(LocalizedUnits.duration(seconds: 3_900, locale: en) == "1h 05m")
        #expect(LocalizedUnits.duration(seconds: 3_900, locale: ru) == "1 ч 05 мин")
        #expect(LocalizedUnits.duration(seconds: 2_700, locale: en) == "45 min")
        #expect(LocalizedUnits.duration(seconds: 2_700, locale: ru) == "45 мин")

        // Compact step goal (7.5k / 7 500)
        #expect(LocalizedUnits.compactStepGoal(7_500, locale: en) == "7.5k")
        let ruGoalNormalized = LocalizedUnits.compactStepGoal(7_500, locale: ru)
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{202F}", with: " ")
        #expect(ruGoalNormalized == "7 500")

        // Elevation (м / ft and m / фт)
        #expect(LocalizedUnits.elevation(meters: 120, unit: .kilometres, locale: ru) == "120 м")
        #expect(LocalizedUnits.elevation(meters: 120, unit: .kilometres, locale: en) == "120 m")
        #expect(LocalizedUnits.elevation(meters: 100, unit: .miles, locale: en) == "328 ft")
        #expect(LocalizedUnits.elevation(meters: 100, unit: .miles, locale: ru) == "328 фт")

        // Local reset time never exposes raw "UTC"
        let sampleDate = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01 00:00:00 GMT
        for locale in [en, ru] {
            let explicitReset = LocalizedUnits.localResetTime(from: sampleDate, locale: locale)
            #expect(!explicitReset.isEmpty)
            #expect(!explicitReset.localizedCaseInsensitiveContains("UTC"))

            let fallbackReset = LocalizedUnits.localResetTime(from: nil, locale: locale, now: sampleDate)
            #expect(!fallbackReset.isEmpty)
            #expect(!fallbackReset.localizedCaseInsensitiveContains("UTC"))
        }
    }

    // MARK: - 2. MarkdownBlocksParser

    @Test("MarkdownBlocksParser strips YAML front-matter and parses headings, bullets, numbered items, dividers, and paragraphs")
    func markdownBlocksParsing() {
        let source = """
        ---
        title: Privacy Policy
        layout: default
        ---

        # Privacy Policy

        ## Data Collection

        ### Local First

        - Steps stay on device
        - GPS routes are optional

        1. Review permissions
        2. Start walking

        ---

        Plain paragraph line one
        continues on line two.
        """

        let blocks = MarkdownBlocksParser.parse(source)

        #expect(blocks.count == 9)
        #expect(blocks[0] == .heading(id: 0, level: 1, text: "Privacy Policy"))
        #expect(blocks[1] == .heading(id: 1, level: 2, text: "Data Collection"))
        #expect(blocks[2] == .heading(id: 2, level: 3, text: "Local First"))
        #expect(blocks[3] == .bullet(id: 3, text: "Steps stay on device"))
        #expect(blocks[4] == .bullet(id: 4, text: "GPS routes are optional"))
        #expect(blocks[5] == .numbered(id: 5, index: "1.", text: "Review permissions"))
        #expect(blocks[6] == .numbered(id: 6, index: "2.", text: "Start walking"))
        #expect(blocks[7] == .divider(id: 7))
        #expect(blocks[8] == .paragraph(id: 8, text: "Plain paragraph line one continues on line two."))
        #expect(!blocks.contains { block in
            if case .paragraph(_, let text) = block {
                return text.contains("layout: default")
            }
            return false
        })
    }

    // MARK: - 3. WCAG AA Contrast Regression Gate (>= 4.5:1)

    private struct RGBColor: Sendable {
        let red: Double
        let green: Double
        let blue: Double

        static let white = RGBColor(red: 1, green: 1, blue: 1)

        var relativeLuminance: Double {
            func linearize(_ channel: Double) -> Double {
                channel <= 0.03928 ? (channel / 12.92) : pow((channel + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linearize(red) + 0.7152 * linearize(green) + 0.0722 * linearize(blue)
        }

        func contrastRatio(against other: RGBColor) -> Double {
            let l1 = relativeLuminance
            let l2 = other.relativeLuminance
            return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
        }
    }

    private struct AppearanceKey: Hashable, Sendable {
        let isDark: Bool
        let isHighContrast: Bool

        var label: String {
            switch (isDark, isHighContrast) {
            case (false, false): return "light"
            case (true, false): return "dark"
            case (false, true): return "light-high-contrast"
            case (true, true): return "dark-high-contrast"
            }
        }
    }

    private static func parseHexOrFloatComponent(_ raw: String) throws -> Double {
        if raw.hasPrefix("0x") || raw.hasPrefix("0X") {
            let hex = String(raw.dropFirst(2))
            let intVal = try #require(Int(hex, radix: 16), "Invalid hex component: \(raw)")
            return Double(intVal) / 255.0
        }
        return try #require(Double(raw), "Invalid numeric component: \(raw)")
    }

    private static func loadColorVariants(named colorName: String) throws -> [AppearanceKey: RGBColor] {
        let url = repositoryRoot
            .appendingPathComponent("Stepper/Assets.xcassets/Colors/\(colorName).colorset/Contents.json")
        let data = try Data(contentsOf: url)
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let entries = try #require(root["colors"] as? [[String: Any]])

        var variants: [AppearanceKey: RGBColor] = [:]
        for entry in entries {
            let appearances = entry["appearances"] as? [[String: String]] ?? []
            let isDark = appearances.contains { $0["appearance"] == "luminosity" && $0["value"] == "dark" }
            let isHighContrast = appearances.contains { $0["appearance"] == "contrast" && $0["value"] == "high" }

            let colorDict = try #require(entry["color"] as? [String: Any])
            let components = try #require(colorDict["components"] as? [String: String])
            let red = try parseHexOrFloatComponent(try #require(components["red"]))
            let green = try parseHexOrFloatComponent(try #require(components["green"]))
            let blue = try parseHexOrFloatComponent(try #require(components["blue"]))
            variants[AppearanceKey(isDark: isDark, isHighContrast: isHighContrast)] = RGBColor(
                red: red,
                green: green,
                blue: blue
            )
        }
        return variants
    }

    @Test("Accent fill and ink colorsets meet WCAG AA (>= 4.5:1) contrast across all appearances")
    func wcagAAContrastTokens() throws {
        let expectedAppearances = [
            AppearanceKey(isDark: false, isHighContrast: false),
            AppearanceKey(isDark: true, isHighContrast: false),
            AppearanceKey(isDark: false, isHighContrast: true),
            AppearanceKey(isDark: true, isHighContrast: true)
        ]

        // Button / badge fill tokens paired with pure white foreground text
        let fillTokens = ["StepperCoralFill", "StepperWayfinderBlueFill", "StepperEmeraldFill"]
        for token in fillTokens {
            let variants = try Self.loadColorVariants(named: token)
            for key in expectedAppearances {
                let rgb = try #require(variants[key], "\(token) missing \(key.label) variant")
                let ratio = rgb.contrastRatio(against: .white)
                #expect(
                    ratio >= 4.5,
                    "\(token) (\(key.label)) contrast vs #FFFFFF is \(String(format: "%.2f", ratio)):1 (< 4.5:1)"
                )
            }
        }

        // Foreground ink tokens paired with StepperSurface and StepperCanvas
        let surfaces = try Self.loadColorVariants(named: "StepperSurface")
        let canvases = try Self.loadColorVariants(named: "StepperCanvas")
        let inkTokens = ["StepperCoral", "StepperEmerald", "StepperAmber"]
        for token in inkTokens {
            let variants = try Self.loadColorVariants(named: token)
            for key in expectedAppearances {
                let ink = try #require(variants[key], "\(token) missing \(key.label) variant")
                let surface = try #require(surfaces[key], "StepperSurface missing \(key.label)")
                let canvas = try #require(canvases[key], "StepperCanvas missing \(key.label)")

                let surfaceRatio = ink.contrastRatio(against: surface)
                let canvasRatio = ink.contrastRatio(against: canvas)
                #expect(
                    surfaceRatio >= 4.5,
                    "\(token) (\(key.label)) contrast vs StepperSurface is \(String(format: "%.2f", surfaceRatio)):1 (< 4.5:1)"
                )
                #expect(
                    canvasRatio >= 4.5,
                    "\(token) (\(key.label)) contrast vs StepperCanvas is \(String(format: "%.2f", canvasRatio)):1 (< 4.5:1)"
                )
            }
        }
    }

    // MARK: - 4. Widget Empty Snapshot & AccountManager Initial Re-Auth State

    private nonisolated final class EmptyKeychainBacking: KeychainBacking, Sendable {
        func add(_ query: [String: Any]) -> OSStatus { errSecSuccess }
        func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus { errSecSuccess }
        func copyMatching(_ query: [String: Any]) -> (OSStatus, Data?) { (errSecItemNotFound, nil) }
        func delete(_ query: [String: Any]) -> OSStatus { errSecItemNotFound }
    }

    @Test("StepperWidgetSnapshot.empty(for:) has zero steps and streak, and AccountManager starts with needsReauthForDeletion == false")
    @MainActor
    func widgetEmptySnapshotAndAccountManagerInitialState() {
        let now = Date(timeIntervalSince1970: 1_767_225_600)
        let snapshot = StepperWidgetSnapshot.empty(for: now)

        #expect(snapshot.todaySteps == 0)
        #expect(snapshot.streakDays == 0)
        #expect(snapshot.last7Days.count == 7)
        #expect(snapshot.last7Days.allSatisfy { $0.steps == 0 })

        let suite = "com.borisdev.StepperTests.waveE.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defer { defaults.removePersistentDomain(forName: suite) }

        let keychain = KeychainStore(service: suite, backing: EmptyKeychainBacking())
        let manager = AccountManager(defaults: defaults, keychain: keychain)
        #expect(manager.needsReauthForDeletion == false)
    }

    // MARK: - 5. Host Siri L10n Mirror & Zero UTC Copy

    @Test("Host Localizable.xcstrings mirrors all extension intent.* keys and removes UTC jargon")
    func hostCatalogMirrorsSiriIntentsWithoutUTC() throws {
        let hostURL = Self.repositoryRoot.appendingPathComponent("Stepper/Localizable.xcstrings")
        let extURL = Self.repositoryRoot.appendingPathComponent("StepperWidgetsExtension/Localizable.xcstrings")

        let hostRoot = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: hostURL)) as? [String: Any])
        let extRoot = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: extURL)) as? [String: Any])
        let hostStrings = try #require(hostRoot["strings"] as? [String: Any])
        let extStrings = try #require(extRoot["strings"] as? [String: Any])

        let intentKeys = extStrings.keys.filter { $0.hasPrefix("intent.") }
        #expect(!intentKeys.isEmpty)
        for key in intentKeys {
            #expect(hostStrings[key] != nil, "Host Localizable.xcstrings missing mirrored key: \(key)")
        }

        let quotaData = try JSONSerialization.data(
            withJSONObject: try #require(hostStrings["ai.coach.error.dailyQuotaReached %lld"])
        )
        let quotaJSON = try #require(String(bytes: quotaData, encoding: .utf8))
        #expect(!quotaJSON.localizedCaseInsensitiveContains("UTC"))
    }
}
