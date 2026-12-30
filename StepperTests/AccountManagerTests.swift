//
//  AccountManagerTests.swift
//  StepperTests
//
//  Verifies KeychainStore CRUD (including duplicate overwrite & accessibility
//  attributes), automatic legacy UserDefaults -> Keychain migration, and guest
//  sign-out / account deletion purging ONLY Stepper data while strictly
//  preserving sibling App Group keys.
//

import Foundation
import os
import Security
@testable import Stepper
import SwiftData
import Testing

@Suite("AccountManager & KeychainStore")
@MainActor
struct AccountManagerTests {
    /// Deterministic Keychain backing mirroring `SecItem*` status semantics
    /// (`errSecSuccess`, `errSecDuplicateItem`, `errSecItemNotFound`) so tests
    /// remain 100% reliable under unsigned `CODE_SIGNING_ALLOWED=NO` CI builds.
    private nonisolated final class InMemoryKeychainBacking: KeychainBacking, @unchecked Sendable {
        private struct Entry {
            var data: Data
            var accessible: String?
        }

        private let stateLock = OSAllocatedUnfairLock<[String: Entry]>(initialState: [:])

        private func compositeKey(from query: [String: Any]) -> String? {
            guard let service = query[kSecAttrService as String] as? String,
                  let account = query[kSecAttrAccount as String] as? String else {
                return nil
            }
            return "\(service)::\(account)"
        }

        func lastAccessibleAttribute(service: String, account: String) -> String? {
            stateLock.withLock { $0["\(service)::\(account)"]?.accessible }
        }

        func add(_ query: [String: Any]) -> OSStatus {
            guard let key = compositeKey(from: query),
                  let data = query[kSecValueData as String] as? Data else {
                return errSecParam
            }
            let accessible = query[kSecAttrAccessible as String] as? String
            return stateLock.withLock { store in
                if store[key] != nil {
                    return errSecDuplicateItem
                }
                store[key] = Entry(data: data, accessible: accessible)
                return errSecSuccess
            }
        }

        func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
            guard let key = compositeKey(from: query),
                  let data = attributes[kSecValueData as String] as? Data else {
                return errSecParam
            }
            let accessible = attributes[kSecAttrAccessible as String] as? String
            return stateLock.withLock { store in
                guard store[key] != nil else { return errSecItemNotFound }
                store[key] = Entry(data: data, accessible: accessible)
                return errSecSuccess
            }
        }

        func copyMatching(_ query: [String: Any]) -> (OSStatus, Data?) {
            guard let key = compositeKey(from: query) else {
                return (errSecParam, nil)
            }
            return stateLock.withLock { store in
                guard let entry = store[key] else { return (errSecItemNotFound, nil) }
                return (errSecSuccess, entry.data)
            }
        }

