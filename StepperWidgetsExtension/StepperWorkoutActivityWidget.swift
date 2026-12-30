//
//  StepperWorkoutActivityWidget.swift
//  StepperWidgetsExtension
//
//  ActivityKit Live Activity & Dynamic Island presentation for active GPS workouts:
//  - Lock Screen / StandBy / Watch Smart Stack Kinetic Coral card with stale-state handling
//  - Dynamic Island compact, minimal, and expanded views with WCAG-compliant Pause/Resume control
//

import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

private enum LiveActivityPalette {
    static let coral = Color(red: 1.00, green: 0.34, blue: 0.20)
    static let coralTint = Color(red: 0.11, green: 0.09, blue: 0.10)
    static let amber = Color(red: 1.00, green: 0.68, blue: 0.18)
    static let emerald = Color(red: 0.16, green: 0.80, blue: 0.52)
    /// WCAG AA verified fills against `#FFFFFF` foreground (`StepperWidgetsExtension` does not bundle main `Assets.xcassets`):
    /// `#C93810` -> 4.96:1 contrast vs white; `#047857` -> 5.48:1 contrast vs white.
    static let coralFill = Color(red: 201.0 / 255.0, green: 56.0 / 255.0, blue: 16.0 / 255.0)
    static let emeraldFill = Color(red: 4.0 / 255.0, green: 120.0 / 255.0, blue: 87.0 / 255.0)
}

struct StepperWorkoutActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: StepperWorkoutActivityAttributes.self) { context in
            WorkoutLockScreenView(context: context)
                .activityBackgroundTint(LiveActivityPalette.coralTint.opacity(0.92))
                .activitySystemActionForegroundColor(LiveActivityPalette.coral)
                .widgetURL(StepperDeepLink.activeWorkout.url)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: context.attributes.sfSymbolName)
                            .font(.headline.weight(.bold))
                            .foregroundStyle(LiveActivityPalette.coral)
                        Text(context.attributes.activityTitle)
                            .font(.subheadline.weight(.heavy))
                            .fontDesign(.rounded)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                }

                DynamicIslandExpandedRegion(.trailing) {
                    WorkoutTimerReadout(context: context)
                        .font(.headline.weight(.heavy))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(context.state.isPaused ? LiveActivityPalette.amber : .white)
                }

                DynamicIslandExpandedRegion(.center) {
                    WorkoutDynamicIslandCenterView(context: context)
                }

                DynamicIslandExpandedRegion(.bottom) {
                    WorkoutDynamicIslandBottomView(context: context)
                }
            } compactLeading: {
                Image(systemName: context.attributes.sfSymbolName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(context.state.isPaused ? LiveActivityPalette.amber : LiveActivityPalette.coral)
            } compactTrailing: {
                WorkoutTimerReadout(context: context)
                    .font(.caption.weight(.heavy))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(context.state.isPaused ? LiveActivityPalette.amber : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .frame(minWidth: 42, maxWidth: 64, alignment: .trailing)
            } minimal: {
                Image(systemName: context.attributes.sfSymbolName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(context.state.isPaused ? LiveActivityPalette.amber : LiveActivityPalette.coral)
            }
            .keylineTint(LiveActivityPalette.coral)
            .widgetURL(StepperDeepLink.activeWorkout.url)
        }
        .supplementalActivityFamilies([.medium, .small])
    }
}

// MARK: - Dynamic Island Child Views

private struct WorkoutDynamicIslandCenterView: View {
    @Environment(\.locale) private var locale
    let context: ActivityViewContext<StepperWorkoutActivityAttributes>

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                Text(
                    context.state.formattedDistance(
                        unitRaw: context.attributes.distanceUnitRaw,
                        locale: locale
                    )
                )
            }
            .font(.footnote.weight(.bold))
            .fontDesign(.rounded)
            .monospacedDigit()
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.8)

            Text(
                context.state.formattedPace(
                    unitRaw: context.attributes.distanceUnitRaw,
                    locale: locale
                )
            )
            .font(.footnote.weight(.semibold))
            .fontDesign(.rounded)
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.78))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
    }
}

private struct WorkoutDynamicIslandBottomView: View {
    @Environment(\.locale) private var locale
    let context: ActivityViewContext<StepperWorkoutActivityAttributes>

    var body: some View {
        HStack(spacing: 6) {
            if context.isStale {
                Label("liveActivity.updating", systemImage: "arrow.trianglehead.2.clockwise")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(1)
            } else {
                HStack(spacing: 8) {
                    HStack(spacing: 3) {
                        Image(systemName: "flame.fill")
                        Text(context.state.formattedEnergy(locale: locale))
                    }
                    .font(.caption.weight(.bold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.90))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                    if context.state.steps > 0 {
                        HStack(spacing: 3) {
                            Image(systemName: "shoeprints.fill")
                            Text(context.state.steps.formatted(.number.grouping(.automatic).locale(locale)))
                        }
                        .font(.caption.weight(.bold))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.90))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    }
                }
            }

