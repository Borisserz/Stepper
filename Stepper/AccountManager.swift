//
//  AccountManager.swift
//  Stepper
//
//  Owns Sign in with Apple + Guest account state, Keychain persistence (with
//  automatic one-time migration from legacy UserDefaults), zero-race Firebase
//  Auth bridging, and bulletproof Apple Guideline 5.1.1(v) account deletion.
//

import AuthenticationServices
import Foundation
import Observation
import SwiftData
import SwiftUI

#if canImport(FirebaseAuth)
import FirebaseAuth
#endif

enum AuthMethod: String, Codable, Sendable {
    case apple
    case guest
}

struct AccountSnapshot: Codable, Equatable, Sendable {
    var userID: String
    var displayName: String?
    var email: String?
    var method: AuthMethod
    var signedInAt: Date
}

@MainActor
@Observable
final class AccountManager {
    /// Currently signed-in account, if any. `nil` means signed-out.
    private(set) var account: AccountSnapshot?

    /// Last error surfaced by an authorization or deletion flow. Cleared on success.
    var lastError: String?

    /// True while a Sign-in-with-Apple flow is in progress.
    private(set) var isAuthorizing: Bool = false

    /// True while account deletion is in progress.
    private(set) var isDeletingAccount: Bool = false

    /// Set when Firebase requires fresh Sign in with Apple re-authentication to complete deletion.
    var needsReauthForDeletion: Bool = false

    /// Set when cloud deletion / Apple token revocation succeeded but Firebase Auth deletion failed,
    /// so the user must retry to finish removing the account.
    var needsDeletionFinalization: Bool = false

    struct CloudDeletionActions {
        var requiresCloudDelete: @MainActor () -> Bool
        var hasRecentLogin: @MainActor () -> Bool
        var deleteCloudData: @MainActor () async throws -> Void
        var revokeAppleToken: @MainActor (_ authorizationCode: String) async throws -> Void
        var deleteAuthUser: @MainActor () async throws -> Void
        var isRequiresRecentLoginError: (Error) -> Bool
    }

    @ObservationIgnored private var currentRawNonce: String?
    @ObservationIgnored private var recentAppleAuthCode: String?
    @ObservationIgnored private var recentAppleAuthCodeDate: Date?
    @ObservationIgnored private var lastAppleAuthDate: Date?
    @ObservationIgnored private let storageKey = "com.borisdev.Stepper.account"
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let keychain: KeychainStore
    @ObservationIgnored private let ecosystemSync: (any EcosystemSyncing)?
    @ObservationIgnored private let cloudSync: (any WorkoutCloudSyncing)?
    @ObservationIgnored private let aiCoach: (any AICoachServing)?
    @ObservationIgnored private let userProfile: UserProfileStore?
    @ObservationIgnored private let settings: SettingsStore?
    @ObservationIgnored private let liveActivity: WorkoutLiveActivityController?
    @ObservationIgnored private let notifications: StepperNotificationManager?
    @ObservationIgnored private let cloudDeletionActions: CloudDeletionActions?
    @ObservationIgnored var onBeforePurge: (@MainActor () -> Void)?

    private static let appleAuthCodeMaxAgeSeconds: TimeInterval = 240
    private static let recentLoginMaxAgeSeconds: TimeInterval = 240

    private static let accountScopedDefaultsKeysToPurgeOnSignOut: [String] = [
        "dailyStepGoal",
        "userHeight",
        "userWeight",
        "userAge",
        "userActivityLevel",
        "stepper.hasCompletedOnboarding",
        "stepper.aiCoach.activityContextConsent",
        "stepper.activeIslandID",
        "stepper.review.completedWorkoutsCount",
        "stepper.review.lastPromptedVersion",
        "settings.notifications"
    ]

    private static let stepperDefaultsKeysToPurge: [String] = [
        "dailyStepGoal",
        "userHeight",
        "userWeight",
        "userAge",
        "userActivityLevel",
        "stepper.hasCompletedOnboarding",
        "stepper.aiCoach.activityContextConsent",
        "stepper.appearanceMode",
        "stepper.activeIslandID",
        "stepper.review.completedWorkoutsCount",
        "stepper.review.lastPromptedVersion",
        "settings.distanceUnit",
        "settings.language",
        "settings.haptics",
        "settings.notifications"
    ]

