//
//  FirebaseAuthBridge.swift
//  Stepper
//
//  Bridges Sign in with Apple to Firebase Auth on `serzhanovich-ecosystem-ce700`,
//  provides App Check & ID tokens for `StepperAIProxyClient`, supports Apple token
//  revocation and `stepperDeleteUserData` Cloud Function deletion (Guideline 5.1.1(v)),
//  and generates unbiased cryptographic nonces via rejection sampling.
//

import AuthenticationServices
import CryptoKit
import Foundation
import Security

#if canImport(FirebaseAuth)
import FirebaseAuth
#endif
#if canImport(FirebaseAppCheck)
import FirebaseAppCheck
#endif
#if canImport(FirebaseFunctions)
import FirebaseFunctions
#endif

nonisolated enum FirebaseBridgeError: Error, LocalizedError {
    case notConfigured
    case notAuthenticated
    case invalidIdentityToken
    case missingAppCheckToken

    var errorDescription: String? {
        let locale = LocalizedUnits.resolvedAppLocale()
        switch self {
        case .notConfigured:
            return LocalizedUnits.localized(
                "firebase.error.notConfigured",
                locale: locale,
                defaultValue: "Cloud service is not configured."
            )
        case .notAuthenticated:
            return LocalizedUnits.localized(
                "firebase.error.notAuthenticated",
                locale: locale,
                defaultValue: "Please sign in with Apple to use cloud features."
            )
        case .invalidIdentityToken:
            return LocalizedUnits.localized(
                "firebase.error.invalidIdentityToken",
                locale: locale,
                defaultValue: "Could not read Apple identity token."
            )
        case .missingAppCheckToken:
            return LocalizedUnits.localized(
                "firebase.error.missingAppCheckToken",
                locale: locale,
                defaultValue: "App attestation is currently unavailable."
            )
        }
    }
}

@MainActor
enum FirebaseAuthBridge {
    static let functionsRegion = "us-central1"
    static let deleteUserDataFunctionName = "stepperDeleteUserData"

    /// Current Firebase UID, if signed in. Used by `FirestoreSyncService` to
    /// scope every read/write strictly to `users/{uid}/stepper_workouts/...`.
    static var currentUID: String? {
        #if canImport(FirebaseAuth)
        guard FirebaseBootstrap.isConfigured else { return nil }
        return Auth.auth().currentUser?.uid
        #else
        return nil
        #endif
    }

    static var hasActiveFirebaseUser: Bool {
        currentUID != nil
    }

    /// Exchanges an Apple ID identity token + raw nonce for a Firebase Auth session.
    @discardableResult
    static func signInWithApple(
        identityToken: Data,
        rawNonce: String,
        fullName: PersonNameComponents?
    ) async throws -> String? {
        #if canImport(FirebaseAuth)
        guard FirebaseBootstrap.isConfigured else { return nil }
        guard let tokenString = String(data: identityToken, encoding: .utf8), !tokenString.isEmpty else {
            throw FirebaseBridgeError.invalidIdentityToken
        }
        let credential = OAuthProvider.appleCredential(
            withIDToken: tokenString,
            rawNonce: rawNonce,
            fullName: fullName
        )
        let result = try await Auth.auth().signIn(with: credential)
        return result.user.uid
        #else
        _ = (identityToken, rawNonce, fullName)
        return nil
        #endif
    }

    /// Re-authenticates the active Firebase user with a fresh Sign in with Apple credential
    /// before sensitive operations such as account deletion.
    static func reauthenticateWithApple(
        identityToken: Data,
        rawNonce: String,
        fullName: PersonNameComponents?
    ) async throws {
        #if canImport(FirebaseAuth)
        guard FirebaseBootstrap.isConfigured else { return }
        guard let user = Auth.auth().currentUser else {
            throw FirebaseBridgeError.notAuthenticated
        }
        guard let tokenString = String(data: identityToken, encoding: .utf8), !tokenString.isEmpty else {
            throw FirebaseBridgeError.invalidIdentityToken
        }
        let credential = OAuthProvider.appleCredential(
            withIDToken: tokenString,
            rawNonce: rawNonce,
            fullName: fullName
        )
        _ = try await user.reauthenticate(with: credential)
        #else
        _ = (identityToken, rawNonce, fullName)
        #endif
    }

    /// Revokes the user's Sign in with Apple token via Firebase Auth (required by Guideline 5.1.1(v)).
    static func revokeAppleToken(authorizationCode: String) async throws {
        #if canImport(FirebaseAuth)
        guard FirebaseBootstrap.isConfigured else { return }
        let trimmed = authorizationCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try await Auth.auth().revokeToken(withAuthorizationCode: trimmed)
        #else
        _ = authorizationCode
        #endif
    }

