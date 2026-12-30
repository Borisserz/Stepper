//
//  WatchShowcasePreviewView.swift
//  Stepper
//
//  DEBUG-only Apple Watch Series 10 (46mm, 208×248 pt) hardware preview wrapper
//  that renders the exact production `StepperWatchViews` components for visual verification.
//

#if DEBUG
import SwiftUI

struct WatchShowcasePreviewView: View {
    let initialScreen: String

    private var screenLabel: String {
        switch initialScreen {
        case "today": return "StepperWatch · Сегодня"
        case "launcher": return "StepperWatch · Тренировка"
        case "week": return "StepperWatch · 7 дней и цель"
        case "activeMetrics": return "StepperWatch · Активная запись"
        case "activeControls": return "StepperWatch · Управление"
        case "activeZones": return "StepperWatch · Зоны пульса и круги"
        case "summary": return "StepperWatch · Итог тренировки"
        case "complications": return "StepperWatch · Циферблат и Смарт-стопка"
        default: return "StepperWatch"
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.05, green: 0.055, blue: 0.07), Color.black],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                VStack(spacing: 4) {
                    Text(screenLabel)
                        .font(.headline.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(.white)
                    Text("Apple Watch Series 10 · 46 mm")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                // Realistic titanium bezel frame around exact 208×248 pt watch viewport scaled 1.55x
                ZStack {
                    // Digital Crown + Side Button
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(white: 0.45), Color(white: 0.22), Color(white: 0.42)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 10, height: 48)
                        .offset(x: 184, y: -56)

                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Color(white: 0.26))
                        .frame(width: 7, height: 74)
                        .offset(x: 182, y: 42)

                    // Outer aluminum/titanium case
                    RoundedRectangle(cornerRadius: 68, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(white: 0.26), Color(white: 0.14), Color(white: 0.22)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 362, height: 428)
                        .shadow(color: WatchPalette.coral.opacity(0.14), radius: 36, y: 12)
                        .overlay(
                            RoundedRectangle(cornerRadius: 68, style: .continuous)
                                .stroke(Color(white: 0.36), lineWidth: 1.5)
                        )

                    // Inner black bezel
                    RoundedRectangle(cornerRadius: 56, style: .continuous)
                        .fill(Color.black)
                        .frame(width: 334, height: 398)

                    // Exact watchOS 208×248 pt viewport scaled 1.52x cleanly
                    watchContent
                        .frame(width: 208, height: 248)
                        .clipped()
                        .scaleEffect(1.52)
                        .frame(width: 316, height: 377)
                        .clipShape(RoundedRectangle(cornerRadius: 48, style: .continuous))
                        .preferredColorScheme(.dark)
                }

                // Bottom page dots indicator mimicking watchOS chrome
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { idx in
                        let active = (initialScreen == "today" || initialScreen == "activeControls") ? 0
                            : (initialScreen == "launcher" || initialScreen == "activeMetrics") ? 1
                            : 2
                        Capsule()
                            .fill(idx == active ? WatchPalette.coral : Color(white: 0.3))
                            .frame(width: idx == active ? 18 : 6, height: 6)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var watchContent: some View {
        switch initialScreen {
        case "today":
            WatchTodayRingView(state: .previewSample(mode: .idle), onStartQuickWalk: {})
        case "launcher":
            WatchWorkoutLauncherView(isPhoneReachable: true, onSelectActivity: { _ in })
        case "week":
            WatchWeekSummaryView(state: .previewSample(mode: .idle), onAdjustGoal: { _ in })
        case "activeMetrics":
            WatchActiveMetricsView(state: .previewSample(mode: .running))
        case "activeControls":
            WatchWorkoutControlsView(
                isPaused: false,
                splitsCount: 3,
                isWaterLocked: false,
                onTogglePause: {},
                onEnd: {},
                onSplit: {},
                onWaterLock: {}
            )
        case "activeZones":
            WatchSplitsAndZoneView(state: .previewSample(mode: .running))
        case "summary":
            WatchWorkoutSummaryView(summary: WatchDisplayState.previewSummary(), onDone: {})
        case "complications":
            let state = WatchDisplayState.previewSample(mode: .idle)
            WatchComplicationsShowcaseView(
                snapshot: StepperWidgetSnapshot(
                    dateKey: EcosystemReadHelper.dateKey(for: Date()),
                    updatedAt: Date(),
                    todaySteps: state.todaySteps,
                    stepGoal: state.stepGoal,
                    todayDistanceMeters: state.todayDistanceMeters,
                    todayActiveCalories: state.todayActiveCalories,
                    streakDays: state.streakDays,
                    last7Days: state.last7Days,
                    activeIslandID: "kyoto",
                    distanceUnitRaw: "kilometres"
                )
            )
        default:
            WatchTodayRingView(state: .previewSample(mode: .idle), onStartQuickWalk: {})
        }
    }
}
#endif
