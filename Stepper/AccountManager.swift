//
//  AccountManager.swift
//  Stepper
//
//  Owns the user-account state of the app: Sign in with Apple + Guest ONLY,
//  plus sign-out and full account deletion (Apple Guideline 5.1.1(v)).
//  Uses constructor DI with zero singletons.
//

import AuthenticationServices
import Foundation
import Observation
import SwiftUI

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

    /// Last error surfaced by an authorization flow. Cleared on success.
    var lastError: String?

    /// True while a Sign-in-with-Apple flow is in progress.
    private(set) var isAuthorizing: Bool = false

    @ObservationIgnored private var currentRawNonce: String?
    @ObservationIgnored private let storageKey = "com.borisdev.Stepper.account"
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let ecosystemSync: (any EcosystemSyncing)?
    @ObservationIgnored private let cloudSync: (any WorkoutCloudSyncing)?
    @ObservationIgnored private let aiCoach: (any AICoachServing)?
    @ObservationIgnored private let userProfile: UserProfileStore?

    init(
        defaults: UserDefaults = .standard,
        ecosystemSync: (any EcosystemSyncing)? = nil,
        cloudSync: (any WorkoutCloudSyncing)? = nil,
        aiCoach: (any AICoachServing)? = nil,
        userProfile: UserProfileStore? = nil
    ) {
        self.defaults = defaults
        self.ecosystemSync = ecosystemSync
        self.cloudSync = cloudSync
        self.aiCoach = aiCoach
        self.userProfile = userProfile
        self.account = Self.load(defaults: defaults, key: storageKey)
    }

    // MARK: - Convenience

    var isSignedIn: Bool { account != nil }
    var isGuest: Bool { account?.method == .guest }

    // MARK: - Apple sign-in

    func configureAppleRequest(_ request: ASAuthorizationAppleIDRequest) {
        request.requestedScopes = [.fullName, .email]
        let raw = FirebaseAuthBridge.makeRandomNonce()
        currentRawNonce = raw
        request.nonce = FirebaseAuthBridge.sha256(raw)
        isAuthorizing = true
        lastError = nil
    }

    /// Awaits Firebase Auth bridging before returning so cloud restore sees the authenticated UID.
    func handleAppleResult(_ result: Result<ASAuthorization, Error>) async {
        defer {
            isAuthorizing = false
            currentRawNonce = nil
        }

        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                lastError = NSLocalizedString("auth.error.unknownCredential",
                                              value: "Unknown credential type",
                                              comment: "")
                return
            }
            let snapshot = AccountSnapshot(
                userID: credential.user,
                displayName: credential.fullName.flatMap(Self.formatPersonName),
                email: credential.email,
                method: .apple,
                signedInAt: Date()
            )
            persist(snapshot)

            if let token = credential.identityToken,
               let rawNonce = currentRawNonce {
                do {
                    _ = try await FirebaseAuthBridge.signInWithApple(
                        identityToken: token,
                        rawNonce: rawNonce,
                        fullName: credential.fullName
                    )
                } catch {
                    lastError = error.localizedDescription
                }
            }

        case .failure(let error as ASAuthorizationError) where error.code == .canceled:
            return

        case .failure(let error):
            lastError = error.localizedDescription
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
    }

    // MARK: - Sign out / Delete account

    func signOut() {
        FirebaseAuthBridge.signOut()
        ecosystemSync?.clearStepperEcosystemState()
        aiCoach?.resetConversation()
        account = nil
        defaults.removeObject(forKey: storageKey)
        lastError = nil
    }

    @discardableResult
    func deleteAccount() async -> Bool {
        await cloudSync?.deleteAllForCurrentUser()

        var deletionError: String?
        do {
            try await FirebaseAuthBridge.deleteAccount()
        } catch {
            deletionError = error.localizedDescription
        }

        userProfile?.reset()
        for key in ["dailyStepGoal", "userHeight", "userWeight", "userAge", "userActivityLevel", "stepper.hasCompletedOnboarding"] {
            defaults.removeObject(forKey: key)
        }

        signOut()
        if let deletionError {
            lastError = deletionError
        }
        return true
    }

    // MARK: - Persistence

    private func persist(_ snapshot: AccountSnapshot) {
        if let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: storageKey)
        }
        account = snapshot
    }

    private static func load(defaults: UserDefaults, key: String) -> AccountSnapshot? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(AccountSnapshot.self, from: data)
    }

    private static func formatPersonName(_ components: PersonNameComponents) -> String? {
        let formatter = PersonNameComponentsFormatter()
        formatter.style = .default
        let result = formatter.string(from: components)
        return result.isEmpty ? nil : result
    }
}