    init(
        defaults: UserDefaults = .standard,
        keychain: KeychainStore = KeychainStore(),
        ecosystemSync: (any EcosystemSyncing)? = nil,
        cloudSync: (any WorkoutCloudSyncing)? = nil,
        aiCoach: (any AICoachServing)? = nil,
        userProfile: UserProfileStore? = nil,
        settings: SettingsStore? = nil,
        liveActivity: WorkoutLiveActivityController? = nil,
        notifications: StepperNotificationManager? = nil,
        cloudDeletionActions: CloudDeletionActions? = nil,
        onBeforePurge: (@MainActor () -> Void)? = nil
    ) {
        self.defaults = defaults
        self.keychain = keychain
        self.ecosystemSync = ecosystemSync
        self.cloudSync = cloudSync
        self.aiCoach = aiCoach
        self.userProfile = userProfile
        self.settings = settings
        self.liveActivity = liveActivity
        self.notifications = notifications
        self.cloudDeletionActions = cloudDeletionActions
        self.onBeforePurge = onBeforePurge
        self.account = Self.loadAndMigrateLegacySnapshot(
            keychain: keychain,
            defaults: defaults,
            key: storageKey
        )
    }

    // MARK: - Convenience

    var isSignedIn: Bool { account != nil }
    var isGuest: Bool { account?.method == .guest }

    /// True when cloud features (AI Coach, Firestore backup) require Sign in with Apple
    /// — including guest sessions and stale Keychain Apple snapshots whose Firebase Auth
    /// session is no longer active.
    var requiresAppleSignInForCloud: Bool {
        guard let account else { return true }
        if account.method == .guest { return true }
        if FirebaseBootstrap.isConfigured && !FirebaseAuthBridge.hasActiveFirebaseUser {
            return true
        }
        return false
    }

    // MARK: - Apple sign-in

    func configureAppleRequest(_ request: ASAuthorizationAppleIDRequest) {
        request.requestedScopes = [.fullName, .email]
        let raw = FirebaseAuthBridge.makeRandomNonce()
        currentRawNonce = raw
        request.nonce = FirebaseAuthBridge.sha256(raw)
        isAuthorizing = true
        lastError = nil
    }

    /// Awaits Firebase Auth completion BEFORE updating `account` / `isSignedIn` so
    /// downstream cloud restore never races against an unauthenticated UID.
    func handleAppleResult(_ result: Result<ASAuthorization, Error>) async {
        defer {
            isAuthorizing = false
            currentRawNonce = nil
        }

        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                lastError = LocalizedUnits.localized(
                    "auth.error.unknownCredential",
                    locale: LocalizedUnits.resolvedAppLocale(defaults: defaults),
                    defaultValue: "Unknown credential type"
                )
                return
            }

            let resolvedName = credential.fullName.flatMap(Self.formatPersonName) ?? account?.displayName
            let resolvedEmail = credential.email ?? account?.email
            let snapshot = AccountSnapshot(
                userID: credential.user,
                displayName: resolvedName,
                email: resolvedEmail,
                method: .apple,
                signedInAt: Date()
            )

            if let codeData = credential.authorizationCode,
               let code = String(data: codeData, encoding: .utf8),
               !code.isEmpty {
                recentAppleAuthCode = code
                recentAppleAuthCodeDate = Date()
            }

            if FirebaseBootstrap.isConfigured {
                guard let token = credential.identityToken,
                      let rawNonce = currentRawNonce else {
                    lastError = FirebaseBridgeError.invalidIdentityToken.localizedDescription
                    return
                }
                do {
                    _ = try await FirebaseAuthBridge.signInWithApple(
                        identityToken: token,
                        rawNonce: rawNonce,
                        fullName: credential.fullName
                    )
                } catch {
                    lastError = error.localizedDescription
                    return
                }
            }

            persist(snapshot)
            lastAppleAuthDate = Date()
            needsReauthForDeletion = false
            lastError = nil