            Spacer(minLength: 4)

            Button(intent: TogglePauseWorkoutIntent()) {
                HStack(spacing: 4) {
                    Image(systemName: context.state.isPaused ? "play.fill" : "pause.fill")
                    Text(context.state.isPaused ? "liveActivity.resume" : "liveActivity.pause")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .font(.caption.weight(.heavy))
                .fontDesign(.rounded)
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    context.state.isPaused ? LiveActivityPalette.emeraldFill : LiveActivityPalette.coralFill,
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)
            .layoutPriority(1)
            .accessibilityLabel(
                Text(
                    context.state.isPaused
                        ? "liveActivity.a11y.resumeWorkout"
                        : "liveActivity.a11y.pauseWorkout"
                )
            )
        }
        .padding(.top, 4)
    }
}

// MARK: - Lock Screen / StandBy / Supplemental Family Card

private struct WorkoutLockScreenView: View {
    @Environment(\.locale) private var locale
    @Environment(\.activityFamily) private var activityFamily
    let context: ActivityViewContext<StepperWorkoutActivityAttributes>

    var body: some View {
        if activityFamily == .small {
            compactWatchSmartStackView
        } else {
            standardLockScreenView
        }
    }

    private var compactWatchSmartStackView: some View {
        HStack(spacing: 8) {
            Image(systemName: context.attributes.sfSymbolName)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(context.state.isPaused ? LiveActivityPalette.amber : LiveActivityPalette.coral)

            VStack(alignment: .leading, spacing: 2) {
                WorkoutTimerReadout(context: context)
                    .font(.headline.weight(.heavy))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(context.state.isPaused ? LiveActivityPalette.amber : .white)
                Text(
                    "\(context.state.formattedDistance(unitRaw: context.attributes.distanceUnitRaw, locale: locale)) · \(context.state.formattedEnergy(locale: locale))"
                )
                .font(.caption2.weight(.semibold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.82))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }

            Spacer(minLength: 4)

            pauseResumeButton
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var standardLockScreenView: some View {
        VStack(spacing: 10) {
            HStack(alignment: .center) {
                HStack(spacing: 8) {
                    ZStack {
                        Circle()
                            .fill(LiveActivityPalette.coral.opacity(0.22))
                            .frame(width: 30, height: 30)
                        Image(systemName: context.attributes.sfSymbolName)
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(LiveActivityPalette.coral)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(context.attributes.activityTitle)
                            .font(.subheadline.weight(.heavy))
                            .fontDesign(.rounded)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        statusSubtitle
                    }
                }

                Spacer()

                WorkoutTimerReadout(context: context)
                    .font(.title2.weight(.black))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(context.state.isPaused ? LiveActivityPalette.amber : .white)
            }

            HStack(spacing: 6) {
                metricCell(
                    labelKey: "liveActivity.distance",
                    value: context.state.formattedDistance(
                        unitRaw: context.attributes.distanceUnitRaw,
                        locale: locale
                    )
                )
                metricCell(
                    labelKey: "liveActivity.pace",
                    value: context.state.formattedPace(
                        unitRaw: context.attributes.distanceUnitRaw,
                        locale: locale
                    )
                )
                metricCell(
                    labelKey: "liveActivity.energy",
                    value: context.state.formattedEnergy(locale: locale)
                )

                pauseResumeButton
            }
        }
        .padding(14)
    }

    private var pauseResumeButton: some View {
        Button(intent: TogglePauseWorkoutIntent()) {
            Image(systemName: context.state.isPaused ? "play.fill" : "pause.fill")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .frame(minWidth: 44, minHeight: 44)
                .frame(width: 44, height: 44)
                .background(
                    context.state.isPaused ? LiveActivityPalette.emeraldFill : LiveActivityPalette.coralFill,
                    in: Circle()
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            Text(
                context.state.isPaused
                    ? "liveActivity.a11y.resumeWorkout"
                    : "liveActivity.a11y.pauseWorkout"
            )
        )
    }

    @ViewBuilder
    private var statusSubtitle: some View {
        if context.isStale {
            Label("liveActivity.updating", systemImage: "arrow.trianglehead.2.clockwise")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.72))
        } else if context.state.isPaused {
            Text("liveActivity.paused")
                .font(.caption2.weight(.bold))
                .foregroundStyle(LiveActivityPalette.amber)
        } else {
            HStack(spacing: 4) {
                Circle()
                    .fill(LiveActivityPalette.emerald)
                    .frame(width: 6, height: 6)
                Text("liveActivity.recording")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.78))
            }
        }
    }

    private func metricCell(labelKey: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(labelKey)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.66))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(value)
                .font(.footnote.weight(.heavy))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct WorkoutTimerReadout: View {
    let context: ActivityViewContext<StepperWorkoutActivityAttributes>

    var body: some View {
        if context.isStale || context.state.isPaused {
            Text(context.state.formattedStaticElapsed)
        } else {
            Text(context.state.timerStartDate, style: .timer)
        }
    }
}
