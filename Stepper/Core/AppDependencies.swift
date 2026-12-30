//
//  AppDependencies.swift
//  Stepper
//
//  Root dependency injection container constructed once at app launch.
//  Injects core services via `@Environment`; lightweight infrastructure caches
//  (`StepperRemoteConfig.shared`, `Stepper3DAssetCache.shared`) remain shared.
//

import CoreMotion
import Foundation
import HealthKit
import Observation
import SwiftData
#if canImport(FirebaseCrashlytics)
import FirebaseCrashlytics
#endif

enum StorageStatus: Equatable {
    case persistent
    case inMemoryFallback(reason: String)
}

@MainActor
@Observable
final class AppDependencies {
    let modelContainer: ModelContainer
    let storageStatus: StorageStatus

    let settings: SettingsStore
    let userProfile: UserProfileStore
    let ecosystemSync: EcosystemSyncManager
    let firestoreSync: FirestoreSyncService
    let aiCoach: AICoachService
    let health: HealthKitManager
    let location: LocationManager
    let pedometer: PedometerService
    let liveActivity: WorkoutLiveActivityController
    let notifications: StepperNotificationManager
    let reviewPrompt: ReviewPromptManager
    let watchBridge: PhoneWatchBridge
    let recorder: WorkoutRecorder
    let account: AccountManager
    let router: AppRouter

    init(
        modelContainer: ModelContainer,
        storageStatus: StorageStatus,
        settings: SettingsStore,
        userProfile: UserProfileStore,
        ecosystemSync: EcosystemSyncManager,
        firestoreSync: FirestoreSyncService,
        aiCoach: AICoachService,
        health: HealthKitManager,
        location: LocationManager,
        pedometer: PedometerService,
        liveActivity: WorkoutLiveActivityController,
        notifications: StepperNotificationManager,
        reviewPrompt: ReviewPromptManager,
        watchBridge: PhoneWatchBridge = PhoneWatchBridge(),
        recorder: WorkoutRecorder,
        account: AccountManager,
        router: AppRouter
    ) {
        self.modelContainer = modelContainer
        self.storageStatus = storageStatus
        self.settings = settings
        self.userProfile = userProfile
        self.ecosystemSync = ecosystemSync
        self.firestoreSync = firestoreSync
        self.aiCoach = aiCoach
        self.health = health
        self.location = location
        self.pedometer = pedometer
        self.liveActivity = liveActivity
        self.notifications = notifications
        self.reviewPrompt = reviewPrompt
        self.watchBridge = watchBridge
        self.recorder = recorder
        self.account = account
        self.router = router
    }

