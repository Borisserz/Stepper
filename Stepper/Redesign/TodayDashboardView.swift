//
//  TodayDashboardView.swift
//  Stepper
//
//  Tab 1 — «Сегодня»:
//  - Circadian Daylight / OLED Night header + live mode switcher
//  - Hero Kinetic Card: Interactive 360° 3D Blender Sneaker (USDZ) + Machined Titanium 3D Step Ring
//  - Real HealthKit Distance / Energy / Exercise Time metric pills
//  - Animated 3D Pixar Max Guide Card (Today_Wave)
//  - 7-Day Streak Strip + FoodTracker Physical Page-Curl Calendar Sheet
//  - 3D Sculpted Floating Island Quick Portal + Quick Actions (Start Walk + AI Coach)
//

import CoreLocation
import SwiftUI

struct TodayDashboardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(HealthKitManager.self) private var health
    @Environment(SettingsStore.self) private var settings
    @Environment(LocationManager.self) private var locManager
    @Environment(PedometerService.self) private var pedometer
    @Environment(UserProfileStore.self) private var userProfile

    @AppStorage("dailyStepGoal") private var dailyGoal: Double = 10000
    @AppStorage("stepper.appearanceMode") private var appearanceRaw: String = StepperAppearanceMode.auto.rawValue
    @AppStorage("stepper.activeIslandID") private var activeIslandID: String = "kyoto"

    var onStartWalk: () -> Void

    @State private var sneakerHopTrigger: Int = 0
    @State private var showCalendarSheet: Bool = false
    @State private var showExpeditionsSheet: Bool = false
    @State private var showAICoachSheet: Bool = false
    @State private var selectedDayDetail: Date?

    private var stepsToday: Int {
        max(Int((health.todaySteps ?? 0).rounded()), pedometer.liveTodaySteps)
    }
    private var goalInt: Int { max(1000, Int(userProfile.dailyStepGoal.rounded())) }

    private var activeIsland: ExpeditionIsland {
        ExpeditionIsland.all.first(where: { $0.id == activeIslandID }) ?? ExpeditionIsland.all[0]
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        ZStack {
            p.canvas.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    // Header row: "Сегодня" + quick circadian Day / OLED Night pill
                    HStack(alignment: .center) {
                        Text("Сегодня")
                            .font(.system(size: 32, weight: .heavy, design: .rounded))
                            .foregroundStyle(p.primaryText)
                        Spacer()
                        Button {
                            triggerImpact(style: .light)
                            let next: StepperAppearanceMode = (colorScheme == .dark) ? .daylight : .oledNight
                            appearanceRaw = next.rawValue
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: colorScheme == .dark ? "moon.stars.fill" : "sun.max.fill")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(StepperPalette.coral)
                                Text(colorScheme == .dark ? "Ночь OLED" : "День")
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundStyle(p.primaryText)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(p.cardSurface, in: Capsule())
                            .overlay(Capsule().strokeBorder(p.cardBorder, lineWidth: 1))
                        }
                        .accessibilityLabel("Переключить тему День или Ночь OLED")
                    }
                    .padding(.top, 4)

                    // App-Review-compliant HealthKit / Location soft banners when permissions are missing
                    permissionBanners

                    // HERO KINETIC CARD: 360° 3D Blender Sneaker + Machined Titanium 3D Step Ring + 3 Metric Pills
                    VStack(spacing: 14) {
                        HStack(spacing: 10) {
                            ZStack {
                                RadialGradient(
                                    colors: [
                                        StepperPalette.coral.opacity(colorScheme == .dark ? 0.22 : 0.10),
                                        Color.clear
                                    ],
                                    center: .center,
                                    startRadius: 8,
                                    endRadius: 84
                                )
                                Sneaker3DView(mode: .hero, hopTrigger: sneakerHopTrigger) {
                                    sneakerHopTrigger += 1
                                }
                            }
                            .frame(height: 150)
                            .frame(maxWidth: .infinity)

                            TitaniumStepRingView(steps: stepsToday, goal: goalInt, size: 146)
                        }

                        // 3 Tactile Real HealthKit Metric Pills
                        HStack(spacing: 10) {
                            metricPill(
                                title: "Дистанция",
                                value: formattedDistance,
                                accent: StepperPalette.wayfinderBlue,
                                palette: p
                            )
                            metricPill(
                                title: "Энергия",
                                value: "\(Int((health.todayActiveKilocalories ?? 0).rounded())) ккал",
                                accent: StepperPalette.coral,
                                palette: p
                            )
                            metricPill(
                                title: "Время",
                                value: "\(Int((health.todayExerciseMinutes ?? 0).rounded())) мин",
                                accent: StepperPalette.emerald,
                                palette: p
                            )
                        }
                    }
                    .stepperCard(cornerRadius: 26, padding: 16)

                    // PIXAR MAX GUIDE CARD (Animated 3D USDZ Today_Wave)
                    MaxGuideCard(
                        badge: "МАКС · ТВОЙ ГИД",
                        tips: [
                            "Привет! Покрути 3D-кроссовок сверху пальцем — а кольцо справа следит за твоей целью дня в Apple Health.",
                            "Нажми «Все» в календаре серии, чтобы полистать блокнот с физическим загибом страниц.",
                            "Открой 3D-острова экспедиций: каждый твой реальный километр продвигает тебя от Киото до Альп!"
                        ],
                        pose: .today
                    )

                    // STREAK CARD + 7-DAY LIVE HEALTHKIT DOTS -> OPENS FOODTRACKER PAGE-CURL CALENDAR
                    streakCard(palette: p)

                    // YOGA-STYLE 3D FLOATING ISLAND QUICK PORTAL
                    Button {
                        triggerImpact(style: .medium)
                        showExpeditionsSheet = true
                    } label: {
                        HStack(spacing: 14) {
                            Image(activeIsland.imageName)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 78, height: 60)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(activeIsland.accentColor.opacity(0.45), lineWidth: 1)
                                )
                            VStack(alignment: .leading, spacing: 3) {
                                Text("3D-ЭКСПЕДИЦИЯ")
                                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                                    .foregroundStyle(activeIsland.accentColor)
                                Text(activeIsland.title)
                                    .font(.system(size: 16, weight: .bold, design: .rounded))
                                    .foregroundStyle(p.primaryText)
                                Text("4 скульптурных острова · нажми, чтобы открыть")
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(p.secondaryText)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(p.secondaryText)
                        }
                        .stepperCard(cornerRadius: 22, padding: 12)
                    }
                    .buttonStyle(.plain)

                    // BOTTOM QUICK ACTIONS: Start Walk + AI Coach
                    HStack(spacing: 12) {
                        Button {
                            triggerImpact(style: .heavy)
                            onStartWalk()
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "figure.walk")
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                                    .background(Color.white.opacity(0.20), in: Circle())
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Начать прогулку")
                                        .font(.system(size: 15, weight: .bold, design: .rounded))
                                        .foregroundStyle(.white)
                                    let remain = max(0, goalInt - stepsToday)
                                    Text(remain > 0 ? "Осталось \(remain.formatted()) ш" : "Цель дня выполнена!")
                                        .font(.system(size: 11, weight: .medium, design: .rounded))
                                        .foregroundStyle(Color.white.opacity(0.85))
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(
                                LinearGradient(
                                    colors: [StepperPalette.coral, StepperPalette.coralGlow],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                in: Capsule()
                            )
                            .shadow(color: StepperPalette.coral.opacity(0.35), radius: 12, y: 5)
                        }

                        Button {
                            triggerImpact(style: .medium)
                            showAICoachSheet = true
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 15, weight: .bold))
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
                                Text("AI-коуч")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(p.primaryText)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(p.cardSurface, in: Capsule())
                            .overlay(Capsule().strokeBorder(p.cardBorder, lineWidth: 1))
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
        .task {
            locManager.requestAuth()
            await health.requestAuthorization()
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
                    .navigationTitle("AI-коуч Stepper")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Готово") { showAICoachSheet = false }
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

    private var formattedDistance: String {
        let meters = health.todayDistanceMeters ?? 0
        return "\(settings.distanceUnit.format(meters: meters)) \(settings.distanceUnit == .kilometres ? "км" : "ми")"
    }

    private func metricPill(title: String, value: String, accent: Color, palette p: StepperPalette) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(accent)
            Text(value)
                .font(.system(size: 15, weight: .heavy, design: .rounded))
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

    private func streakCard(palette p: StepperPalette) -> some View {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let streak = health.currentStreakDays(goal: dailyGoal)
        let last7: [Date] = (0..<7).compactMap { cal.date(byAdding: .day, value: $0 - 6, to: todayStart) }
        let df = DateFormatter()
        df.locale = Locale(identifier: "ru_RU")
        df.dateFormat = "EE"

        return VStack(spacing: 12) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [StepperPalette.amber.opacity(0.26), StepperPalette.coral.opacity(0.18)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 40, height: 40)
                    Image(systemName: "flame.fill")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [StepperPalette.amber, StepperPalette.coral],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(streak) дн. подряд")
                        .font(.system(size: 16, weight: .heavy, design: .rounded))
                        .foregroundStyle(p.primaryText)
                    Text("Нажми на день для разбора по часам")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(p.secondaryText)
                }

                Spacer()

                Button {
                    triggerImpact(style: .light)
                    showCalendarSheet = true
                } label: {
                    Label("Все", systemImage: "calendar")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(StepperPalette.coral)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(StepperPalette.coral.opacity(colorScheme == .dark ? 0.18 : 0.11), in: Capsule())
                }
            }

            HStack(spacing: 6) {
                ForEach(last7, id: \.self) { day in
                    let isToday = (day == todayStart)
                    let s = isToday ? Double(stepsToday) : (health.recentDailySteps[day] ?? 0)
                    let met = s >= dailyGoal
                    let prog = min(1.0, s / max(1, dailyGoal))
                    let wd = df.string(from: day).uppercased()
                    let num = cal.component(.day, from: day)

                    Button {
                        triggerImpact(style: .light)
                        selectedDayDetail = day
                    } label: {
                        VStack(spacing: 5) {
                            Text(wd)
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(isToday ? .white.opacity(0.9) : p.secondaryText)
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
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(isToday ? .white : p.primaryText)
                            }
                            Circle()
                                .fill(isToday ? .white : (met ? StepperPalette.emerald : StepperPalette.coral.opacity(prog > 0 ? 0.85 : 0.2)))
                                .frame(width: 5, height: 5)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(isToday ? StepperPalette.coral : p.subtleSurface)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .stepperCard(cornerRadius: 24, padding: 14)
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
