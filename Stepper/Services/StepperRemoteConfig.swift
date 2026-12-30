//
//  StepperRemoteConfig.swift
//  Stepper
//
//  Manages Firebase Remote Config flags for Stepper AI Coach kill-switch,
//  fair-use daily limit, and OpenRouter proxy URL with safe built-in defaults.
//

import Foundation
import Observation

#if canImport(FirebaseRemoteConfig)
import FirebaseRemoteConfig
#endif

@MainActor
@Observable
final class StepperRemoteConfig {
    static let shared = StepperRemoteConfig()

    enum Keys {
        static let aiCoachEnabled = "stepper_ai_coach_enabled"
        static let aiDailyLimit = "stepper_ai_daily_limit"
        static let aiProxyURL = "stepper_ai_proxy_url"
    }

    nonisolated static let defaultAICoachEnabled = true
    nonisolated static let defaultAIDailyLimit = 20
    nonisolated static let defaultAIProxyURLString = "https://us-central1-serzhanovich-ecosystem-ce700.cloudfunctions.net/stepperAiProxy"

    private(set) var aiCoachEnabled: Bool = StepperRemoteConfig.defaultAICoachEnabled
    private(set) var aiDailyLimit: Int = StepperRemoteConfig.defaultAIDailyLimit
    private(set) var aiProxyURLString: String = StepperRemoteConfig.defaultAIProxyURLString
    private(set) var lastFetchedAt: Date?

    @ObservationIgnored private var hasConfiguredDefaults = false
    @ObservationIgnored private var inFlightFetch: Task<Void, Never>?

    init() {}

    /// Validated HTTPS endpoint for `stepperAiProxy`. Falls back to the built-in URL
    /// if a remote override is malformed or non-HTTPS.
    var aiProxyURL: URL {
        if let candidate = Self.validatedHTTPSURL(from: aiProxyURLString) {
            return candidate
        }
        return Self.fallbackProxyURL
    }

    /// Registers Remote Config defaults and fetch cadence. Safe to call multiple times.
    func configureDefaults() {
        #if canImport(FirebaseRemoteConfig)
        guard FirebaseBootstrap.isConfigured else { return }
        guard !hasConfiguredDefaults else {
            applyCurrentValues()
            return
        }

        let remoteConfig = RemoteConfig.remoteConfig()
        let settings = RemoteConfigSettings()
        #if DEBUG
        settings.minimumFetchInterval = 0
        #else
        settings.minimumFetchInterval = 3600
        #endif
        remoteConfig.configSettings = settings
        remoteConfig.setDefaults([
            Keys.aiCoachEnabled: Self.defaultAICoachEnabled as NSObject,
            Keys.aiDailyLimit: Self.defaultAIDailyLimit as NSObject,
            Keys.aiProxyURL: Self.defaultAIProxyURLString as NSObject
        ])
        hasConfiguredDefaults = true
        applyCurrentValues()
        #endif
    }

    /// Fetches and activates fresh Remote Config values, keeping safe defaults on error.
    func fetchAndActivate(force: Bool = false) async {
        #if canImport(FirebaseRemoteConfig)
        guard FirebaseBootstrap.isConfigured else { return }
        configureDefaults()

        if let existing = inFlightFetch {
            await existing.value
            if !force {
                return
            }
        }

        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            let remoteConfig = RemoteConfig.remoteConfig()
            do {
                if force {
                    _ = try await remoteConfig.fetch(withExpirationDuration: 0)
                    _ = try await remoteConfig.activate()
                } else {
                    _ = try await remoteConfig.fetchAndActivate()
                }
                self.lastFetchedAt = Date()
                self.applyCurrentValues()
            } catch {
                self.applyCurrentValues()
                #if DEBUG
                print("[StepperRemoteConfig] fetchAndActivate failed: \(error.localizedDescription)")
                #endif
            }
        }

        inFlightFetch = task
        await task.value
        inFlightFetch = nil
        #endif
    }

    // MARK: - Internals

    #if canImport(FirebaseRemoteConfig)
    private func applyCurrentValues() {
        let remoteConfig = RemoteConfig.remoteConfig()
        aiCoachEnabled = remoteConfig.configValue(forKey: Keys.aiCoachEnabled).boolValue

        let fetchedLimit = remoteConfig.configValue(forKey: Keys.aiDailyLimit).numberValue.intValue
        aiDailyLimit = fetchedLimit > 0 ? fetchedLimit : Self.defaultAIDailyLimit

        let fetchedURL = remoteConfig.configValue(forKey: Keys.aiProxyURL).stringValue
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if Self.validatedHTTPSURL(from: fetchedURL) != nil {
            aiProxyURLString = fetchedURL
        } else {
            aiProxyURLString = Self.defaultAIProxyURLString
        }
    }
    #endif

    private static var fallbackProxyURL: URL {
        guard let url = URL(string: defaultAIProxyURLString) else {
            preconditionFailure("Invalid default Stepper AI proxy URL constant")
        }
        return url
    }

    nonisolated static let allowedProxyHosts: Set<String> = [
        "us-central1-serzhanovich-ecosystem-ce700.cloudfunctions.net"
    ]
    nonisolated static let allowedProxyPath = "/stepperAiProxy"

    nonisolated static func validatedHTTPSURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              allowedProxyHosts.contains(host),
              url.path == allowedProxyPath,
              url.user == nil,
              url.password == nil else {
            return nil
        }
        return url
    }
}