    static func live() -> AppDependencies {
        #if DEBUG
        let debugRoute = AppRouter.debugLaunchRoute
        let debugSeed = AppRouter.debugSeedDataEnabled
        if debugRoute != nil {
            return makeDebugDependencies(seedData: debugSeed)
        }
        #endif

        // Boot Firebase before constructing services that bridge to Auth/Firestore.
        FirebaseBootstrap.configure()

        let (container, status) = makeModelContainer()

        let defaults = UserDefaults.standard
        let settings = SettingsStore(defaults: defaults)
        let userProfile = UserProfileStore(defaults: defaults)
        let ecosystemSync = EcosystemSyncManager(
            ecosystemDefaults: UserDefaults(suiteName: EcosystemSyncManager.ecosystemSuiteName),
            stepperDefaults: UserDefaults(suiteName: EcosystemSyncManager.stepperSuiteName),
            standardDefaults: defaults
        )
        let firestoreSync = FirestoreSyncService()
        let aiCoach = AICoachService()
        let healthStoreProvider = LiveHealthStoreProvider()
        let health = HealthKitManager(
            storeProvider: healthStoreProvider,
            ecosystemSync: ecosystemSync,
            userProfile: userProfile
        )
        health.modelContextProvider = { container.mainContext }
        Task.detached(priority: .utility) {
            await Stepper3DAssetCache.shared.prewarmDefaultAssets()
        }
        let location = LocationManager()
        let pedometer = PedometerService(provider: LivePedometerProvider())
        health.liveStepsProvider = { [weak pedometer] in pedometer?.liveTodaySteps ?? 0 }
        let liveActivity = WorkoutLiveActivityController()
        let notifications = StepperNotificationManager()
        let reviewPrompt = ReviewPromptManager(defaults: defaults)
        let watchBridge = PhoneWatchBridge()
        watchBridge.activate()
        ecosystemSync.onWidgetSnapshotUpdated = { [weak watchBridge] snapshot in
            watchBridge?.pushDailySnapshot(snapshot)
        }
        let recorder = WorkoutRecorder(
            locationManager: location,
            healthManager: health,
            pedometer: pedometer,
            ecosystemSync: ecosystemSync,
            cloudSync: firestoreSync,
            userProfile: userProfile,
            settings: settings,
            liveActivity: liveActivity,
            reviewPrompt: reviewPrompt,
            watchBridge: watchBridge
        )
        liveActivity.onTogglePauseRequested = { [weak recorder] in
            guard let recorder else { return }
            switch recorder.state {
            case .recording:
                recorder.pause()
            case .paused:
                recorder.resume()
            case .idle:
                break
            }
        }
        let account = AccountManager(
            defaults: defaults,
            ecosystemSync: ecosystemSync,
            cloudSync: firestoreSync,
            aiCoach: aiCoach,
            userProfile: userProfile,
            settings: settings,
            liveActivity: liveActivity,
            notifications: notifications,
            onBeforePurge: { [weak recorder] in
                guard let recorder, recorder.state != .idle else { return }
                recorder.discard(in: container.mainContext)
            }
        )
        let router = AppRouter(defaults: defaults, isSignedIn: account.isSignedIn)

        return AppDependencies(
            modelContainer: container,
            storageStatus: status,
            settings: settings,
            userProfile: userProfile,
            ecosystemSync: ecosystemSync,
            firestoreSync: firestoreSync,
            aiCoach: aiCoach,
            health: health,
            location: location,
            pedometer: pedometer,
            liveActivity: liveActivity,
            notifications: notifications,
            reviewPrompt: reviewPrompt,
            watchBridge: watchBridge,
            recorder: recorder,
            account: account,
            router: router
        )
    }

    // MARK: - SwiftData Container Setup

    private static func resolvedStoreDirectoryURL(fileManager: FileManager = .default) -> URL {
        if let groupURL = fileManager.containerURL(
            forSecurityApplicationGroupIdentifier: EcosystemSyncManager.stepperSuiteName
        ) {
            return groupURL
        }
        let appSupportBase = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let fallbackDir = appSupportBase.appendingPathComponent("StepperStore", isDirectory: true)
        try? fileManager.createDirectory(at: fallbackDir, withIntermediateDirectories: true)
        return fallbackDir
    }

    private static func makeModelContainer() -> (ModelContainer, StorageStatus) {
        let schema = Schema(versionedSchema: StepperSchemaV2.self)
        let storeDir = resolvedStoreDirectoryURL()
        let dbURL = storeDir.appendingPathComponent("StepperDatabase.sqlite")
        let config = ModelConfiguration(schema: schema, url: dbURL)

        do {
            let container = try ModelContainer(
                for: schema,
                migrationPlan: StepperMigrationPlan.self,
                configurations: [config]
            )
            return (container, .persistent)
        } catch {
            #if canImport(FirebaseCrashlytics)
            if FirebaseBootstrap.isConfigured {
                Crashlytics.crashlytics().record(error: error)
            }
            #endif
            // Fallback: open directly with V2 schema (handles stores without prior migration metadata)
            // before dropping to in-memory storage.
            do {
                let container = try ModelContainer(for: schema, configurations: [config])
                return (container, .persistent)
            } catch let fallbackError {
                #if canImport(FirebaseCrashlytics)
                if FirebaseBootstrap.isConfigured {
                    Crashlytics.crashlytics().record(error: fallbackError)
                }
                #endif
                let memoryConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
                // swiftlint:disable:next force_try
                let memoryContainer = try! ModelContainer(for: schema, configurations: [memoryConfig])
                return (memoryContainer, .inMemoryFallback(reason: fallbackError.localizedDescription))
            }
        }
    }

