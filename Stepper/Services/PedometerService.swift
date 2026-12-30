//
//  PedometerService.swift
//  Stepper
//
//  Observable CoreMotion CMPedometer live stream for instant foreground step count,
//  cadence, and floors ascended, with automatic midnight rollover.
//

import CoreMotion
import Foundation
import Observation

@MainActor
@Observable
final class PedometerService {
    private(set) var liveTodaySteps: Int = 0
    private(set) var currentCadence: Double?
    private(set) var floorsAscended: Int?
    private(set) var isActive: Bool = false

    @ObservationIgnored var onBeforeDayChangeReset: (() -> Void)?

    @ObservationIgnored private let provider: any PedometerProviding
    @ObservationIgnored private let notificationCenter: NotificationCenter
    @ObservationIgnored private var streamTask: Task<Void, Never>?
    @ObservationIgnored private var dayChangeTask: Task<Void, Never>?
    @ObservationIgnored private var activeStreamToken: UUID?

    var isAvailable: Bool { provider.isStepCountingAvailable }
    var authorizationStatus: CMAuthorizationStatus { provider.authorizationStatus }

    init(
        provider: any PedometerProviding = LivePedometerProvider(),
        notificationCenter: NotificationCenter = .default
    ) {
        self.provider = provider
        self.notificationCenter = notificationCenter
    }

    func startLiveUpdates() {
        guard provider.isStepCountingAvailable else { return }
        stopLiveUpdates()

        isActive = true
        beginStreamFromTodayStart()
        observeMidnightRollover()
    }

    func stopLiveUpdates() {
        activeStreamToken = nil
        streamTask?.cancel()
        streamTask = nil
        dayChangeTask?.cancel()
        dayChangeTask = nil
        provider.stopUpdates()
        isActive = false
    }

    // MARK: - Internals

    private func beginStreamFromTodayStart() {
        streamTask?.cancel()
        let token = UUID()
        activeStreamToken = token
        let dayStart = Calendar.current.startOfDay(for: Date())
        let stream = provider.startUpdates(from: dayStart)

        streamTask = Task { @MainActor [weak self] in
            for await sample in stream {
                guard let self, !Task.isCancelled, self.activeStreamToken == token else { break }
                self.liveTodaySteps = sample.steps
                self.currentCadence = sample.currentCadence
                self.floorsAscended = sample.floorsAscended
            }
        }
    }

    private func observeMidnightRollover() {
        dayChangeTask?.cancel()
        let center = notificationCenter
        dayChangeTask = Task { @MainActor [weak self] in
            for await _ in center.notifications(named: .NSCalendarDayChanged) {
                guard let self, !Task.isCancelled, self.isActive else { break }
                self.onBeforeDayChangeReset?()
                self.liveTodaySteps = 0
                self.currentCadence = nil
                self.floorsAscended = nil
                self.provider.stopUpdates()
                self.beginStreamFromTodayStart()
            }
        }
    }
}
