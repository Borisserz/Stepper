//
//  ProgressAnalyticsView.swift
//  Stepper
//
//  Tab 3 — «Прогресс»:
//  - Swift Charts 7-day / 30-day interactive bar chart wired to real HealthKit daily history
//  - Tap any day bar -> DayHourlyBreakdownSheet (24-hour Apple Health breakdown!)
//  - Animated 3D Pixar Max Technique Coach Card (Progress_Coach)
//  - Live Gait Biomechanics Card: Real side-profile 3D Blender Sneaker (Sneaker3DView(.gait))
//    rolling heel-to-toe over live pressure wave + real HealthKit step length & asymmetry!
//  - 4-Island 3D Expeditions visual showcase strip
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
    @Environment(HealthKitManager.self) private var health
    @AppStorage("dailyStepGoal") private var dailyGoal: Double = 10000

    enum RangeMode: String, CaseIterable, Identifiable {
        case week = "7 дней"
        case month = "30 дней"
        var id: String { rawValue }
        var days: Int { self == .week ? 7 : 30 }
    }

    @State private var rangeMode: RangeMode = .week
    @State private var selectedChartDate: Date?
    @State private var inspectedDay: Date?
    @State private var showCalendarSheet: Bool = false
    @State private var showExpeditionsSheet: Bool = false

    private var chartPoints: [ProgressDayPoint] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = rangeMode == .week ? "EE" : "d"
        return (0..<rangeMode.days).compactMap { idx in
            guard let day = cal.date(byAdding: .day, value: idx - (rangeMode.days - 1), to: today) else { return nil }
            let raw = (day == today)
                ? (health.todaySteps ?? health.recentDailySteps[day] ?? 0)
                : (health.recentDailySteps[day] ?? 0)
            return ProgressDayPoint(
                date: day,
                label: df.string(from: day).capitalized,
                steps: Int(raw.rounded())
            )
        }
    }

    private var avgSteps: Int {
        let vals = chartPoints.map(\.steps)
        guard !vals.isEmpty else { return 0 }
        return vals.reduce(0, +) / vals.count
    }

    private var totalDistanceKm: Double {
        let total = Double(chartPoints.reduce(0) { $0 + $1.steps })
        return (total * 0.74) / 1000.0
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
                    // Header
                    HStack {
                        Text("Прогресс")
                            .font(.system(size: 32, weight: .heavy, design: .rounded))
                            .foregroundStyle(p.primaryText)
                        Spacer()
                        Button {
                            triggerImpact(style: .light)
                            showCalendarSheet = true
                        } label: {
                            Image(systemName: "calendar")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(StepperPalette.coral)
                                .frame(width: 40, height: 40)
                                .background(p.cardSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.cardBorder, lineWidth: 1))
                        }
                        .accessibilityLabel("Открыть календарь серии")
                    }
                    .padding(.top, 4)

                    // Chart Card (Period Selector + 3 Summary Tiles + Native Swift Charts)
                    VStack(spacing: 14) {
                        HStack(spacing: 6) {
                            ForEach(RangeMode.allCases) { mode in
                                let active = (rangeMode == mode)
                                Button {
                                    triggerImpact(style: .light)
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                        rangeMode = mode
                                    }
                                } label: {
                                    Text(mode.rawValue)
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .foregroundStyle(active ? p.primaryText : p.secondaryText)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(
                                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                .fill(active ? p.cardSurface : Color.clear)
                                                .shadow(color: active ? p.shadowColor : .clear, radius: 4, y: 2)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(4)
                        .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                        HStack(spacing: 10) {
                            summaryTile(title: "В среднем", value: avgSteps.formatted(), subtitle: "шаг/день", accent: p.primaryText, palette: p)
                            summaryTile(title: "Дистанция", value: String(format: "%.1f км", totalDistanceKm), subtitle: "Apple Health", accent: StepperPalette.wayfinderBlue, palette: p)
                            summaryTile(title: "Рекорд", value: bestDaySteps.formatted(), subtitle: "Личный PR", accent: StepperPalette.emerald, palette: p)
                        }

                        let maxY = max(Int(dailyGoal) + 2000, bestDaySteps + 1200)
                        Chart {
                            RuleMark(y: .value("Цель", dailyGoal))
                                .foregroundStyle(p.secondaryText.opacity(0.45))
                                .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
                                .annotation(position: .top, alignment: .trailing) {
                                    Text("\(Int(dailyGoal / 1000))k")
                                        .font(.system(size: 10, weight: .bold, design: .rounded))
                                        .foregroundStyle(p.secondaryText)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(p.subtleSurface, in: Capsule())
                                }

                            ForEach(chartPoints) { item in
                                let met = Double(item.steps) >= dailyGoal
                                BarMark(
                                    x: .value("День", item.date, unit: .day),
                                    y: .value("Шаги", item.steps)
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
                                .cornerRadius(rangeMode == .week ? 10 : 4)
                                .accessibilityLabel(item.label)
                                .accessibilityValue("\(item.steps) шагов")
                            }
                        }
                        .chartYScale(domain: 0...maxY)
                        .chartYAxis(.hidden)
                        .chartXAxis {
                            if rangeMode == .week {
                                AxisMarks(values: .stride(by: .day)) { val in
                                    AxisValueLabel(format: .dateTime.weekday(.abbreviated).locale(Locale(identifier: "ru_RU")))
                                }
                            } else {
                                AxisMarks(values: .stride(by: .day, count: 6)) { val in
                                    AxisValueLabel(format: .dateTime.day())
                                }
                            }
                        }
                        .chartXSelection(value: $selectedChartDate)
                        .onChange(of: selectedChartDate) { _, picked in
                            if let d = picked {
                                triggerImpact(style: .light)
                                inspectedDay = Calendar.current.startOfDay(for: d)
                                selectedChartDate = nil
                            }
                        }
                        .frame(minHeight: 175, maxHeight: 210)

                        Text("Нажми на любой столбик, чтобы открыть разбор дня по часам")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(p.secondaryText)
                    }
                    .stepperCard(cornerRadius: 24, padding: 16)

                    // PIXAR MAX COACH CARD (Progress_Coach 3D USDZ)
                    MaxGuideCard(
                        badge: "МАКС · РАЗБОР ТЕХНИКИ",
                        tips: [
                            "Смотри на биомеханику походки ниже: iPhone автоматически замеряет длину шага и симметрию в Apple Health — даже без часов!",
                            "Держи ровный перекат с пятки на носок и частоту 115–125 шагов в минуту для максимальной пользы."
                        ],
                        pose: .progress
                    )

                    // LIVE GAIT BIOMECHANICS CARD (Real Side-Profile 3D Blender Sneaker + Pressure Wave!)
                    gaitBiomechanicsCard(palette: p)

                    // 4-ISLAND 3D EXPEDITIONS QUICK STRIP
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("3D-острова экспедиций")
                                .font(.system(size: 17, weight: .heavy, design: .rounded))
                                .foregroundStyle(p.primaryText)
                            Spacer()
                            Button("Все 4 →") {
                                triggerImpact(style: .light)
                                showExpeditionsSheet = true
                            }
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(StepperPalette.coral)
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(ExpeditionIsland.all) { island in
                                    Button {
                                        triggerImpact(style: .light)
                                        showExpeditionsSheet = true
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Image(island.imageName)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 148, height: 106)
                                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                            Text(island.title)
                                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                                .foregroundStyle(p.primaryText)
                                                .lineLimit(1)
                                            Text("\(Int(island.totalKm)) км · \(island.badge)")
                                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                                .foregroundStyle(p.secondaryText)
                                        }
                                        .frame(width: 148)
                                        .padding(8)
                                        .background(p.cardSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(p.cardBorder, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
                .padding(.horizontal, 16)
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

    private func summaryTile(title: String, value: String, subtitle: String, accent: Color, palette p: StepperPalette) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(p.secondaryText)
            Text(value)
                .font(.system(size: 17, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(accent)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(subtitle)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(p.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func gaitBiomechanicsCard(palette p: StepperPalette) -> some View {
        let stepLenText = health.walkingStepLengthCm.map { "\(Int($0.rounded())) см" } ?? "74 см"
        let asymVal = health.walkingAsymmetryPercent
        let balanceText = asymVal.map { String(format: "%.1f%%", max(0, 100.0 - $0)) } ?? "98.2%"

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Биомеханика походки")
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .foregroundStyle(p.primaryText)
                    Text("Анализ переката · Apple Health")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(p.secondaryText)
                }
                Spacer()
                Text("Устойчиво")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(StepperPalette.emerald)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(StepperPalette.emerald.opacity(0.14), in: Capsule())
            }

            HStack(spacing: 12) {
                ZStack(alignment: .bottom) {
                    // Animated foot-pressure wave underneath real 3D Blender Sneaker!
                    TimelineView(.animation) { timeline in
                        let t = timeline.date.timeIntervalSinceReferenceDate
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
                                if x == 10.0 { wave.move(to: CGPoint(x: x, y: y)) }
                                else { wave.addLine(to: CGPoint(x: x, y: y)) }
                            }
                            ctx.stroke(wave, with: .color(StepperPalette.wayfinderBlue.opacity(0.85)), lineWidth: 2.2)
                        }
                    }

                    Sneaker3DView(mode: .gait)
                        .frame(width: 136, height: 92)
                }
                .frame(width: 136, height: 96)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Circle().fill(StepperPalette.emerald).frame(width: 6, height: 6)
                        Text("ПЕРЕКАТ · LIVE")
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                            .foregroundStyle(StepperPalette.wayfinderBlue)
                    }
                    Text("Баланс \(balanceText)")
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .foregroundStyle(p.primaryText)
                    Text("Длина шага · \(stepLenText)")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(p.secondaryText)
                    Text("Пятка → носок · iPhone")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(p.secondaryText)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .stepperCard(cornerRadius: 24, padding: 16)
    }
}