    #if DEBUG
    private static func makeDebugDependencies(seedData: Bool) -> AppDependencies {
        let schema = Schema(versionedSchema: StepperSchemaV2.self)
        let memoryConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        // swiftlint:disable:next force_try
        let container = try! ModelContainer(for: schema, configurations: [memoryConfig])

        let suiteName = "com.borisdev.Stepper.debugLaunch"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        defaults.removePersistentDomain(forName: suiteName)

        let settings = SettingsStore(defaults: defaults)
        let userProfile = UserProfileStore(defaults: defaults)
        let ecosystemSync = EcosystemSyncManager(
            ecosystemDefaults: nil,
            stepperDefaults: nil,
            standardDefaults: defaults
        )
        let firestoreSync = FirestoreSyncService()
        let aiCoach = AICoachService()
        let healthProvider: any HealthStoreProviding = DebugHealthStoreProvider(seeded: seedData)
        let health = HealthKitManager(
            storeProvider: healthProvider,
            ecosystemSync: ecosystemSync,
            userProfile: userProfile
        )
        let location = LocationManager()
        let pedometer = PedometerService(provider: DebugPedometerProvider(seeded: seedData))
        let liveActivity = WorkoutLiveActivityController()
        let notifications = StepperNotificationManager()
        let reviewPrompt = ReviewPromptManager(defaults: defaults)
        let watchBridge = PhoneWatchBridge()
        let recorder = WorkoutRecorder(
            locationManager: location,
            healthManager: health,
            pedometer: pedometer,
            ecosystemSync: ecosystemSync,
            cloudSync: firestoreSync,
            userProfile: userProfile,
            settings: settings,
            liveActivity: liveActivity,
            reviewPrompt: reviewPrompt,
            watchBridge: watchBridge
        )
        let account = AccountManager(
            defaults: defaults,
            ecosystemSync: ecosystemSync,
            cloudSync: firestoreSync,
            aiCoach: aiCoach,
            userProfile: userProfile,
            liveActivity: liveActivity,
            notifications: notifications
        )
        let router = AppRouter(defaults: defaults, isSignedIn: account.isSignedIn)

        if seedData {
            account.continueAsGuest()
            seedDebugWorkouts(into: container.mainContext)
        }

        return AppDependencies(
            modelContainer: container,
            storageStatus: .persistent,
            settings: settings,
            userProfile: userProfile,
            ecosystemSync: ecosystemSync,
            firestoreSync: firestoreSync,
            aiCoach: aiCoach,
            health: health,
            location: location,
            pedometer: pedometer,
            liveActivity: liveActivity,
            notifications: notifications,
            reviewPrompt: reviewPrompt,
            watchBridge: watchBridge,
            recorder: recorder,
            account: account,
            router: router
        )
    }

    private static func seedDebugWorkouts(into context: ModelContext) {
        let now = Date()
        let sampleRoute: [WorkoutLocation] = [
            WorkoutLocation(latitude: 53.9045, longitude: 27.5615, altitudeMeters: 215, horizontalAccuracy: 5, speed: 1.5, timestamp: now.addingTimeInterval(-3600)),
            WorkoutLocation(latitude: 53.9062, longitude: 27.5648, altitudeMeters: 218, horizontalAccuracy: 5, speed: 1.5, timestamp: now.addingTimeInterval(-3200)),
            WorkoutLocation(latitude: 53.9089, longitude: 27.5621, altitudeMeters: 221, horizontalAccuracy: 5, speed: 1.6, timestamp: now.addingTimeInterval(-2700)),
            WorkoutLocation(latitude: 53.9108, longitude: 27.5579, altitudeMeters: 224, horizontalAccuracy: 5, speed: 1.4, timestamp: now.addingTimeInterval(-2200))
        ]
        let walk = WorkoutSession(
            activityRaw: ActivityType.walk.rawValue,
            startedAt: now.addingTimeInterval(-3600),
            endedAt: now.addingTimeInterval(-1800),
            distanceMeters: 2_840,
            elapsedSeconds: 1_800,
            caloriesKcal: 168,
            elevationGainMeters: 19,
            avgPaceSecPerKm: 634,
            title: "Morning Park Walk"
        )
        walk.locations = sampleRoute
        let run = WorkoutSession(
            activityRaw: ActivityType.run.rawValue,
            startedAt: now.addingTimeInterval(-86_400 - 2_400),
            endedAt: now.addingTimeInterval(-86_400),
            distanceMeters: 5_120,
            elapsedSeconds: 1_620,
            caloriesKcal: 382,
            elevationGainMeters: 34,
            avgPaceSecPerKm: 316,
            title: "Tempo Run"
        )
        let hike = WorkoutSession(
            activityRaw: ActivityType.hike.rawValue,
            startedAt: now.addingTimeInterval(-259_200 - 5_400),
            endedAt: now.addingTimeInterval(-259_200),
            distanceMeters: 8_460,
            elapsedSeconds: 5_400,
            caloriesKcal: 610,
            elevationGainMeters: 185,
            avgPaceSecPerKm: 638,
            title: "Forest Loop Hike"
        )
        context.insert(walk)
        context.insert(run)
        context.insert(hike)
        try? context.save()
    }
    #endif
}

