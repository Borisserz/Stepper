//
//  StepperWatchViews.swift
//  StepperShared
//
//  Production Apple Watch UI views shared verbatim between the `StepperWatch`
//  watchOS app target and the `#if DEBUG` iOS Watch preview showcase, guaranteeing
//  pixel-for-pixel fidelity across real Apple Watch hardware and captured previews.
//

import SwiftUI

struct WatchDisplayState: Sendable {
    enum Mode: Sendable {
        case idle
        case running
        case paused
    }

    var mode: Mode = .idle
    var todaySteps: Int = 0
    var stepGoal: Int = 10_000
    var todayDistanceMeters: Double = 0
    var todayActiveCalories: Int = 0
    var streakDays: Int = 0
    var last7Days: [StepperWidgetSnapshot.DailyStepPoint] = []
    var isMiles: Bool = false
    var isPhoneReachable: Bool = false

    // Active workout telemetry
    var selectedActivity: WatchWorkoutActivity = .walk
    var elapsedSeconds: TimeInterval = 0
    var distanceMeters: Double = 0
    var activeCaloriesKcal: Double = 0
    var heartRateBPM: Double = 0
    var workoutSteps: Int = 0
    var splits: [WatchWorkoutSplit] = []
    var lastSplitToast: WatchWorkoutSplit?
    var isWaterLocked: Bool = false

    var progress: Double {
        guard stepGoal > 0 else { return 0 }
        return min(1.0, max(0.0, Double(todaySteps) / Double(stepGoal)))
    }

    var completionPercent: Int {
        Int((progress * 100.0).rounded())
    }

    var currentZone: WatchHeartRateZone? {
        WatchHeartRateZone.zone(for: heartRateBPM)
    }

    var currentPaceSecondsPerUnit: Double? {
        WatchTelemetryMath.paceSecondsPerUnit(
            elapsedSeconds: elapsedSeconds,
            distanceMeters: distanceMeters,
            isMiles: isMiles
        )
    }

    static func previewSample(mode: Mode = .idle) -> WatchDisplayState {
        let now = Date()
        let cal = Calendar.current
        let samples = [7_420, 11_240, 9_180, 12_560, 10_410, 10_890, 8_432]
        let points: [StepperWidgetSnapshot.DailyStepPoint] = (0..<7).compactMap { idx in
            guard let day = cal.date(byAdding: .day, value: idx - 6, to: now) else { return nil }
            return StepperWidgetSnapshot.DailyStepPoint(
                dateKey: EcosystemReadHelper.dateKey(for: day),
                steps: samples[idx]
            )
        }
        let split1 = WatchWorkoutSplit(
            index: 1,
            elapsedSeconds: 344,
            splitDurationSeconds: 344,
            distanceMeters: 1_000,
            splitDistanceMeters: 1_000
        )
        let split2 = WatchWorkoutSplit(
            index: 2,
            elapsedSeconds: 696,
            splitDurationSeconds: 352,
            distanceMeters: 2_000,
            splitDistanceMeters: 1_000
        )
        let split3 = WatchWorkoutSplit(
            index: 3,
            elapsedSeconds: 1_042,
            splitDurationSeconds: 346,
            distanceMeters: 3_000,
            splitDistanceMeters: 1_000
        )
        return WatchDisplayState(
            mode: mode,
            todaySteps: 8_432,
            stepGoal: 10_000,
            todayDistanceMeters: 6_280,
            todayActiveCalories: 342,
            streakDays: 7,
            last7Days: points,
            isMiles: false,
            isPhoneReachable: true,
            selectedActivity: .run,
            elapsedSeconds: 1_694,
            distanceMeters: 4_860,
            activeCaloriesKcal: 318,
            heartRateBPM: 146,
            workoutSteps: 5_240,
            splits: [split1, split2, split3],
            lastSplitToast: nil,
            isWaterLocked: false
        )
    }

    static func previewSummary() -> WatchWorkoutSummary {
        let end = Date()
        return WatchWorkoutSummary(
            id: UUID(),
            activity: .run,
            startedAt: end.addingTimeInterval(-1_694),
            endedAt: end,
            elapsedSeconds: 1_694,
            distanceMeters: 4_860,
            activeCaloriesKcal: 318,
            averageHeartRateBPM: 146,
            steps: 5_240,
            splitsCount: 3,
            savedToHealthKit: true,
            discardedTooShort: false,
            isMiles: false
        )
    }
}

