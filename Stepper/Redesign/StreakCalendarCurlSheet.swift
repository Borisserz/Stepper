//
//  StreakCalendarCurlSheet.swift
//  Stepper
//
//  Spiral Notebook Calendar & 24-Hour Day Breakdown Sheet:
//  - Respects `@Environment(\.locale)` and `@Environment(\.accessibilityReduceMotion)`
//  - Uses structured Swift Concurrency `Task.sleep` (zero `DispatchQueue.main.asyncAfter`)
//  - Honest empty state for 0-step days + full VoiceOver labels + modern clipShape styling
//

import Charts
import SwiftUI

struct StreakCalendarCurlSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(HealthKitManager.self) private var health
    @Environment(PedometerService.self) private var pedometer
    @Environment(UserProfileStore.self) private var userProfile

    @State private var monthOffset: Int = 0
    @State private var dragCurlProgress: CGFloat = 0
    @State private var isTurningPage: Bool = false
    @State private var selectedDay: IdentifiableDate?
    @State private var pageTurnTask: Task<Void, Never>?

    private var dailyGoal: Double {
        userProfile.dailyStepGoal
    }

    private var localizedCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = locale
        if LocalizedUnits.isRussian(locale) {
            cal.firstWeekday = 2 // Monday
        }
        return cal
    }

    private var weekdaySymbols: [String] {
        let cal = localizedCalendar
        let symbols = LocalizedUnits.isRussian(locale)
            ? cal.shortStandaloneWeekdaySymbols
            : cal.veryShortStandaloneWeekdaySymbols
        guard symbols.count == 7 else { return ["S", "M", "T", "W", "T", "F", "S"] }
        let startIndex = max(0, min(6, cal.firstWeekday - 1))
        return Array(symbols[startIndex...]) + Array(symbols[..<startIndex])
    }

    private var displayedMonth: Date {
        let cal = localizedCalendar
        let base = cal.date(from: cal.dateComponents([.year, .month], from: Date())) ?? Date()
        return cal.date(byAdding: .month, value: monthOffset, to: base) ?? base
    }

    private var monthTitle: String {
        displayedMonth
            .formatted(Date.FormatStyle(date: .omitted, time: .omitted, locale: locale).month(.wide).year())
            .capitalized(with: locale)
    }

    private var calendarCells: [Date?] {
        let cal = localizedCalendar
        guard let range = cal.range(of: .day, in: .month, for: displayedMonth) else { return [] }
        let firstWeekdayOfMonth = cal.component(.weekday, from: displayedMonth)
        let leadingBlanks = (firstWeekdayOfMonth - cal.firstWeekday + 7) % 7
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
                                    .fill(StepperPalette.coralFill)
                                    .frame(width: 44, height: 44)
                                Image(systemName: "flame.fill")
                                    .font(.title3.weight(.bold))
                                    .foregroundStyle(.white)
                            }
                            .accessibilityHidden(true)

                            VStack(alignment: .leading, spacing: 2) {
                                let streak = health.currentStreakDays(goal: dailyGoal)
                                if streak > 0 {
                                    Text("today.streak.days \(streak)")
                                        .font(.title3.weight(.heavy))
                                        .fontDesign(.rounded)
                                        .foregroundStyle(p.primaryText)
                                } else {
                                    Text("today.streak.zero")
                                        .font(.title3.weight(.heavy))
                                        .fontDesign(.rounded)
                                        .foregroundStyle(p.primaryText)
                                }
                                Text("calendar.swipeHint")
                                    .font(.footnote)
                                    .foregroundStyle(p.secondaryText)
                            }
                            Spacer()
                        }
                        .stepperCard(cornerRadius: 22, padding: 14)

                        // Spiral Sketchbook Notebook
                        ZStack {
                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .fill(p.subtleSurface.opacity(0.65))
                                .offset(y: 7)
                                .padding(.horizontal, 8)

                            RoundedRectangle(cornerRadius: 26, style: .continuous)
                                .fill(p.subtleSurface)
                                .offset(y: 3.5)
                                .padding(.horizontal, 4)

                            notebookSheet(palette: p)
                                .rotation3DEffect(
                                    .degrees(reduceMotion ? 0 : Double(dragCurlProgress) * -26.0),
                                    axis: (x: 0.08, y: 1.0, z: 0.02),
                                    anchor: dragCurlProgress < 0 ? .leading : .trailing,
                                    perspective: 0.55
                                )
                                .offset(x: reduceMotion ? 0 : dragCurlProgress * 18)
                                .overlay(
                                    LinearGradient(
                                        colors: [
                                            Color.black.opacity(reduceMotion ? 0 : abs(dragCurlProgress) * 0.16),
                                            Color.white.opacity(reduceMotion ? 0 : abs(dragCurlProgress) * 0.20),
                                            Color.black.opacity(reduceMotion ? 0 : abs(dragCurlProgress) * 0.20)
                                        ],
                                        startPoint: dragCurlProgress < 0 ? .leading : .trailing,
                                        endPoint: dragCurlProgress < 0 ? .trailing : .leading
                                    )
                                    .clipShape(.rect(cornerRadius: 26))
                                    .allowsHitTesting(false)
                                )
                                .gesture(
                                    DragGesture(minimumDistance: 14)
                                        .onChanged { val in
                                            guard !isTurningPage, !reduceMotion else { return }
                                            if monthOffset >= 0 && val.translation.width < 0 {
                                                dragCurlProgress = max(-0.25, val.translation.width / 480.0)
                                            } else {
                                                dragCurlProgress = max(-1.0, min(1.0, val.translation.width / 220.0))
                                            }
                                        }
                                        .onEnded { val in
                                            if val.translation.width < -55 {
                                                if monthOffset >= 0 {
                                                    resetDragCurl()
                                                } else {
                                                    turnMonth(by: 1)
                                                }
                                            } else if val.translation.width > 55 {
                                                turnMonth(by: -1)
                                            } else {
                                                resetDragCurl()
                                            }
                                        }
                                )
                        }
                        .padding(.top, 8)
                    }
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle(Text("calendar.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("common.done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(StepperPalette.coral)
                }
            }
            .onDisappear {
                pageTurnTask?.cancel()
                pageTurnTask = nil
            }
            .sheet(item: $selectedDay) { item in
                DayHourlyBreakdownSheet(date: item.date)
            }
        }
    }

    private func notebookSheet(palette p: StepperPalette) -> some View {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())

        return VStack(spacing: 14) {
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
            .accessibilityHidden(true)

            // Month navigation controls
            HStack {
                Button {
                    turnMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(p.primaryText)
                        .frame(width: 44, height: 44)
                        .background(p.subtleSurface, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("calendar.previousMonth"))

                Spacer()

                Text(monthTitle)
                    .font(.headline.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)

                Spacer()

                Button {
                    turnMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(monthOffset < 0 ? p.primaryText : p.secondaryText.opacity(0.35))
                        .frame(width: 44, height: 44)
                        .background(p.subtleSurface, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(monthOffset >= 0)
                .accessibilityLabel(Text("calendar.nextMonth"))
            }

            // Weekday header
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 4) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, wd in
                    Text(wd.uppercased(with: locale))
                        .font(.caption.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(p.secondaryText)
                }
            }

            // Calendar days grid
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 6) {
                ForEach(Array(calendarCells.enumerated()), id: \.offset) { _, dateOpt in
                    if let day = dateOpt {
                        let isToday = (day == todayStart)
                        let steps = isToday
                            ? max(health.todaySteps ?? health.recentDailySteps[day] ?? 0, Double(pedometer.liveTodaySteps))
                            : (health.recentDailySteps[day] ?? 0)
                        let progress = dailyGoal > 0 ? min(1.0, steps / dailyGoal) : 0
                        let metGoal = progress >= 1.0
                        let dayNum = cal.component(.day, from: day)

                        Button {
                            StepperHaptics.impact(.light)
                            selectedDay = IdentifiableDate(date: day)
                        } label: {
                            ZStack {
                                if isToday {
                                    Circle()
                                        .fill(StepperPalette.coralFill)
                                        .frame(width: 36, height: 36)
                                    Circle()
                                        .stroke(Color.white.opacity(0.35), lineWidth: 2.2)
                                        .frame(width: 30, height: 30)
                                    if progress > 0.02 {
                                        Circle()
                                            .trim(from: 0, to: progress)
                                            .stroke(.white, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                                            .rotationEffect(.degrees(-90))
                                            .frame(width: 30, height: 30)
                                    }
                                } else {
                                    Circle()
                                        .stroke(p.secondaryText.opacity(0.18), lineWidth: 2.5)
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
                                    .font(.footnote.weight(isToday ? .heavy : .semibold))
                                    .fontDesign(.rounded)
                                    .monospacedDigit()
                                    .foregroundStyle(isToday ? .white : p.primaryText)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("calendar.day.accessibility \(dayNum) \(Int(steps.rounded()))"))
                    } else {
                        Color.clear.frame(height: 44)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 18)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(p.cardSurface)
                .shadow(
                    color: p.shadowColor,
                    radius: colorScheme == .dark ? 0 : 12,
                    y: colorScheme == .dark ? 0 : 6
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(p.cardBorder, lineWidth: 1)
        )
    }

    private func resetDragCurl() {
        if reduceMotion {
            dragCurlProgress = 0
        } else {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
                dragCurlProgress = 0
            }
        }
    }

    private func turnMonth(by delta: Int) {
        if delta > 0 && monthOffset >= 0 {
            resetDragCurl()
            return
        }
        StepperHaptics.impact(.light)

        if reduceMotion {
            monthOffset += delta
            return
        }

        pageTurnTask?.cancel()
        isTurningPage = true
        withAnimation(.easeIn(duration: 0.16)) {
            dragCurlProgress = delta > 0 ? -0.95 : 0.95
        }
        pageTurnTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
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

// MARK: - Full Day Hourly Breakdown Popup

struct DayHourlyBreakdownSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(HealthKitManager.self) private var health
    @Environment(PedometerService.self) private var pedometer
    @Environment(UserProfileStore.self) private var userProfile

    let date: Date

    @State private var hourlySteps: [Double] = Array(repeating: 0, count: 24)
    @State private var isLoading = true

    private var dailyGoal: Double {
        userProfile.dailyStepGoal
    }

    private var dateTitle: String {
        date.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: locale))
    }

    private var totalSteps: Int {
        let sum = Int(hourlySteps.reduce(0, +).rounded())
        if sum > 0 { return sum }
        let cal = Calendar.current
        let key = cal.startOfDay(for: date)
        if key == cal.startOfDay(for: Date()) {
            return max(Int((health.todaySteps ?? 0).rounded()), pedometer.liveTodaySteps)
        }
        return Int((health.recentDailySteps[key] ?? 0).rounded())
    }

    private var hasHourlyData: Bool {
        hourlySteps.contains { $0 > 0 }
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(dateTitle)
                                    .font(.subheadline.weight(.semibold))
                                    .fontDesign(.rounded)
                                    .foregroundStyle(p.secondaryText)
                                Text("dayBreakdown.stepsTotal \(totalSteps)")
                                    .font(.title.weight(.heavy))
                                    .fontDesign(.rounded)
                                    .monospacedDigit()
                                    .foregroundStyle(p.primaryText)
                            }
                            Spacer()
                            let met = Double(totalSteps) >= dailyGoal
                            let pct = Int(min(100, (Double(totalSteps) / max(1, dailyGoal)) * 100))
                            Group {
                                if met {
                                    Text("dayBreakdown.goalMet")
                                } else {
                                    Text("\(pct)%")
                                }
                            }
                            .font(.footnote.weight(.bold))
                            .fontDesign(.rounded)
                            .monospacedDigit()
                            .foregroundStyle(met ? StepperPalette.emerald : StepperPalette.coral)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                (met ? StepperPalette.emerald : StepperPalette.coral)
                                    .opacity(colorScheme == .dark ? 0.16 : 0.08),
                                in: Capsule()
                            )
                        }
                        .stepperCard(cornerRadius: 22, padding: 16)

                        VStack(alignment: .leading, spacing: 12) {
                            Text("dayBreakdown.hourlyTitle")
                                .font(.subheadline.weight(.bold))
                                .fontDesign(.rounded)
                                .foregroundStyle(p.primaryText)

                            if isLoading {
                                ProgressView()
                                    .frame(maxWidth: .infinity, minHeight: 180)
                            } else if !hasHourlyData {
                                VStack(spacing: 8) {
                                    Image(systemName: "chart.bar.xaxis")
                                        .font(.title)
                                        .foregroundStyle(p.secondaryText)
                                    Text("dayBreakdown.empty.title")
                                        .font(.subheadline.weight(.bold))
                                        .fontDesign(.rounded)
                                        .foregroundStyle(p.primaryText)
                                    Text("dayBreakdown.empty.subtitle")
                                        .font(.footnote)
                                        .foregroundStyle(p.secondaryText)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity, minHeight: 180)
                                .padding(.horizontal, 12)
                            } else {
                                Chart {
                                    ForEach(0..<24, id: \.self) { hour in
                                        BarMark(
                                            x: .value("Hour", hour),
                                            y: .value("Steps", hourlySteps[hour])
                                        )
                                        .foregroundStyle(
                                            LinearGradient(
                                                colors: [StepperPalette.coral, StepperPalette.amber],
                                                startPoint: .bottom,
                                                endPoint: .top
                                            )
                                        )
                                        .clipShape(.rect(cornerRadius: 4))
                                        .accessibilityLabel(Text(LocalizedUnits.hourAxisLabel(hour: hour, locale: locale)))
                                        .accessibilityValue(Text("progress.chart.stepsValue \(Int(hourlySteps[hour].rounded()))"))
                                    }
                                }
                                .chartXScale(domain: 0...23)
                                .chartYScale(domain: .automatic(includesZero: true))
                                .chartYAxis {
                                    AxisMarks(position: .leading, values: .automatic(desiredCount: 4))
                                }
                                .chartXAxis {
                                    AxisMarks(values: [0, 6, 12, 18]) { val in
                                        if let hr = val.as(Int.self) {
                                            AxisValueLabel(LocalizedUnits.hourAxisLabel(hour: hr, locale: locale))
                                        }
                                    }
                                }
                                .frame(minHeight: 180, maxHeight: 220)
                            }
                        }
                        .stepperCard(cornerRadius: 22, padding: 16)
                    }
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                    .padding(16)
                }
            }
            .navigationTitle(Text("dayBreakdown.navTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("common.close") { dismiss() }
                        .fontWeight(.semibold)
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
