//
//  AppDependencies.swift
//  Stepper
//
//  Root dependency injection container constructed once at app launch.
//  Eliminates all service singletons (`.shared`) across the app.
//

import Foundation
import Observation
import SwiftData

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
        let location = LocationManager()
        let pedometer = PedometerService(provider: LivePedometerProvider())
        let liveActivity = WorkoutLiveActivityController()
        let notifications = StepperNotificationManager()
        let reviewPrompt = ReviewPromptManager(defaults: defaults)
        let watchBridge = PhoneWatchBridge()
        watchBridge.activate()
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
            liveActivity: liveActivity,
            notifications: notifications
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
            // Fallback: open directly with V2 schema (handles stores without prior migration metadata)
            // before dropping to in-memory storage.
            do {
                let container = try ModelContainer(for: schema, configurations: [config])
                return (container, .persistent)
            } catch let fallbackError {
                let memoryConfig = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
                // swiftlint:disable:next force_try
                let memoryContainer = try! ModelContainer(for: schema, configurations: [memoryConfig])
                return (memoryContainer, .inMemoryFallback(reason: fallbackError.localizedDescription))
            }
        }
    }
}
