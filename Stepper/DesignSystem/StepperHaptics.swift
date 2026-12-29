//
//  StepperHaptics.swift
//  Stepper
//
//  Centralized haptic feedback helper respecting `settings.haptics`.
//

import Foundation
import UIKit

@MainActor
enum StepperHaptics {
    private static let hapticsKey = "settings.haptics"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: hapticsKey) as? Bool ?? true
    }

    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
        guard isEnabled else { return }
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred()
    }

    static func notification(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        guard isEnabled else { return }
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(type)
    }

    static func selection() {
        guard isEnabled else { return }
        let generator = UISelectionFeedbackGenerator()
        generator.prepare()
        generator.selectionChanged()
    }
}

// MARK: - Compatibility Bridges

@MainActor
func triggerImpact(style: UIImpactFeedbackGenerator.FeedbackStyle = .medium) {
    StepperHaptics.impact(style)
}

@MainActor
func triggerNotification(type: UINotificationFeedbackGenerator.FeedbackType) {
    StepperHaptics.notification(type)
}
