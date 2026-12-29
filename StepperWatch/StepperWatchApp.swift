//
//  StepperWatchApp.swift
//  StepperWatch
//
//  Independent watchOS companion app entry point: quick-start outdoor workouts
//  (`HKWorkoutSession`), live HR/distance/kcal telemetry, and daily step ring.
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

    var body: some View {
        NavigationStack {
            if manager.workoutState == .idle {
                WatchLauncherView()
            } else {
                WatchActiveWorkoutView()
            }
        }
        .task {
            await manager.requestHealthAuthorization()
        }
    }
}

private struct WatchLauncherView: View {
    @Environment(WatchWorkoutManager.self) private var manager

    private var progress: Double {
        guard manager.stepGoal > 0 else { return 0 }
        return min(1.0, Double(manager.todaySteps) / Double(manager.stepGoal))
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 10) {
                    Gauge(value: progress) {
                        Image(systemName: "figure.walk")
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                    .tint(Color(red: 1.0, green: 0.37, blue: 0.25))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(manager.todaySteps)")
                            .font(.headline.monospacedDigit())
                        Text("of \(manager.stepGoal) steps")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Start Workout") {
                ForEach(WatchWorkoutActivity.allCases) { activity in
                    Button {
                        Task {
                            await manager.startWorkout(activity: activity)
                        }
                    } label: {
                        Label(activity.displayTitle, systemImage: activity.sfSymbolName)
                    }
                }
            }
        }
        .navigationTitle("Stepper")
    }
}

private struct WatchActiveWorkoutView: View {
    @Environment(WatchWorkoutManager.self) private var manager

    private var formattedElapsed: String {
        let total = Int(max(0, manager.elapsedSeconds))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(manager.selectedActivity.displayTitle, systemImage: manager.selectedActivity.sfSymbolName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(red: 1.0, green: 0.37, blue: 0.25))
                Spacer()
                Text(formattedElapsed)
                    .font(.headline.monospacedDigit())
            }

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                GridRow {
                    metricCell(
                        title: "KM",
                        value: String(format: "%.2f", manager.distanceMeters / 1000.0)
                    )
                    metricCell(
                        title: "BPM",
                        value: manager.heartRateBPM > 0 ? "\(Int(manager.heartRateBPM.rounded()))" : "--"
                    )
                }
                GridRow {
                    metricCell(
                        title: "KCAL",
                        value: "\(Int(manager.activeCaloriesKcal.rounded()))"
                    )
                    metricCell(
                        title: "STATE",
                        value: manager.workoutState == .paused ? "Paused" : "Live"
                    )
                }
            }

            HStack(spacing: 8) {
                Button(manager.workoutState == .paused ? "Resume" : "Pause") {
                    manager.togglePause()
                }
                .buttonStyle(.bordered)

                Button("End", role: .destructive) {
                    Task {
                        await manager.endWorkout()
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 4)
        .navigationBarBackButtonHidden(true)
    }

    private func metricCell(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
        }
    }
}
