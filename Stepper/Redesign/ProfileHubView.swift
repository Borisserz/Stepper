//
//  ProfileHubView.swift
//  Stepper
//
//  Tab 4 — «Профиль»:
//  - Clean Athlete Profile Card + Animated 3D Pixar Max Goal Card (Profile_ThumbsUp)
//  - Brushed-Titanium Stepper Pro Banner -> wired to real PremiumPaywallScreen (StoreKit 2)
//  - 1-Tap Daily Step Goal Selector (6k / 8k / 10k / 12k) synced to @AppStorage("dailyStepGoal")
//  - Live 3D Miniature Sneaker row -> Widgets & Dynamic Island Preview Sheet
//  - Complete Apple-Review-Compliant Settings (Theme, Units, Language, Haptics, HealthKit,
//    Workout History, Sign In with Apple, Sign Out, Account Deletion, Restore Purchases, Legal)
//

import AuthenticationServices
import SwiftUI

struct ProfileHubView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(AccountManager.self) private var account
    @Environment(SettingsStore.self) private var settings
    @Environment(HealthKitManager.self) private var health
    @Environment(SubscriptionManager.self) private var subscriptions

    @AppStorage("dailyStepGoal") private var dailyGoal: Double = 10000
    @AppStorage("stepper.appearanceMode") private var appearanceRaw: String = StepperAppearanceMode.auto.rawValue

    @State private var showPaywall: Bool = false
    @State private var showWidgetsSheet: Bool = false
    @State private var showHistory: Bool = false
    @State private var showHub: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var isDeleting: Bool = false
    @State private var legalSheet: LegalSheetKind?
    @State private var restoreAlertText: String?

    private let goalPresets: [(Int, String)] = [
        (6000, "6k"),
        (8000, "8k"),
        (10000, "10k"),
        (12000, "12k")
    ]

    private var displayName: String {
        if let name = account.account?.displayName, !name.isEmpty { return name }
        if let email = account.account?.email, !email.isEmpty { return email }
        return "Шагоход"
    }

    private var initials: String {
        let parts = displayName.split(separator: " ")
        let chars = parts.prefix(2).compactMap { $0.first }.map { String($0).uppercased() }
        return chars.isEmpty ? "ST" : chars.joined()
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        ZStack {
            p.canvas.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    // Header
                    HStack {
                        Text("Профиль")
                            .font(.system(size: 32, weight: .heavy, design: .rounded))
                            .foregroundStyle(p.primaryText)
                        Spacer()
                    }
                    .padding(.top, 4)

                    // Athlete Identity Card
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [StepperPalette.coral, StepperPalette.coralGlow],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                                .frame(width: 50, height: 50)
                            Text(initials)
                                .font(.system(size: 18, weight: .heavy, design: .rounded))
                                .foregroundStyle(.white)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(displayName)
                                .font(.system(size: 18, weight: .heavy, design: .rounded))
                                .foregroundStyle(p.primaryText)
                            Text("Серия \(health.currentStreakDays(goal: dailyGoal)) дн. · Apple Health")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(p.secondaryText)
                        }
                        Spacer()
                        Text(subscriptions.isPremium ? "PRO" : "Базовый")
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .foregroundStyle(StepperPalette.emerald)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(StepperPalette.emerald.opacity(0.14), in: Capsule())
                    }
                    .stepperCard(cornerRadius: 24, padding: 14)

                    // PIXAR MAX PROFILE GUIDE CARD (Profile_ThumbsUp 3D USDZ)
                    MaxGuideCard(
                        badge: "МАКС · НАСТРОЙКА ЦЕЛИ",
                        tips: [
                            "Отличный ритм! Выбери дневную цель в один тап или открой «Виджеты iOS», чтобы примерить 3D-кроссовок на экран Домой.",
                            "Переключай тему «День / Ночь OLED» внизу — интерфейс подстраивается под улицу и тёмную ночь."
                        ],
                        pose: .profile
                    )

                    // BRUSHED-TITANIUM STEPPER PRO BANNER (Wired to StoreKit 2 PremiumPaywallScreen!)
                    if !subscriptions.isPremium {
                        Button {
                            triggerImpact(style: .medium)
                            showPaywall = true
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("STEPPER PRO · 7 ДНЕЙ БЕСПЛАТНО")
                                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                                        .tracking(0.8)
                                        .foregroundStyle(StepperPalette.coralGlow)
                                    Text("4 3D-острова, Походка и AI-коуч")
                                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                                        .foregroundStyle(.white)
                                        .multilineTextAlignment(.leading)
                                    HStack(spacing: 6) {
                                        ForEach(["3D-острова", "Походка", "AI-коуч"], id: \.self) { tag in
                                            Text(tag)
                                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                                .foregroundStyle(Color.white.opacity(0.85))
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(Color.white.opacity(0.12), in: Capsule())
                                        }
                                    }
                                }
                                Spacer()
                                Text("Открыть")
                                    .font(.system(size: 13, weight: .heavy, design: .rounded))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(StepperPalette.coral, in: Capsule())
                            }
                            .padding(16)
                            .background(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.11, green: 0.115, blue: 0.145),
                                        Color(red: 0.19, green: 0.135, blue: 0.115)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                in: RoundedRectangle(cornerRadius: 24, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .strokeBorder(StepperPalette.pastelOat.opacity(0.18), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }

                    // 1-TAP DAILY STEP GOAL SELECTOR
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Дневная цель шагов")
                                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                                    .foregroundStyle(p.primaryText)
                                let estKm = (dailyGoal * 0.74) / 1000.0
                                let estMin = Int((dailyGoal / 112.0).rounded())
                                Text(String(format: "≈ %.1f км · ~%d мин прогулки", estKm, estMin))
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(p.secondaryText)
                            }
                            Spacer()
                            Text(Int(dailyGoal).formatted())
                                .font(.system(size: 20, weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(StepperPalette.coral)
                        }

                        HStack(spacing: 8) {
                            ForEach(goalPresets, id: \.0) { target, title in
                                let selected = Int(dailyGoal.rounded()) == target
                                Button {
                                    triggerImpact(style: .light)
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.78)) {
                                        dailyGoal = Double(target)
                                    }
                                } label: {
                                    Text(title)
                                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                                        .foregroundStyle(selected ? .white : p.primaryText)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(
                                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                .fill(selected ? StepperPalette.coral : p.subtleSurface)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .stepperCard(cornerRadius: 24, padding: 16)

                    // QUICK NAVIGATION ROWS (Duels, Live 3D Sneaker Widgets Sheet, Workout History)
                    VStack(spacing: 0) {
                        profileActionRow(
                            icon: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(StepperPalette.coral)
                                        .frame(width: 40, height: 40)
                                    Image(systemName: "trophy.fill")
                                        .font(.system(size: 17, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            },
                            title: "Клубы и дуэли",
                            subtitle: "Маршруты, вызовы и рейтинг",
                            palette: p
                        ) {
                            showHub = true
                        }

                        Divider().padding(.leading, 62)

                        profileActionRow(
                            icon: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(p.subtleSurface)
                                        .frame(width: 40, height: 40)
                                    Sneaker3DView(mode: .mini)
                                        .frame(width: 40, height: 40)
                                }
                            },
                            title: "Виджеты и Dynamic Island",
                            subtitle: "3D-кроссовок и кольцо на Home Screen",
                            palette: p
                        ) {
                            showWidgetsSheet = true
                        }

                        Divider().padding(.leading, 62)

                        profileActionRow(
                            icon: {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(StepperPalette.wayfinderBlue)
                                        .frame(width: 40, height: 40)
                                    Image(systemName: "list.bullet.clipboard.fill")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            },
                            title: "История тренировок",
                            subtitle: "Все записанные GPS-прогулки",
                            palette: p
                        ) {
                            showHistory = true
                        }
                    }
                    .stepperCard(cornerRadius: 24, padding: 8)

                    // APPEARANCE & PREFERENCES CARD
                    preferencesCard(palette: p)

                    // ACCOUNT, SUBSCRIPTION RESTORE & LEGAL (100% App Store Guideline 5.1.1(v) Compliant!)
                    accountAndLegalCard(palette: p)
                        .padding(.bottom, 26)
                }
                .padding(.horizontal, 16)
            }
        }
        .sheet(isPresented: $showWidgetsSheet) {
            WidgetsPreviewSheet()
        }
        .sheet(isPresented: $showHistory) {
            WorkoutHistoryView()
        }
        .fullScreenCover(isPresented: $showHub) {
            RoutesAndChallengesHub()
        }
        .fullScreenCover(isPresented: $showPaywall) {
            PremiumPaywallScreen {
                showPaywall = false
            }
        }
        .sheet(item: $legalSheet) { kind in
            LegalSheet(kind: kind)
        }
        .alert("Удалить аккаунт?", isPresented: $showDeleteConfirm) {
            Button("Удалить навсегда", role: .destructive) {
                Task {
                    isDeleting = true
                    defer { isDeleting = false }
                    await account.deleteAccount()
                }
            }
            Button("Отмена", role: .cancel) { }
        } message: {
            Text("Все облачные и локальные данные тренировок будут удалены без возможности восстановления.")
        }
        .alert("Покупки", isPresented: Binding(
            get: { restoreAlertText != nil },
            set: { if !$0 { restoreAlertText = nil } }
        )) {
            Button("ОК", role: .cancel) { restoreAlertText = nil }
        } message: {
            Text(restoreAlertText ?? "")
        }
    }

    private func profileActionRow<Icon: View>(
        @ViewBuilder icon: () -> Icon,
        title: String,
        subtitle: String,
        palette p: StepperPalette,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            triggerImpact(style: .light)
            action()
        } label: {
            HStack(spacing: 12) {
                icon()
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(p.primaryText)
                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(p.secondaryText)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(p.secondaryText)
            }
            .padding(10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func preferencesCard(palette p: StepperPalette) -> some View {
        @Bindable var settings = settings
        return VStack(alignment: .leading, spacing: 14) {
            Text("Оформление и настройки")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(p.primaryText)

            // Circadian Theme Picker
            HStack(spacing: 6) {
                ForEach(StepperAppearanceMode.allCases) { mode in
                    let active = (appearanceRaw == mode.rawValue)
                    Button {
                        triggerImpact(style: .light)
                        appearanceRaw = mode.rawValue
                    } label: {
                        Text(mode.label)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(active ? .white : p.primaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(active ? StepperPalette.coral : p.subtleSurface)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Label("Единицы", systemImage: "ruler")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(p.primaryText)
                Spacer()
                Picker("Единицы", selection: $settings.distanceUnit) {
                    Text("км").tag(DistanceUnit.kilometres)
                    Text("мили").tag(DistanceUnit.miles)
                }
                .pickerStyle(.segmented)
                .frame(width: 130)
            }

            Toggle(isOn: $settings.hapticsEnabled) {
                Label("Тактильный отклик", systemImage: "waveform")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(p.primaryText)
            }
            .tint(StepperPalette.coral)

            Toggle(isOn: $settings.notificationsEnabled) {
                Label("Уведомления о серии", systemImage: "bell.fill")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(p.primaryText)
            }
            .tint(StepperPalette.coral)
        }
        .stepperCard(cornerRadius: 24, padding: 16)
    }

    private func accountAndLegalCard(palette p: StepperPalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Аккаунт, подписка и документы")
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .foregroundStyle(p.primaryText)

            if account.account == nil {
                SignInWithAppleButton { request in
                    account.configureAppleRequest(request)
                } onCompletion: { result in
                    account.handleAppleResult(result)
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .frame(height: 46)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                HStack(spacing: 10) {
                    Button {
                        account.signOut()
                    } label: {
                        Text("Выйти")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(p.primaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    Button {
                        showDeleteConfirm = true
                    } label: {
                        Text("Удалить аккаунт")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.red.opacity(0.11), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .disabled(isDeleting)
                }
            }

            Button {
                Task {
                    await subscriptions.restore()
                    if let err = subscriptions.lastError {
                        restoreAlertText = err
                    } else if subscriptions.isPremium {
                        restoreAlertText = "Подписка Stepper Pro активна и восстановлена!"
                    } else {
                        restoreAlertText = "Активных покупок для этого Apple ID не найдено."
                    }
                }
            } label: {
                Label("Восстановить покупки", systemImage: "arrow.clockwise")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(StepperPalette.wayfinderBlue)
            }

            Divider()

            HStack(spacing: 16) {
                Button("Конфиденциальность") { legalSheet = .privacy }
                Button("Условия") { legalSheet = .terms }
                Button("Поддержка") { legalSheet = .support }
            }
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(p.secondaryText)
        }
        .stepperCard(cornerRadius: 24, padding: 16)
    }
}

// MARK: - iOS 18 Widgets & Dynamic Island Preview Sheet (with Live 3D Sneaker!)
struct WidgetsPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(HealthKitManager.self) private var health
    @AppStorage("dailyStepGoal") private var dailyGoal: Double = 10000

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)
        let steps = Int((health.todaySteps ?? 0).rounded())
        let pct = Int(min(100, (Double(steps) / max(1, dailyGoal)) * 100).rounded())

        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("HOME SCREEN · ЦЕЛЬ ДНЯ")
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .foregroundStyle(p.secondaryText)

                        HStack(spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(p.subtleSurface)
                                Sneaker3DView(mode: .mini)
                                    .frame(width: 96, height: 86)
                            }
                            .frame(width: 96, height: 86)

                            VStack(alignment: .leading, spacing: 4) {
                                Text("STEPPER · СЕГОДНЯ")
                                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                                    .foregroundStyle(StepperPalette.coral)
                                Text(steps.formatted())
                                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(p.primaryText)
                                Text("\(pct)% от цели \(Int(dailyGoal).formatted())")
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .foregroundStyle(p.secondaryText)
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(p.subtleSurface)
                                        Capsule()
                                            .fill(StepperPalette.coral)
                                            .frame(width: max(8, geo.size.width * min(1, Double(steps) / max(1, dailyGoal))))
                                    }
                                }
                                .frame(height: 6)
                                .padding(.top, 2)
                            }
                        }
                        .stepperCard(cornerRadius: 24, padding: 14)

                        Text("LOCK SCREEN · LIVE ACTIVITY")
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .foregroundStyle(p.secondaryText)

                        HStack(spacing: 16) {
                            ZStack {
                                Circle()
                                    .stroke(Color.white.opacity(0.14), lineWidth: 4)
                                    .frame(width: 52, height: 52)
                                Circle()
                                    .trim(from: 0, to: min(1, Double(steps) / max(1, dailyGoal)))
                                    .stroke(StepperPalette.coral, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                    .frame(width: 52, height: 52)
                                Text("\(pct)%")
                                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                                    .foregroundStyle(.white)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("STEPPER · ЦЕЛЬ ДНЯ")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color.white.opacity(0.65))
                                Text("\(steps.formatted()) / \(Int(dailyGoal).formatted())")
                                    .font(.system(size: 18, weight: .heavy, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                            }
                            Spacer()
                        }
                        .padding(16)
                        .background(Color(red: 0.08, green: 0.095, blue: 0.135), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Виджеты iOS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(StepperPalette.coral)
                }
            }
        }
    }
}
