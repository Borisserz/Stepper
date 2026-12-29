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
        TypeDisplayRepresentation(name: "Workout Type")
    }

    static var caseDisplayRepresentations: [StepperWorkoutIntentOption: DisplayRepresentation] {
        [
            .walk: DisplayRepresentation(title: "Walk", image: .init(systemName: "figure.walk")),
            .run: DisplayRepresentation(title: "Run", image: .init(systemName: "figure.run")),
            .hike: DisplayRepresentation(title: "Hike", image: .init(systemName: "figure.hiking")),
            .ride: DisplayRepresentation(title: "Ride", image: .init(systemName: "bicycle"))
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
    static var title: LocalizedStringResource { "Start Walk in Stepper" }
    static var description: IntentDescription {
        IntentDescription("Opens Stepper and starts a live GPS workout.")
    }
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "Activity", default: .walk)
    var activity: StepperWorkoutIntentOption

    init() {
        self.activity = .walk
    }

    init(activity: StepperWorkoutIntentOption) {
        self.activity = activity
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        StepperIntentBridge.enqueueDeepLink(.startWorkout(activity.workoutKind))
        return .result(dialog: "Starting your \(activity.rawValue) in Stepper.")
    }
}

// MARK: - Today's Steps Siri Query Intent

nonisolated struct GetTodayStepsIntent: AppIntent {
    static var title: LocalizedStringResource { "Get Today's Steps" }
    static var description: IntentDescription {
        IntentDescription("Checks your current step count and daily goal progress from Stepper.")
    }
    static var openAppWhenRun: Bool { false }

    init() {}

    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        guard let snapshot = StepperWidgetSnapshot.load() else {
            return .result(
                value: 0,
                dialog: "Open Stepper once to sync your daily steps."
            )
        }

        let stepsText = snapshot.todaySteps.formatted(.number.grouping(.automatic))
        let goalText = snapshot.stepGoal.formatted(.number.grouping(.automatic))
        let pct = snapshot.completionPercent
        return .result(
            value: snapshot.todaySteps,
            dialog: "You have \(stepsText) steps today — \(pct)% of your \(goalText) step goal."
        )
    }
}

// MARK: - Live Activity Interactive Pause / Resume Intent

nonisolated struct TogglePauseWorkoutIntent: LiveActivityIntent {
    static var title: LocalizedStringResource { "Pause or Resume Workout" }
    static var description: IntentDescription {
        IntentDescription("Pauses or resumes your active Stepper GPS workout from the Lock Screen or Dynamic Island.")
    }
    static var openAppWhenRun: Bool { false }

    init() {}

    func perform() async throws -> some IntentResult {
        await MainActor.run {
            NotificationCenter.default.post(name: StepperIntentBridge.togglePauseNotification, object: nil)
        }
        return .result()
    }
}

// MARK: - Control Center Launch Intent

struct StartWorkoutControlIntent: AppIntent {
    static var title: LocalizedStringResource { "Start GPS Workout" }
    static var description: IntentDescription {
        IntentDescription("Launches Stepper and begins recording a GPS workout.")
    }
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "Activity", default: .walk)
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
            shortTitle: "Start Walk",
            systemImageName: "figure.walk"
        )
        AppShortcut(
            intent: GetTodayStepsIntent(),
            phrases: [
                "Check my steps in \(.applicationName)",
                "How many steps today in \(.applicationName)",
                "Show today's steps in \(.applicationName)"
            ],
            shortTitle: "Today's Steps",
            systemImageName: "shoeprints.fill"
        )
    }
}
