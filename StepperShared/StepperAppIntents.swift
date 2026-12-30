//
//  StepperAppIntents.swift
//  StepperShared
//
//  AppIntents, Control Center actions, Live Activity interactive pause/resume intent,
//  and Siri AppShortcuts shared across `Stepper` and `StepperWidgetsExtension`.
//

import AppIntents
import Foundation

nonisolated enum StepperWorkoutIntentOption: String, AppEnum, Sendable {
    case walk
    case run
    case hike
    case ride

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(
            name: LocalizedStringResource("intent.workoutType.name", defaultValue: "Workout Type")
        )
    }

    static var caseDisplayRepresentations: [StepperWorkoutIntentOption: DisplayRepresentation] {
        [
            .walk: DisplayRepresentation(
                title: LocalizedStringResource("intent.workoutType.walk", defaultValue: "Walk"),
                image: .init(systemName: "figure.walk")
            ),
            .run: DisplayRepresentation(
                title: LocalizedStringResource("intent.workoutType.run", defaultValue: "Run"),
                image: .init(systemName: "figure.run")
            ),
            .hike: DisplayRepresentation(
                title: LocalizedStringResource("intent.workoutType.hike", defaultValue: "Hike"),
                image: .init(systemName: "figure.hiking")
            ),
            .ride: DisplayRepresentation(
                title: LocalizedStringResource("intent.workoutType.ride", defaultValue: "Ride"),
                image: .init(systemName: "bicycle")
            )
        ]
    }

    var workoutKind: StepperWorkoutKind {
        switch self {
        case .walk: return .walk
        case .run: return .run
        case .hike: return .hike
        case .ride: return .ride
        }
    }
}

/// Lightweight cross-target bridge delivering intent actions to the active Stepper host app.
nonisolated enum StepperIntentBridge {
    static let togglePauseNotification = Notification.Name("com.borisdev.Stepper.intent.togglePause")
    static let deepLinkNotification = Notification.Name("com.borisdev.Stepper.intent.deepLink")

    static func enqueueDeepLink(
        _ link: StepperDeepLink,
        defaults: UserDefaults? = UserDefaults(suiteName: StepperSharedConstants.stepperSuiteName)
    ) {
        defaults?.set(link.url.absoluteString, forKey: StepperSharedConstants.pendingDeepLinkKey)
        Task { @MainActor in
            NotificationCenter.default.post(name: deepLinkNotification, object: link.url)
        }
    }

    static func consumePendingDeepLink(
        defaults: UserDefaults? = UserDefaults(suiteName: StepperSharedConstants.stepperSuiteName)
    ) -> StepperDeepLink? {
        guard let raw = defaults?.string(forKey: StepperSharedConstants.pendingDeepLinkKey),
              let url = URL(string: raw),
              let link = StepperDeepLink(url: url) else {
            return nil
        }
        defaults?.removeObject(forKey: StepperSharedConstants.pendingDeepLinkKey)
        return link
    }
}

// MARK: - Start Walk / Workout Siri & Shortcuts Intent

struct StartWalkIntent: AppIntent {
    static var title: LocalizedStringResource {
        LocalizedStringResource("intent.startWalk.title", defaultValue: "Start Walk in Stepper")
    }
    static var description: IntentDescription {
        IntentDescription(
            LocalizedStringResource(
                "intent.startWalk.description",
                defaultValue: "Opens Stepper and starts a live GPS workout."
            )
        )
    }
    static var openAppWhenRun: Bool { true }

    @Parameter(
        title: LocalizedStringResource("intent.param.activity", defaultValue: "Activity"),
        default: .walk
    )
    var activity: StepperWorkoutIntentOption

    init() {
        self.activity = .walk
    }

    init(activity: StepperWorkoutIntentOption) {
        self.activity = activity
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        StepperIntentBridge.enqueueDeepLink(.startWorkout(activity.workoutKind))
        let spoken = StepperSharedUnits.startWorkoutDialog(activityRaw: activity.rawValue)
        return .result(dialog: IntentDialog(stringLiteral: spoken))
    }
}

