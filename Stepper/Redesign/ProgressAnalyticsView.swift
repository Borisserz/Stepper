//
//  ProgressAnalyticsView.swift
//  Stepper
//
//  Tab 3 — Progress:
//  - Native NavigationStack with large title + Calendar toolbar button
//  - Swift Charts 7-day / 30-day interactive bar chart fused with live CoreMotion
//    pedometer today steps (100% parity with Today)
//  - Delicate Y-axis ticks + interactive scrub popover before opening DayHourlyBreakdownSheet
//  - Honest estimated-distance label & honest Gait Biomechanics empty state
//  - Context-preserving Expedition strip (sets activeIslandID before opening sheet)
//

import Charts
import SwiftData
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
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppRouter.self) private var router
    @Environment(HealthKitManager.self) private var health
    @Environment(PedometerService.self) private var pedometer
    @Environment(SettingsStore.self) private var settings
    @Environment(UserProfileStore.self) private var userProfile
    @Environment(EcosystemSyncManager.self) private var ecosystemSync

    @AppStorage("stepper.activeIslandID") private var activeIslandID: String = "kyoto"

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
    @State private var inspectedDay: IdentifiableDate?
    @State private var showCalendarSheet: Bool = false
    @State private var showExpeditionsSheet: Bool = false

    private var isTabVisible: Bool {
        router.selectedTab == 2 && !showCalendarSheet && !showExpeditionsSheet && inspectedDay == nil
    }

    private var dailyGoal: Double {
        userProfile.dailyStepGoal
    }

    private var fusedTodaySteps: Double {
        max(health.todaySteps ?? 0, Double(pedometer.liveTodaySteps))
    }

    private var chartPoints: [ProgressDayPoint] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let weekStyle = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale).weekday(.abbreviated)
        let dayStyle = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale).day()

        return (0..<rangeMode.days).compactMap { idx in
            guard let day = cal.date(byAdding: .day, value: idx - (rangeMode.days - 1), to: today) else { return nil }
            let raw = (day == today)
                ? max(fusedTodaySteps, health.recentDailySteps[day] ?? 0)
                : (health.recentDailySteps[day] ?? 0)
            let formatted = (rangeMode == .week ? day.formatted(weekStyle) : day.formatted(dayStyle))
                .capitalized(with: locale)
            return ProgressDayPoint(
                date: day,
                label: formatted,
                steps: Int(raw.rounded())
            )
        }
    }

    private var selectedChartPoint: ProgressDayPoint? {
        guard let selectedChartDate else { return nil }
        let cal = Calendar.current
        let target = cal.startOfDay(for: selectedChartDate)
        return chartPoints.first(where: { cal.isDate($0.date, inSameDayAs: target) })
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

        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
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
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
                .refreshable {
                    await health.refreshAll(context: modelContext)
                    ecosystemSync.refreshEcosystemReadState()
                }
            }
            .navigationTitle(Text("tab.progress"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        StepperHaptics.impact(.light)
                        showCalendarSheet = true
                    } label: {
                        Image(systemName: "calendar")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(StepperPalette.coral)
                    }
                    .accessibilityLabel(Text("progress.openCalendar.accessibility"))
                }
            }
        }
        .sheet(isPresented: $showCalendarSheet) {
            StreakCalendarCurlSheet()
        }
        .sheet(isPresented: $showExpeditionsSheet) {
            ExpeditionsIslandsSheet()
        }
        .sheet(item: $inspectedDay) { item in
            DayHourlyBreakdownSheet(date: item.date)
        }
    }

    // MARK: - Sections

    private func chartCard(palette p: StepperPalette) -> some View {
        let points = chartPoints
        let activeSelection = selectedChartPoint
        let maxY = max(Int(dailyGoal) + 2000, bestDaySteps + 1200)
        let barRadius: CGFloat = rangeMode == .week ? 10 : 4

        return VStack(spacing: 14) {
            HStack(spacing: 6) {
                ForEach(RangeMode.allCases) { mode in
                    let active = (rangeMode == mode)
                    Button {
                        StepperHaptics.selection()
                        selectedChartDate = nil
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
                            .frame(minHeight: 44)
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
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            .padding(4)
            .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) {
                    summaryTilesContent(palette: p)
                }
            } else {
                HStack(spacing: 10) {
                    summaryTilesContent(palette: p)
                }
            }

            if let selected = activeSelection {
                scrubPopoverBanner(point: selected, palette: p)
            }

            HStack {
                Spacer()
                HStack(spacing: 6) {
                    Capsule()
                        .fill(p.secondaryText.opacity(0.55))
                        .frame(width: 14, height: 1.5)
                    Text("ring.ofGoal \(LocalizedUnits.compactStepGoal(dailyGoal, locale: locale))")
                        .font(.caption.weight(.semibold))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(p.secondaryText)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(p.subtleSurface, in: Capsule())
            }

            Chart {
                RuleMark(y: .value("Goal", dailyGoal))
                    .foregroundStyle(p.secondaryText.opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))

                if let selected = activeSelection {
                    RuleMark(x: .value("Selected", selected.date, unit: .day))
                        .foregroundStyle(StepperPalette.coral.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                }

                ForEach(points) { item in
                    let met = Double(item.steps) >= dailyGoal
                    let isSelected = activeSelection?.id == item.id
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
                    .opacity(activeSelection == nil || isSelected ? 1.0 : 0.48)
                    .clipShape(.rect(cornerRadius: barRadius))
                    .accessibilityLabel(item.label)
                    .accessibilityValue(Text("progress.chart.stepsValue \(item.steps)"))
                }
            }
            .chartYScale(domain: 0...maxY)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6))
                        .foregroundStyle(p.cardBorder.opacity(0.65))
                    AxisValueLabel {
                        if let steps = value.as(Int.self) {
                            Text(LocalizedUnits.compactStepGoal(Double(steps), locale: locale))
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(p.secondaryText)
                        }
                    }
                }
            }
            .chartXAxis {
                if rangeMode == .week {
                    AxisMarks(values: .stride(by: .day)) { _ in
                        AxisValueLabel(format: .dateTime.weekday(.abbreviated).locale(locale), centered: true)
                    }
                } else {
                    AxisMarks(values: .stride(by: .day, count: 6)) { _ in
                        AxisValueLabel(format: .dateTime.day().locale(locale), centered: true)
                    }
                }
            }
            .chartXSelection(value: $selectedChartDate)
            .onChange(of: selectedChartDate) { _, picked in
                if picked != nil {
                    StepperHaptics.selection()
                }
            }
            .frame(minHeight: 190, maxHeight: 230)

            Text("progress.chart.tapHint")
                .font(.caption)
                .foregroundStyle(p.secondaryText)
        }
        .stepperCard(cornerRadius: 24, padding: 16)
    }

    private func scrubPopoverBanner(point: ProgressDayPoint, palette p: StepperPalette) -> some View {
        let dateText = point.date.formatted(
            Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale)
        )
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(dateText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(p.secondaryText)
                Text("dayBreakdown.stepsTotal \(point.steps)")
                    .font(.subheadline.weight(.heavy))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(p.primaryText)
            }

            Spacer(minLength: 6)

            Button {
                StepperHaptics.impact(.light)
                inspectedDay = IdentifiableDate(date: point.date)
            } label: {
                HStack(spacing: 4) {
                    Text("progress.chart.hourlyDetails")
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                }
                .font(.caption.weight(.bold))
                .fontDesign(.rounded)
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(StepperPalette.coralFill, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(StepperPalette.coral.opacity(0.35), lineWidth: 1)
        )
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
                        .accessibilityAddTraits(.isHeader)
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
                        .background(
                            status.color.opacity(StepperPalette.pillTintOpacity(for: colorScheme)),
                            in: Capsule()
                        )
                }
            }

            if hasGaitData {
                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 12) {
                            gaitSneakerStage(palette: p)
                            gaitMetricsDetails(stepLenCm: stepLenCm, asymPercent: asymPercent, palette: p)
                        }
                    } else {
                        HStack(spacing: 12) {
                            gaitSneakerStage(palette: p)
                            gaitMetricsDetails(stepLenCm: stepLenCm, asymPercent: asymPercent, palette: p)
                            Spacer(minLength: 0)
                        }
                    }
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
            let floorY = size.height * 0.50
            let phase = t * 2.55
            let norm = 0.5 + 0.34 * sin(phase + 0.35)
            let px = size.width * (0.18 + norm * 0.64)

            var base = Path()
            base.move(to: CGPoint(x: 8, y: floorY))
            base.addLine(to: CGPoint(x: size.width - 8, y: floorY))
            ctx.stroke(base, with: .color(p.secondaryText.opacity(0.24)), lineWidth: 1.5)

            var wave = Path()
            for x in stride(from: 10.0, through: Double(size.width) - 10.0, by: 4.0) {
                let dist = abs(x - px) / 28.0
                let amp = exp(-dist * dist * 1.4) * 6.5
                let y = floorY + amp * sin((x - px) * 0.12 + Double.pi * 0.5)
                if x == 10.0 {
                    wave.move(to: CGPoint(x: x, y: y))
                } else {
                    wave.addLine(to: CGPoint(x: x, y: y))
                }
            }
            ctx.stroke(wave, with: .color(StepperPalette.wayfinderBlue.opacity(0.88)), lineWidth: 2.2)
        }
    }

    private func expeditionsStrip(palette p: StepperPalette) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("progress.expeditions.title")
                    .font(.headline.weight(.heavy))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)
                    .accessibilityAddTraits(.isHeader)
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

            if horizontalSizeClass == .regular {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: 4),
                    spacing: 14
                ) {
                    ForEach(ExpeditionIsland.all) { island in
                        expeditionCardButton(island, fillWidth: true, palette: p)
                    }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(ExpeditionIsland.all) { island in
                            expeditionCardButton(island, fillWidth: false, palette: p)
                        }
                    }
                }
            }
        }
    }

    private func expeditionCardButton(_ island: ExpeditionIsland, fillWidth: Bool, palette p: StepperPalette) -> some View {
        Button {
            StepperHaptics.impact(.light)
            activeIslandID = island.id
            showExpeditionsSheet = true
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(island.imageName)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: fillWidth ? .infinity : 152)
                    .frame(height: 108)
                    .clipped()
                    .clipShape(.rect(cornerRadius: 18))
                    .accessibilityHidden(true)

                Text(island.titleKey)
                    .font(.footnote.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)
                    .lineLimit(1)

                HStack(spacing: 4) {
                    Text(ExpeditionIsland.formatDistance(meters: island.totalKm * 1000, unit: settings.distanceUnit, locale: locale))
                    Text("·")
                    Text(island.badgeKey)
                }
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(p.secondaryText)
                .lineLimit(1)
            }
            .frame(maxWidth: fillWidth ? .infinity : nil, alignment: .leading)
            .frame(width: fillWidth ? nil : 152)
            .padding(8)
            .background(p.cardSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(p.cardBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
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
                .font(.caption)
                .foregroundStyle(p.secondaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private func summaryTilesContent(palette p: StepperPalette) -> some View {
        summaryTile(
            titleKey: "progress.summary.average",
            value: avgSteps.formatted(.number.grouping(.automatic).locale(locale)),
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
            subtitleKey: "progress.summary.estimated",
            accent: StepperPalette.wayfinderBlue,
            palette: p
        )
        summaryTile(
            titleKey: "progress.summary.best",
            value: bestDaySteps.formatted(.number.grouping(.automatic).locale(locale)),
            subtitleKey: "progress.summary.personalRecord",
            accent: StepperPalette.emerald,
            palette: p
        )
    }

    private func gaitSneakerStage(palette p: StepperPalette) -> some View {
        VStack(spacing: 0) {
            Sneaker3DView(mode: .gait, isVisible: isTabVisible)
                .frame(width: 132, height: 74)

            Group {
                if !reduceMotion && isTabVisible {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                        pressureWaveCanvas(time: timeline.date.timeIntervalSinceReferenceDate, palette: p)
                    }
                } else {
                    pressureWaveCanvas(time: 0, palette: p)
                }
            }
            .frame(width: 132, height: 24)
        }
        .frame(width: 132, height: 98)
    }

    private func gaitMetricsDetails(
        stepLenCm: Double?,
        asymPercent: Double?,
        palette p: StepperPalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let asym = asymPercent {
                let balanceValue = max(0, 100.0 - asym)
                    .formatted(.number.precision(.fractionLength(1)).locale(locale))
                let balance = "\(balanceValue)%"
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
    }
}
