//
//  WorkoutLiveActivityController.swift
//  Stepper
//
//  Manages the ActivityKit lifecycle (`Activity<StepperWorkoutActivityAttributes>`)
//  for active GPS workouts: start, throttled update, pause/resume sync, end,
//  cold-launch orphan cleanup, and bridging `TogglePauseWorkoutIntent` back to `WorkoutRecorder`.
//

import ActivityKit
import Foundation
import Observation

nonisolated struct WorkoutLiveActivityMetrics: Sendable, Equatable {
    let distanceMeters: Double
    let paceSecondsPerKm: Double?
    let activeCalories: Int
    let steps: Int
    let isPaused: Bool
    let accumulatedSeconds: Double

    static let zero = WorkoutLiveActivityMetrics(
        distanceMeters: 0,
        paceSecondsPerKm: nil,
        activeCalories: 0,
        steps: 0,
        isPaused: false,
        accumulatedSeconds: 0
    )

    init(
        distanceMeters: Double,
        paceSecondsPerKm: Double?,
        activeCalories: Int,
        steps: Int,
        isPaused: Bool,
        accumulatedSeconds: Double
    ) {
        self.distanceMeters = max(0, distanceMeters)
        self.paceSecondsPerKm = paceSecondsPerKm
        self.activeCalories = max(0, activeCalories)
        self.steps = max(0, steps)
        self.isPaused = isPaused
        self.accumulatedSeconds = max(0, accumulatedSeconds)
    }
}

@MainActor
@Observable
final class WorkoutLiveActivityController {
    private(set) var isActivityActive: Bool = false
    private(set) var lastError: String?

    /// Hook invoked when the user taps Pause/Resume from the Lock Screen or Dynamic Island.
    @ObservationIgnored var onTogglePauseRequested: (() -> Void)?

    @ObservationIgnored private var currentActivity: Activity<StepperWorkoutActivityAttributes>?
    @ObservationIgnored private var lastUpdateAt: Date = .distantPast
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var toggleObserverTask: Task<Void, Never>?
    @ObservationIgnored private let minUpdateInterval: TimeInterval

    init(minUpdateInterval: TimeInterval = 5.0) {
        self.minUpdateInterval = minUpdateInterval
        startObservingToggleIntent()
    }

    deinit {
        startTask?.cancel()
        toggleObserverTask?.cancel()
    }

    // MARK: - Lifecycle

    func startWorkout(
        workoutID: UUID,
        activity: ActivityType,
        startedAt: Date,
        distanceUnitRaw: String,
        initialMetrics: WorkoutLiveActivityMetrics = .zero
    ) {
        let authInfo = ActivityAuthorizationInfo()
        guard authInfo.areActivitiesEnabled else {
            isActivityActive = false
            return
        }

        startTask?.cancel()
        let taskID = UUID()
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.activeStartTaskID == taskID {
                    self.startTask = nil
                    self.activeStartTaskID = nil
                }
            }
            await self.endAllLingeringActivities(immediate: true)
            guard !Task.isCancelled else { return }

            let now = Date()
            let attributes = StepperWorkoutActivityAttributes(
                workoutID: workoutID.uuidString,
                activityTypeRaw: activity.rawValue.lowercased(),
                activityTitle: Self.localizedActivityTitle(for: activity),
                startedAt: startedAt,
                distanceUnitRaw: distanceUnitRaw
            )
            let state = StepperWorkoutActivityAttributes.ContentState(
                distanceMeters: initialMetrics.distanceMeters,
                paceSecondsPerKm: initialMetrics.paceSecondsPerKm,
                activeCalories: initialMetrics.activeCalories,
                steps: initialMetrics.steps,
                isPaused: initialMetrics.isPaused,
                timerStartDate: now.addingTimeInterval(-initialMetrics.accumulatedSeconds),
                accumulatedSeconds: initialMetrics.accumulatedSeconds,
                lastUpdatedAt: now
            )
            let staleDate = initialMetrics.isPaused ? nil : now.addingTimeInterval(120)
            let content = ActivityContent(
                state: state,
                staleDate: staleDate,
                relevanceScore: initialMetrics.isPaused ? 40 : 80
            )