        case .failure(let error as ASAuthorizationError) where error.code == .canceled:
            return

        case .failure(let error):
            lastError = error.localizedDescription
        }
    }

    /// Re-authenticates with Sign in with Apple and immediately completes account deletion
    /// when Firebase previously required a recent login.
    @discardableResult
    func handleAppleReauthAndDelete(
        _ result: Result<ASAuthorization, Error>,
        modelContext: ModelContext? = nil
    ) async -> Bool {
        guard !isDeletingAccount else { return false }
        defer {
            isAuthorizing = false
            currentRawNonce = nil
        }

        switch result {
        case .success(let authorization):
            guard FirebaseBootstrap.isConfigured else {
                lastError = FirebaseBridgeError.notConfigured.localizedDescription
                return false
            }
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let token = credential.identityToken,
                  let rawNonce = currentRawNonce else {
                lastError = FirebaseBridgeError.invalidIdentityToken.localizedDescription
                return false
            }

            if let codeData = credential.authorizationCode,
               let code = String(data: codeData, encoding: .utf8),
               !code.isEmpty {
                recentAppleAuthCode = code
                recentAppleAuthCodeDate = Date()
            }

            do {
                try await FirebaseAuthBridge.reauthenticateWithApple(
                    identityToken: token,
                    rawNonce: rawNonce,
                    fullName: credential.fullName
                )
            } catch {
                lastError = error.localizedDescription
                return false
            }

            lastAppleAuthDate = Date()
            needsReauthForDeletion = false
            return await deleteAccount(modelContext: modelContext)

        case .failure(let error as ASAuthorizationError) where error.code == .canceled:
            return false

        case .failure(let error):
            lastError = error.localizedDescription
            return false
        }
    }

    // MARK: - Guest

    func continueAsGuest() {
        let snapshot = AccountSnapshot(
            userID: "guest-" + UUID().uuidString,
            displayName: nil,
            email: nil,
            method: .guest,
            signedInAt: Date()
        )
        persist(snapshot)
        lastError = nil
    }

    // MARK: - Sign out / Bulletproof Account Deletion (Guideline 5.1.1(v))

    func signOut() {
        onBeforePurge?()
        FirebaseAuthBridge.signOut()
        (cloudSync as? FirestoreSyncService)?.clearPendingOutbox()
        ecosystemSync?.clearStepperEcosystemState()
        aiCoach?.resetConversation()
        if let concreteCoach = aiCoach as? AICoachService {
            concreteCoach.hasConsentedToActivityContext = false
        }
        userProfile?.reset()
        notifications?.cancelAllReminders()
        Task { [weak liveActivity] in
            await liveActivity?.endWorkout(immediate: true)
        }
        for key in Self.accountScopedDefaultsKeysToPurgeOnSignOut {
            defaults.removeObject(forKey: key)
        }
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("stepper.review.") {
            defaults.removeObject(forKey: key)
        }
        keychain.delete(forKey: storageKey)
        defaults.removeObject(forKey: storageKey)
        recentAppleAuthCode = nil
        recentAppleAuthCodeDate = nil
        lastAppleAuthDate = nil
        needsReauthForDeletion = false
        needsDeletionFinalization = false
        account = nil
        lastError = nil
    }

    /// Deletes cloud Stepper subcollections (`users/{uid}/stepper_workouts/*` and
    /// `users/{uid}/stepper_ai_usage/*` — NEVER root `users/{uid}`), verifies recent
    /// login first, revokes the Apple token immediately before `deleteAccount()`, and
    /// only on cloud success (or guest mode) purges all local Stepper state. Returns
    /// `false` and sets `lastError` if cloud deletion or re-auth fails.
    ///
    /// Note: Deleting the Firebase Auth user deletes the shared Auth UID on
    /// `serzhanovich-ecosystem-ce700` while preserving sibling Firestore collections.
    @discardableResult
    func deleteAccount(modelContext: ModelContext? = nil) async -> Bool {
        guard !isDeletingAccount else { return false }
        isDeletingAccount = true
        defer { isDeletingAccount = false }
        lastError = nil

        let actions = resolvedCloudDeletionActions()

        if actions.requiresCloudDelete() {
            guard actions.hasRecentLogin() else {
                markRequiresRecentLogin()
                return false
            }

            var didCompleteCloudWipeAndRevoke = needsDeletionFinalization
            do {
                if !needsDeletionFinalization {
                    // Step 1: Wipe Stepper-owned cloud subcollections first so a failed wipe
                    // never leaves an Apple authorization token prematurely revoked.
                    try await actions.deleteCloudData()

                    // Step 2: Revoke Apple token immediately before Auth deletion (avoiding
                    // post-delete Firebase SDK deadlock).
                    if let authCode = freshAppleAuthorizationCode() {
                        try await actions.revokeAppleToken(authCode)
                        recentAppleAuthCode = nil
                        recentAppleAuthCodeDate = nil
                    }
                    didCompleteCloudWipeAndRevoke = true
                }

                // Step 3: Delete the Firebase Auth user record.
                try await actions.deleteAuthUser()
                recentAppleAuthCode = nil
                recentAppleAuthCodeDate = nil
                needsDeletionFinalization = false
            } catch {
                if didCompleteCloudWipeAndRevoke {
                    needsDeletionFinalization = true
                }
                if actions.isRequiresRecentLoginError(error) {
                    markRequiresRecentLogin()
                } else if didCompleteCloudWipeAndRevoke {
                    lastError = LocalizedUnits.localized(
                        "auth.delete.finalizationPending",
                        locale: LocalizedUnits.resolvedAppLocale(defaults: defaults),
                        defaultValue: "Cloud data was removed, but final account deletion could not finish. Please try deleting your account again."
                    )
                } else {
                    lastError = error.localizedDescription
                }
                return false
            }
        }

        // Cloud deletion succeeded (or guest mode): stop active recording before purging SwiftData.
        onBeforePurge?()
        if let modelContext {
            purgeSwiftDataWorkouts(in: modelContext)
        }

        (cloudSync as? FirestoreSyncService)?.clearPendingOutbox()
        aiCoach?.resetConversation()
        ecosystemSync?.clearStepperEcosystemState()
        userProfile?.reset()
        resetInMemorySettings()
        notifications?.cancelAllReminders()
        await liveActivity?.endWorkout(immediate: true)

        for key in Self.stepperDefaultsKeysToPurge {
            defaults.removeObject(forKey: key)
        }
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("stepper.review.") {
            defaults.removeObject(forKey: key)
        }
        defaults.removeObject(forKey: storageKey)
        keychain.delete(forKey: storageKey)

        FirebaseAuthBridge.signOut()
        recentAppleAuthCode = nil
        recentAppleAuthCodeDate = nil
        lastAppleAuthDate = nil
        needsReauthForDeletion = false
        needsDeletionFinalization = false
        account = nil
        lastError = nil
        return true
    }

    // MARK: - Deletion Helpers

    private func resolvedCloudDeletionActions() -> CloudDeletionActions {
        if let cloudDeletionActions {
            return cloudDeletionActions
        }
        return CloudDeletionActions(
            requiresCloudDelete: { [weak self] in
                (self?.account?.method == .apple || FirebaseAuthBridge.hasActiveFirebaseUser)
                    && FirebaseBootstrap.isConfigured
            },
            hasRecentLogin: { [weak self] in
                self?.isFirebaseLoginRecent() ?? false
            },
            deleteCloudData: { [weak self] in
                try await FirebaseAuthBridge.deleteStepperCloudDataViaFunction(
                    firestoreSync: self?.cloudSync as? FirestoreSyncService
                )
            },
            revokeAppleToken: { authCode in
                try await FirebaseAuthBridge.revokeAppleToken(authorizationCode: authCode)
            },
            deleteAuthUser: {
                try await FirebaseAuthBridge.deleteAccount()
            },
            isRequiresRecentLoginError: { error in
                FirebaseAuthBridge.isRequiresRecentLoginError(error)
            }
        )
    }

    func hasRecentLoginForDeletion() -> Bool {
        isFirebaseLoginRecent()
    }

    private func isFirebaseLoginRecent() -> Bool {
        // Guideline 5.1.1(v): after an app restart, Firebase `lastSignInDate` may still be
        // fresh on disk while the in-memory Apple authorization code needed for token
        // revocation is gone. Force fresh SIWA re-auth so revocation is never skipped.
        if account?.method == .apple && freshAppleAuthorizationCode() == nil {
            return false
        }
        if let lastAuth = lastAppleAuthDate,
           Date().timeIntervalSince(lastAuth) <= Self.recentLoginMaxAgeSeconds {
            return true
        }
        #if canImport(FirebaseAuth)
        guard FirebaseBootstrap.isConfigured else { return true }
        guard let user = Auth.auth().currentUser else { return true }
        if let signInDate = user.metadata.lastSignInDate {
            return Date().timeIntervalSince(signInDate) <= Self.recentLoginMaxAgeSeconds
        }
        return false
        #else
        return true
        #endif
    }

    private func markRequiresRecentLogin() {
        needsReauthForDeletion = true
        lastError = LocalizedUnits.localized(
            "auth.delete.requiresRecentLogin",
            locale: LocalizedUnits.resolvedAppLocale(defaults: defaults),
            defaultValue: "Please sign in with Apple once more to confirm permanent account deletion."
        )
    }

    private func resetInMemorySettings() {
        guard let settings else { return }
        settings.distanceUnit = .kilometres
        settings.language = .system
        settings.hapticsEnabled = true
        settings.notificationsEnabled = false
    }

    /// Test/debug helper to seed a fresh Apple authorization code without invoking ASAuthorization.
    func setAppleAuthorizationCodeForTesting(_ code: String, capturedAt: Date = Date()) {
        recentAppleAuthCode = code
        recentAppleAuthCodeDate = capturedAt
    }

    var hasCachedAppleAuthorizationCode: Bool {
        recentAppleAuthCode != nil
    }

    // MARK: - Persistence & Migration

    private func freshAppleAuthorizationCode() -> String? {
        guard let code = recentAppleAuthCode,
              let capturedAt = recentAppleAuthCodeDate,
              Date().timeIntervalSince(capturedAt) <= Self.appleAuthCodeMaxAgeSeconds else {
            return nil
        }
        return code
    }

    private func purgeSwiftDataWorkouts(in context: ModelContext) {
        do {
            try context.delete(model: WorkoutLocation.self)
            try context.delete(model: WorkoutSession.self)
            try context.save()
        } catch {
            #if DEBUG
            print("[AccountManager] SwiftData purge failed: \(error)")
            #endif
        }
    }

    private func persist(_ snapshot: AccountSnapshot) {
        do {
            try keychain.saveCodable(snapshot, forKey: storageKey)
            defaults.removeObject(forKey: storageKey)
        } catch {
            #if DEBUG
            print("[AccountManager] Keychain save failed: \(error.localizedDescription)")
            #endif
        }
        account = snapshot
    }

    private static func loadAndMigrateLegacySnapshot(
        keychain: KeychainStore,
        defaults: UserDefaults,
        key: String
    ) -> AccountSnapshot? {
        if let stored = keychain.loadCodable(AccountSnapshot.self, forKey: key) {
            // Ensure any leftover plain-text legacy entry is removed.
            if defaults.object(forKey: key) != nil {
                defaults.removeObject(forKey: key)
            }
            return stored
        }

        guard let legacyData = defaults.data(forKey: key),
              let legacySnapshot = try? JSONDecoder().decode(AccountSnapshot.self, from: legacyData) else {
            return nil
        }

        // One-time automatic migration from UserDefaults -> Keychain, then erase plain text.
        do {
            try keychain.saveCodable(legacySnapshot, forKey: key)
            defaults.removeObject(forKey: key)
        } catch {
            #if DEBUG
            print("[AccountManager] Legacy Keychain migration failed: \(error.localizedDescription)")
            #endif
        }
        return legacySnapshot
    }

    private static func formatPersonName(_ components: PersonNameComponents) -> String? {
        let formatter = PersonNameComponentsFormatter()
        formatter.style = .default
        let result = formatter.string(from: components)
        return result.isEmpty ? nil : result
    }
}