// MARK: - Page 1 (Idle): Today Step Ring

struct WatchTodayRingView: View {
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let state: WatchDisplayState
    let onStartQuickWalk: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            RadialGradient(
                colors: [WatchPalette.coral.opacity(0.24), .clear],
                center: .top,
                startRadius: 8,
                endRadius: 118
            )
            .ignoresSafeArea()

            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    Text("Stepper")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(WatchPalette.coral)

                    Spacer(minLength: 4)

                    if state.streakDays > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(WatchPalette.amber)
                            Text("watch.streak.days \(state.streakDays)")
                                .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(WatchPalette.surfaceElevated, in: Capsule())
                    }
                }
                .padding(.horizontal, 2)

                ZStack {
                    Circle()
                        .stroke(WatchPalette.track, lineWidth: 11)

                    Circle()
                        .trim(from: 0, to: state.progress)
                        .stroke(
                            AngularGradient(
                                colors: [WatchPalette.coralDeep, WatchPalette.coral, WatchPalette.amber],
                                center: .center,
                                startAngle: .degrees(0),
                                endAngle: .degrees(360)
                            ),
                            style: StrokeStyle(lineWidth: 11, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.8), value: state.progress)

                    VStack(spacing: 1) {
                        Text(state.todaySteps.formatted(.number.grouping(.automatic).locale(locale)))
                            .font(.system(size: 26, weight: .heavy, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)

                        Text("\(state.completionPercent)%")
                            .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(WatchPalette.coral)

                        Text("watch.steps.ofGoal \(state.stepGoal)")
                            .font(.system(size: 10, weight: .medium, design: .rounded).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .padding(.horizontal, 18)
                }
                .frame(width: 118, height: 118)
                .accessibilityElement(children: .combine)

                HStack(spacing: 10) {
                    miniStat(
                        symbol: "map.fill",
                        color: WatchPalette.wayfinderBlue,
                        value: StepperSharedUnits.formattedDistanceValue(
                            meters: state.todayDistanceMeters,
                            isMiles: state.isMiles,
                            fractionDigits: 1,
                            locale: locale
                        ),
                        unitKey: state.isMiles ? "watch.metric.mi" : "watch.metric.km"
                    )
                    miniStat(
                        symbol: "flame.fill",
                        color: WatchPalette.coral,
                        value: "\(state.todayActiveCalories)",
                        unitKey: "watch.metric.kcal"
                    )
                }

                Button(action: onStartQuickWalk) {
                    HStack(spacing: 5) {
                        Image(systemName: "figure.walk")
                            .font(.system(size: 13, weight: .bold))
                        Text("watch.action.quickWalk")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(
                        LinearGradient(
                            colors: [WatchPalette.coral, WatchPalette.coralDeep],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
    }

    private func miniStat(symbol: String, color: Color, value: String, unitKey: LocalizedStringKey) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(color)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
            Text(unitKey)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

// MARK: - Page 2 (Idle): Workout Launcher

struct WatchWorkoutLauncherView: View {
    let isPhoneReachable: Bool
    let onSelectActivity: (WatchWorkoutActivity) -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 6) {
                HStack {
                    Text("watch.section.startWorkout")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: isPhoneReachable ? "iphone" : "applewatch")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isPhoneReachable ? WatchPalette.emerald : .secondary)
                }
                .padding(.horizontal, 4)

                VStack(spacing: 6) {
                    ForEach(WatchWorkoutActivity.allCases) { activity in
                        Button {
                            onSelectActivity(activity)
                        } label: {
                            HStack(spacing: 10) {
                                ZStack {
                                    Circle()
                                        .fill(activity.accentColor.opacity(0.22))
                                        .frame(width: 30, height: 30)
                                    Image(systemName: activity.sfSymbolName)
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(activity.accentColor)
                                }

                                Text(LocalizedStringKey(activity.localizationKey))
                                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)

                                Spacer(minLength: 4)

                                Image(systemName: "play.fill")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(activity.accentColor)
                            }
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(WatchPalette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(activity.accentColor.opacity(0.28), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
    }
}

// MARK: - Page 3 (Idle): 7-Day Progress & Step Goal Adjuster

struct WatchWeekSummaryView: View {
    @Environment(\.locale) private var locale

    let state: WatchDisplayState
    let onAdjustGoal: (Int) -> Void

    private var maxBarSteps: Int {
        let peak = state.last7Days.map(\.steps).max() ?? 0
        return max(state.stepGoal, peak, 1_000)
    }

    private var averageSteps: Int {
        guard !state.last7Days.isEmpty else { return 0 }
        let sum = state.last7Days.reduce(0) { $0 + $1.steps }
        return Int((Double(sum) / Double(state.last7Days.count)).rounded())
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("watch.week.title")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("watch.week.avg \(averageSteps)")
                            .font(.system(size: 10, weight: .medium, design: .rounded).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if state.streakDays > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(WatchPalette.amber)
                            Text("\(state.streakDays)")
                                .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(WatchPalette.surfaceElevated, in: Capsule())
                    }
                }
                .padding(.horizontal, 2)

                // 7-day vertical capsule bars
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(Array(state.last7Days.enumerated()), id: \.offset) { index, point in
                        let ratio = max(0.08, min(1.0, Double(point.steps) / Double(maxBarSteps)))
                        let hitGoal = point.steps >= state.stepGoal
                        let isToday = index == state.last7Days.count - 1
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(
                                    hitGoal
                                        ? WatchPalette.emerald
                                        : (isToday ? WatchPalette.coral : WatchPalette.coral.opacity(0.65))
                                )
                                .frame(height: max(8, 72 * ratio))
                                .frame(maxWidth: .infinity)

                            Text(dayLetter(for: point.dateKey))
                                .font(.system(size: 9, weight: isToday ? .heavy : .semibold, design: .rounded))
                                .foregroundStyle(isToday ? WatchPalette.coral : .secondary)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(height: 94, alignment: .bottom)
                .padding(.horizontal, 6)
                .padding(.vertical, 8)
                .background(WatchPalette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                // Step Goal Adjuster
                VStack(spacing: 4) {
                    Text("watch.goal.title")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        goalButton(symbol: "minus", delta: -500)
                        Text(state.stepGoal.formatted(.number.grouping(.automatic).locale(locale)))
                            .font(.system(size: 15, weight: .heavy, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity)
                        goalButton(symbol: "plus", delta: 500)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .background(WatchPalette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
    }

    private func goalButton(symbol: String, delta: Int) -> some View {
        Button {
            onAdjustGoal(delta)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(WatchPalette.surfaceElevated, in: Circle())
        }
        .buttonStyle(.plain)
    }

    private func dayLetter(for dateKey: String) -> String {
        guard let date = EcosystemReadHelper.date(fromDateKey: dateKey) else { return "•" }
        var cal = Calendar.current
        cal.locale = locale
        let formatter = DateFormatter()
        formatter.calendar = cal
        formatter.locale = locale
        formatter.dateFormat = "EEEEEE"
        return formatter.string(from: date).uppercased(with: locale)
    }
}

// MARK: - Active Workout Center Page: Live Metrics (AOD-Aware)

struct WatchActiveMetricsView: View {
    @Environment(\.locale) private var locale
    #if os(watchOS)
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    #else
    private var isLuminanceReduced: Bool { false }
    #endif

    let state: WatchDisplayState

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 6) {
                // Header: Activity + Status
                HStack(spacing: 5) {
                    Circle()
                        .fill(state.mode == .paused ? WatchPalette.amber : state.selectedActivity.accentColor)
                        .frame(width: 7, height: 7)
                        .opacity(isLuminanceReduced ? 0.55 : 1.0)

                    Text(LocalizedStringKey(state.selectedActivity.localizationKey))
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(state.selectedActivity.accentColor)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    Text(state.mode == .paused ? "watch.state.paused" : "watch.state.live")
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                        .foregroundStyle(state.mode == .paused ? WatchPalette.amber : WatchPalette.emerald)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            (state.mode == .paused ? WatchPalette.amber : WatchPalette.emerald).opacity(0.18),
                            in: Capsule()
                        )
                }

                // Hero Elapsed Clock
                Text(StepperSharedUnits.formattedElapsedClock(seconds: state.elapsedSeconds))
                    .font(.system(size: 38, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(state.mode == .paused ? WatchPalette.amber : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .opacity(isLuminanceReduced ? 0.78 : 1.0)

                Divider()
                    .background(WatchPalette.surfaceBorder)

                // Heart Rate Row + Zone Badge
                HStack(spacing: 6) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(WatchPalette.heartRed)
                        .opacity(isLuminanceReduced ? 0.5 : 1.0)

                    Text(state.heartRateBPM > 0 ? "\(Int(state.heartRateBPM.rounded()))" : "--")
                        .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text("watch.metric.bpm")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)

                    Spacer(minLength: 2)

                    if let zone = state.currentZone {
                        Text(zone.shortLabel)
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(zone.color, in: Capsule())
                    }
                }

                // Distance + Pace Row
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(state.isMiles ? "watch.metric.mi" : "watch.metric.km")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                        Text(
                            StepperSharedUnits.formattedDistanceValue(
                                meters: state.distanceMeters,
                                isMiles: state.isMiles,
                                fractionDigits: 2,
                                locale: locale
                            )
                        )
                        .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(WatchPalette.wayfinderBlue)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 0) {
                        Text(state.isMiles ? "watch.metric.paceMi" : "watch.metric.paceKm")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                        Text(WatchTelemetryMath.formattedPace(secondsPerUnit: state.currentPaceSecondsPerUnit))
                            .font(.system(size: 20, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // Calories + Steps Row
                HStack(spacing: 6) {
                    HStack(spacing: 3) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(WatchPalette.coral)
                        Text("\(Int(state.activeCaloriesKcal.rounded()))")
                            .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                        Text("watch.metric.kcal")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 3) {
                        Image(systemName: "shoeprints.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(WatchPalette.emerald)
                        Text(state.workoutSteps.formatted(.number.grouping(.automatic).locale(locale)))
                            .font(.system(size: 14, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                }

                if let toast = state.lastSplitToast {
                    HStack(spacing: 4) {
                        Image(systemName: "flag.checkered")
                            .font(.system(size: 10, weight: .bold))
                        Text("watch.split.toast \(toast.index) \(WatchTelemetryMath.formattedPace(secondsPerUnit: toast.paceSecondsPerUnit(isMiles: state.isMiles)))")
                            .font(.system(size: 10, weight: .bold, design: .rounded).monospacedDigit())
                            .lineLimit(1)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .frame(maxWidth: .infinity)
                    .background(WatchPalette.wayfinderBlue, in: Capsule())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
    }
}

// MARK: - Active Workout Left Page: 2x2 Controls

struct WatchWorkoutControlsView: View {
    let isPaused: Bool
    let splitsCount: Int
    let isWaterLocked: Bool
    let onTogglePause: () -> Void
    let onEnd: () -> Void
    let onSplit: () -> Void
    let onWaterLock: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 8) {
                Text("watch.controls.title")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)

                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        controlTile(
                            symbol: isPaused ? "play.fill" : "pause.fill",
                            labelKey: isPaused ? "watch.action.resume" : "watch.action.pause",
                            tint: isPaused ? WatchPalette.emerald : WatchPalette.amber,
                            action: onTogglePause
                        )
                        controlTile(
                            symbol: "stop.fill",
                            labelKey: "watch.action.end",
                            tint: WatchPalette.heartRed,
                            action: onEnd
                        )
                    }
                    GridRow {
                        controlTile(
                            symbol: "flag.fill",
                            labelKey: "watch.action.split",
                            badgeText: splitsCount > 0 ? "\(splitsCount)" : nil,
                            tint: WatchPalette.wayfinderBlue,
                            action: onSplit
                        )
                        controlTile(
                            symbol: isWaterLocked ? "lock.fill" : "drop.fill",
                            labelKey: "watch.action.waterLock",
                            tint: WatchPalette.cyan,
                            action: onWaterLock
                        )
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
        }
    }

    private func controlTile(
        symbol: String,
        labelKey: LocalizedStringKey,
        badgeText: String? = nil,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: symbol)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(tint)
                        .frame(width: 34, height: 28)

                    if let badgeText {
                        Text(badgeText)
                            .font(.system(size: 9, weight: .heavy, design: .rounded).monospacedDigit())
                            .foregroundStyle(.black)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(tint, in: Capsule())
                            .offset(x: 8, y: -4)
                    }
                }

                Text(labelKey)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 82)
            .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(tint.opacity(0.35), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Active Workout Right Page: Heart Rate Zones & Splits

struct WatchSplitsAndZoneView: View {
    @Environment(\.locale) private var locale
    let state: WatchDisplayState

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(alignment: .leading, spacing: 8) {
                // HR Zone Card
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(state.currentZone?.color ?? WatchPalette.heartRed)
                        Text(state.heartRateBPM > 0 ? "\(Int(state.heartRateBPM.rounded()))" : "--")
                            .font(.system(size: 16, weight: .heavy, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                        Text("watch.metric.bpm")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let zone = state.currentZone {
                            Text(LocalizedStringKey(zone.localizationKey))
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(zone.color)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }

                    HStack(spacing: 3) {
                        ForEach(WatchHeartRateZone.allCases) { zone in
                            let isActive = state.currentZone == zone
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(zone.color.opacity(isActive ? 1.0 : 0.25))
                                .frame(height: isActive ? 12 : 7)
                                .overlay(
                                    isActive
                                        ? RoundedRectangle(cornerRadius: 4).stroke(.white, lineWidth: 1)
                                        : nil
                                )
                        }
                    }
                    .frame(height: 14)

                    HStack {
                        ForEach(WatchHeartRateZone.allCases) { zone in
                            Text(zone.shortLabel)
                                .font(.system(size: 8, weight: state.currentZone == zone ? .heavy : .medium, design: .rounded))
                                .foregroundStyle(state.currentZone == zone ? .white : .secondary)
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(10)
                .background(WatchPalette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                // Splits List
                VStack(alignment: .leading, spacing: 4) {
                    Text("watch.splits.title")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 2)

                    if state.splits.isEmpty {
                        Text("watch.splits.empty")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(WatchPalette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    } else {
                        ForEach(state.splits.suffix(3).reversed()) { split in
                            HStack(spacing: 6) {
                                Text("watch.split.label \(split.index)")
                                    .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(WatchPalette.wayfinderBlue)
                                    .lineLimit(1)
                                Spacer(minLength: 2)
                                Text(
                                    StepperSharedUnits.formattedDistanceValue(
                                        meters: split.splitDistanceMeters,
                                        isMiles: state.isMiles,
                                        fractionDigits: 2,
                                        locale: locale
                                    )
                                )
                                .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                Text(WatchTelemetryMath.formattedPace(secondsPerUnit: split.paceSecondsPerUnit(isMiles: state.isMiles)))
                                    .font(.system(size: 12, weight: .bold, design: .rounded).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(WatchPalette.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
    }
}

// MARK: - Post-Workout Summary Sheet

struct WatchWorkoutSummaryView: View {
    @Environment(\.locale) private var locale

    let summary: WatchWorkoutSummary
    let onDone: () -> Void

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: summary.discardedTooShort ? "info.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(summary.discardedTooShort ? WatchPalette.amber : WatchPalette.emerald)
                    Text(LocalizedStringKey(summary.activity.localizationKey))
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                }

                Text(StepperSharedUnits.formattedElapsedClock(seconds: summary.elapsedSeconds))
                    .font(.system(size: 32, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Grid(horizontalSpacing: 8, verticalSpacing: 6) {
                    GridRow {
                        summaryCell(
                            titleKey: summary.isMiles ? "watch.metric.mi" : "watch.metric.km",
                            value: StepperSharedUnits.formattedDistanceValue(
                                meters: summary.distanceMeters,
                                isMiles: summary.isMiles,
                                fractionDigits: 2,
                                locale: locale
                            ),
                            color: WatchPalette.wayfinderBlue
                        )
                        summaryCell(
                            titleKey: summary.isMiles ? "watch.metric.paceMi" : "watch.metric.paceKm",
                            value: WatchTelemetryMath.formattedPace(secondsPerUnit: summary.averagePaceSecondsPerUnit),
                            color: .white
                        )
                    }
                    GridRow {
                        summaryCell(
                            titleKey: "watch.metric.kcal",
                            value: "\(Int(summary.activeCaloriesKcal.rounded()))",
                            color: WatchPalette.coral
                        )
                        summaryCell(
                            titleKey: "watch.summary.avgHr",
                            value: summary.averageHeartRateBPM > 0 ? "\(Int(summary.averageHeartRateBPM.rounded()))" : "--",
                            color: WatchPalette.heartRed
                        )
                    }
                }

                Text(summary.savedToHealthKit ? "watch.summary.savedHealth" : "watch.summary.tooShort")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(summary.savedToHealthKit ? WatchPalette.emerald : WatchPalette.amber)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                Button(action: onDone) {
                    Text("watch.summary.done")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(WatchPalette.coral, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
    }

    private func summaryCell(titleKey: LocalizedStringKey, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(titleKey)
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WatchPalette.surface, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }
}

// MARK: - Watch Face Complication & Smart Stack Visuals

struct WatchComplicationsShowcaseView: View {
    @Environment(\.locale) private var locale
    let snapshot: StepperWidgetSnapshot

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 10) {
                Text("watch.complications.title")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                // Circular + Corner row
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .stroke(WatchPalette.track, lineWidth: 5)
                        Circle()
                            .trim(from: 0, to: snapshot.progress)
                            .stroke(WatchPalette.coral, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        VStack(spacing: 0) {
                            Image(systemName: "figure.walk")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(WatchPalette.coral)
                            Text(snapshot.compactStepsLabel(locale: locale))
                                .font(.system(size: 11, weight: .heavy, design: .rounded).monospacedDigit())
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                    }
                    .frame(width: 58, height: 58)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 3) {
                            Image(systemName: "figure.walk")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(WatchPalette.coral)
                            Text(snapshot.compactStepsLabel(locale: locale))
                                .font(.system(size: 13, weight: .heavy, design: .rounded).monospacedDigit())
                                .foregroundStyle(.white)
                        }
                        Capsule()
                            .fill(WatchPalette.track)
                            .frame(height: 5)
                            .overlay(alignment: .leading) {
                                GeometryReader { geo in
                                    Capsule()
                                        .fill(WatchPalette.coral)
                                        .frame(width: max(6, geo.size.width * snapshot.progress))
                                }
                            }
                            .frame(height: 5)
                        Text("watch.complication.inlineSteps \(snapshot.compactStepsLabel(locale: locale))")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // Rectangular Smart Stack Card
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 4) {
                        Image(systemName: "figure.walk")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(WatchPalette.coral)
                        Text("watch.complication.stepsCount \(snapshot.todaySteps)")
                            .font(.system(size: 13, weight: .heavy, design: .rounded).monospacedDigit())
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Spacer(minLength: 2)
                        Text("\(snapshot.completionPercent)%")
                            .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                            .foregroundStyle(WatchPalette.coral)
                    }

                    HStack(alignment: .bottom, spacing: 4) {
                        ForEach(Array(snapshot.last7Days.enumerated()), id: \.offset) { idx, pt in
                            let peak = max(snapshot.stepGoal, snapshot.last7Days.map(\.steps).max() ?? 1)
                            let h = max(5, 28 * min(1.0, Double(pt.steps) / Double(peak)))
                            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                .fill(
                                    pt.steps >= snapshot.stepGoal
                                        ? WatchPalette.emerald
                                        : (idx == snapshot.last7Days.count - 1 ? WatchPalette.coral : WatchPalette.coral.opacity(0.6))
                                )
                                .frame(height: h)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 30, alignment: .bottom)

                    if snapshot.streakDays > 0 {
                        Text("watch.complication.progressStreak \(snapshot.completionPercent) \(snapshot.streakDays)")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .padding(10)
                .background(WatchPalette.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(WatchPalette.surfaceBorder, lineWidth: 1)
                )

                // Inline Pill
                HStack(spacing: 4) {
                    Image(systemName: "figure.walk")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(WatchPalette.coral)
                    Text("watch.complication.inlineSteps \(snapshot.compactStepsLabel(locale: locale))")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(WatchPalette.surfaceElevated, in: Capsule())
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
    }
}
