//
//  TodayDashboardView.swift
//  Stepper
//
//  Tab 1 — Today:
//  - Native NavigationStack with large title + 3-state appearance menu (Auto/Daylight/OLED)
//  - Interactive 360° 3D Sneaker (battery-aware, tab-visibility gated) + Titanium Step Ring
//  - Real HealthKit Distance / Energy / Exercise Time metrics
//  - 7-Day Streak Strip (zero DateFormatter allocations) + Physical Page-Curl Calendar Sheet
//  - 2.5D Expedition Portal + adaptive ViewThatFits Quick Actions (Start Walk + AI Coach)
//

import CoreLocation
import SwiftData
import SwiftUI

struct TodayDashboardView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(AppRouter.self) private var router
    @Environment(HealthKitManager.self) private var health
    @Environment(SettingsStore.self) private var settings
    @Environment(LocationManager.self) private var locManager
    @Environment(PedometerService.self) private var pedometer
    @Environment(UserProfileStore.self) private var userProfile
    @Environment(EcosystemSyncManager.self) private var ecosystemSync
    @Environment(WorkoutRecorder.self) private var recorder

    @AppStorage("stepper.appearanceMode") private var appearanceRaw: String = StepperAppearanceMode.auto.rawValue
    @AppStorage("stepper.activeIslandID") private var activeIslandID: String = "kyoto"

    var onStartWalk: () -> Void

    @State private var sneakerHopTrigger: Int = 0
    @State private var stepsRingHighlight: Bool = false
    @State private var highlightResetTask: Task<Void, Never>?
    @State private var showCalendarSheet: Bool = false
    @State private var showExpeditionsSheet: Bool = false
    @State private var showAICoachSheet: Bool = false
    @State private var selectedDayDetail: IdentifiableDate?

    private var currentAppearance: StepperAppearanceMode {
        StepperAppearanceMode(rawValue: appearanceRaw) ?? .auto
    }

    private var isTabVisible: Bool {
        router.selectedTab == 0 && !showCalendarSheet && !showExpeditionsSheet && !showAICoachSheet
    }

    private var stepsToday: Int {
        max(Int((health.todaySteps ?? 0).rounded()), pedometer.liveTodaySteps)
    }

    private var goalInt: Int {
        max(1_000, Int(userProfile.dailyStepGoal.rounded()))
    }

    private var activeIsland: ExpeditionIsland {
        ExpeditionIsland.all.first(where: { $0.id == activeIslandID }) ?? ExpeditionIsland.all[0]
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()

                ScrollViewReader { scrollProxy in
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 16) {
                            permissionBanners

                            if horizontalSizeClass == .regular {
                                HStack(alignment: .top, spacing: 18) {
                                    VStack(spacing: 16) {
                                        heroKineticCard(palette: p)
                                            .id("stepper_hero_card")
                                        expeditionPortalButton(palette: p)
                                        quickActionsRow(palette: p)
                                    }
                                    .frame(maxWidth: .infinity)

                                    VStack(spacing: 16) {
                                        maxGuideCard
                                        streakCard(palette: p)
                                    }
                                    .frame(maxWidth: .infinity)
                                }

                                ConnectedEcosystemCard()
                                    .id("stepper_ecosystem_card")
                            } else {
                                heroKineticCard(palette: p)
                                    .id("stepper_hero_card")
                                maxGuideCard
                                streakCard(palette: p)
                                expeditionPortalButton(palette: p)
                                quickActionsRow(palette: p)
                                ConnectedEcosystemCard()
                                    .id("stepper_ecosystem_card")
                            }
                        }
                        .frame(maxWidth: 940)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 28)
                    }
                    .onChange(of: router.stepsHighlightTrigger) { _, _ in
                        triggerStepsHighlight(using: scrollProxy)
                    }
                    .onAppear {
                        #if DEBUG
                        if ProcessInfo.processInfo.arguments.contains("-stepperDebugScrollEcosystem") {
                            ecosystemSync.refreshEcosystemReadState()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                                withAnimation(.easeOut(duration: 0.2)) {
                                    scrollProxy.scrollTo("stepper_ecosystem_card", anchor: .center)
                                }
                            }
                        }
                        #endif
                    }
                    .refreshable {
                        await health.refreshAll(context: modelContext)
                        ecosystemSync.refreshEcosystemReadState()
                    }
                }
            }
            .navigationTitle(Text("tab.today"))
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        StepperHaptics.impact(.light)
                        showAICoachSheet = true
                    } label: {
                        Image(systemName: "sparkles")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(StepperPalette.wayfinderBlue)
                    }
                    .accessibilityLabel(Text("today.action.aiCoach"))

                    themeMenu(palette: p)
                }
            }
        }
        .task {
            await health.requestAuthorization()
            if router.shouldPresentExpeditions {
                router.shouldPresentExpeditions = false
                showExpeditionsSheet = true
            }
        }
        .onDisappear {
            highlightResetTask?.cancel()
            highlightResetTask = nil
        }
        .onChange(of: router.shouldPresentExpeditions) { _, shouldPresent in
            if shouldPresent {
                router.shouldPresentExpeditions = false
                showExpeditionsSheet = true
            }
        }
        .sheet(isPresented: $showCalendarSheet) {
            StreakCalendarCurlSheet()
        }
        .sheet(isPresented: $showExpeditionsSheet) {
            ExpeditionsIslandsSheet()
        }
        .sheet(isPresented: $showAICoachSheet) {
            NavigationStack {
                AICoachChatView()
                    .background(p.canvas.ignoresSafeArea())
                    .navigationTitle(Text("today.aiCoach.navTitle"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("common.done") { showAICoachSheet = false }
                                .fontWeight(.semibold)
                                .foregroundStyle(StepperPalette.coral)
                        }
                    }
            }
        }
        .sheet(item: $selectedDayDetail) { item in
            DayHourlyBreakdownSheet(date: item.date)
        }
    }

    // MARK: - Sections

    private func themeMenu(palette p: StepperPalette) -> some View {
        Menu {
            ForEach(StepperAppearanceMode.allCases) { mode in
                Button {
                    StepperHaptics.selection()
                    appearanceRaw = mode.rawValue
                } label: {
                    if currentAppearance == mode {
                        Label(mode.labelKey, systemImage: "checkmark")
                    } else {
                        Label(mode.labelKey, systemImage: themeSymbol(for: mode))
                    }
                }
            }
        } label: {
            Image(systemName: themeSymbol(for: currentAppearance))
                .font(.subheadline.weight(.bold))
                .foregroundStyle(StepperPalette.coral)
        }
        .accessibilityLabel(Text("today.themeToggle.accessibility"))
    }

    private func themeSymbol(for mode: StepperAppearanceMode) -> String {
        switch mode {
        case .auto: return "circle.lefthalf.filled"
        case .daylight: return "sun.max.fill"
        case .oledNight: return "moon.stars.fill"
        }
    }

    private func heroKineticCard(palette p: StepperPalette) -> some View {
        VStack(spacing: 14) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 14) {
                    sneakerStage
                    TitaniumStepRingView(steps: stepsToday, goal: goalInt, size: 152)
                }
            } else {
                HStack(spacing: 12) {
                    sneakerStage
                    TitaniumStepRingView(steps: stepsToday, goal: goalInt, size: 148)
                }
            }

            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) {
                    metricPill(
                        titleKey: "metric.distance",
                        value: formattedDistance,
                        accent: StepperPalette.wayfinderBlue,
                        palette: p
                    )
                    metricPill(
                        titleKey: "metric.energy",
                        value: formattedCalories,
                        accent: StepperPalette.coral,
                        palette: p
                    )
                    metricPill(
                        titleKey: "metric.time",
                        value: formattedMinutes,
                        accent: StepperPalette.emerald,
                        palette: p
                    )
                }
            } else {
                HStack(spacing: 10) {
                    metricPill(
                        titleKey: "metric.distance",
                        value: formattedDistance,
                        accent: StepperPalette.wayfinderBlue,
                        palette: p
                    )
                    metricPill(
                        titleKey: "metric.energy",
                        value: formattedCalories,
                        accent: StepperPalette.coral,
                        palette: p
                    )
                    metricPill(
                        titleKey: "metric.time",
                        value: formattedMinutes,
                        accent: StepperPalette.emerald,
                        palette: p
                    )
                }
            }
        }
        .stepperCard(cornerRadius: 26, padding: 16)
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    StepperPalette.coral.opacity(stepsRingHighlight ? 0.85 : 0.0),
                    lineWidth: stepsRingHighlight ? 2.5 : 0.0
                )
                .allowsHitTesting(false)
        }
        .shadow(
            color: StepperPalette.coral.opacity(stepsRingHighlight ? (colorScheme == .dark ? 0.35 : 0.22) : 0.0),
            radius: stepsRingHighlight ? 14 : 0,
            x: 0,
            y: stepsRingHighlight ? 4 : 0
        )
    }

    private func triggerStepsHighlight(using scrollProxy: ScrollViewProxy) {
        StepperHaptics.impact(.light)
        sneakerHopTrigger += 1
        highlightResetTask?.cancel()

        if reduceMotion {
            scrollProxy.scrollTo("stepper_hero_card", anchor: .top)
            stepsRingHighlight = true
        } else {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
                scrollProxy.scrollTo("stepper_hero_card", anchor: .top)
                stepsRingHighlight = true
            }
        }

        highlightResetTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            if reduceMotion {
                stepsRingHighlight = false
            } else {
                withAnimation(.easeOut(duration: 0.35)) {
                    stepsRingHighlight = false
                }
            }
        }
    }

    private var sneakerStage: some View {
        ZStack {
            RadialGradient(
                colors: [
                    StepperPalette.coral.opacity(colorScheme == .dark ? 0.20 : 0.10),
                    Color.clear
                ],
                center: .center,
                startRadius: 8,
                endRadius: 84
            )
            Sneaker3DView(
                mode: .hero,
                hopTrigger: sneakerHopTrigger,
                isVisible: isTabVisible
            ) {
                sneakerHopTrigger += 1
            }
        }
        .frame(height: 152)
        .frame(maxWidth: .infinity)
    }

    private var maxGuideCard: some View {
        MaxGuideCard(
            badgeKey: "today.guide.badge",
            tipKeys: [
                "today.guide.tip1",
                "today.guide.tip2",
                "today.guide.tip3"
            ],
            pose: .today,
            isVisible: isTabVisible
        )
    }

    private func expeditionPortalButton(palette p: StepperPalette) -> some View {
        Button {
            StepperHaptics.impact(.medium)
            showExpeditionsSheet = true
        } label: {
            HStack(spacing: 14) {
                Image(activeIsland.imageName)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 78, height: 60)
                    .clipShape(.rect(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(activeIsland.accentColor.opacity(0.45), lineWidth: 1)
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text("today.expedition.eyebrow")
                        .font(.caption.weight(.heavy))
                        .fontDesign(.rounded)
                        .foregroundStyle(activeIsland.accentColor)
                    Text(activeIsland.titleKey)
                        .font(.headline.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(p.primaryText)
                    Text("today.expedition.subtitle")
                        .font(.footnote)
                        .foregroundStyle(p.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(p.secondaryText)
            }
            .frame(minHeight: 64)
            .stepperCard(cornerRadius: 22, padding: 12)
        }
        .buttonStyle(.plain)
    }

    private func quickActionsRow(palette p: StepperPalette) -> some View {
        let remain = max(0, goalInt - stepsToday)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                startWalkQuickButton(remain: remain, isVertical: false)
                aiCoachQuickButton(palette: p, fullWidth: false)
            }

            VStack(spacing: 10) {
                startWalkQuickButton(remain: remain, isVertical: true)
                aiCoachQuickButton(palette: p, fullWidth: true)
            }
        }
    }

    private func startWalkQuickButton(remain: Int, isVertical: Bool) -> some View {
        let isWorkoutActive = recorder.state != .idle
        return Button {
            StepperHaptics.impact(.heavy)
            if isWorkoutActive {
                router.shouldPresentActiveWorkout = true
            } else {
                onStartWalk()
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isWorkoutActive ? recorder.activity.icon : "figure.walk")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.20), in: Circle())
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 1) {
                    if isWorkoutActive {
                        Text("walk.action.returnToWorkout")
                            .font(.subheadline.weight(.bold))
                            .fontDesign(.rounded)
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: !isVertical, vertical: isVertical)
                        Text(recorder.state == .recording ? "workout.record.status.recording" : "workout.record.status.paused")
                            .font(.caption.weight(.medium))
                            .fontDesign(.rounded)
                            .foregroundStyle(Color.white.opacity(0.92))
                            .fixedSize(horizontal: !isVertical, vertical: isVertical)
                    } else {
                        Text("today.action.startWalk")
                            .font(.subheadline.weight(.bold))
                            .fontDesign(.rounded)
                            .foregroundStyle(.white)
                            .fixedSize(horizontal: !isVertical, vertical: isVertical)
                        if remain > 0 {
                            Text("today.action.remaining \(remain)")
                                .font(.caption.weight(.medium))
                                .fontDesign(.rounded)
                                .foregroundStyle(Color.white.opacity(0.92))
                                .fixedSize(horizontal: !isVertical, vertical: isVertical)
                        } else {
                            Text("today.action.goalComplete")
                                .font(.caption.weight(.medium))
                                .fontDesign(.rounded)
                                .foregroundStyle(Color.white.opacity(0.92))
                                .fixedSize(horizontal: !isVertical, vertical: isVertical)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(StepperPalette.coralFill, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func aiCoachQuickButton(palette p: StepperPalette, fullWidth: Bool) -> some View {
        Button {
            StepperHaptics.impact(.medium)
            showAICoachSheet = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(StepperPalette.wayfinderBlueFill, in: Circle())
                    .accessibilityHidden(true)

                Text("today.action.aiCoach")
                    .font(.subheadline.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)
                    .fixedSize(horizontal: !fullWidth, vertical: false)

                if fullWidth {
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 58)
            .background(p.cardSurface, in: Capsule())
            .overlay(Capsule().strokeBorder(p.cardBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func streakCard(palette p: StepperPalette) -> some View {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let dailyGoal = userProfile.dailyStepGoal
        let streak = health.currentStreakDays(goal: dailyGoal)
        let last7: [Date] = (0..<7).compactMap { cal.date(byAdding: .day, value: $0 - 6, to: todayStart) }

        return VStack(spacing: 12) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [StepperPalette.amber.opacity(0.24), StepperPalette.coral.opacity(0.16)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 40, height: 40)
                    Image(systemName: "flame.fill")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [StepperPalette.amber, StepperPalette.coral],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    if streak > 0 {
                        Text("today.streak.days \(streak)")
                            .font(.headline.weight(.heavy))
                            .fontDesign(.rounded)
                            .foregroundStyle(p.primaryText)
                            .accessibilityAddTraits(.isHeader)
                    } else {
                        Text("today.streak.zero")
                            .font(.headline.weight(.heavy))
                            .fontDesign(.rounded)
                            .foregroundStyle(p.primaryText)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Text("today.streak.hint")
                        .font(.caption)
                        .foregroundStyle(p.secondaryText)
                }

                Spacer()

                Button {
                    StepperHaptics.impact(.light)
                    showCalendarSheet = true
                } label: {
                    Label("today.streak.all", systemImage: "calendar")
                        .font(.footnote.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(StepperPalette.coral)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(
                            StepperPalette.coral.opacity(StepperPalette.pillTintOpacity(for: colorScheme)),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }

            if dynamicTypeSize.isAccessibilitySize {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 68), spacing: 8)],
                    spacing: 8
                ) {
                    streakDayButtons(days: last7, todayStart: todayStart, dailyGoal: dailyGoal, palette: p)
                }
            } else {
                HStack(spacing: 6) {
                    streakDayButtons(days: last7, todayStart: todayStart, dailyGoal: dailyGoal, palette: p)
                }
            }
        }
        .stepperCard(cornerRadius: 24, padding: 14)
    }

    private func streakDayButtons(
        days: [Date],
        todayStart: Date,
        dailyGoal: Double,
        palette p: StepperPalette
    ) -> some View {
        let cal = Calendar.current
        let weekdayStyle = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale).weekday(.abbreviated)
        return ForEach(days, id: \.self) { day in
            let isToday = (day == todayStart)
            let s = isToday ? Double(stepsToday) : (health.recentDailySteps[day] ?? 0)
            let met = s >= dailyGoal
            let prog = min(1.0, s / max(1, dailyGoal))
            let wd = day.formatted(weekdayStyle).uppercased(with: locale)
            let num = cal.component(.day, from: day)

            Button {
                StepperHaptics.impact(.light)
                selectedDayDetail = IdentifiableDate(date: day)
            } label: {
                VStack(spacing: 5) {
                    Text(wd)
                        .font(.caption.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(isToday ? .white.opacity(0.9) : p.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)

                    ZStack {
                        Circle()
                            .stroke(isToday ? Color.white.opacity(0.35) : p.secondaryText.opacity(0.20), lineWidth: 2.2)
                            .frame(width: 30, height: 30)
                        if prog > 0.02 {
                            Circle()
                                .trim(from: 0, to: prog)
                                .stroke(
                                    isToday ? .white : (met ? StepperPalette.emerald : StepperPalette.coral),
                                    style: StrokeStyle(lineWidth: 2.4, lineCap: .round)
                                )
                                .rotationEffect(.degrees(-90))
                                .frame(width: 30, height: 30)
                        }
                        Text("\(num)")
                            .font(.caption.weight(.bold))
                            .fontDesign(.rounded)
                            .monospacedDigit()
                            .foregroundStyle(isToday ? .white : p.primaryText)
                    }

                    Circle()
                        .fill(isToday ? .white : (met ? StepperPalette.emerald : StepperPalette.coral.opacity(prog > 0 ? 0.85 : 0.2)))
                        .frame(width: 5, height: 5)
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 68)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(isToday ? StepperPalette.coralFill : p.subtleSurface)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("calendar.day.accessibility \(num) \(Int(s.rounded()))"))
        }
    }

    private var formattedDistance: String {
        let meters = health.todayDistanceMeters ?? 0
        return LocalizedUnits.distance(meters: meters, unit: settings.distanceUnit, locale: locale)
    }

    private var formattedCalories: String {
        let kcal = Int((health.todayActiveKilocalories ?? 0).rounded())
        return LocalizedUnits.energy(kcal: kcal, locale: locale)
    }

    private var formattedMinutes: String {
        let mins = Int((health.todayExerciseMinutes ?? 0).rounded())
        return LocalizedUnits.minutes(mins, locale: locale)
    }

    private func metricPill(
        titleKey: LocalizedStringKey,
        value: String,
        accent: Color,
        palette p: StepperPalette
    ) -> some View {
        VStack(spacing: 3) {
            Text(titleKey)
                .font(.caption.weight(.semibold))
                .fontDesign(.rounded)
                .foregroundStyle(accent)
            Text(value)
                .font(.subheadline.weight(.heavy))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(p.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private var permissionBanners: some View {
        VStack(spacing: 10) {
            if health.isAvailable && !health.hasRequestedAuthorization {
                PermissionBanner(kind: .healthNotAsked) {
                    Task { await health.requestAuthorization() }
                }
            } else if health.isAvailable && health.allMetricsUnavailable {
                PermissionBanner(kind: .healthDenied) {
                    openAppSettings()
                }
            }
            if locManager.authorizationStatus == .denied || locManager.authorizationStatus == .restricted {
                PermissionBanner(kind: .locationDenied) {
                    openAppSettings()
                }
            }
        }
    }
}