        func delete(_ query: [String: Any]) -> OSStatus {
            guard let key = compositeKey(from: query) else {
                return errSecParam
            }
            return stateLock.withLock { store in
                guard store.removeValue(forKey: key) != nil else { return errSecItemNotFound }
                return errSecSuccess
            }
        }
    }

    private func makeIsolatedDefaults(_ label: String) -> (suite: String, defaults: UserDefaults) {
        let suite = "com.borisdev.StepperTests.\(label).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (suite, defaults)
    }

    private func makeIsolatedKeychain(_ label: String) -> (KeychainStore, InMemoryKeychainBacking) {
        let backing = InMemoryKeychainBacking()
        let service = "com.borisdev.StepperTests.\(label).\(UUID().uuidString)"
        return (KeychainStore(service: service, backing: backing), backing)
    }

    private func makeInMemoryContext() throws -> ModelContext {
        let schema = Schema(versionedSchema: StepperSchemaV2.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    @Test("KeychainStore saves, overwrites, reads, and deletes Codable payloads cleanly")
    func keychainCrud() throws {
        let (keychain, backing) = makeIsolatedKeychain("crud")
        let key = "account_snapshot"
        defer { keychain.delete(forKey: key) }

        let first = AccountSnapshot(
            userID: "user-1",
            displayName: "Boris",
            email: "boris@example.com",
            method: .apple,
            signedInAt: Date(timeIntervalSince1970: 1_760_000_000)
        )
        try keychain.saveCodable(first, forKey: key)
        #expect(keychain.loadCodable(AccountSnapshot.self, forKey: key) == first)
        #expect(
            backing.lastAccessibleAttribute(service: keychain.service, account: key)
                == (kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
        )

        // Update existing item (exercises errSecDuplicateItem -> update path).
        let updated = AccountSnapshot(
            userID: "user-1",
            displayName: "Boris S.",
            email: "boris@example.com",
            method: .apple,
            signedInAt: Date(timeIntervalSince1970: 1_760_001_000)
        )
        try keychain.saveCodable(updated, forKey: key)
        #expect(keychain.loadCodable(AccountSnapshot.self, forKey: key) == updated)

        // Delete removes item cleanly.
        keychain.delete(forKey: key)
        #expect(keychain.load(forKey: key) == nil)
    }

    @Test("Migrates legacy UserDefaults account snapshot into Keychain and erases plain text")
    func legacyUserDefaultsMigration() throws {
        let std = makeIsolatedDefaults("legacy-migration")
        let (keychain, _) = makeIsolatedKeychain("legacy-migration")
        let storageKey = "com.borisdev.Stepper.account"
        defer {
            std.defaults.removePersistentDomain(forName: std.suite)
            keychain.delete(forKey: storageKey)
        }

        let legacySnapshot = AccountSnapshot(
            userID: "legacy-user-42",
            displayName: "Legacy Runner",
            email: nil,
            method: .guest,
            signedInAt: Date(timeIntervalSince1970: 1_750_000_000)
        )
        let encoded = try JSONEncoder().encode(legacySnapshot)
        std.defaults.set(encoded, forKey: storageKey)

        let manager = AccountManager(defaults: std.defaults, keychain: keychain)

        #expect(manager.isSignedIn)
        #expect(manager.account == legacySnapshot)
        #expect(keychain.loadCodable(AccountSnapshot.self, forKey: storageKey) == legacySnapshot)
        #expect(std.defaults.data(forKey: storageKey) == nil)
    }

    @Test("Guest sign-out and deleteAccount purge local Stepper state while preserving sibling App Group keys")
    func guestSignOutAndDeletePreservesSiblingKeys() async throws {
        let std = makeIsolatedDefaults("guest-std")
        let eco = makeIsolatedDefaults("guest-eco")
        let own = makeIsolatedDefaults("guest-own")
        let (keychain, _) = makeIsolatedKeychain("guest-delete")
        let storageKey = "com.borisdev.Stepper.account"
        defer {
            std.defaults.removePersistentDomain(forName: std.suite)
            eco.defaults.removePersistentDomain(forName: eco.suite)
            own.defaults.removePersistentDomain(forName: own.suite)
            keychain.delete(forKey: storageKey)
        }

        let today = Date()
        let siblingWorkoutKey = EcosystemSyncManager.workoutCaloriesKey(for: today)
        let siblingWaterKey = EcosystemSyncManager.waterLitersKey(for: today)
        let siblingWidgetData = Data("{\"streak\":5}".utf8)

        eco.defaults.set(510, forKey: siblingWorkoutKey)
        eco.defaults.set(1.8, forKey: siblingWaterKey)
        eco.defaults.set(siblingWidgetData, forKey: "widget_data")

        let ecosystemSync = EcosystemSyncManager(
            ecosystemDefaults: eco.defaults,
            stepperDefaults: own.defaults,
            standardDefaults: std.defaults
        )
        let profile = UserProfileStore(defaults: std.defaults)
        profile.weightKg = 88.0
        profile.dailyStepGoal = 14_000

        let manager = AccountManager(
            defaults: std.defaults,
            keychain: keychain,
            ecosystemSync: ecosystemSync,
            userProfile: profile
        )

        // 1. Guest sign-in & sign-out preserves sibling keys while wiping Stepper ecosystem & account.
        manager.continueAsGuest()
        #expect(manager.isSignedIn)
        #expect(manager.isGuest)
        #expect(keychain.loadCodable(AccountSnapshot.self, forKey: storageKey)?.method == .guest)

        ecosystemSync.publishDailySnapshot(
            for: today,
            steps: 6_500,
            stepGoal: 14_000,
            distanceMeters: 4_800,
            activeCaloriesBurned: 260,
            streakDays: 3
        )
        #expect(eco.defaults.data(forKey: EcosystemSyncManager.stepperActivityKey(for: today)) != nil)

        manager.signOut()
        #expect(!manager.isSignedIn)
        #expect(keychain.load(forKey: storageKey) == nil)
        #expect(eco.defaults.data(forKey: EcosystemSyncManager.stepperActivityKey(for: today)) == nil)
        #expect(eco.defaults.integer(forKey: siblingWorkoutKey) == 510)
        #expect(eco.defaults.double(forKey: siblingWaterKey) == 1.8)
        #expect(eco.defaults.data(forKey: "widget_data") == siblingWidgetData)

        // 2. Guest deleteAccount purges SwiftData workouts, profile, defaults, Keychain, and ONLY stepper_* keys.
        manager.continueAsGuest()
        std.defaults.set(true, forKey: "stepper.hasCompletedOnboarding")
        ecosystemSync.publishDailySnapshot(
            for: today,
            steps: 7_200,
            stepGoal: 14_000,
            distanceMeters: 5_200,
            activeCaloriesBurned: 290,
            streakDays: 4
        )

        let context = try makeInMemoryContext()
        let session = WorkoutSession(
            activityRaw: ActivityType.walk.rawValue,
            startedAt: today.addingTimeInterval(-600),
            endedAt: today,
            distanceMeters: 1_000,
            elapsedSeconds: 600,
            caloriesKcal: 45,
            avgPaceSecPerKm: 600,
            title: "Morning Walk"
        )
        context.insert(session)
        try context.save()

        let deleted = await manager.deleteAccount(modelContext: context)
        #expect(deleted)
        #expect(!manager.isSignedIn)
        #expect(keychain.load(forKey: storageKey) == nil)
        #expect(std.defaults.object(forKey: "stepper.hasCompletedOnboarding") == nil)
        #expect(profile.dailyStepGoal == 10_000)

        let remainingWorkouts = try context.fetch(FetchDescriptor<WorkoutSession>())
        #expect(remainingWorkouts.isEmpty)

        // Sibling keys untouched after full account deletion.
        #expect(eco.defaults.data(forKey: EcosystemSyncManager.stepperActivityKey(for: today)) == nil)
        #expect(own.defaults.data(forKey: EcosystemSyncManager.widgetSnapshotKey) == nil)
        #expect(eco.defaults.integer(forKey: siblingWorkoutKey) == 510)
        #expect(eco.defaults.double(forKey: siblingWaterKey) == 1.8)
        #expect(eco.defaults.data(forKey: "widget_data") == siblingWidgetData)
    }

    @Test("Apple account requires fresh auth code for deletion reauth and signOut resets profile/consent while keeping device prefs")
    func appleRestartReauthAndSignOutCleanup() throws {
        let std = makeIsolatedDefaults("apple-cleanup")
        let (keychain, _) = makeIsolatedKeychain("apple-cleanup")
        let storageKey = "com.borisdev.Stepper.account"
        defer {
            std.defaults.removePersistentDomain(forName: std.suite)
            keychain.delete(forKey: storageKey)
        }

        let snapshot = AccountSnapshot(
            userID: "apple-user-1",
            displayName: "Boris",
            email: "boris@example.com",
            method: .apple,
            signedInAt: Date()
        )
        try keychain.saveCodable(snapshot, forKey: storageKey)

        let profile = UserProfileStore(defaults: std.defaults)
        profile.dailyStepGoal = 15_000
        profile.weightKg = 82
        let coach = AICoachService(defaults: std.defaults)
        coach.hasConsentedToActivityContext = true
        std.defaults.set("ru", forKey: "settings.language")
        std.defaults.set("dark", forKey: "stepper.appearanceMode")
        std.defaults.set("alps", forKey: "stepper.activeIslandID")
        std.defaults.set(true, forKey: "stepper.hasCompletedOnboarding")

        let manager = AccountManager(
            defaults: std.defaults,
            keychain: keychain,
            aiCoach: coach,
            userProfile: profile
        )

        // Simulates app restart: Apple snapshot restored from Keychain, in-memory auth code is nil.
        #expect(manager.account?.method == .apple)
        #expect(!manager.hasRecentLoginForDeletion())

        // Once a fresh Apple authorization code is captured, reauth check can pass.
        manager.setAppleAuthorizationCodeForTesting("fresh-code")
        #expect(manager.hasRecentLoginForDeletion())

        // signOut resets profile, AI consent, and account-scoped keys while keeping device language/appearance.
        manager.signOut()
        #expect(!manager.isSignedIn)
        #expect(!coach.hasConsentedToActivityContext)
        #expect(profile.dailyStepGoal == 10_000)
        #expect(std.defaults.object(forKey: "stepper.activeIslandID") == nil)
        #expect(std.defaults.object(forKey: "stepper.hasCompletedOnboarding") == nil)
        #expect(std.defaults.string(forKey: "settings.language") == "ru")
        #expect(std.defaults.string(forKey: "stepper.appearanceMode") == "dark")
    }
}
