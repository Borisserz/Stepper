//
//  StreakCalendarCurlSheet.swift
//  Stepper
//
//  FoodTracker-inspired Physical Spiral Sketchbook Calendar:
//  - Metallic wire coil spine along the top edge
//  - Interactive 3D cylindrical page-curl swipe & tap between months
//  - Live HealthKit daily step rings + Day Hourly Breakdown popup
//

import Charts
import SwiftUI

struct StreakCalendarCurlSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(HealthKitManager.self) private var health
    @AppStorage("dailyStepGoal") private var dailyGoal: Double = 10000

    @State private var monthOffset: Int = 0
    @State private var dragCurlProgress: CGFloat = 0 // -1...1 physical page curl
    @State private var isTurningPage: Bool = false
    @State private var selectedDay: Date?

    private let weekdays = ["ПН", "ВТ", "СР", "ЧТ", "ПТ", "СБ", "ВС"]

    private var displayedMonth: Date {
        let cal = Calendar.current
        let base = cal.date(from: cal.dateComponents([.year, .month], from: Date())) ?? Date()
        return cal.date(byAdding: .month, value: monthOffset, to: base) ?? base
    }

    private var monthTitle: String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "LLLL yyyy"
        return df.string(from: displayedMonth).capitalized
    }

    private var calendarCells: [Date?] {
        let cal = Calendar.current
        guard let range = cal.range(of: .day, in: .month, for: displayedMonth) else { return [] }
        let firstWeekday = cal.component(.weekday, from: displayedMonth)
        // Monday-first index (0...6)
        let leadingBlanks = (firstWeekday + 5) % 7
        var items: [Date?] = Array(repeating: nil, count: leadingBlanks)
        for day in range {
            if let d = cal.date(byAdding: .day, value: day - 1, to: displayedMonth) {
                items.append(cal.startOfDay(for: d))
            }
        }
        return items
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)
        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        // Streak summary pill
                        HStack(spacing: 14) {
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [StepperPalette.amber, StepperPalette.coral],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(width: 44, height: 44)
                                    .shadow(color: StepperPalette.coral.opacity(0.4), radius: 8, y: 3)
                                Image(systemName: "flame.fill")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(health.currentStreakDays(goal: dailyGoal)) дн. подряд")
                                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                                    .foregroundStyle(p.primaryText)
                                Text("Свайпай лист влево или вправо — перелистывание")
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(p.secondaryText)
                            }
                            Spacer()
                        }
                        .stepperCard(cornerRadius: 22, padding: 14)

                        // Physical Spiral Sketchbook Notebook with 3D Cylindrical Page Curl!
                        ZStack {
                            // Underlying paper stack edge
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .fill(colorScheme == .dark ? Color(red: 0.06, green: 0.07, blue: 0.10) : Color(white: 0.91))
                                .offset(y: 7)
                                .padding(.horizontal, 8)

                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .fill(colorScheme == .dark ? Color(red: 0.075, green: 0.085, blue: 0.115) : Color(white: 0.95))
                                .offset(y: 3.5)
                                .padding(.horizontal, 4)

                            // Active Curled Page Sheet
                            notebookSheet(palette: p)
                                .rotation3DEffect(
                                    .degrees(Double(dragCurlProgress) * -28.0),
                                    axis: (x: 0.08, y: 1.0, z: 0.02),
                                    anchor: dragCurlProgress < 0 ? .leading : .trailing,
                                    perspective: 0.55
                                )
                                .offset(x: dragCurlProgress * 18)
                                .overlay(
                                    // Dynamic physical curl highlight & crease shadow
                                    LinearGradient(
                                        colors: [
                                            Color.black.opacity(abs(dragCurlProgress) * 0.18),
                                            Color.white.opacity(abs(dragCurlProgress) * 0.22),
                                            Color.black.opacity(abs(dragCurlProgress) * 0.24)
                                        ],
                                        startPoint: dragCurlProgress < 0 ? .leading : .trailing,
                                        endPoint: dragCurlProgress < 0 ? .trailing : .leading
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                                    .allowsHitTesting(false)
                                )
                                .gesture(
                                    DragGesture(minimumDistance: 12)
                                        .onChanged { val in
                                            guard !isTurningPage else { return }
                                            let norm = max(-1.0, min(1.0, val.translation.width / 220.0))
                                            dragCurlProgress = norm
                                        }
                                        .onEnded { val in
                                            if val.translation.width < -55 {
                                                turnMonth(by: 1)
                                            } else if val.translation.width > 55 {
                                                turnMonth(by: -1)
                                            } else {
                                                withAnimation(.spring(response: 0.45, dampingFraction: 0.72)) {
                                                    dragCurlProgress = 0
                                                }
                                            }
                                        }
                                )
                        }
                        .padding(.top, 8)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle("Календарь серии")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(StepperPalette.coral)
                }
            }
            .sheet(item: Binding(
                get: { selectedDay.map(IdentifiableDate.init) },
                set: { selectedDay = $0?.date }
            )) { item in
                DayHourlyBreakdownSheet(date: item.date)
            }
        }
    }

    @ViewBuilder
    private func notebookSheet(palette p: StepperPalette) -> some View {
        VStack(spacing: 14) {
            // Metallic spiral wire rings along top spine
            HStack(spacing: 0) {
                ForEach(0..<11, id: \.self) { _ in
                    Spacer()
                    VStack(spacing: 0) {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: colorScheme == .dark
                                        ? [Color(white: 0.65), Color(white: 0.30), Color(white: 0.55)]
                                        : [Color(white: 0.78), Color(white: 0.45), Color(white: 0.85)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: 6, height: 18)
                        Circle()
                            .fill(p.canvas)
                            .frame(width: 9, height: 9)
                            .offset(y: -4)
                    }
                    Spacer()
                }
            }
            .padding(.top, -10)

            // Month controls header
            HStack {
                Button { turnMonth(by: -1) } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(p.primaryText)
                        .frame(width: 34, height: 34)
                        .background(p.subtleSurface, in: Circle())
                }
                Spacer()
                Text(monthTitle)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(p.primaryText)
                Spacer()
                Button { turnMonth(by: 1) } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(monthOffset < 0 ? p.primaryText : p.secondaryText.opacity(0.35))
                        .frame(width: 34, height: 34)
                        .background(p.subtleSurface, in: Circle())
                }
                .disabled(monthOffset >= 0)
            }

            // Weekday labels
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 8) {
                ForEach(weekdays, id: \.self) { wd in
                    Text(wd)
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(p.secondaryText)
                }
            }

            // Calendar days grid with live HealthKit progress rings
            let cal = Calendar.current
            let todayStart = cal.startOfDay(for: Date())
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 10) {
                ForEach(Array(calendarCells.enumerated()), id: \.offset) { _, dateOpt in
                    if let day = dateOpt {
                        let isToday = (day == todayStart)
                        let steps = isToday ? (health.todaySteps ?? health.recentDailySteps[day] ?? 0) : (health.recentDailySteps[day] ?? 0)
                        let progress = dailyGoal > 0 ? min(1.0, steps / dailyGoal) : 0
                        let metGoal = progress >= 1.0
                        let dayNum = cal.component(.day, from: day)

                        Button {
                            triggerImpact(style: .light)
                            selectedDay = day
                        } label: {
                            ZStack {
                                if isToday {
                                    Circle()
                                        .fill(StepperPalette.coral)
                                        .frame(width: 36, height: 36)
                                } else {
                                    Circle()
                                        .stroke(p.secondaryText.opacity(0.16), lineWidth: 2.5)
                                        .frame(width: 36, height: 36)
                                    if progress > 0.02 {
                                        Circle()
                                            .trim(from: 0, to: progress)
                                            .stroke(
                                                metGoal ? StepperPalette.emerald : StepperPalette.coral,
                                                style: StrokeStyle(lineWidth: 2.8, lineCap: .round)
                                            )
                                            .rotationEffect(.degrees(-90))
                                            .frame(width: 36, height: 36)
                                    }
                                }
                                Text("\(dayNum)")
                                    .font(.system(size: 13, weight: isToday ? .heavy : .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(isToday ? .white : p.primaryText)
                            }
                            .frame(height: 38)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Color.clear.frame(height: 38)
                    }
                }
            }
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(colorScheme == .dark ? p.cardSurface : Color(red: 0.996, green: 0.992, blue: 0.980))
                .shadow(color: p.shadowColor, radius: 14, y: 7)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(p.cardBorder, lineWidth: 1)
        )
    }

    private func turnMonth(by delta: Int) {
        if delta > 0 && monthOffset >= 0 { return }
        isTurningPage = true
        triggerImpact(style: .light)
        withAnimation(.easeIn(duration: 0.16)) {
            dragCurlProgress = delta > 0 ? -0.95 : 0.95
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            monthOffset += delta
            dragCurlProgress = delta > 0 ? 0.45 : -0.45
            withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
                dragCurlProgress = 0
            }
            isTurningPage = false
        }
    }
}