#if DEBUG
private nonisolated struct DebugHealthStoreProvider: HealthStoreProviding {
    let seeded: Bool

    func isHealthDataAvailable() -> Bool { true }

    func requestAuthorization(toShare: Set<HKSampleType>, read: Set<HKObjectType>) async throws {}

    func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus {
        seeded ? .sharingAuthorized : .notDetermined
    }

    func statisticsSum(type: HKQuantityType, unit: HKUnit, start: Date, end: Date) async -> Double? {
        guard seeded else { return nil }
        switch type.identifier {
        case HKQuantityTypeIdentifier.stepCount.rawValue:
            return 8_432
        case HKQuantityTypeIdentifier.distanceWalkingRunning.rawValue:
            return 6_280
        case HKQuantityTypeIdentifier.activeEnergyBurned.rawValue:
            return 342
        case HKQuantityTypeIdentifier.appleExerciseTime.rawValue:
            return 42
        default:
            return nil
        }
    }

    func dailyStatisticsCollection(type: HKQuantityType, unit: HKUnit, days: Int) async -> [Date: Double] {
        guard seeded else { return [:] }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let pattern: [Double] = [
            8_432, 10_640, 7_210, 11_480, 9_350, 10_120, 6_480,
            12_040, 8_910, 10_380, 5_620, 9_840, 11_110, 7_690
        ]
        var result: [Date: Double] = [:]
        for offset in 0..<days {
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { continue }
            result[day] = pattern[offset % pattern.count]
        }
        return result
    }

    func hourlyStatisticsCollection(type: HKQuantityType, unit: HKUnit, date: Date) async -> [Double] {
        guard seeded else { return Array(repeating: 0, count: 24) }
        return [
            0, 0, 0, 0, 0, 0,
            180, 640, 1_120, 480, 320, 590,
            860, 410, 290, 620, 780, 1_040,
            720, 382, 0, 0, 0, 0
        ]
    }

    func mostRecentQuantity(type: HKQuantityType, unit: HKUnit, lookbackDays: Int?) async -> Double? {
        guard seeded else { return nil }
        switch type.identifier {
        case HKQuantityTypeIdentifier.heartRate.rawValue:
            return 68
        case HKQuantityTypeIdentifier.walkingStepLength.rawValue:
            return 72.5
        case HKQuantityTypeIdentifier.walkingAsymmetryPercentage.rawValue:
            return 0.032
        case HKQuantityTypeIdentifier.bodyMass.rawValue:
            return 74.0
        default:
            return nil
        }
    }

    func lifetimeDistanceMeters() async -> Double {
        seeded ? 184_500 : 0
    }

    func hasOverlappingExternalWorkout(start: Date, end: Date, overlapThreshold: Double) async -> Bool { false }

    func saveWorkout(_ request: WorkoutSaveRequest) async -> HealthKitWriteOutcome {
        .skipped("debug")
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
        HKObserverQuery(sampleType: type, predicate: nil) { _, completion, _ in
            completion()
        }
    }

    func stopQuery(_ query: HKQuery) {}

    func enableBackgroundDelivery(type: HKObjectType, frequency: HKUpdateFrequency) async throws {}
}

private nonisolated struct DebugPedometerProvider: PedometerProviding {
    let seeded: Bool

    var isStepCountingAvailable: Bool { seeded }
    var isCadenceAvailable: Bool { seeded }
    var isFloorCountingAvailable: Bool { seeded }
    var authorizationStatus: CMAuthorizationStatus { seeded ? .authorized : .notDetermined }

    func startUpdates(from start: Date) -> AsyncStream<PedometerSample> {
        AsyncStream { continuation in
            if seeded {
                continuation.yield(
                    PedometerSample(
                        steps: 8_432,
                        distanceMeters: 6_280,
                        currentCadence: 1.9,
                        floorsAscended: 9,
                        timestamp: Date()
                    )
                )
            }
            continuation.finish()
        }
    }

    func stopUpdates() {}
}
#endif
