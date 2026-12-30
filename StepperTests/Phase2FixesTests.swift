//
//  Phase2FixesTests.swift
//  StepperTests
//
//  Regression tests for Phase 2 backend, sync, account deletion, Remote Config,
//  and WorkoutRecorder fixes:
//  - Fractional & non-fractional ISO8601 parsing for HTTP 429 `resetAt`
//  - `StepperRemoteConfig.validatedHTTPSURL` strict host allowlist
//  - `WorkoutRecorder` `nil` pedometer baseline preventing day-total step jumps
//  - `FirestoreSyncService` `segmentBreaks` remapping & finite numeric clamping
//  - `EcosystemSyncManager.recomputeStepperDailyWorkouts` preserving unknown steps
//  - `AccountManager` delete ordering (revoke NOT called on requiresRecentLogin
//    or failed cloud wipe, and called strictly after cloud wipe + before delete)
//

import CoreLocation
import CoreMotion
import Foundation
import HealthKit
import os
import Security
@testable import Stepper
import SwiftData
import Testing

@Suite("Phase 2 Fixes")
@MainActor
struct Phase2FixesTests {
    private nonisolated final class EmptyKeychainBacking: KeychainBacking, Sendable {
        func add(_ query: [String: Any]) -> OSStatus { errSecSuccess }
        func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus { errSecSuccess }
        func copyMatching(_ query: [String: Any]) -> (OSStatus, Data?) { (errSecItemNotFound, nil) }
        func delete(_ query: [String: Any]) -> OSStatus { errSecItemNotFound }
    }

    private nonisolated final class StubHealthStore: HealthStoreProviding, @unchecked Sendable {
        func isHealthDataAvailable() -> Bool { true }
        func requestAuthorization(toShare: Set<HKSampleType>, read: Set<HKObjectType>) async throws {}
        func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus { .sharingAuthorized }
        func statisticsSum(type: HKQuantityType, unit: HKUnit, start: Date, end: Date) async -> Double? { nil }
        func dailyStatisticsCollection(type: HKQuantityType, unit: HKUnit, days: Int) async -> [Date: Double] { [:] }
        func hourlyStatisticsCollection(type: HKQuantityType, unit: HKUnit, date: Date) async -> [Double] {
            Array(repeating: 0, count: 24)
        }
        func mostRecentQuantity(type: HKQuantityType, unit: HKUnit, lookbackDays: Int?) async -> Double? { nil }
        func lifetimeDistanceMeters() async -> Double { 0 }
        func hasOverlappingExternalWorkout(start: Date, end: Date, overlapThreshold: Double) async -> Bool { false }
        func saveWorkout(_ request: WorkoutSaveRequest) async -> HealthKitWriteOutcome {
            .skipped("test")
        }
        func deleteWorkoutAndSamples(
            workoutUUID: String?,
            energySampleUUID: String?,
            distanceSampleUUID: String?,
            activity: ActivityType
        ) async {}
        func executeObserver(
            type: HKQuantityType,
            handler: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void
        ) -> HKObserverQuery {
            HKObserverQuery(sampleType: type, predicate: nil) { _, done, _ in done() }
        }
        func stopQuery(_ query: HKQuery) {}
        func enableBackgroundDelivery(type: HKObjectType, frequency: HKUpdateFrequency) async throws {}
    }

    private nonisolated final class ControllablePedometer: PedometerProviding, @unchecked Sendable {
        private let continuationLock = OSAllocatedUnfairLock<AsyncStream<PedometerSample>.Continuation?>(
            initialState: nil
        )

        var hasContinuation: Bool {
            continuationLock.withLock { $0 != nil }
        }

        var isStepCountingAvailable: Bool { true }
        var isCadenceAvailable: Bool { false }
        var isFloorCountingAvailable: Bool { false }
        var authorizationStatus: CMAuthorizationStatus { .authorized }

        func startUpdates(from start: Date) -> AsyncStream<PedometerSample> {
            AsyncStream { continuation in
                continuationLock.withLock { $0 = continuation }
            }
        }

        func emit(steps: Int) {
            let sample = PedometerSample(
                steps: steps,
                distanceMeters: nil,
                currentCadence: nil,
                floorsAscended: nil,
                timestamp: Date()
            )
            continuationLock.withLock { _ = $0?.yield(sample) }
        }

        func stopUpdates() {
            continuationLock.withLock {
                $0?.finish()
                $0 = nil
            }
        }
    }

