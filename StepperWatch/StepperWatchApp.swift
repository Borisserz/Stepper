//
//  StepperWatchApp.swift
//  StepperWatch
//
//  Independent Apple Watch app entry point with vertical paging for daily ring,
//  workout launcher, and 7-day progress + horizontal paging during active workouts
//  (Controls | Live Metrics | Heart Rate Zones & Splits).
//

import SwiftUI

@main
struct StepperWatchApp: App {
    @State private var workoutManager = WatchWorkoutManager()

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environment(workoutManager)
        }
    }
}

private struct WatchRootView: View {
    @Environment(WatchWorkoutManager.self) private var manager
    @Environment(\.scenePhase) private var scenePhase
    @State private var activeWorkoutPage: Int = 1
    @State private var showEndConfirmation: Bool = false

    var body: some View {
        Group {
            if manager.workoutState == .idle {
                WatchIdlePagerView()
            } else {
                TabView(selection: $activeWorkoutPage) {
                    WatchWorkoutControlsView(
                        isPaused: manager.workoutState == .paused,
                        splitsCount: manager.splits.count,
                        isWaterLocked: manager.isWaterLocked,
                        onTogglePause: { manager.togglePause() },
                        onEnd: { showEndConfirmation = true },
                        onSplit: { manager.recordSplit() },
                        onWaterLock: { manager.enableWaterLock() }
                    )
                    .tag(0)

                    WatchActiveMetricsView(state: manager.displayState)
                        .tag(1)

                    WatchSplitsAndZoneView(state: manager.displayState)
                        .tag(2)
                }
                .tabViewStyle(.page)
                .alert("watch.endAlert.title", isPresented: $showEndConfirmation) {
                    Button("watch.endAlert.confirm", role: .destructive) {
                        Task {
                            await manager.endWorkout()
                            activeWorkoutPage = 1
                        }
                    }
                    Button("watch.endAlert.cancel", role: .cancel) {}
                } message: {
                    Text("watch.endAlert.message")
                }
            }
        }
        .sheet(
            isPresented: Binding(
                get: { manager.lastCompletedSummary != nil },
                set: { if !$0 { manager.dismissSummary() } }
            )
        ) {
            if let summary = manager.lastCompletedSummary {
                WatchWorkoutSummaryView(summary: summary) {
                    manager.dismissSummary()
                }
            }
        }
        .task {
            await manager.requestHealthAuthorization()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && manager.workoutState == .idle {
                Task {
                    await manager.refreshTodayHealthMetrics()
                }
            }
        }
    }
}

private struct WatchIdlePagerView: View {
    @Environment(WatchWorkoutManager.self) private var manager

    var body: some View {
        TabView {
            WatchTodayRingView(
                state: manager.displayState,
                onStartQuickWalk: {
                    Task {
                        await manager.startWorkout(activity: .walk)
                    }
                }
            )

            WatchWorkoutLauncherView(
                isPhoneReachable: manager.isPhoneReachable,
                onSelectActivity: { activity in
                    Task {
                        await manager.startWorkout(activity: activity)
                    }
                }
            )

            WatchWeekSummaryView(
                state: manager.displayState,
                onAdjustGoal: { delta in
                    manager.adjustStepGoal(delta: delta)
                }
            )
        }
        .tabViewStyle(.verticalPage)
    }
}
