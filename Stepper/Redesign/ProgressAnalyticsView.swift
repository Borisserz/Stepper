//
//  ProgressAnalyticsView.swift
//  Stepper
//
//  Tab 3 — Progress:
//  - Swift Charts 7-day / 30-day interactive bar chart wired to real Apple Health data
//  - Honest Gait Biomechanics card: shows real HealthKit step length & asymmetry when available,
//    or an honest empty state when no walking gait samples exist yet (ZERO fabricated numbers!)
//  - Adaptive 2-column iPad layout, Dynamic Type, full EN+RU localization, modern clipShape styling
//

import Charts
import SwiftUI

struct ProgressDayPoint: Identifiable {
    let date: Date
    let label: String
    let steps: Int
    var id: TimeInterval { date.timeIntervalSince1970 }
}

struct ProgressAnalyticsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppRouter.self) private var router
    @Environment(HealthKitManager.self) private var health
    @Environment(SettingsStore.self) private var settings
    @Environment(UserProfileStore.self) private var userProfile

    enum RangeMode: String, CaseIterable, Identifiable {
        case week
        case month

        var id: String { rawValue }
        var days: Int { self == .week ? 7 : 30 }

        var titleKey: LocalizedStringKey {
            switch self {
            case .week: return "progress.range.7days"
            case .month: return "progress.range.30days"
            }
        }
    }

    @State private var rangeMode: RangeMode = .week
    @State private var selectedChartDate: Date?
    @State private var inspectedDay: Date?
    @State private var showCalendarSheet: Bool = false
    @State private var showExpeditionsSheet: Bool = false

    private var isTabVisible: Bool {
        router.selectedTab == 2 && !showCalendarSheet && !showExpeditionsSheet && inspectedDay == nil
    }

    private var dailyGoal: Double {
        userProfile.dailyStepGoal
    }

    private var chartPoints: [ProgressDayPoint] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let df = DateFormatter()
        df.locale = locale
        df.dateFormat = rangeMode == .week ? "EE" : "d"

        return (0..<rangeMode.days).compactMap { idx in
            guard let day = cal.date(byAdding: .day, value: idx - (rangeMode.days - 1), to: today) else { return nil }
            let raw = (day == today)
                ? (health.todaySteps ?? health.recentDailySteps[day] ?? 0)
                : (health.recentDailySteps[day] ?? 0)
            return ProgressDayPoint(
                date: day,
                label: df.string(from: day).capitalized(with: locale),
                steps: Int(raw.rounded())
            )
        }
    }

    private var avgSteps: Int {
        let vals = chartPoints.map(\.steps)
        guard !vals.isEmpty else { return 0 }
        return vals.reduce(0, +) / vals.count
    }

    private var estimatedMeters: Double {
        let stepLengthMeters = (health.walkingStepLengthCm ?? 74.0) / 100.0
        let totalSteps = Double(chartPoints.reduce(0) { $0 + $1.steps })
        return totalSteps * stepLengthMeters
    }

    private var bestDaySteps: Int {
        chartPoints.map(\.steps).max() ?? 0
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        ZStack {
            p.canvas.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    headerRow(palette: p)

                    if horizontalSizeClass == .regular {
                        HStack(alignment: .top, spacing: 18) {
                            chartCard(palette: p)
                                .frame(maxWidth: .infinity)

                            VStack(spacing: 16) {
                                maxGuideCard
                                gaitBiomechanicsCard(palette: p)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    } else {
                        chartCard(palette: p)
                        maxGuideCard
                        gaitBiomechanicsCard(palette: p)
                    }

                    expeditionsStrip(palette: p)
                }
                .frame(maxWidth: 940)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .refreshable {
                await health.refreshAll()
            }
        }
        .sheet(isPresented: $showCalendarSheet) {
            StreakCalendarCurlSheet()
        }
        .sheet(isPresented: $showExpeditionsSheet) {
            ExpeditionsIslandsSheet()
        }
        .sheet(item: Binding(
            get: { inspectedDay.map(IdentifiableDate.init) },
            set: { inspectedDay = $0?.date }
        )) { item in
            DayHourlyBreakdownSheet(date: item.date)
        }
    }

    // MARK: - Sections

    private func headerRow(palette p: StepperPalette) -> some View {
        HStack {
            Text("tab.progress")
                .font(.largeTitle.weight(.heavy))
                .fontDesign(.rounded)
                .foregroundStyle(p.primaryText)

            Spacer()

            Button {
                StepperHaptics.impact(.light)
                showCalendarSheet = true
            } label: {
                Image(systemName: "calendar")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(StepperPalette.coral)
                    .frame(width: 44, height: 44)
                    .background(p.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.cardBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("progress.openCalendar.accessibility"))
        }
        .padding(.top, 4)
    }

    private func chartCard(palette p: StepperPalette) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 6) {
                ForEach(RangeMode.allCases) { mode in
                    let active = (rangeMode == mode)
                    Button {
                        StepperHaptics.selection()
                        if reduceMotion {
                            rangeMode = mode
                        } else {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                rangeMode = mode
                            }
                        }
                    } label: {
                        Text(mode.titleKey)
                            .font(.footnote.weight(.bold))
                            .fontDesign(.rounded)
                            .foregroundStyle(active ? p.primaryText : p.secondaryText)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 40)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(active ? p.cardSurface : Color.clear)
                                    .shadow(
                                        color: active ? p.shadowColor : .clear,
                                        radius: active && colorScheme != .dark ? 4 : 0,
                                        y: active && colorScheme != .dark ? 2 : 0
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            HStack(spacing: 10) {
                summaryTile(
                    titleKey: "progress.summary.average",
                    value: avgSteps.formatted(),
                    subtitleKey: "progress.summary.stepsPerDay",
                    accent: p.primaryText,
                    palette: p
                )
                summaryTile(
                    titleKey: "metric.distance",
                    value: LocalizedUnits.distance(
                        meters: estimatedMeters,
                        unit: settings.distanceUnit,
                        locale: locale
                    ),
                    subtitleKey: "progress.summary.appleHealth",
                    accent: StepperPalette.wayfinderBlue,
                    palette: p
                )
                summaryTile(
                    titleKey: "progress.summary.best",
                    value: bestDaySteps.formatted(),
                    subtitleKey: "progress.summary.personalRecord",
                    accent: StepperPalette.emerald,
                    palette: p
                )
            }

            let maxY = max(Int(dailyGoal) + 2000, bestDaySteps + 1200)
            let barRadius: CGFloat = rangeMode == .week ? 10 : 4

            Chart {
                RuleMark(y: .value("Goal", dailyGoal))
                    .foregroundStyle(p.secondaryText.opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                    .annotation(position: .top, alignment: .trailing) {
                        Text(LocalizedUnits.compactStepGoal(dailyGoal, locale: locale))
                            .font(.caption2.weight(.bold))
                            .fontDesign(.rounded)
                            .monospacedDigit()
                            .foregroundStyle(p.secondaryText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(p.subtleSurface, in: Capsule())
                    }

                ForEach(chartPoints) { item in
                    let met = Double(item.steps) >= dailyGoal
                    BarMark(
                        x: .value("Day", item.date, unit: .day),
                        y: .value("Steps", item.steps)
                    )
                    .foregroundStyle(
                        LinearGradient(
                            colors: met
                                ? [StepperPalette.emerald, StepperPalette.emerald.opacity(0.75)]
                                : [StepperPalette.coral, StepperPalette.coralGlow],
                            startPoint: .bottom,
                            endPoint: .top
                        )
                    )
                    .clipShape(.rect(cornerRadius: barRadius))
                    .accessibilityLabel(item.label)
                    .accessibilityValue(Text("progress.chart.stepsValue \(item.steps)"))
                }
            }
            .chartYScale(domain: 0...maxY)
            .chartYAxis(.hidden)
            .chartXAxis {
                if rangeMode == .week {
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisValueLabel(format: .dateTime.weekday(.abbreviated).locale(locale))
                    }
                } else {
                    AxisMarks(values: .stride(by: .day, count: 6)) { _ in
                        AxisValueLabel(format: .dateTime.day().locale(locale))
                    }
                }
            }
            .chartXSelection(value: $selectedChartDate)
            .onChange(of: selectedChartDate) { _, picked in
                if let d = picked {
                    StepperHaptics.impact(.light)
                    inspectedDay = Calendar.current.startOfDay(for: d)
                    selectedChartDate = nil
                }
            }
            .frame(minHeight: 180, maxHeight: 220)

            Text("progress.chart.tapHint")
                .font(.caption)
                .foregroundStyle(p.secondaryText)
        }
        .stepperCard(cornerRadius: 24, padding: 16)
    }

    private var maxGuideCard: some View {
        MaxGuideCard(
            badgeKey: "progress.guide.badge",
            tipKeys: [
                "progress.guide.tip1",
                "progress.guide.tip2"
            ],
            pose: .progress,
            isVisible: isTabVisible
        )
    }

    private func gaitBiomechanicsCard(palette p: StepperPalette) -> some View {
        let stepLenCm = health.walkingStepLengthCm
        let asymPercent = health.walkingAsymmetryPercent
        let hasGaitData = (stepLenCm != nil || asymPercent != nil)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("progress.gait.title")
                        .font(.headline.weight(.heavy))
                        .fontDesign(.rounded)
                        .foregroundStyle(p.primaryText)
                    Text("progress.gait.subtitle")
                        .font(.footnote)
                        .foregroundStyle(p.secondaryText)
                }

                Spacer()

                if let asym = asymPercent {
                    let status = gaitStatus(asymmetry: asym)
                    Text(status.labelKey)
                        .font(.caption.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(status.color)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(status.color.opacity(0.14), in: Capsule())
                }
            }

            if hasGaitData {
                HStack(spacing: 12) {
                    ZStack(alignment: .bottom) {
                        if !reduceMotion && isTabVisible {
                            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                                pressureWaveCanvas(time: timeline.date.timeIntervalSinceReferenceDate, palette: p)
                            }
                        } else {
                            pressureWaveCanvas(time: 0, palette: p)
                        }

                        Sneaker3DView(mode: .gait, isVisible: isTabVisible)
                            .frame(width: 132, height: 88)
                    }
                    .frame(width: 132, height: 94)

                    VStack(alignment: .leading, spacing: 6) {
                        if let asym = asymPercent {
                            let balance = String(format: "%.1f%%", max(0, 100.0 - asym))
                            Text("progress.gait.balance \(balance)")
                                .font(.headline.weight(.heavy))
                                .fontDesign(.rounded)
                                .monospacedDigit()
                                .foregroundStyle(p.primaryText)
                        }

                        if let len = stepLenCm {
                            let cmUnit = LocalizedUnits.lengthSymbol(locale: locale)
                            Text("progress.gait.stepLength \(Int(len.rounded())) \(cmUnit)")
                                .font(.footnote.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(p.secondaryText)
                        }

                        Text("progress.gait.sourceNote")
                            .font(.caption)
                            .foregroundStyle(p.secondaryText)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                // Honest empty state — ZERO fabricated metrics!
                HStack(spacing: 14) {
                    Image(systemName: "figure.walk.motion")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(StepperPalette.wayfinderBlue)
                        .frame(width: 48, height: 48)
                        .background(
                            StepperPalette.wayfinderBlue.opacity(colorScheme == .dark ? 0.18 : 0.11),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                        )
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("progress.gait.empty.title")
                            .font(.subheadline.weight(.bold))
                            .fontDesign(.rounded)
                            .foregroundStyle(p.primaryText)
                        Text("progress.gait.empty.subtitle")
                            .font(.footnote)
                            .foregroundStyle(p.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
        .stepperCard(cornerRadius: 24, padding: 16)
    }

    private func gaitStatus(asymmetry: Double) -> (labelKey: LocalizedStringKey, color: Color) {
        if asymmetry <= 5.0 {
            return ("progress.gait.status.balanced", StepperPalette.emerald)
        } else if asymmetry <= 10.0 {
            return ("progress.gait.status.moderate", StepperPalette.amber)
        } else {
            return ("progress.gait.status.elevated", StepperPalette.coral)
        }
    }

    private func pressureWaveCanvas(time t: TimeInterval, palette p: StepperPalette) -> some View {
        Canvas { ctx, size in
            let floorY = size.height * 0.84
            let phase = t * 2.55
            let norm = 0.5 + 0.34 * sin(phase + 0.35)
            let px = size.width * (0.18 + norm * 0.64)

            var base = Path()
            base.move(to: CGPoint(x: 8, y: floorY))
            base.addLine(to: CGPoint(x: size.width - 8, y: floorY))
            ctx.stroke(base, with: .color(p.secondaryText.opacity(0.22)), lineWidth: 1.5)

            var wave = Path()
            for x in stride(from: 10.0, through: Double(size.width) - 10.0, by: 4.0) {
                let dist = abs(x - px) / 28.0
                let amp = exp(-dist * dist * 1.4) * 8.0
                let y = floorY + 1 + amp * sin((x - px) * 0.12 + Double.pi * 0.5)
                if x == 10.0 {
                    wave.move(to: CGPoint(x: x, y: y))
                } else {
                    wave.addLine(to: CGPoint(x: x, y: y))
                }
            }
            ctx.stroke(wave, with: .color(StepperPalette.wayfinderBlue.opacity(0.85)), lineWidth: 2.2)
        }
    }

    private func expeditionsStrip(palette p: StepperPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("progress.expeditions.title")
                    .font(.headline.weight(.heavy))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)
                Spacer()
                Button {
                    StepperHaptics.impact(.light)
                    showExpeditionsSheet = true
                } label: {
                    Text("progress.expeditions.all")
                        .font(.footnote.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(StepperPalette.coral)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(ExpeditionIsland.all) { island in
                        Button {
                            StepperHaptics.impact(.light)
                            showExpeditionsSheet = true
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Image(island.imageName)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 152, height: 108)
                                    .clipShape(.rect(cornerRadius: 18))
                                    .accessibilityHidden(true)

                                Text(island.titleKey)
                                    .font(.footnote.weight(.bold))
                                    .fontDesign(.rounded)
                                    .foregroundStyle(p.primaryText)
                                    .lineLimit(1)

                                HStack(spacing: 4) {
                                    Text(LocalizedUnits.distance(meters: island.totalKm * 1000, unit: settings.distanceUnit, locale: locale))
                                    Text("·")
                                    Text(island.badgeKey)
                                }
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(p.secondaryText)
                                .lineLimit(1)
                            }
                            .frame(width: 152)
                            .padding(8)
                            .background(p.cardSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(p.cardBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func summaryTile(
        titleKey: LocalizedStringKey,
        value: String,
        subtitleKey: LocalizedStringKey,
        accent: Color,
        palette p: StepperPalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(titleKey)
                .font(.caption.weight(.semibold))
                .fontDesign(.rounded)
                .foregroundStyle(p.secondaryText)
            Text(value)
                .font(.headline.weight(.heavy))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(accent)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(subtitleKey)
                .font(.caption2)
                .foregroundStyle(p.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