// MARK: - Today's Steps Siri Query Intent

nonisolated struct GetTodayStepsIntent: AppIntent {
    static var title: LocalizedStringResource {
        LocalizedStringResource("intent.getTodaySteps.title", defaultValue: "Get Today's Steps")
    }
    static var description: IntentDescription {
        IntentDescription(
            LocalizedStringResource(
                "intent.getTodaySteps.description",
                defaultValue: "Checks your current step count and daily goal progress from Stepper."
            )
        )
    }
    static var openAppWhenRun: Bool { false }

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        guard let snapshot = StepperWidgetSnapshot.load() else {
            return .result(
                value: 0,
                dialog: IntentDialog(stringLiteral: StepperSharedUnits.syncStepsPromptDialog())
            )
        }

        let spoken = StepperSharedUnits.todayStepsDialog(
            steps: snapshot.todaySteps,
            goal: snapshot.stepGoal,
            completionPercent: snapshot.completionPercent
        )
        return .result(
            value: snapshot.todaySteps,
            dialog: IntentDialog(stringLiteral: spoken)
        )
    }
}

// MARK: - Live Activity Interactive Pause / Resume Intent

#if !os(watchOS)
nonisolated struct TogglePauseWorkoutIntent: LiveActivityIntent {
    static var title: LocalizedStringResource {
        LocalizedStringResource("intent.togglePause.title", defaultValue: "Pause or Resume Workout")
    }
    static var description: IntentDescription {
        IntentDescription(
            LocalizedStringResource(
                "intent.togglePause.description",
                defaultValue: "Pauses or resumes your active Stepper GPS workout from the Lock Screen or Dynamic Island."
            )
        )
    }
    static var openAppWhenRun: Bool { false }

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            NotificationCenter.default.post(name: StepperIntentBridge.togglePauseNotification, object: nil)
        }
        return .result()
    }
}
#endif

// MARK: - Control Center Launch Intent

struct StartWorkoutControlIntent: AppIntent {
    static var title: LocalizedStringResource {
        LocalizedStringResource("intent.startWorkoutControl.title", defaultValue: "Start GPS Workout")
    }
    static var description: IntentDescription {
        IntentDescription(
            LocalizedStringResource(
                "intent.startWorkoutControl.description",
                defaultValue: "Launches Stepper and begins recording a GPS workout."
            )
        )
    }
    static var openAppWhenRun: Bool { true }

    @Parameter(
        title: LocalizedStringResource("intent.param.activity", defaultValue: "Activity"),
        default: .walk
    )
    var activity: StepperWorkoutIntentOption

    init() {
        self.activity = .walk
    }

    init(activity: StepperWorkoutIntentOption) {
        self.activity = activity
    }

    func perform() async throws -> some IntentResult {
        StepperIntentBridge.enqueueDeepLink(.startWorkout(activity.workoutKind))
        return .result()
    }
}

// MARK: - App Shortcuts Provider (Siri & Action Button)

nonisolated struct StepperAppShortcuts: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor { .orange }

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartWalkIntent(),
            phrases: [
                "Start a walk in \(.applicationName)",
                "Start walking in \(.applicationName)",
                "Track a walk with \(.applicationName)"
            ],
            shortTitle: LocalizedStringResource("intent.shortcut.startWalk.shortTitle", defaultValue: "Start Walk"),
            systemImageName: "figure.walk"
        )
        AppShortcut(
            intent: GetTodayStepsIntent(),
            phrases: [
                "Check my steps in \(.applicationName)",
                "How many steps today in \(.applicationName)",
                "Show today's steps in \(.applicationName)"
            ],
            shortTitle: LocalizedStringResource("intent.shortcut.todaySteps.shortTitle", defaultValue: "Today's Steps"),
            systemImageName: "shoeprints.fill"
        )
    }
}
