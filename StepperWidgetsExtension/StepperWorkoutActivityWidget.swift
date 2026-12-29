//
//  StepperWorkoutActivityWidget.swift
//  StepperWidgetsExtension
//
//  ActivityKit Live Activity & Dynamic Island presentation for active GPS workouts:
//  - Lock Screen / StandBy Kinetic Coral card with stale-state handling
//  - Dynamic Island compact, minimal, and expanded views with interactive Pause/Resume button
//

import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct StepperWorkoutActivityWidget: Widget {
    private static let coral = Color(red: 1.00, green: 0.34, blue: 0.20)
    private static let coralTint = Color(red: 0.11, green: 0.09, blue: 0.10)
    private static let amber = Color(red: 1.00, green: 0.68, blue: 0.18)
    private static let emerald = Color(red: 0.16, green: 0.80, blue: 0.52)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: StepperWorkoutActivityAttributes.self) { context in
            lockScreenView(context: context)
                .activityBackgroundTint(Self.coralTint.opacity(0.92))
                .activitySystemActionForegroundColor(Self.coral)
                .widgetURL(StepperDeepLink.activeWorkout.url)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: context.attributes.sfSymbolName)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(Self.coral)
                        Text(context.attributes.activityTitle)
                            .font(.subheadline.weight(.heavy))
                            .fontDesign(.rounded)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    timerReadout(context: context)
                        .font(.headline.weight(.heavy))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(context.state.isPaused ? Self.amber : .white)
                }

                DynamicIslandExpandedRegion(.center) {
                    HStack(spacing: 14) {
                        Label(
                            context.state.formattedDistance(unitRaw: context.attributes.distanceUnitRaw),
                            systemImage: "point.topleft.down.curvedto.point.bottomright.up"
                        )
                        .font(.footnote.weight(.bold))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(.white)

                        Text(context.state.formattedPace(unitRaw: context.attributes.distanceUnitRaw))
                            .font(.footnote.weight(.semibold))
                            .fontDesign(.rounded)
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }

                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 10) {
                        if context.isStale {
                            Label("liveActivity.updating", systemImage: "arrow.trianglehead.2.clockwise")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.75))
                        } else {
                            HStack(spacing: 10) {
                                Label("\(context.state.activeCalories) kcal", systemImage: "flame.fill")
                                    .font(.caption.weight(.bold))
                                    .fontDesign(.rounded)
                                    .monospacedDigit()
                                    .foregroundStyle(.white.opacity(0.88))

                                if context.state.steps > 0 {
                                    Label(
                                        context.state.steps.formatted(.number.grouping(.automatic)),
                                        systemImage: "shoeprints.fill"
                                    )
                                    .font(.caption.weight(.bold))
                                    .fontDesign(.rounded)
                                    .monospacedDigit()
                                    .foregroundStyle(.white.opacity(0.88))
                                }
                            }
                        }

                        Spacer(minLength: 4)

                        Button(intent: TogglePauseWorkoutIntent()) {
                            Label(
                                context.state.isPaused ? "liveActivity.resume" : "liveActivity.pause",
                                systemImage: context.state.isPaused ? "play.fill" : "pause.fill"
                            )
                            .font(.caption.weight(.heavy))
                            .fontDesign(.rounded)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                context.state.isPaused ? Self.emerald : Self.coral,
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: context.attributes.sfSymbolName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(context.state.isPaused ? Self.amber : Self.coral)
            } compactTrailing: {
                timerReadout(context: context)
                    .font(.caption.weight(.heavy))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(context.state.isPaused ? Self.amber : .white)
                    .frame(minWidth: 42, alignment: .trailing)
            } minimal: {
                Image(systemName: context.attributes.sfSymbolName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(context.state.isPaused ? Self.amber : Self.coral)
            }
            .keylineTint(Self.coral)
            .widgetURL(StepperDeepLink.activeWorkout.url)
        }
    }

    // MARK: - Lock Screen / StandBy Card

    private func lockScreenView(context: ActivityViewContext<StepperWorkoutActivityAttributes>) -> some View {
        VStack(spacing: 10) {
            HStack(alignment: .center) {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(Self.coral.opacity(0.22))
                            .frame(width: 30, height: 30)
                        Image(systemName: context.attributes.sfSymbolName)
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Self.coral)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(context.attributes.activityTitle)
                            .font(.subheadline.weight(.heavy))
                            .fontDesign(.rounded)
                            .foregroundStyle(.white)
                        statusSubtitle(context: context)
                    }
                }

                Spacer()

                timerReadout(context: context)
                    .font(.title2.weight(.black))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(context.state.isPaused ? Self.amber : .white)
            }

            HStack(spacing: 8) {
                metricCell(
                    labelKey: "liveActivity.distance",
                    value: context.state.formattedDistance(unitRaw: context.attributes.distanceUnitRaw)
                )
                metricCell(
                    labelKey: "liveActivity.pace",
                    value: context.state.formattedPace(unitRaw: context.attributes.distanceUnitRaw)
                )
                metricCell(
                    labelKey: "liveActivity.energy",
                    value: "\(context.state.activeCalories) kcal"
                )

                Button(intent: TogglePauseWorkoutIntent()) {
                    Image(systemName: context.state.isPaused ? "play.fill" : "pause.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(
                            context.state.isPaused ? Self.emerald : Self.coral,
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
    }

    @ViewBuilder
    private func statusSubtitle(context: ActivityViewContext<StepperWorkoutActivityAttributes>) -> some View {
        if context.isStale {
            Label("liveActivity.updating", systemImage: "arrow.trianglehead.2.clockwise")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.72))
        } else if context.state.isPaused {
            Text("liveActivity.paused")
                .font(.caption2.weight(.bold))
                .foregroundStyle(Self.amber)
        } else {
            HStack(spacing: 4) {
                Circle()
                    .fill(Self.emerald)
                    .frame(width: 6, height: 6)
                Text("liveActivity.recording")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.78))
            }
        }
    }

    @ViewBuilder
    private func timerReadout(context: ActivityViewContext<StepperWorkoutActivityAttributes>) -> some View {
        if context.isStale || context.state.isPaused {
            Text(context.state.formattedStaticElapsed)
        } else {
            Text(context.state.timerStartDate, style: .timer)
        }
    }

    private func metricCell(labelKey: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(labelKey)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.62))
            Text(value)
                .font(.footnote.weight(.heavy))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
