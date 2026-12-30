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
    @Environment(\.locale) private var locale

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
                        Text(manager.todaySteps.formatted(.number.grouping(.automatic).locale(locale)))
                            .font(.headline.monospacedDigit())
                        Text("watch.steps.ofGoal \(manager.stepGoal)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("watch.section.startWorkout") {
                ForEach(WatchWorkoutActivity.allCases) { activity in
                    Button {
                        Task {
                            await manager.startWorkout(activity: activity)
                        }
                    } label: {
                        Label(
                            LocalizedStringKey(activity.localizationKey),
                            systemImage: activity.sfSymbolName
                        )
                    }
                }
            }
        }
        .navigationTitle("Stepper")
    }
}

private struct WatchActiveWorkoutView: View {
    @Environment(WatchWorkoutManager.self) private var manager
    @Environment(\.locale) private var locale
    @State private var showEndConfirmation = false

    private var formattedElapsed: String {
        StepperSharedUnits.formattedElapsedClock(seconds: manager.elapsedSeconds)
    }

    private var distanceTitleKey: LocalizedStringKey {
        manager.isMiles ? "watch.metric.mi" : "watch.metric.km"
    }

    private var formattedDistance: String {
        StepperSharedUnits.formattedDistanceValue(
            meters: manager.distanceMeters,
            isMiles: manager.isMiles,
            fractionDigits: 2,
            locale: locale
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(
                    LocalizedStringKey(manager.selectedActivity.localizationKey),
                    systemImage: manager.selectedActivity.sfSymbolName
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color(red: 1.0, green: 0.37, blue: 0.25))
                .lineLimit(1)
                .minimumScaleFactor(0.8)

                Spacer()

                Text(formattedElapsed)
                    .font(.headline.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                GridRow {
                    metricCell(
                        titleKey: distanceTitleKey,
                        valueText: formattedDistance
                    )
                    metricCell(
                        titleKey: "watch.metric.bpm",
                        valueText: manager.heartRateBPM > 0 ? "\(Int(manager.heartRateBPM.rounded()))" : "--"
                    )
                }
                GridRow {
                    metricCell(
                        titleKey: "watch.metric.kcal",
                        valueText: "\(Int(manager.activeCaloriesKcal.rounded()))"
                    )
                    metricCell(
                        titleKey: "watch.metric.state",
                        valueKey: manager.workoutState == .paused ? "watch.state.paused" : "watch.state.live"
                    )
                }
            }

            HStack(spacing: 8) {
                Button {
                    manager.togglePause()
                } label: {
                    Text(manager.workoutState == .paused ? "watch.action.resume" : "watch.action.pause")
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }
                .buttonStyle(.bordered)

                Button(role: .destructive) {
                    showEndConfirmation = true
                } label: {
                    Text("watch.action.end")
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(.horizontal, 4)
        .navigationBarBackButtonHidden(true)
        .alert("watch.endAlert.title", isPresented: $showEndConfirmation) {
            Button("watch.endAlert.confirm", role: .destructive) {
                Task {
                    await manager.endWorkout()
                }
            }
            Button("watch.endAlert.cancel", role: .cancel) {}
        } message: {
            Text("watch.endAlert.message")
        }
    }

    private func metricCell(titleKey: LocalizedStringKey, valueText: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(titleKey)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(valueText)
                .font(.title3.weight(.semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    private func metricCell(titleKey: LocalizedStringKey, valueKey: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(titleKey)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(valueKey)
                .font(.title3.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }
}
