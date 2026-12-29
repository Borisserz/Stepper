//
//  FirebaseBootstrap.swift
//  Stepper
//
//  Single idempotent entry point for initialising the shared Firebase project
//  (`serzhanovich-ecosystem-ce700`). Registers `StepperAppCheckFactory` strictly
//  BEFORE `FirebaseApp.configure()`, enables zero-PII Crashlytics collection,
//  and bootstraps `StepperRemoteConfig`.
//

import Foundation
import os

#if canImport(FirebaseCore)
import FirebaseCore
#endif
#if canImport(FirebaseAppCheck)
import FirebaseAppCheck
#endif
#if canImport(FirebaseCrashlytics)
import FirebaseCrashlytics
#endif

nonisolated enum FirebaseBootstrap {
    private static let configuredLock = OSAllocatedUnfairLock<Bool>(initialState: false)

    /// True once `configure()` has succeeded. Safe to read from any isolation domain.
    static var isConfigured: Bool {
        configuredLock.withLock { $0 }
    }

    /// Idempotent. Safe to call from `AppDependencies.live()` at app startup.
    static func configure() {
        #if canImport(FirebaseCore)
        if FirebaseApp.app() != nil {
            configuredLock.withLock { $0 = true }
            return
        }

        // App Check MUST be installed strictly before `FirebaseApp.configure()`
        // so the very first Auth, Firestore, Functions, or AI Proxy call carries
        // an attested token.
        #if canImport(FirebaseAppCheck)
        AppCheck.setAppCheckProviderFactory(StepperAppCheckFactory())
        #endif

        FirebaseApp.configure()
        configuredLock.withLock { $0 = true }

        // Enable Crashlytics crash collection without ever attaching PII
        // (no userID, email, name, or health data is set on Crashlytics).
        #if canImport(FirebaseCrashlytics)
        Crashlytics.crashlytics().setCrashlyticsCollectionEnabled(true)
        #endif

        Task { @MainActor in
            StepperRemoteConfig.shared.configureDefaults()
            await StepperRemoteConfig.shared.fetchAndActivate()
        }
        #else
        configuredLock.withLock { $0 = false }
        #endif
    }
}