    /// Deletes ONLY Stepper-owned cloud subcollections (`users/{uid}/stepper_workouts/*`
    /// and `users/{uid}/stepper_ai_usage/*`) via the `stepperDeleteUserData` callable.
    /// Falls back to direct `users/{uid}/stepper_workouts/*` deletion ONLY if the callable
    /// has not yet been deployed (`notFound` / `unimplemented`). NEVER touches root `users/{uid}`.
    static func deleteStepperCloudDataViaFunction(
        firestoreSync: FirestoreSyncService? = nil
    ) async throws {
        guard FirebaseBootstrap.isConfigured else { return }
        guard currentUID != nil else { return }

        #if canImport(FirebaseFunctions)
        do {
            let functions = Functions.functions(region: functionsRegion)
            _ = try await functions.httpsCallable(deleteUserDataFunctionName).call()
            firestoreSync?.clearPendingOutbox()
            return
        } catch {
            if shouldFallbackToDirectWorkoutDelete(for: error) {
                if let firestoreSync {
                    try await firestoreSync.deleteAllForCurrentUserStrict()
                } else {
                    try await FirestoreSyncService.deleteAllStepperWorkoutsForCurrentUser()
                }
                return
            }
            throw error
        }
        #else
        if let firestoreSync {
            try await firestoreSync.deleteAllForCurrentUserStrict()
        } else {
            try await FirestoreSyncService.deleteAllStepperWorkoutsForCurrentUser()
        }
        #endif
    }

    /// Returns a valid Firebase ID token for authenticating `stepperAiProxy` requests.
    static func idToken(forceRefresh: Bool = false) async throws -> String {
        #if canImport(FirebaseAuth)
        guard FirebaseBootstrap.isConfigured else {
            throw FirebaseBridgeError.notConfigured
        }
        guard let user = Auth.auth().currentUser else {
            throw FirebaseBridgeError.notAuthenticated
        }
        let result = try await user.getIDTokenResult(forcingRefresh: forceRefresh)
        return result.token
        #else
        _ = forceRefresh
        throw FirebaseBridgeError.notConfigured
        #endif
    }

    /// Returns an attested Firebase App Check token for `X-Firebase-AppCheck`.
    static func appCheckToken(forcingRefresh: Bool = false) async throws -> String {
        #if canImport(FirebaseAppCheck)
        guard FirebaseBootstrap.isConfigured else {
            throw FirebaseBridgeError.notConfigured
        }
        let tokenResult = try await AppCheck.appCheck().token(forcingRefresh: forcingRefresh)
        guard !tokenResult.token.isEmpty else {
            throw FirebaseBridgeError.missingAppCheckToken
        }
        return tokenResult.token
        #else
        _ = forcingRefresh
        throw FirebaseBridgeError.notConfigured
        #endif
    }

    static func signOut() {
        #if canImport(FirebaseAuth)
        guard FirebaseBootstrap.isConfigured else { return }
        try? Auth.auth().signOut()
        #endif
    }

    /// Permanently deletes the signed-in Firebase Auth user record.
    static func deleteAccount() async throws {
        #if canImport(FirebaseAuth)
        guard FirebaseBootstrap.isConfigured else { return }
        guard let user = Auth.auth().currentUser else { return }
        try await user.delete()
        #endif
    }

    static func isRequiresRecentLoginError(_ error: Error) -> Bool {
        #if canImport(FirebaseAuth)
        let nsError = error as NSError
        return nsError.domain == AuthErrorDomain
            && nsError.code == AuthErrorCode.requiresRecentLogin.rawValue
        #else
        _ = error
        return false
        #endif
    }

    // MARK: - Nonce helpers (64-char RFC 4648 URL-safe charset + rejection sampling)

    /// Generates a cryptographically unbiased random nonce using a full 64-character
    /// alphabet (`0-9`, `A-Z`, `a-z`, `-`, `_`) and rejection sampling to prevent modulo bias.
    nonisolated static func makeRandomNonce(length: Int = 32) -> String {
        precondition(length > 0)
        let charset: [Character] = Array(
            "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_"
        )
        let count = charset.count
        let rejectionLimit = 256 - (256 % count)

        var result = ""
        result.reserveCapacity(length)
        var fallbackRNG = SystemRandomNumberGenerator()

        while result.count < length {
            var randomBytes = [UInt8](repeating: 0, count: 32)
            let status = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
            if status != errSecSuccess {
                for index in randomBytes.indices {
                    randomBytes[index] = UInt8.random(in: 0...255, using: &fallbackRNG)
                }
            }
            for byte in randomBytes {
                if result.count == length { break }
                let value = Int(byte)
                guard value < rejectionLimit else { continue }
                result.append(charset[value % count])
            }
        }
        return result
    }

    nonisolated static func sha256(_ input: String) -> String {
        let data = Data(input.utf8)
        let hash = SHA256.hash(data: data)
        return hash.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Internals

    #if canImport(FirebaseFunctions)
    private static func shouldFallbackToDirectWorkoutDelete(for error: Error) -> Bool {
        let nsError = error as NSError
        guard nsError.domain == FunctionsErrorDomain,
              let code = FunctionsErrorCode(rawValue: nsError.code) else {
            return false
        }
        return code == .notFound || code == .unimplemented
    }
    #endif
}
