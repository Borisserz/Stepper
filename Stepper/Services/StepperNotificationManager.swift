//
//  StepperNotificationManager.swift
//  Stepper
//
//  Respectful opt-in local notifications for evening daily step goal nudges and
//  streak-at-risk reminders. Permission is requested ONLY when the user toggles
//  notifications on. Zero trial or promotional notifications.
//

import Foundation
import Observation
import UserNotifications

@MainActor
@Observable
final class StepperNotificationManager {
    nonisolated static let eveningGoalIdentifier = "com.borisdev.Stepper.notification.eveningGoal"
    nonisolated static let streakRiskIdentifier = "com.borisdev.Stepper.notification.streakRisk"

    private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    var lastError: String?

    @ObservationIgnored private let center: UNUserNotificationCenter

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    var isSystemDenied: Bool {
        authorizationStatus == .denied
    }

    func refreshAuthorizationStatus() async {
        let settings = await center.notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }

    /// Invoked directly from the user's Notifications toggle in Profile.
    /// Requests system notification permission strictly on explicit opt-in.
    func setEnabled(
        _ enabled: Bool,
        settings: SettingsStore,
        currentSteps: Int,
        stepGoal: Int,
        streakDays: Int
    ) async {
        lastError = nil

        guard enabled else {
            settings.notificationsEnabled = false
            cancelAllReminders()
            return
        }

        await refreshAuthorizationStatus()

        switch authorizationStatus {
        case .notDetermined:
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound])
                await refreshAuthorizationStatus()
                settings.notificationsEnabled = granted
                if granted {
                    await rescheduleReminders(
                        isEnabled: true,
                        currentSteps: currentSteps,
                        stepGoal: stepGoal,
                        streakDays: streakDays
                    )
                } else {
                    cancelAllReminders()
                }
            } catch {
                settings.notificationsEnabled = false
                lastError = error.localizedDescription
            }

        case .authorized, .provisional, .ephemeral:
            settings.notificationsEnabled = true
            await rescheduleReminders(
                isEnabled: true,
                currentSteps: currentSteps,
                stepGoal: stepGoal,
                streakDays: streakDays
            )

        case .denied:
            settings.notificationsEnabled = false
            cancelAllReminders()

        @unknown default:
            settings.notificationsEnabled = false
            cancelAllReminders()
        }
    }

    /// Recomputes today's smart evening goal nudge (19:30) and streak-at-risk reminder (21:00).
    /// Skips today if the daily step goal is already completed, scheduling tomorrow's check-in instead.
    func rescheduleReminders(
        isEnabled: Bool,
        currentSteps: Int,
        stepGoal: Int,
        streakDays: Int,
        now: Date = Date()
    ) async {
        cancelAllReminders()
        guard isEnabled else { return }

        await refreshAuthorizationStatus()
        guard authorizationStatus == .authorized
            || authorizationStatus == .provisional
            || authorizationStatus == .ephemeral else {
            return
        }

        let remaining = max(0, stepGoal - currentSteps)
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: now)

        let locale = LocalizedUnits.resolvedAppLocale()

        if remaining > 0 {
            if let eveningFire = dateAt(hour: 19, minute: 30, on: todayStart, calendar: cal),
               eveningFire > now {
                let title = LocalizedUnits.localized(
                    "notification.eveningGoal.title",
                    locale: locale,
                    defaultValue: "Almost at your step goal"
                )
                let body = LocalizedUnits.localizedFormat(
                    "notification.eveningGoal.body %lld",
                    locale: locale,
                    arguments: [Int64(remaining)]
                )
                await scheduleOneShot(
                    id: Self.eveningGoalIdentifier,
                    title: title,
                    body: body,
                    fireDate: eveningFire,
                    calendar: cal
                )
            }

            if streakDays >= 2,
               let streakFire = dateAt(hour: 21, minute: 0, on: todayStart, calendar: cal),
               streakFire > now {
                let title = LocalizedUnits.localized(
                    "notification.streakRisk.title",
                    locale: locale,
                    defaultValue: "Keep your streak alive"
                )
                let body = LocalizedUnits.localizedFormat(
                    "notification.streakRisk.body %lld %lld",
                    locale: locale,
                    arguments: [Int64(streakDays), Int64(remaining)]
                )
                await scheduleOneShot(
                    id: Self.streakRiskIdentifier,
                    title: title,
                    body: body,
                    fireDate: streakFire,
                    calendar: cal
                )
            }
        } else if let tomorrow = cal.date(byAdding: .day, value: 1, to: todayStart),
                  let tomorrowEvening = dateAt(hour: 19, minute: 30, on: tomorrow, calendar: cal) {
            let title = LocalizedUnits.localized(
                "notification.tomorrowCheckIn.title",
                locale: locale,
                defaultValue: "Evening step check-in"
            )
            let body = LocalizedUnits.localized(
                "notification.tomorrowCheckIn.body",
                locale: locale,
                defaultValue: "See how close you are to today's step goal in Stepper."
            )
            await scheduleOneShot(
                id: Self.eveningGoalIdentifier,
                title: title,
                body: body,
                fireDate: tomorrowEvening,
                calendar: cal
            )
        }
    }

    func cancelAllReminders() {
        center.removePendingNotificationRequests(withIdentifiers: [
            Self.eveningGoalIdentifier,
            Self.streakRiskIdentifier
        ])
    }

    // MARK: - Helpers

    private func dateAt(hour: Int, minute: Int, on dayStart: Date, calendar: Calendar) -> Date? {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: dayStart)
    }

    private func scheduleOneShot(
        id: String,
        title: String,
        body: String,
        fireDate: Date,
        calendar: Calendar
    ) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)

        do {
            try await center.add(request)
        } catch {
            lastError = error.localizedDescription
        }
    }
}
