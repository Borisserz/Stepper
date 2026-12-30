//
//  ProfileHubView.swift
//  Stepper
//
//  Tab 4 — Profile:
//  - Native NavigationStack with large title
//  - Athlete Identity Card with Auth Method status (Apple ID / Guest)
//  - Daily Step Goal selector (4 quick presets + 2,000–30,000 slider/stepper) synced
//    immediately to EcosystemSyncManager & StepsRingWidget, using real step length
//  - Body Metrics editor sheet (Age, Height, Weight, Activity Level -> UserProfileStore)
//  - Personal Routes & Records, Widgets Setup Guide (SF Symbol icon — single SCNView),
//    Workout History, compact Ecosystem launcher row
//  - Complete Settings, 44pt+ hit targets, zero manual Binding(get:set:) in body,
//    and full-width Legal rows with chevrons
//

import AuthenticationServices
import SwiftData
import SwiftUI

struct ProfileHubView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.modelContext) private var modelContext
    @Environment(AppRouter.self) private var router
    @Environment(AccountManager.self) private var account
    @Environment(SettingsStore.self) private var settings
    @Environment(HealthKitManager.self) private var health
    @Environment(UserProfileStore.self) private var userProfile
    @Environment(PedometerService.self) private var pedometer
    @Environment(EcosystemSyncManager.self) private var ecosystemSync
    @Environment(StepperNotificationManager.self) private var notifications

    @AppStorage("stepper.appearanceMode") private var appearanceRaw: String = StepperAppearanceMode.auto.rawValue

    @State private var showBodyMetricsSheet: Bool = false
    @State private var showWidgetsSheet: Bool = false
    @State private var showHistory: Bool = false
    @State private var showPersonalHub: Bool = false
    @State private var showSignOutConfirm: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var showAccountError: Bool = false
    @State private var isDeleting: Bool = false
    @State private var isRefreshingHealth: Bool = false
    @State private var notificationsToggle: Bool = false
    @State private var isSyncingNotificationsToggle: Bool = false
    @State private var customStepGoal: Double = 10_000
    @State private var legalSheet: LegalSheetKind?

    private let goalPresets: [Int] = [6000, 8000, 10000, 12000]
    private let minStepGoal: Double = 2_000
    private let maxStepGoal: Double = 30_000
    private let stepGoalIncrement: Double = 500

    private var isTabVisible: Bool {
        router.selectedTab == 3
            && !showBodyMetricsSheet
            && !showWidgetsSheet
            && !showHistory
            && !showPersonalHub
            && legalSheet == nil
    }

    private var dailyGoal: Double {
        userProfile.dailyStepGoal
    }

    private var displayName: String {
        if let name = account.account?.displayName, !name.isEmpty { return name }
        if let email = account.account?.email, !email.isEmpty { return email }
        return LocalizedUnits.localized("profile.defaultName", locale: locale, defaultValue: "Athlete")
    }

    private var initials: String {
        let parts = displayName.split(separator: " ")
        let chars = parts.prefix(2).compactMap { $0.first }.map { String($0).uppercased() }
        return chars.isEmpty ? "ST" : chars.joined()
    }

    private var authStatusKey: LocalizedStringKey {
        switch account.account?.method {
        case .apple: return "profile.auth.apple"
        case .guest: return "profile.auth.guest"
        case nil: return "profile.auth.signedOut"
        }
    }

    private var bodyMetricsSummary: String {
        let ageUnit = LocalizedUnits.yearsSymbol(locale: locale)
        let cmUnit = LocalizedUnits.lengthSymbol(locale: locale)
        let kgUnit = LocalizedUnits.weightSymbol(locale: locale)
        let weightInt = Int(userProfile.weightKg.rounded())
        return "\(userProfile.age) \(ageUnit) · \(userProfile.heightCm) \(cmUnit) · \(weightInt) \(kgUnit)"
    }

    private var appVersionString: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
    }

    var body: some View {
        @Bindable var account = account
        let p = StepperPalette(isDark: colorScheme == .dark)

        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        if horizontalSizeClass == .regular {
                            HStack(alignment: .top, spacing: 18) {
                                VStack(spacing: 16) {
                                    identityCard(palette: p)
                                    maxGuideCard
                                    dailyGoalCard(palette: p)
                                    navigationRowsCard(palette: p)
                                }
                                .frame(maxWidth: .infinity)

                                VStack(spacing: 16) {
                                    compactEcosystemCard(palette: p)
                                    preferencesCard(palette: p)
                                    accountAndLegalCard(palette: p)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        } else {
                            identityCard(palette: p)
                            maxGuideCard
                            dailyGoalCard(palette: p)
                            navigationRowsCard(palette: p)
                            compactEcosystemCard(palette: p)
                            preferencesCard(palette: p)
                            accountAndLegalCard(palette: p)
                        }
                    }
                    .frame(maxWidth: 940)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
            .navigationTitle(Text("tab.profile"))
            .navigationBarTitleDisplayMode(.large)
        }
        .onAppear {
            customStepGoal = min(maxStepGoal, max(minStepGoal, userProfile.dailyStepGoal))
            isSyncingNotificationsToggle = true
            notificationsToggle = settings.notificationsEnabled
            isSyncingNotificationsToggle = false
        }
        .onChange(of: userProfile.dailyStepGoal) { _, newGoal in
            let clamped = min(maxStepGoal, max(minStepGoal, newGoal))
            if abs(customStepGoal - clamped) >= 1 {
                customStepGoal = clamped
            }
            syncGoalAndUnitsToWidgets()
        }
        .onChange(of: settings.distanceUnit) { _, _ in
            syncGoalAndUnitsToWidgets()
        }
        .onChange(of: settings.notificationsEnabled) { _, enabled in
            if notificationsToggle != enabled {
                isSyncingNotificationsToggle = true
                notificationsToggle = enabled
                isSyncingNotificationsToggle = false
            }
        }
        .onChange(of: notificationsToggle) { _, newValue in
            guard !isSyncingNotificationsToggle else { return }
            let currentSteps = max(Int((health.todaySteps ?? 0).rounded()), pedometer.liveTodaySteps)
            let goal = max(1_000, Int(userProfile.dailyStepGoal.rounded()))
            let streak = health.currentStreakDays(goal: userProfile.dailyStepGoal)
            Task {
                await notifications.setEnabled(
                    newValue,
                    settings: settings,
                    currentSteps: currentSteps,
                    stepGoal: goal,
                    streakDays: streak
                )
            }
        }
        .onChange(of: account.lastError) { _, newError in
            showAccountError = (newError != nil && !account.needsReauthForDeletion)
        }
        .onChange(of: account.needsReauthForDeletion) { _, needsReauth in
            if needsReauth {
                showAccountError = false
            }
        }
        .sheet(isPresented: $showBodyMetricsSheet) {
            BodyMetricsEditorSheet()
        }
        .sheet(isPresented: $showWidgetsSheet) {
            WidgetsSetupGuideSheet()
        }
        .sheet(isPresented: $showHistory) {
            WorkoutHistoryView()
        }
        .sheet(isPresented: $showPersonalHub) {
            PersonalHubView()
        }
        .sheet(item: $legalSheet) { kind in
            LegalSheet(kind: kind)
        }
        .confirmationDialog(
            Text("profile.signOut.confirm.title"),
            isPresented: $showSignOutConfirm,
            titleVisibility: .visible
        ) {
            Button(
                account.isGuest ? "profile.signOut.guest.confirm" : "profile.account.signOut",
                role: .destructive
            ) {
                account.signOut()
            }
            Button("common.cancel", role: .cancel) { }
        } message: {
            Text(account.isGuest ? "profile.signOut.guest.message" : "profile.signOut.message")
        }
        .sheet(isPresented: $account.needsReauthForDeletion) {
            AccountReauthDeleteSheet(isDeleting: $isDeleting)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .alert(
            Text(account.isGuest ? "profile.delete.guest.confirm.title" : "profile.delete.confirm.title"),
            isPresented: $showDeleteConfirm
        ) {
            Button(
                account.isGuest ? "profile.delete.guest.confirm.action" : "profile.delete.confirm.action",
                role: .destructive
            ) {
                Task {
                    isDeleting = true
                    defer { isDeleting = false }
                    _ = await account.deleteAccount(modelContext: modelContext)
                }
            }
            Button("common.cancel", role: .cancel) { }
        } message: {
            Text(account.isGuest ? "profile.delete.guest.confirm.message" : "profile.delete.confirm.message")
        }
        .alert(Text("profile.account.errorTitle"), isPresented: $showAccountError) {
            Button("common.ok", role: .cancel) {
                account.lastError = nil
            }
        } message: {
            Text(account.lastError ?? "")
        }
    }

    // MARK: - Widget & Ecosystem Instant Sync

    private func syncGoalAndUnitsToWidgets() {
        let steps = max(Int((health.todaySteps ?? 0).rounded()), pedometer.liveTodaySteps)
        let goal = max(1_000, Int(userProfile.dailyStepGoal.rounded()))
        let streak = health.currentStreakDays(goal: userProfile.dailyStepGoal)
        ecosystemSync.publishDailySnapshot(
            steps: steps,
            stepGoal: goal,
            distanceMeters: health.todayDistanceMeters ?? 0,
            activeCaloriesBurned: Int((health.todayActiveKilocalories ?? 0).rounded()),
            streakDays: streak,
            recentDailySteps: health.recentDailySteps,
            context: modelContext,
            distanceUnitRaw: settings.distanceUnit.rawValue
        )
    }

    private func updateStepGoal(_ newValue: Double) {
        let clamped = min(maxStepGoal, max(minStepGoal, newValue))
        let rounded = (clamped / stepGoalIncrement).rounded() * stepGoalIncrement
        if reduceMotion {
            customStepGoal = rounded
            userProfile.dailyStepGoal = rounded
        } else {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                customStepGoal = rounded
                userProfile.dailyStepGoal = rounded
            }
        }
    }

    // MARK: - Cards

    private func identityCard(palette p: StepperPalette) -> some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(StepperPalette.coralFill)
                    .frame(width: 52, height: 52)
                Text(initials)
                    .font(.headline.weight(.heavy))
                    .fontDesign(.rounded)
                    .foregroundStyle(.white)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(displayName)
                    .font(.headline.weight(.heavy))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)
                let streak = health.currentStreakDays(goal: dailyGoal)
                if streak > 0 {
                    Text("profile.identity.streak \(streak)")
                        .font(.footnote)
                        .foregroundStyle(p.secondaryText)
                } else {
                    Text("profile.identity.streakZero")
                        .font(.footnote)
                        .foregroundStyle(p.secondaryText)
                }
            }

            Spacer(minLength: 4)

            Text(authStatusKey)
                .font(.caption.weight(.bold))
                .fontDesign(.rounded)
                .foregroundStyle(account.account?.method == .apple ? StepperPalette.emerald : StepperPalette.wayfinderBlue)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    (account.account?.method == .apple ? StepperPalette.emerald : StepperPalette.wayfinderBlue)
                        .opacity(StepperPalette.pillTintOpacity(for: colorScheme)),
                    in: Capsule()
                )
        }
        .stepperCard(cornerRadius: 24, padding: 14)
    }

    private var maxGuideCard: some View {
        MaxGuideCard(
            badgeKey: "profile.guide.badge",
            tipKeys: [
                "profile.guide.tip1",
                "profile.guide.tip2"
            ],
            pose: .profile,
            isVisible: isTabVisible
        )
    }

    private func dailyGoalCard(palette p: StepperPalette) -> some View {
        let stepLengthMeters = (health.walkingStepLengthCm ?? 74.0) / 100.0
        let estMeters = dailyGoal * stepLengthMeters
        let estMin = Int((dailyGoal / 112.0).rounded())

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("profile.goal.title")
                        .font(.subheadline.weight(.heavy))
                        .fontDesign(.rounded)
                        .foregroundStyle(p.primaryText)
                        .accessibilityAddTraits(.isHeader)
                    Text("profile.goal.estimate \(settings.distanceUnit.format(meters: estMeters)) \(settings.distanceUnit.symbol(locale: locale)) \(estMin)")
                        .font(.footnote)
                        .foregroundStyle(p.secondaryText)
                }
                Spacer()
                Text(Int(dailyGoal).formatted(.number.grouping(.automatic).locale(locale)))
                    .font(.title3.weight(.heavy))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(StepperPalette.coral)
            }

            if dynamicTypeSize.isAccessibilitySize {
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                    spacing: 8
                ) {
                    goalPresetButtons(palette: p)
                }
            } else {
                HStack(spacing: 8) {
                    goalPresetButtons(palette: p)
                }
            }

            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    Button {
                        StepperHaptics.selection()
                        updateStepGoal(dailyGoal - stepGoalIncrement)
                    } label: {
                        Image(systemName: "minus")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(dailyGoal <= minStepGoal ? p.secondaryText.opacity(0.4) : p.primaryText)
                            .frame(width: 44, height: 44)
                            .background(p.subtleSurface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(dailyGoal <= minStepGoal)
                    .accessibilityLabel(Text("profile.goal.decrease.accessibility"))

                    Slider(
                        value: $customStepGoal,
                        in: minStepGoal...maxStepGoal
                    ) {
                        Text("profile.goal.title")
                    } onEditingChanged: { editing in
                        if !editing {
                            StepperHaptics.selection()
                            let snapped = (customStepGoal / stepGoalIncrement).rounded() * stepGoalIncrement
                            let clamped = min(maxStepGoal, max(minStepGoal, snapped))
                            if abs(customStepGoal - clamped) >= 1 {
                                customStepGoal = clamped
                            }
                            userProfile.dailyStepGoal = clamped
                        }
                    }
                    .tint(StepperPalette.coral)
                    .onChange(of: customStepGoal) { _, newValue in
                        let snapped = (newValue / stepGoalIncrement).rounded() * stepGoalIncrement
                        let clamped = min(maxStepGoal, max(minStepGoal, snapped))
                        if abs(userProfile.dailyStepGoal - clamped) >= 1 {
                            userProfile.dailyStepGoal = clamped
                        }
                    }

                    Button {
                        StepperHaptics.selection()
                        updateStepGoal(dailyGoal + stepGoalIncrement)
                    } label: {
                        Image(systemName: "plus")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(dailyGoal >= maxStepGoal ? p.secondaryText.opacity(0.4) : p.primaryText)
                            .frame(width: 44, height: 44)
                            .background(p.subtleSurface, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(dailyGoal >= maxStepGoal)
                    .accessibilityLabel(Text("profile.goal.increase.accessibility"))
                }

                HStack {
                    Text(LocalizedUnits.compactStepGoal(minStepGoal, locale: locale))
                    Spacer()
                    Text(LocalizedUnits.compactStepGoal(maxStepGoal, locale: locale))
                }
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(p.secondaryText)
            }
        }
        .stepperCard(cornerRadius: 24, padding: 16)
    }

    private func goalPresetButtons(palette p: StepperPalette) -> some View {
        ForEach(goalPresets, id: \.self) { target in
            let selected = Int(dailyGoal.rounded()) == target
            Button {
                StepperHaptics.selection()
                updateStepGoal(Double(target))
            } label: {
                Text(LocalizedUnits.compactStepGoal(Double(target), locale: locale))
                    .font(.subheadline.weight(.heavy))
                    .fontDesign(.rounded)
                    .foregroundStyle(selected ? .white : p.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(selected ? StepperPalette.coralFill : p.subtleSurface)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    private func navigationRowsCard(palette p: StepperPalette) -> some View {
        VStack(spacing: 0) {
            profileActionRow(
                icon: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(StepperPalette.emeraldFill)
                            .frame(width: 40, height: 40)
                        Image(systemName: "figure.stand")
                            .font(.body.weight(.bold))
                            .foregroundStyle(.white)
                    }
                },
                titleKey: "profile.nav.bodyMetrics.title",
                subtitleText: bodyMetricsSummary,
                palette: p
            ) {
                showBodyMetricsSheet = true
            }

            Divider().padding(.leading, 62)

            profileActionRow(
                icon: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(StepperPalette.coralFill)
                            .frame(width: 40, height: 40)
                        Image(systemName: "trophy.fill")
                            .font(.body.weight(.bold))
                            .foregroundStyle(.white)
                    }
                },
                titleKey: "profile.nav.personalHub.title",
                subtitleKey: "profile.nav.personalHub.subtitle",
                palette: p
            ) {
                showPersonalHub = true
            }

            Divider().padding(.leading, 62)

            profileActionRow(
                icon: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(StepperPalette.coral.opacity(colorScheme == .dark ? 0.22 : 0.12))
                            .frame(width: 40, height: 40)
                        Image(systemName: "square.grid.2x2.fill")
                            .font(.body.weight(.bold))
                            .foregroundStyle(StepperPalette.coral)
                    }
                },
                titleKey: "profile.nav.widgets.title",
                subtitleKey: "profile.nav.widgets.subtitle",
                palette: p
            ) {
                showWidgetsSheet = true
            }

            Divider().padding(.leading, 62)

            profileActionRow(
                icon: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(StepperPalette.wayfinderBlueFill)
                            .frame(width: 40, height: 40)
                        Image(systemName: "list.bullet.clipboard.fill")
                            .font(.body.weight(.bold))
                            .foregroundStyle(.white)
                    }
                },
                titleKey: "profile.nav.history.title",
                subtitleKey: "profile.nav.history.subtitle",
                palette: p
            ) {
                showHistory = true
            }
        }
        .stepperCard(cornerRadius: 24, padding: 8)
    }

    private func profileActionRow<Icon: View>(
        @ViewBuilder icon: () -> Icon,
        titleKey: LocalizedStringKey,
        subtitleKey: LocalizedStringKey? = nil,
        subtitleText: String? = nil,
        palette p: StepperPalette,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            StepperHaptics.impact(.light)
            action()
        } label: {
            HStack(spacing: 12) {
                icon()
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(titleKey)
                        .font(.subheadline.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(p.primaryText)
                    if let subtitleKey {
                        Text(subtitleKey)
                            .font(.footnote)
                            .foregroundStyle(p.secondaryText)
                    } else if let subtitleText {
                        Text(subtitleText)
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(p.secondaryText)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(p.secondaryText)
            }
            .frame(minHeight: 54)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Compact ecosystem status & quick launcher (avoids duplicating Today's full `ConnectedEcosystemCard`).
    private func compactEcosystemCard(palette p: StepperPalette) -> some View {
        let installedApps = SisterAppsCatalog.all.filter { SisterAppsCatalog.isInstalled($0) }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(StepperPalette.wayfinderBlue.opacity(colorScheme == .dark ? 0.22 : 0.12))
                        .frame(width: 36, height: 36)
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(StepperPalette.wayfinderBlue)
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("ecosystem.card.title")
                        .font(.subheadline.weight(.heavy))
                        .fontDesign(.rounded)
                        .foregroundStyle(p.primaryText)
                        .accessibilityAddTraits(.isHeader)
                    Text(
                        installedApps.isEmpty
                            ? "profile.ecosystem.status.none"
                            : "profile.ecosystem.status.connected \(installedApps.count)"
                    )
                    .font(.caption)
                    .foregroundStyle(p.secondaryText)
                }

                Spacer(minLength: 4)

                Button {
                    StepperHaptics.impact(.light)
                    router.selectedTab = 0
                } label: {
                    Text("profile.ecosystem.viewOnToday")
                        .font(.caption.weight(.bold))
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

            if !installedApps.isEmpty {
                HStack(spacing: 8) {
                    ForEach(installedApps) { app in
                        Button {
                            StepperHaptics.impact(.light)
                            SisterAppsCatalog.open(app)
                        } label: {
                            Label(app.name, systemImage: app.iconName)
                                .font(.caption.weight(.bold))
                                .fontDesign(.rounded)
                                .foregroundStyle(p.primaryText)
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 44)
                                .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .stepperCard(cornerRadius: 24, padding: 14)
    }

    private func preferencesCard(palette p: StepperPalette) -> some View {
        @Bindable var settings = settings

        return VStack(alignment: .leading, spacing: 14) {
            Text("profile.preferences.title")
                .font(.subheadline.weight(.heavy))
                .fontDesign(.rounded)
                .foregroundStyle(p.primaryText)
                .accessibilityAddTraits(.isHeader)

            // Appearance Picker
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 8) {
                    appearancePickerButtons(palette: p)
                }
            } else {
                HStack(spacing: 6) {
                    appearancePickerButtons(palette: p)
                }
            }

            // Language Picker
            HStack {
                Label("settings.language.title", systemImage: "globe")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(p.primaryText)
                Spacer()
                Picker("settings.language.title", selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName(locale: locale)).tag(lang)
                    }
                }
                .pickerStyle(.menu)
                .tint(StepperPalette.coral)
            }
            .frame(minHeight: 44)

            // Distance Unit Picker
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("settings.units.title", systemImage: "ruler")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(p.primaryText)
                        Picker("settings.units.title", selection: $settings.distanceUnit) {
                            Text("unit.km").tag(DistanceUnit.kilometres)
                            Text("unit.mi").tag(DistanceUnit.miles)
                        }
                        .pickerStyle(.segmented)
                    }
                } else {
                    HStack {
                        Label("settings.units.title", systemImage: "ruler")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(p.primaryText)
                        Spacer()
                        Picker("settings.units.title", selection: $settings.distanceUnit) {
                            Text("unit.km").tag(DistanceUnit.kilometres)
                            Text("unit.mi").tag(DistanceUnit.miles)
                        }
                        .pickerStyle(.segmented)
                        .frame(minWidth: 120)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
            .frame(minHeight: 44)

            // HealthKit Connect / Refresh Row
            HStack(spacing: 10) {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("profile.health.title")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(p.primaryText)
                        Text(healthStatusKey)
                            .font(.caption)
                            .foregroundStyle(p.secondaryText)
                    }
                } icon: {
                    Image(systemName: "heart.fill")
                        .foregroundStyle(StepperPalette.coral)
                }

                Spacer()

                Button {
                    StepperHaptics.impact(.light)
                    Task {
                        isRefreshingHealth = true
                        defer { isRefreshingHealth = false }
                        if !health.hasRequestedAuthorization {
                            await health.requestAuthorization()
                        } else if health.allMetricsUnavailable {
                            openAppSettings()
                        } else {
                            await health.refreshAll(context: modelContext)
                        }
                    }
                } label: {
                    if isRefreshingHealth {
                        ProgressView()
                            .frame(minWidth: 76, minHeight: 44)
                    } else {
                        Text(healthActionKey)
                            .font(.footnote.weight(.bold))
                            .fontDesign(.rounded)
                            .foregroundStyle(StepperPalette.coral)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(
                                StepperPalette.coral.opacity(StepperPalette.pillTintOpacity(for: colorScheme)),
                                in: Capsule()
                            )
                    }
                }
                .buttonStyle(.plain)
                .disabled(isRefreshingHealth || !health.isAvailable)
            }
            .frame(minHeight: 44)

            Toggle(isOn: $settings.hapticsEnabled) {
                Label("settings.haptics", systemImage: "waveform")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(p.primaryText)
            }
            .tint(StepperPalette.coral)
            .frame(minHeight: 44)

            Toggle(isOn: $notificationsToggle) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("settings.notifications", systemImage: "bell.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(p.primaryText)
                    Text(notifications.isSystemDenied ? "settings.notifications.deniedHint" : "settings.notifications.hint")
                        .font(.caption)
                        .foregroundStyle(p.secondaryText)
                }
            }
            .tint(StepperPalette.coral)
            .frame(minHeight: 44)

            if notifications.isSystemDenied {
                Button {
                    openAppSettings()
                } label: {
                    HStack {
                        Text("permission.cta.openSettings")
                            .font(.footnote.weight(.bold))
                            .fontDesign(.rounded)
                            .foregroundStyle(StepperPalette.coral)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(StepperPalette.coral)
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(
                        StepperPalette.coral.opacity(StepperPalette.pillTintOpacity(for: colorScheme)),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .stepperCard(cornerRadius: 24, padding: 16)
    }

    private func appearancePickerButtons(palette p: StepperPalette) -> some View {
        ForEach(StepperAppearanceMode.allCases) { mode in
            let active = (appearanceRaw == mode.rawValue)
            Button {
                StepperHaptics.selection()
                appearanceRaw = mode.rawValue
            } label: {
                Text(mode.labelKey)
                    .font(.footnote.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(active ? .white : p.primaryText)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 44)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(active ? StepperPalette.coralFill : p.subtleSurface)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(active ? .isSelected : [])
        }
    }

    private var healthStatusKey: LocalizedStringKey {
        if !health.isAvailable { return "profile.health.status.unavailable" }
        if !health.hasRequestedAuthorization { return "profile.health.status.notConnected" }
        if health.allMetricsUnavailable { return "profile.health.status.denied" }
        return "profile.health.status.connected"
    }

    private var healthActionKey: LocalizedStringKey {
        if !health.hasRequestedAuthorization { return "profile.health.action.connect" }
        if health.allMetricsUnavailable { return "permission.cta.openSettings" }
        return "profile.health.action.refresh"
    }

    private func accountAndLegalCard(palette p: StepperPalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("profile.account.title")
                .font(.subheadline.weight(.heavy))
                .fontDesign(.rounded)
                .foregroundStyle(p.primaryText)
                .accessibilityAddTraits(.isHeader)

            if account.requiresAppleSignInForCloud {
                SignInWithAppleButton(.signIn) { request in
                    account.configureAppleRequest(request)
                } onCompletion: { result in
                    Task { await account.handleAppleResult(result) }
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .id(colorScheme)
                .frame(height: 48)
                .clipShape(.rect(cornerRadius: 14))
                .disabled(account.isAuthorizing)
            }

            if account.needsReauthForDeletion {
                VStack(alignment: .leading, spacing: 10) {
                    Text("profile.delete.reauth.banner")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(p.primaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    SignInWithAppleButton(.continue) { request in
                        account.configureAppleRequest(request)
                    } onCompletion: { result in
                        Task {
                            isDeleting = true
                            defer { isDeleting = false }
                            _ = await account.handleAppleReauthAndDelete(result, modelContext: modelContext)
                        }
                    }
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                    .id(colorScheme)
                    .frame(height: 48)
                    .clipShape(.rect(cornerRadius: 14))
                    .disabled(account.isAuthorizing || isDeleting)
                }
                .padding(12)
                .background(
                    StepperPalette.destructive.opacity(
                        StepperPalette.pillTintOpacity(for: colorScheme, isDestructive: true)
                    ),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
            }

            if account.account != nil {
                HStack(spacing: 10) {
                    Button {
                        StepperHaptics.impact(.light)
                        showSignOutConfirm = true
                    } label: {
                        Text("profile.account.signOut")
                            .font(.subheadline.weight(.bold))
                            .fontDesign(.rounded)
                            .foregroundStyle(p.primaryText)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 46)
                            .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        StepperHaptics.impact(.medium)
                        showDeleteConfirm = true
                    } label: {
                        if isDeleting {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 46)
                        } else {
                            Text("profile.account.delete")
                                .font(.subheadline.weight(.bold))
                                .fontDesign(.rounded)
                                .foregroundStyle(StepperPalette.destructive)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 46)
                                .background(
                                    StepperPalette.destructive.opacity(
                                        StepperPalette.pillTintOpacity(for: colorScheme, isDestructive: true)
                                    ),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isDeleting)
                }
            }

            Divider()

            VStack(spacing: 0) {
                legalRow(titleKey: "settings.legal.privacyPolicy", kind: .privacy, palette: p)
                Divider()
                legalRow(titleKey: "settings.legal.termsOfService", kind: .terms, palette: p)
                Divider()
                legalRow(titleKey: "settings.legal.support", kind: .support, palette: p)
            }

            Divider()

            HStack {
                Text("profile.version.label")
                    .font(.caption)
                    .foregroundStyle(p.secondaryText)
                Spacer()
                Text(appVersionString)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(p.secondaryText)
            }
        }
        .stepperCard(cornerRadius: 24, padding: 16)
    }

    private func legalRow(
        titleKey: LocalizedStringKey,
        kind: LegalSheetKind,
        palette p: StepperPalette
    ) -> some View {
        Button {
            StepperHaptics.impact(.light)
            legalSheet = kind
        } label: {
            HStack {
                Text(titleKey)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(p.primaryText)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(p.secondaryText)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Body Metrics Editor Sheet

struct BodyMetricsEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(UserProfileStore.self) private var userProfile

    @State private var age: Int = 25
    @State private var heightCm: Int = 175
    @State private var weightKg: Int = 75
    @State private var activityLevel: UserActivityLevel = .light

    private let selectableLevels: [UserActivityLevel] = [.office, .light, .active, .beast]

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("profile.bodyMetrics.subtitle")
                            .font(.subheadline)
                            .foregroundStyle(p.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)

                        // Wheel Pickers with clear unit headers
                        HStack(spacing: 6) {
                            metricWheelColumn(
                                titleKey: "onboarding.metrics.age",
                                unitText: LocalizedUnits.yearsSymbol(locale: locale),
                                selection: $age,
                                range: 14...100,
                                palette: p
                            )
                            metricWheelColumn(
                                titleKey: "onboarding.metrics.height",
                                unitText: LocalizedUnits.lengthSymbol(locale: locale),
                                selection: $heightCm,
                                range: 120...230,
                                palette: p
                            )
                            metricWheelColumn(
                                titleKey: "onboarding.metrics.weight",
                                unitText: LocalizedUnits.weightSymbol(locale: locale),
                                selection: $weightKg,
                                range: 30...250,
                                palette: p
                            )
                        }
                        .stepperCard(cornerRadius: 24, padding: 12)

                        VStack(alignment: .leading, spacing: 10) {
                            Text("profile.bodyMetrics.activityTitle")
                                .font(.subheadline.weight(.heavy))
                                .fontDesign(.rounded)
                                .foregroundStyle(p.primaryText)
                                .accessibilityAddTraits(.isHeader)

                            ForEach(selectableLevels) { level in
                                let isSelected = (activityLevel == level)
                                Button {
                                    StepperHaptics.selection()
                                    activityLevel = level
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: level.symbolName)
                                            .font(.headline.weight(.semibold))
                                            .foregroundStyle(isSelected ? .white : StepperPalette.coral)
                                            .frame(width: 40, height: 40)
                                            .background(
                                                isSelected
                                                    ? StepperPalette.coralFill
                                                    : StepperPalette.coral.opacity(colorScheme == .dark ? 0.18 : 0.10),
                                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            )
                                            .accessibilityHidden(true)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(level.localizedTitleKey)
                                                .font(.subheadline.weight(.bold))
                                                .fontDesign(.rounded)
                                                .foregroundStyle(p.primaryText)
                                            Text(level.localizedDescriptionKey)
                                                .font(.caption)
                                                .foregroundStyle(p.secondaryText)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }

                                        Spacer(minLength: 4)

                                        if isSelected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.title3)
                                                .foregroundStyle(StepperPalette.coral)
                                        }
                                    }
                                    .frame(minHeight: 54)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(p.cardSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .strokeBorder(isSelected ? StepperPalette.coral : p.cardBorder, lineWidth: isSelected ? 1.8 : 1)
                                    )
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                            }
                        }
                    }
                    .frame(maxWidth: 620)
                    .frame(maxWidth: .infinity)
                    .padding(16)
                }
            }
            .navigationTitle(Text("profile.nav.bodyMetrics.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("common.cancel") { dismiss() }
                        .foregroundStyle(p.secondaryText)
                }
                ToolbarItem(placement: .principal) {
                    Text("profile.nav.bodyMetrics.title")
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("common.save") {
                        StepperHaptics.notification(.success)
                        userProfile.apply(
                            metrics: UserMetrics(
                                age: age,
                                height: heightCm,
                                weight: weightKg,
                                activityLevel: activityLevel
                            )
                        )
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .foregroundStyle(StepperPalette.coral)
                }
            }
            .onAppear {
                age = userProfile.age
                heightCm = userProfile.heightCm
                weightKg = Int(userProfile.weightKg.rounded())
                activityLevel = userProfile.activityLevel == .none ? .light : userProfile.activityLevel
            }
        }
        .presentationDetents([.large])
    }

    private func metricWheelColumn(
        titleKey: LocalizedStringKey,
        unitText: String,
        selection: Binding<Int>,
        range: ClosedRange<Int>,
        palette p: StepperPalette
    ) -> some View {
        VStack(spacing: 4) {
            Text(titleKey)
                .font(.caption.weight(.bold))
                .fontDesign(.rounded)
                .foregroundStyle(p.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(unitText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(StepperPalette.coral)

            Picker("", selection: selection) {
                ForEach(range, id: \.self) { value in
                    Text("\(value)")
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .tag(value)
                }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            .accessibilityLabel(Text("\(Text(titleKey)), \(unitText)"))
            .frame(height: 150)
            .clipped()
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Re-Authentication Sheet for Account Deletion

private struct AccountReauthDeleteSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.modelContext) private var modelContext
    @Environment(AccountManager.self) private var account

    @Binding var isDeleting: Bool

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        ZStack {
                            Circle()
                                .fill(StepperPalette.coral.opacity(0.15))
                                .frame(width: 60, height: 60)
                            Image(systemName: "person.badge.shield.checkmark.fill")
                                .font(.title2.weight(.bold))
                                .foregroundStyle(StepperPalette.coral)
                        }
                        .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 6) {
                            Text("profile.delete.reauth.title")
                                .font(.title2.weight(.heavy))
                                .fontDesign(.rounded)
                                .foregroundStyle(p.primaryText)
                            Text("profile.delete.reauth.message")
                                .font(.subheadline)
                                .foregroundStyle(p.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if let err = account.lastError, !err.isEmpty {
                            Text(err)
                                .font(.footnote)
                                .foregroundStyle(p.primaryText)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    StepperPalette.destructive.opacity(
                                        StepperPalette.pillTintOpacity(for: colorScheme, isDestructive: true)
                                    ),
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                )
                        }

                        if isDeleting || account.isDeletingAccount {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 52)
                        } else {
                            SignInWithAppleButton(.continue) { request in
                                account.configureAppleRequest(request)
                            } onCompletion: { result in
                                Task {
                                    isDeleting = true
                                    defer { isDeleting = false }
                                    let deleted = await account.handleAppleReauthAndDelete(
                                        result,
                                        modelContext: modelContext
                                    )
                                    if deleted {
                                        dismiss()
                                    }
                                }
                            }
                            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                            .id(colorScheme)
                            .frame(height: 52)
                            .clipShape(.rect(cornerRadius: 16))
                            .disabled(account.isAuthorizing)
                        }
                    }
                    .frame(maxWidth: 480, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(24)
                }
            }
            .navigationTitle(Text("profile.account.delete"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("common.cancel") {
                        account.needsReauthForDeletion = false
                        dismiss()
                    }
                    .foregroundStyle(StepperPalette.coral)
                }
            }
        }
    }
}