struct IdentifiableDate: Identifiable {
    let date: Date
    var id: TimeInterval { date.timeIntervalSince1970 }
}

// MARK: - Full Day Hourly Breakdown Popup (Tapped from Calendar OR Progress Bar)
struct DayHourlyBreakdownSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(HealthKitManager.self) private var health
    @AppStorage("dailyStepGoal") private var dailyGoal: Double = 10000

    let date: Date
    @State private var hourlySteps: [Double] = Array(repeating: 0, count: 24)
    @State private var isLoading = true

    private var dateTitle: String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateStyle = .long
        return df.string(from: date)
    }

    private var totalSteps: Int {
        let sum = Int(hourlySteps.reduce(0, +).rounded())
        if sum > 0 { return sum }
        let cal = Calendar.current
        let key = cal.startOfDay(for: date)
        if key == cal.startOfDay(for: Date()) {
            return Int((health.todaySteps ?? 0).rounded())
        }
        return Int((health.recentDailySteps[key] ?? 0).rounded())
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)
        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()
                VStack(spacing: 18) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(dateTitle)
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(p.secondaryText)
                            Text("\(totalSteps.formatted()) шагов")
                                .font(.system(size: 32, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(p.primaryText)
                        }
                        Spacer()
                        let met = Double(totalSteps) >= dailyGoal
                        Text(met ? "Цель взята" : "\(Int(min(100, (Double(totalSteps) / max(1, dailyGoal)) * 100)))%")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(met ? StepperPalette.emerald : StepperPalette.coral)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background((met ? StepperPalette.emerald : StepperPalette.coral).opacity(0.14), in: Capsule())
                    }
                    .stepperCard(cornerRadius: 22, padding: 16)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Активность по часам (Apple Health)")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(p.primaryText)

                        if isLoading {
                            ProgressView()
                                .frame(maxWidth: .infinity, minHeight: 180)
                        } else {
                            Chart {
                                ForEach(0..<24, id: \.self) { hour in
                                    BarMark(
                                        x: .value("Час", hour),
                                        y: .value("Шаги", hourlySteps[hour])
                                    )
                                    .foregroundStyle(
                                        LinearGradient(
                                            colors: [StepperPalette.coral, StepperPalette.amber],
                                            startPoint: .bottom,
                                            endPoint: .top
                                        )
                                    )
                                    .cornerRadius(4)
                                }
                            }
                            .chartXScale(domain: 0...23)
                            .chartXAxis {
                                AxisMarks(values: [0, 6, 12, 18, 23]) { val in
                                    if let hr = val.as(Int.self) {
                                        AxisValueLabel("\(hr):00")
                                    }
                                }
                            }
                            .frame(minHeight: 180, maxHeight: 220)
                        }
                    }
                    .stepperCard(cornerRadius: 22, padding: 16)

                    Spacer()
                }
                .padding(16)
            }
            .navigationTitle("Разбор дня")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Закрыть") { dismiss() }
                        .foregroundStyle(StepperPalette.coral)
                }
            }
            .task {
                isLoading = true
                hourlySteps = await health.fetchHourlySteps(for: date)
                isLoading = false
            }
        }
        .presentationDetents([.medium, .large])
    }
}
