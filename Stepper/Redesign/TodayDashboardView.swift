//
//  TodayDashboardView.swift
//  Stepper
//
//  Tab 1 — Today:
//  - Unified Daylight/OLED Kinetic Coral layout, adaptive 2-column grid on iPad
//  - Interactive 360° 3D Sneaker (battery-aware, tab-visibility gated) + Titanium Step Ring
//  - Real HealthKit Distance / Energy / Exercise Time metrics
//  - 7-Day Streak Strip + Physical Page-Curl Calendar Sheet
//  - 2.5D Expedition Portal + Quick Actions (Start Walk + AI Coach)
//

import CoreLocation
import SwiftUI

struct TodayDashboardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(AppRouter.self) private var router
    @Environment(HealthKitManager.self) private var health
    @Environment(SettingsStore.self) private var settings
    @Environment(LocationManager.self) private var locManager
    @Environment(PedometerService.self) private var pedometer
    @Environment(UserProfileStore.self) private var userProfile

    @AppStorage("stepper.appearanceMode") private var appearanceRaw: String = StepperAppearanceMode.auto.rawValue
    @AppStorage("stepper.activeIslandID") private var activeIslandID: String = "kyoto"

    var onStartWalk: () -> Void

    @State private var sneakerHopTrigger: Int = 0
    @State private var showCalendarSheet: Bool = false
    @State private var showExpeditionsSheet: Bool = false
    @State private var showAICoachSheet: Bool = false
    @State private var selectedDayDetail: Date?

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

        ZStack {
            p.canvas.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    headerRow(palette: p)
                    permissionBanners

                    if horizontalSizeClass == .regular {
                        HStack(alignment: .top, spacing: 18) {
                            VStack(spacing: 16) {
                                heroKineticCard(palette: p)
                                quickActionsRow(palette: p)
                                ConnectedEcosystemCard()
                            }
                            .frame(maxWidth: .infinity)

                            VStack(spacing: 16) {
                                maxGuideCard
                                streakCard(palette: p)
                                expeditionPortalButton(palette: p)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    } else {
                        heroKineticCard(palette: p)
                        maxGuideCard
                        streakCard(palette: p)
                        expeditionPortalButton(palette: p)
                        quickActionsRow(palette: p)
                        ConnectedEcosystemCard()
                    }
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
        .task {
            locManager.requestAuth()
            await health.requestAuthorization()
            if router.shouldPresentExpeditions {
                router.shouldPresentExpeditions = false
                showExpeditionsSheet = true
            }
        }
        .onChange(of: router.shouldPresentExpeditions) { _, shouldPresent in
            if shouldPresent {
                router.shouldPresentExpeditions = false
                showExpeditionsSheet = true
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await health.refreshAll() }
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
        .sheet(item: Binding(
            get: { selectedDayDetail.map(IdentifiableDate.init) },
            set: { selectedDayDetail = $0?.date }
        )) { item in
            DayHourlyBreakdownSheet(date: item.date)
        }
    }

    // MARK: - Sections

    private func headerRow(palette p: StepperPalette) -> some View {
        HStack(alignment: .center) {
            Text("tab.today")
                .font(.largeTitle.weight(.heavy))
                .fontDesign(.rounded)
                .foregroundStyle(p.primaryText)

            Spacer()

            Button {
                StepperHaptics.impact(.light)
                let next: StepperAppearanceMode = (colorScheme == .dark) ? .daylight : .oledNight
                appearanceRaw = next.rawValue
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: colorScheme == .dark ? "moon.stars.fill" : "sun.max.fill")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(StepperPalette.coral)
                    Text(colorScheme == .dark ? "appearance.oledNight" : "appearance.daylight")
                        .font(.footnote.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(p.primaryText)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(p.cardSurface, in: Capsule())
                .overlay(Capsule().strokeBorder(p.cardBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("today.themeToggle.accessibility"))
        }
        .padding(.top, 4)
    }

    private func heroKineticCard(palette p: StepperPalette) -> some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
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

                TitaniumStepRingView(steps: stepsToday, goal: goalInt, size: 148)
            }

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
        .stepperCard(cornerRadius: 26, padding: 16)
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
        return HStack(spacing: 12) {
            Button {
                StepperHaptics.impact(.heavy)
                onStartWalk()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "figure.walk")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.white.opacity(0.20), in: Circle())
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("today.action.startWalk")
                            .font(.subheadline.weight(.bold))
                            .fontDesign(.rounded)
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if remain > 0 {
                            Text("today.action.remaining \(remain.formatted())")
                                .font(.caption.weight(.medium))
                                .fontDesign(.rounded)
                                .foregroundStyle(Color.white.opacity(0.88))
                                .lineLimit(1)
                        } else {
                            Text("today.action.goalComplete")
                                .font(.caption.weight(.medium))
                                .fontDesign(.rounded)
                                .foregroundStyle(Color.white.opacity(0.88))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 58)
                .background(
                    LinearGradient(
                        colors: [StepperPalette.coral, StepperPalette.coralGlow],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    in: Capsule()
                )
            }
            .buttonStyle(.plain)

            Button {
                StepperHaptics.impact(.medium)
                showAICoachSheet = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(
                            LinearGradient(
                                colors: [StepperPalette.wayfinderBlue, StepperPalette.lavender],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            in: Circle()
                        )
                        .accessibilityHidden(true)

                    Text("today.action.aiCoach")
                        .font(.subheadline.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(p.primaryText)
                        .lineLimit(1)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 58)
                .background(p.cardSurface, in: Capsule())
                .overlay(Capsule().strokeBorder(p.cardBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    private func streakCard(palette p: StepperPalette) -> some View {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let dailyGoal = userProfile.dailyStepGoal
        let streak = health.currentStreakDays(goal: dailyGoal)
        let last7: [Date] = (0..<7).compactMap { cal.date(byAdding: .day, value: $0 - 6, to: todayStart) }

        let df = DateFormatter()
        df.locale = locale
        df.dateFormat = "EE"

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
                    Text("today.streak.days \(streak)")
                        .font(.headline.weight(.heavy))
                        .fontDesign(.rounded)
                        .foregroundStyle(p.primaryText)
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
                            StepperPalette.coral.opacity(colorScheme == .dark ? 0.18 : 0.11),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                ForEach(last7, id: \.self) { day in
                    let isToday = (day == todayStart)
                    let s = isToday ? Double(stepsToday) : (health.recentDailySteps[day] ?? 0)
                    let met = s >= dailyGoal
                    let prog = min(1.0, s / max(1, dailyGoal))
                    let wd = df.string(from: day).uppercased(with: locale)
                    let num = cal.component(.day, from: day)

                    Button {
                        StepperHaptics.impact(.light)
                        selectedDayDetail = day
                    } label: {
                        VStack(spacing: 5) {
                            Text(wd)
                                .font(.caption2.weight(.bold))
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
                                .fill(isToday ? StepperPalette.coral : p.subtleSurface)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("calendar.day.accessibility \(num) \(Int(s.rounded()))"))
                }
            }
        }
        .stepperCard(cornerRadius: 24, padding: 14)
    }

    private var formattedDistance: String {
        let meters = health.todayDistanceMeters ?? 0
        return "\(settings.distanceUnit.format(meters: meters)) \(settings.distanceUnit.symbol)"
    }

    private var formattedCalories: String {
        let kcal = Int((health.todayActiveKilocalories ?? 0).rounded())
        let unit = NSLocalizedString("unit.kcal", value: "kcal", comment: "")
        return "\(kcal) \(unit)"
    }

    private var formattedMinutes: String {
        let mins = Int((health.todayExerciseMinutes ?? 0).rounded())
        let unit = NSLocalizedString("unit.min", value: "min", comment: "")
        return "\(mins) \(unit)"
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