            do {
                let requested = try Activity.request(
                    attributes: attributes,
                    content: content,
                    pushType: nil,
                    style: .standard
                )
                if Task.isCancelled {
                    await requested.end(content, dismissalPolicy: .immediate)
                    return
                }
                self.currentActivity = requested
                self.isActivityActive = true
                self.lastUpdateAt = now
                self.lastError = nil
            } catch {
                self.isActivityActive = false
                self.lastError = error.localizedDescription
            }
        }
        activeStartTaskID = taskID
        startTask = task
    }

    func updateWorkout(_ metrics: WorkoutLiveActivityMetrics, force: Bool = false) {
        guard let active = currentActivity ?? Activity<StepperWorkoutActivityAttributes>.activities.first else {
            isActivityActive = false
            return
        }
        currentActivity = active

        let now = Date()
        if !force && now.timeIntervalSince(lastUpdateAt) < minUpdateInterval {
            return
        }
        lastUpdateAt = now

        let state = StepperWorkoutActivityAttributes.ContentState(
            distanceMeters: metrics.distanceMeters,
            paceSecondsPerKm: metrics.paceSecondsPerKm,
            activeCalories: metrics.activeCalories,
            steps: metrics.steps,
            isPaused: metrics.isPaused,
            timerStartDate: now.addingTimeInterval(-metrics.accumulatedSeconds),
            accumulatedSeconds: metrics.accumulatedSeconds,
            lastUpdatedAt: now
        )
        let staleDate = metrics.isPaused ? nil : now.addingTimeInterval(120)
        let content = ActivityContent(
            state: state,
            staleDate: staleDate,
            relevanceScore: metrics.isPaused ? 40 : 80
        )

        let activityID = active.id
        Task {
            await Self.performActivityUpdate(id: activityID, content: content)
        }
    }

    private nonisolated static func performActivityUpdate(
        id: String,
        content: ActivityContent<StepperWorkoutActivityAttributes.ContentState>
    ) async {
        if let live = Activity<StepperWorkoutActivityAttributes>.activities.first(where: { $0.id == id }) {
            await live.update(content)
        }
    }

    func endWorkout(finalMetrics: WorkoutLiveActivityMetrics? = nil, immediate: Bool = false) async {
        if let pendingStart = startTask {
            pendingStart.cancel()
            await pendingStart.value
        }

        let now = Date()
        let activities = Activity<StepperWorkoutActivityAttributes>.activities
        let policy: ActivityUIDismissalPolicy = immediate
            ? .immediate
            : .after(now.addingTimeInterval(30))

        for activity in activities {
            let finalState = StepperWorkoutActivityAttributes.ContentState(
                distanceMeters: finalMetrics?.distanceMeters ?? activity.content.state.distanceMeters,
                paceSecondsPerKm: finalMetrics?.paceSecondsPerKm ?? activity.content.state.paceSecondsPerKm,
                activeCalories: finalMetrics?.activeCalories ?? activity.content.state.activeCalories,
                steps: finalMetrics?.steps ?? activity.content.state.steps,
                isPaused: true,
                timerStartDate: now,
                accumulatedSeconds: finalMetrics?.accumulatedSeconds ?? activity.content.state.accumulatedSeconds,
                lastUpdatedAt: now
            )
            let finalContent = ActivityContent(state: finalState, staleDate: nil, relevanceScore: 0)
            await activity.end(finalContent, dismissalPolicy: policy)
        }

        currentActivity = nil
        isActivityActive = false
        lastUpdateAt = .distantPast
    }

    /// Cleans up stale/orphaned Live Activities on cold launch when no GPS workout is active.
    func cleanupOrphanedActivitiesIfNeeded(isRecording: Bool) async {
        guard !isRecording else {
            currentActivity = Activity<StepperWorkoutActivityAttributes>.activities.first
            isActivityActive = (currentActivity != nil)
            return
        }
        if let pendingStart = startTask {
            pendingStart.cancel()
            await pendingStart.value
        }
        await endAllLingeringActivities(immediate: true)
    }

    // MARK: - Internals

    @ObservationIgnored private var activeStartTaskID: UUID?

    private func endAllLingeringActivities(immediate: Bool) async {
        let activities = Activity<StepperWorkoutActivityAttributes>.activities
        guard !activities.isEmpty else {
            currentActivity = nil
            isActivityActive = false
            return
        }
        let policy: ActivityUIDismissalPolicy = immediate ? .immediate : .default
        for activity in activities {
            await activity.end(activity.content, dismissalPolicy: policy)
        }
        currentActivity = nil
        isActivityActive = false
    }

    private func startObservingToggleIntent() {
        toggleObserverTask?.cancel()
        toggleObserverTask = Task { @MainActor [weak self] in
            for await _ in NotificationCenter.default.notifications(named: StepperIntentBridge.togglePauseNotification) {
                guard let self, !Task.isCancelled else { break }
                self.onTogglePauseRequested?()
            }
        }
    }

    private static func localizedActivityTitle(for activity: ActivityType) -> String {
        LocalizedUnits.activityTitle(activity, locale: LocalizedUnits.resolvedAppLocale())
    }
}