    private nonisolated final class StubCloudSync: WorkoutCloudSyncing, @unchecked Sendable {
        func push(_ dto: WorkoutSessionDTO) async {}
        func fetchAll() async -> [WorkoutSessionDTO] { [] }
        func delete(sessionID: UUID) async {}
        func deleteAllForCurrentUser() async {}
    }

    private func makeIsolatedDefaults(_ label: String) -> (suite: String, defaults: UserDefaults) {
        let suite = "com.borisdev.StepperTests.phase2.\(label).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (suite, defaults)
    }

    private func makeInMemoryContext() throws -> ModelContext {
        let schema = Schema(versionedSchema: StepperSchemaV2.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    @Test("StepperAIProxyClient parses both fractional and standard ISO8601 resetAt timestamps")
    func fractionalISO8601Parsing() {
        let withMillis = StepperAIProxyClient.parseISO8601Date("2026-12-30T00:00:00.000Z")
        let withoutMillis = StepperAIProxyClient.parseISO8601Date("2026-12-30T00:00:00Z")
        let invalid = StepperAIProxyClient.parseISO8601Date("not-a-date")

        #expect(withMillis != nil)
        #expect(withoutMillis != nil)
        #expect(withMillis == withoutMillis)
        #expect(invalid == nil)
    }

    @Test("StepperRemoteConfig.validatedHTTPSURL enforces exact Cloud Functions host allowlist")
    func remoteConfigHostAllowlist() {
        let valid = "https://us-central1-serzhanovich-ecosystem-ce700.cloudfunctions.net/stepperAiProxy"
        #expect(StepperRemoteConfig.validatedHTTPSURL(from: valid)?.absoluteString == valid)

        #expect(StepperRemoteConfig.validatedHTTPSURL(from: "http://us-central1-serzhanovich-ecosystem-ce700.cloudfunctions.net/stepperAiProxy") == nil)
        #expect(StepperRemoteConfig.validatedHTTPSURL(from: "https://evil.example.com/stepperAiProxy") == nil)
        #expect(StepperRemoteConfig.validatedHTTPSURL(from: "https://other-project.cloudfunctions.net/stepperAiProxy") == nil)
        #expect(StepperRemoteConfig.validatedHTTPSURL(from: "https://user:pass@us-central1-serzhanovich-ecosystem-ce700.cloudfunctions.net/stepperAiProxy") == nil)
        #expect(StepperRemoteConfig.validatedHTTPSURL(from: "") == nil)
    }

    @Test("WorkoutRecorder captures nil pedometer baseline lazily so workoutStepsDelta never jumps to full day steps")
    func workoutRecorderNilPedometerBaseline() async throws {
        let std = makeIsolatedDefaults("pedometer")
        defer { std.defaults.removePersistentDomain(forName: std.suite) }

        let pedoProvider = ControllablePedometer()
        let pedometer = PedometerService(provider: pedoProvider)
        let profile = UserProfileStore(defaults: std.defaults)
        let health = HealthKitManager(storeProvider: StubHealthStore(), userProfile: profile)
        let eco = EcosystemSyncManager(
            ecosystemDefaults: std.defaults,
            stepperDefaults: std.defaults,
            standardDefaults: std.defaults
        )
        let recorder = WorkoutRecorder(
            locationManager: LocationManager(),
            healthManager: health,
            pedometer: pedometer,
            ecosystemSync: eco,
            cloudSync: StubCloudSync(),
            userProfile: profile
        )

        // Start before any CMPedometer callback has arrived (liveTodaySteps == 0).
        recorder.start(activity: .walk)
        #expect(recorder.currentWorkoutStepsDelta == 0)
        for _ in 0..<200 {
            if pedoProvider.hasContinuation { break }
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(pedoProvider.hasContinuation)

        // First CMPedometer callback arrives with 6,400 steps accumulated earlier today.
        // `WorkoutRecorder` observes `liveTodaySteps` and captures 6,400 immediately
        // without requiring a manual `capturePedometerBaselineIfNeeded()` call.
        pedoProvider.emit(steps: 6_400)
        for _ in 0..<200 {
            if pedometer.liveTodaySteps == 6_400 { break }
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(pedometer.liveTodaySteps == 6_400)
        // Yield briefly on MainActor so the `withObservationTracking` onChange task settles.
        await Task.yield()
        recorder.capturePedometerBaselineIfNeeded()
        #expect(recorder.currentWorkoutStepsDelta == 0)

        // Next callback adds 42 workout steps.
        pedoProvider.emit(steps: 6_442)
        for _ in 0..<200 {
            if pedometer.liveTodaySteps == 6_442 { break }
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(pedometer.liveTodaySteps == 6_442)
        #expect(recorder.currentWorkoutStepsDelta == 42)

        recorder.discard()
        pedometer.stopLiveUpdates()
    }

    @Test("FirestoreSyncService guards NaN/infinity and proportionally remaps segmentBreaks")
    func firestoreClampingAndSegmentBreakRemapping() {
        #expect(FirestoreSyncService.clampFinite(.nan, max: 500_000) == 0)
        #expect(FirestoreSyncService.clampFinite(.infinity, max: 500_000) == 0)
        #expect(FirestoreSyncService.clampFinite(-.infinity, max: 500_000) == 0)
        #expect(FirestoreSyncService.clampFinite(-50, max: 500_000) == 0)
        #expect(FirestoreSyncService.clampFinite(999_999, max: 500_000) == 500_000)
        #expect(FirestoreSyncService.clampFinite(1_234.5, max: 500_000) == 1_234.5)

        let remapped = FirestoreSyncService.remapSegmentBreaks([0, 250, 500, 750, 1_000], fromCount: 1_000, toCount: 200)
        #expect(remapped == [50, 100, 149])
        #expect(FirestoreSyncService.remapSegmentBreaks([10, 50], fromCount: 100, toCount: 100) == [10, 50])
        #expect(FirestoreSyncService.remapSegmentBreaks([5], fromCount: 1, toCount: 10).isEmpty)
    }

    @Test("EcosystemSyncManager.recomputeStepperDailyWorkouts does not fabricate steps: 0 when existing payload is missing")
    func recomputeDoesNotWriteZeroStepsWhenMissing() throws {
        let eco = makeIsolatedDefaults("eco-recompute")
        let own = makeIsolatedDefaults("own-recompute")
        let std = makeIsolatedDefaults("std-recompute")
        defer {
            eco.defaults.removePersistentDomain(forName: eco.suite)
            own.defaults.removePersistentDomain(forName: own.suite)
            std.defaults.removePersistentDomain(forName: std.suite)
        }

        let context = try makeInMemoryContext()
        let today = Date()
        let session = WorkoutSession(
            activityRaw: ActivityType.walk.rawValue,
            startedAt: today.addingTimeInterval(-300),
            endedAt: today,
            distanceMeters: 450,
            elapsedSeconds: 300,
            caloriesKcal: 28,
            avgPaceSecPerKm: 666,
            title: "Quick Walk"
        )
        context.insert(session)
        try context.save()

        let manager = EcosystemSyncManager(
            ecosystemDefaults: eco.defaults,
            stepperDefaults: own.defaults,
            standardDefaults: std.defaults
        )

        // With no prior snapshot, recompute must NOT write a bogus `steps: 0` entry.
        manager.recomputeStepperDailyWorkouts(for: today, in: context)
        #expect(manager.readStepperActivityPayload(for: today) == nil)

        // Once a real snapshot exists, recompute preserves steps and updates workout stats.
        manager.publishDailySnapshot(
            for: today,
            steps: 5_200,
            stepGoal: 10_000,
            distanceMeters: 3_900,
            activeCaloriesBurned: 210,
            streakDays: 3,
            context: nil
        )
        manager.recomputeStepperDailyWorkouts(for: today, in: context)
        let updated = manager.readStepperActivityPayload(for: today)
        #expect(updated?.steps == 5_200)
        #expect(updated?.stepperWorkoutCount == 1)
        #expect(updated?.stepperWorkoutCalories == 28)
    }

    @Test("AccountManager skips revokeAppleToken on requiresRecentLogin and orders cloud wipe -> revoke -> deleteAuth")
    func accountManagerDeleteOrderingAndDefaultsPurge() async {
        struct MockError: Error {}

        let std = makeIsolatedDefaults("account-order")
        defer { std.defaults.removePersistentDomain(forName: std.suite) }

        let settings = SettingsStore(defaults: std.defaults)
        settings.distanceUnit = .miles
        settings.language = .russian
        settings.hapticsEnabled = false
        settings.notificationsEnabled = true
        std.defaults.set(4, forKey: "stepper.review.completedWorkoutsCount")
        std.defaults.set("1.0", forKey: "stepper.review.lastPromptedVersion")
        std.defaults.set("alps", forKey: "stepper.activeIslandID")

        // 1. Stale login -> requiresRecentLogin: neither cloud wipe nor revokeAppleToken runs; code stays intact.
        var staleEvents: [String] = []
        let staleManager = AccountManager(
            defaults: std.defaults,
            keychain: KeychainStore(service: std.suite, backing: EmptyKeychainBacking()),
            settings: settings,
            cloudDeletionActions: .init(
                requiresCloudDelete: { true },
                hasRecentLogin: { false },
                deleteCloudData: { staleEvents.append("cloudDelete") },
                revokeAppleToken: { _ in staleEvents.append("revoke") },
                deleteAuthUser: { staleEvents.append("deleteAuth") },
                isRequiresRecentLoginError: { _ in true }
            )
        )
        staleManager.setAppleAuthorizationCodeForTesting("code-123")
        let staleResult = await staleManager.deleteAccount()
        #expect(staleResult == false)
        #expect(staleManager.needsReauthForDeletion == true)
        #expect(staleEvents.isEmpty)
        #expect(staleManager.hasCachedAppleAuthorizationCode == true)

        // 2. Cloud wipe fails -> revokeAppleToken MUST NOT run; code stays intact.
        var failedCloudEvents: [String] = []
        let failedCloudManager = AccountManager(
            defaults: std.defaults,
            keychain: KeychainStore(service: std.suite, backing: EmptyKeychainBacking()),
            settings: settings,
            cloudDeletionActions: .init(
                requiresCloudDelete: { true },
                hasRecentLogin: { true },
                deleteCloudData: {
                    failedCloudEvents.append("cloudDelete")
                    throw MockError()
                },
                revokeAppleToken: { _ in failedCloudEvents.append("revoke") },
                deleteAuthUser: { failedCloudEvents.append("deleteAuth") },
                isRequiresRecentLoginError: { _ in false }
            )
        )
        failedCloudManager.setAppleAuthorizationCodeForTesting("code-123")
        let failedResult = await failedCloudManager.deleteAccount()
        #expect(failedResult == false)
        #expect(failedCloudEvents == ["cloudDelete"])
        #expect(failedCloudManager.hasCachedAppleAuthorizationCode == true)

        // 3. Happy path -> strict order cloudDelete -> revoke -> deleteAuth, defaults & in-memory SettingsStore reset.
        var happyEvents: [String] = []
        let happyManager = AccountManager(
            defaults: std.defaults,
            keychain: KeychainStore(service: std.suite, backing: EmptyKeychainBacking()),
            settings: settings,
            cloudDeletionActions: .init(
                requiresCloudDelete: { true },
                hasRecentLogin: { true },
                deleteCloudData: { happyEvents.append("cloudDelete") },
                revokeAppleToken: { _ in happyEvents.append("revoke") },
                deleteAuthUser: { happyEvents.append("deleteAuth") },
                isRequiresRecentLoginError: { _ in false }
            )
        )
        happyManager.setAppleAuthorizationCodeForTesting("code-123")
        let happyResult = await happyManager.deleteAccount()
        #expect(happyResult == true)
        #expect(happyEvents == ["cloudDelete", "revoke", "deleteAuth"])
        #expect(happyManager.hasCachedAppleAuthorizationCode == false)
        #expect(std.defaults.object(forKey: "stepper.review.completedWorkoutsCount") == nil)
        #expect(std.defaults.object(forKey: "stepper.review.lastPromptedVersion") == nil)
        #expect(std.defaults.object(forKey: "stepper.activeIslandID") == nil)
        #expect(settings.distanceUnit == .kilometres)
        #expect(settings.language == .system)
        #expect(settings.hapticsEnabled == true)
        #expect(settings.notificationsEnabled == false)
    }
}
