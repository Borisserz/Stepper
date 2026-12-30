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
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif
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

    @Test("StepperRemoteConfig uses namespaced stepper_* keys and enforces exact Cloud Functions host allowlist")
    func remoteConfigHostAllowlist() {
        #expect(StepperRemoteConfig.Keys.aiCoachEnabled == "stepper_ai_coach_enabled")
        #expect(StepperRemoteConfig.Keys.aiDailyLimit == "stepper_ai_daily_limit")
        #expect(StepperRemoteConfig.Keys.aiProxyURL == "stepper_ai_proxy_url")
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

        let isolatedCenter = NotificationCenter()
        let pedoProvider = ControllablePedometer()
        let pedometer = PedometerService(provider: pedoProvider, notificationCenter: isolatedCenter)
        let profile = UserProfileStore(defaults: std.defaults)
        let health = HealthKitManager(storeProvider: StubHealthStore(), userProfile: profile, notificationCenter: isolatedCenter)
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

    @Test("EcosystemSyncManager.recomputeStepperDailyWorkouts creates baseline when workouts exist and skips empty days")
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
        let manager = EcosystemSyncManager(
            ecosystemDefaults: eco.defaults,
            stepperDefaults: own.defaults,
            standardDefaults: std.defaults
        )

        // With no prior snapshot and zero workouts, recompute must NOT write a bogus `steps: 0` entry.
        manager.recomputeStepperDailyWorkouts(for: today, in: context)
        #expect(manager.readStepperActivityPayload(for: today) == nil)

        // Once a completed workout exists (e.g. HealthKit denied), recompute creates a baseline payload.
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

        manager.recomputeStepperDailyWorkouts(for: today, in: context)
        let baseline = try #require(manager.readStepperActivityPayload(for: today))
        #expect(baseline.steps == 0)
        #expect(baseline.stepperWorkoutCount == 1)
        #expect(baseline.stepperWorkoutCalories == 28)
        #expect(baseline.stepperWorkoutIDs == [session.id.uuidString])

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

    @Test("LocalizedUnits resolves AppLanguage rawValues and formats RU distance with comma separator")
    func localizedUnitsAppLanguageAndCommaDecimal() {
        let std = makeIsolatedDefaults("locale-fix")
        defer { std.defaults.removePersistentDomain(forName: std.suite) }

        let settings = SettingsStore(defaults: std.defaults)
        settings.language = .russian
        let ruLocale = LocalizedUnits.resolvedAppLocale(defaults: std.defaults)
        #expect(LocalizedUnits.isRussian(ruLocale))
        #expect(DistanceUnit.kilometres.format(meters: 6_280, locale: ruLocale) == "6,28")
        #expect(LocalizedUnits.distance(meters: 6_280, unit: .kilometres, locale: ruLocale) == "6,28 км")

        settings.language = .english
        let enLocale = LocalizedUnits.resolvedAppLocale(defaults: std.defaults)
        #expect(!LocalizedUnits.isRussian(enLocale))
        #expect(DistanceUnit.kilometres.format(meters: 6_280, locale: enLocale) == "6.28")
        #expect(LocalizedUnits.distance(meters: 6_280, unit: .kilometres, locale: enLocale) == "6.28 km")
    }

    @Test("WorkoutRecorder banks pre-midnight pedometer delta across midnight rollover")
    func midnightWorkoutPedometerBanking() async {
        let std = makeIsolatedDefaults("midnight-bank")
        defer { std.defaults.removePersistentDomain(forName: std.suite) }

        let isolatedCenter = NotificationCenter()
        let pedoProvider = ControllablePedometer()
        let pedometer = PedometerService(provider: pedoProvider, notificationCenter: isolatedCenter)
        let profile = UserProfileStore(defaults: std.defaults)
        let health = HealthKitManager(storeProvider: StubHealthStore(), userProfile: profile, notificationCenter: isolatedCenter)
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

        recorder.start(activity: .walk)
        for _ in 0..<200 {
            if pedoProvider.hasContinuation { break }
            try? await Task.sleep(for: .milliseconds(10))
        }
        pedoProvider.emit(steps: 5_000)
        for _ in 0..<200 {
            if pedometer.liveTodaySteps == 5_000 { break }
            try? await Task.sleep(for: .milliseconds(10))
        }
        await Task.yield()
        recorder.capturePedometerBaselineIfNeeded()

        pedoProvider.emit(steps: 5_120)
        for _ in 0..<200 {
            if pedometer.liveTodaySteps == 5_120 { break }
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(recorder.currentWorkoutStepsDelta == 120)

        isolatedCenter.post(name: .NSCalendarDayChanged, object: nil)
        for _ in 0..<200 {
            if pedometer.liveTodaySteps == 0 && pedoProvider.hasContinuation { break }
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(recorder.currentWorkoutStepsDelta == 120)

        pedoProvider.emit(steps: 35)
        for _ in 0..<200 {
            if pedometer.liveTodaySteps == 35 { break }
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(recorder.currentWorkoutStepsDelta == 155)

        recorder.discard()
        pedometer.stopLiveUpdates()
    }

    @Test("EcosystemSyncManager diff-gates and throttles WidgetKit reloads while invoking Watch callback")
    func widgetReloadDiffGatingAndWatchCallback() {
        let eco = makeIsolatedDefaults("eco-gate")
        let own = makeIsolatedDefaults("own-gate")
        let std = makeIsolatedDefaults("std-gate")
        defer {
            eco.defaults.removePersistentDomain(forName: eco.suite)
            own.defaults.removePersistentDomain(forName: own.suite)
            std.defaults.removePersistentDomain(forName: std.suite)
        }

        var watchPushes: [StepperWidgetSnapshot] = []
        let manager = EcosystemSyncManager(
            ecosystemDefaults: eco.defaults,
            stepperDefaults: own.defaults,
            standardDefaults: std.defaults,
            minWidgetReloadInterval: 300
        )
        manager.onWidgetSnapshotUpdated = { snapshot in
            watchPushes.append(snapshot)
        }

        let today = Date()
        manager.publishDailySnapshot(
            for: today,
            steps: 1_000,
            stepGoal: 10_000,
            distanceMeters: 750,
            activeCaloriesBurned: 45,
            streakDays: 2
        )
        #expect(manager.widgetReloadCount == 1)
        #expect(watchPushes.count == 1)

        // Identical snapshot -> skipped widget reload.
        manager.publishDailySnapshot(
            for: today,
            steps: 1_000,
            stepGoal: 10_000,
            distanceMeters: 750,
            activeCaloriesBurned: 45,
            streakDays: 2
        )
        #expect(manager.widgetReloadCount == 1)

        // Minor step delta within throttle window -> throttled.
        manager.publishDailySnapshot(
            for: today,
            steps: 1_010,
            stepGoal: 10_000,
            distanceMeters: 760,
            activeCaloriesBurned: 46,
            streakDays: 2
        )
        #expect(manager.widgetReloadCount == 1)
        #expect(watchPushes.last?.todaySteps == 1_010)

        // Goal change bypasses throttle immediately.
        manager.publishDailySnapshot(
            for: today,
            steps: 1_010,
            stepGoal: 8_000,
            distanceMeters: 760,
            activeCaloriesBurned: 46,
            streakDays: 2
        )
        #expect(manager.widgetReloadCount == 2)
    }

    @Test("AccountManager invokes pre-purge hook and surfaces partial deletion retry state")
    func accountManagerPrePurgeAndPartialDeletionRetry() async {
        struct MockError: Error {}

        let std = makeIsolatedDefaults("account-partial")
        defer { std.defaults.removePersistentDomain(forName: std.suite) }

        var events: [String] = []
        var failDeleteAuthOnce = true
        let manager = AccountManager(
            defaults: std.defaults,
            keychain: KeychainStore(service: std.suite, backing: EmptyKeychainBacking()),
            cloudDeletionActions: .init(
                requiresCloudDelete: { true },
                hasRecentLogin: { true },
                deleteCloudData: { events.append("cloudDelete") },
                revokeAppleToken: { _ in events.append("revoke") },
                deleteAuthUser: {
                    events.append("deleteAuth")
                    if failDeleteAuthOnce {
                        failDeleteAuthOnce = false
                        throw MockError()
                    }
                },
                isRequiresRecentLoginError: { _ in false }
            ),
            onBeforePurge: { events.append("beforePurge") }
        )
        manager.setAppleAuthorizationCodeForTesting("code-xyz")

        // First attempt: cloudDelete + revoke succeed, deleteAuth fails -> retry finalization state set.
        let first = await manager.deleteAccount()
        #expect(first == false)
        #expect(manager.needsDeletionFinalization == true)
        #expect(manager.hasCachedAppleAuthorizationCode == false)
        #expect(manager.lastError != nil)
        #expect(events == ["cloudDelete", "revoke", "deleteAuth"])

        // Retry finalization skips already-completed cloudDelete/revoke and calls beforePurge before completion.
        let second = await manager.deleteAccount()
        #expect(second == true)
        #expect(manager.needsDeletionFinalization == false)
        #expect(events == ["cloudDelete", "revoke", "deleteAuth", "deleteAuth", "beforePurge"])
    }

    @Test("AccountManager.requiresAppleSignInForCloud handles signed-out, guest, and apple snapshots")
    func accountManagerRequiresAppleSignInForCloud() throws {
        final class MemoryKeychainBacking: KeychainBacking, @unchecked Sendable {
            private var storage: [String: Data] = [:]
            func add(_ query: [String: Any]) -> OSStatus {
                guard let key = query[kSecAttrAccount as String] as? String,
                      let data = query[kSecValueData as String] as? Data else {
                    return errSecParam
                }
                storage[key] = data
                return errSecSuccess
            }
            func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
                guard let key = query[kSecAttrAccount as String] as? String,
                      let data = attributes[kSecValueData as String] as? Data else {
                    return errSecParam
                }
                storage[key] = data
                return errSecSuccess
            }
            func copyMatching(_ query: [String: Any]) -> (OSStatus, Data?) {
                guard let key = query[kSecAttrAccount as String] as? String,
                      let data = storage[key] else {
                    return (errSecItemNotFound, nil)
                }
                return (errSecSuccess, data)
            }
            func delete(_ query: [String: Any]) -> OSStatus {
                guard let key = query[kSecAttrAccount as String] as? String else { return errSecParam }
                return storage.removeValue(forKey: key) != nil ? errSecSuccess : errSecItemNotFound
            }
        }

        let std = makeIsolatedDefaults("account-cloud-gate")
        defer { std.defaults.removePersistentDomain(forName: std.suite) }

        let keychain = KeychainStore(service: std.suite, backing: MemoryKeychainBacking())
        let signedOut = AccountManager(defaults: std.defaults, keychain: keychain)
        #expect(signedOut.requiresAppleSignInForCloud == true)

        signedOut.continueAsGuest()
        #expect(signedOut.isGuest == true)
        #expect(signedOut.requiresAppleSignInForCloud == true)

        let appleSnapshot = AccountSnapshot(
            userID: "apple-user-1",
            displayName: "Boris",
            email: nil,
            method: .apple,
            signedInAt: Date()
        )
        try keychain.saveCodable(appleSnapshot, forKey: "com.borisdev.Stepper.account")
        let appleManager = AccountManager(defaults: std.defaults, keychain: keychain)
        #expect(appleManager.account?.method == .apple)
        // When Firebase is unconfigured in unit tests, Apple snapshot unlocks cloud.
        // When Firebase IS configured without an active FirebaseAuth session, it locks cloud.
        let expected = FirebaseBootstrap.isConfigured && !FirebaseAuthBridge.hasActiveFirebaseUser
        #expect(appleManager.requiresAppleSignInForCloud == expected)
    }

    @Test("AICoachService cancelActiveRequest stops streaming while preserving text, and clears expired quota")
    func aiCoachCancelAndExpiredQuota() {
        let std = makeIsolatedDefaults("ai-coach-cancel-quota")
        defer { std.defaults.removePersistentDomain(forName: std.suite) }

        let coach = AICoachService(defaults: std.defaults)
        coach.seedStreamingTurnForTesting(text: "Keep walking steadily")
        #expect(coach.isThinking == true)
        #expect(coach.isStreaming == true)
        #expect(coach.transcript.last?.isStreaming == true)

        coach.cancelActiveRequest()
        #expect(coach.isThinking == false)
        #expect(coach.isStreaming == false)
        #expect(coach.transcript.last?.isStreaming == false)
        #expect(coach.transcript.last?.text == "Keep walking steadily")

        let now = Date()
        coach.setQuotaLimitForTesting(QuotaLimitInfo(dailyLimit: 20, resetAt: now.addingTimeInterval(3_600)))
        coach.clearExpiredQuotaIfNeeded(now: now)
        #expect(coach.quotaLimitReached != nil)

        coach.setQuotaLimitForTesting(QuotaLimitInfo(dailyLimit: 20, resetAt: now.addingTimeInterval(-60)))
        coach.clearExpiredQuotaIfNeeded(now: now)
        #expect(coach.quotaLimitReached == nil)
    }

    @Test("CoachContextSnapshot formats recent workout distance in miles or kilometres")
    func coachContextSnapshotDistanceUnit() {
        let workout = CoachContextSnapshot.WorkoutSummary(
            activityRaw: "walk",
            distanceMeters: 1_609.344,
            elapsedSeconds: 1_200,
            startedAt: Date(timeIntervalSince1970: 1_767_000_000)
        )
        let metric = CoachContextSnapshot(
            todaySteps: 5_000,
            dailyStepGoal: 10_000,
            sevenDayAverageSteps: 7_200,
            streakDays: 3,
            recentWorkouts: [workout],
            distanceUnit: .kilometres
        )
        let imperial = CoachContextSnapshot(
            todaySteps: 5_000,
            dailyStepGoal: 10_000,
            sevenDayAverageSteps: 7_200,
            streakDays: 3,
            recentWorkouts: [workout],
            distanceUnit: .miles
        )

        #expect(metric.formattedSummary(localeCode: "en")?.contains("1.61km") == true)
        #expect(imperial.formattedSummary(localeCode: "en")?.contains("1.00mi") == true)
    }

    @Test("Wave H localization keys exist in both EN and RU")
    func waveHLocalizationKeysPresent() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Stepper/Localizable.xcstrings")
        let data = try Data(contentsOf: url)
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(root["strings"] as? [String: Any])

        let requiredKeys = [
            "onboarding.guest.message",
            "onboarding.guest.bullet.noCloud",
            "profile.delete.guest.confirm.title",
            "profile.delete.guest.confirm.action",
            "profile.delete.guest.confirm.message",
            "ai.coach.stop.accessibility",
            "ai.coach.mic.speechUnavailable",
            "walk.action.returnToWorkout",
            "onboarding.activity.goalBadge %@",
            "workout.record.savedLocalHealthFailed %@"
        ]
        for key in requiredKeys {
            let entry = try #require(strings[key] as? [String: Any], "Missing key: \(key)")
            let locs = try #require(entry["localizations"] as? [String: Any], "Missing localizations: \(key)")
            let en = (locs["en"] as? [String: Any])?["stringUnit"] as? [String: Any]
            let ru = (locs["ru"] as? [String: Any])?["stringUnit"] as? [String: Any]
            #expect((en?["value"] as? String)?.isEmpty == false, "Empty EN for \(key)")
            #expect((ru?["value"] as? String)?.isEmpty == false, "Empty RU for \(key)")
        }
    }

    @Test("FirestoreSyncService normalizes Run/Hike/Ride lowercase on encode, decodes case-insensitively and integer numbers, and rejects invalid IDs")
    func firestoreActivityCaseIntegerAndIDValidation() throws {
        let baseDate = Date(timeIntervalSince1970: 1_760_000_000)

        for activity in ActivityType.allCases {
            #expect(ActivityType(firestoreRaw: activity.rawValue) == activity)
            #expect(ActivityType(firestoreRaw: activity.rawValue.lowercased()) == activity)
            #expect(FirestoreSyncService.normalizedFirestoreActivityRaw(from: activity.rawValue) == activity.rawValue.lowercased())
            #expect(FirestoreSyncService.canonicalLocalActivityRaw(from: activity.rawValue.lowercased()) == activity.rawValue)

            #if canImport(FirebaseFirestore)
            let dto = WorkoutSessionDTO(
                id: UUID(),
                activityRaw: activity.rawValue,
                startedAt: baseDate,
                endedAt: baseDate.addingTimeInterval(1800),
                distanceMeters: 5000,
                elapsedSeconds: 1800,
                caloriesKcal: 350,
                elevationGainMeters: 42,
                title: "\(activity.rawValue) Test"
            )
            let encoded = FirestoreSyncService.encode(dto: dto)
            #expect(encoded["activityRaw"] as? String == activity.rawValue.lowercased())
            let decoded = try #require(FirestoreSyncService.decode(documentID: dto.id.uuidString, data: encoded))
            #expect(decoded.activityRaw == activity.rawValue)
            #expect(decoded.id == dto.id)
            #endif
        }

        #if canImport(FirebaseFirestore)
        let validID = UUID().uuidString
        let intData: [String: Any] = [
            "activityRaw": "ride",
            "startedAt": Timestamp(date: baseDate),
            "endedAt": Timestamp(date: baseDate.addingTimeInterval(1200)),
            "distanceMeters": 10_000,
            "elapsedSeconds": 1_200,
            "caloriesKcal": 420,
            "elevationGainMeters": 55,
            "avgPaceSecPerKm": 120,
            "title": "Integer Ride"
        ]
        let intDecoded = try #require(FirestoreSyncService.decode(documentID: validID, data: intData))
        #expect(intDecoded.activityRaw == ActivityType.ride.rawValue)
        #expect(intDecoded.distanceMeters == 10_000)
        #expect(intDecoded.elapsedSeconds == 1_200)
        #expect(intDecoded.caloriesKcal == 420)
        #expect(intDecoded.elevationGainMeters == 55)
        #expect(intDecoded.avgPaceSecPerKm == 120)

        #expect(FirestoreSyncService.doubleValue(for: "flag", in: ["flag": true]) == nil)
        #expect(FirestoreSyncService.decode(documentID: "not-a-valid-uuid", data: intData) == nil)
        #endif
    }

    @Test("PedometerService rapid restart ignores stale stream token and keeps new updates live")
    func pedometerRapidRestartTokenIsolation() async throws {
        let pedometer = ControllablePedometer()
        let service = PedometerService(provider: pedometer)
        service.startLiveUpdates()
        await Task.yield()
        pedometer.emit(steps: 100)
        try await Task.sleep(for: .milliseconds(30))
        #expect(service.liveTodaySteps == 100)

        service.startLiveUpdates()
        await Task.yield()
        pedometer.emit(steps: 250)
        try await Task.sleep(for: .milliseconds(30))
        #expect(service.isActive)
        #expect(service.liveTodaySteps == 250)
        service.stopLiveUpdates()
        #expect(!service.isActive)
    }
}
