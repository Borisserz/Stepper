//
//  ProfileHubView.swift
//  Stepper
//
//  Tab 4 — Profile:
//  - Athlete Identity Card with Auth Method status (Apple ID / Guest)
//  - 1-Tap Daily Step Goal Selector synced to UserProfileStore
//  - Personal Routes & Records, Widgets Preview (honestly labeled), Workout History
//  - Complete Settings: Theme, Language (`AppLanguage`), Units, HealthKit Connect/Refresh,
//    Haptics, Notifications, Sign in with Apple, Sign Out, Bulletproof Account Deletion
//    (surfacing `account.lastError` and clarifying Stepper-scoped cloud removal), Legal & App Version
//  - Adaptive 2-column iPad layout, Dynamic Type, full EN+RU localization, modern clipShape styling
//

import AuthenticationServices
import SwiftData
import SwiftUI

struct ProfileHubView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.modelContext) private var modelContext
    @Environment(AppRouter.self) private var router
    @Environment(AccountManager.self) private var account
    @Environment(SettingsStore.self) private var settings
    @Environment(HealthKitManager.self) private var health
    @Environment(UserProfileStore.self) private var userProfile
    @Environment(PedometerService.self) private var pedometer
    @Environment(StepperNotificationManager.self) private var notifications

    @AppStorage("stepper.appearanceMode") private var appearanceRaw: String = StepperAppearanceMode.auto.rawValue

    @State private var showWidgetsSheet: Bool = false
    @State private var showHistory: Bool = false
    @State private var showPersonalHub: Bool = false
    @State private var showSignOutConfirm: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var isDeleting: Bool = false
    @State private var isRefreshingHealth: Bool = false
    @State private var legalSheet: LegalSheetKind?

    private let goalPresets: [Int] = [6000, 8000, 10000, 12000]

    private var isTabVisible: Bool {
        router.selectedTab == 3 && !showWidgetsSheet && !showHistory && !showPersonalHub && legalSheet == nil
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

    private var appVersionString: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "\(version) (\(build))"
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        ZStack {
            p.canvas.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    HStack {
                        Text("tab.profile")
                            .font(.largeTitle.weight(.heavy))
                            .fontDesign(.rounded)
                            .foregroundStyle(p.primaryText)
                        Spacer()
                    }
                    .padding(.top, 4)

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
                                ConnectedEcosystemCard()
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
                        ConnectedEcosystemCard()
                        preferencesCard(palette: p)
                        accountAndLegalCard(palette: p)
                    }
                }
                .frame(maxWidth: 940)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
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
        .sheet(
            isPresented: Binding(
                get: { account.needsReauthForDeletion },
                set: { if !$0 { account.needsReauthForDeletion = false } }
            )
        ) {
            AccountReauthDeleteSheet(isDeleting: $isDeleting)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .alert(Text("profile.delete.confirm.title"), isPresented: $showDeleteConfirm) {
            Button("profile.delete.confirm.action", role: .destructive) {
                Task {
                    isDeleting = true
                    defer { isDeleting = false }
                    _ = await account.deleteAccount(modelContext: modelContext)
                }
            }
            Button("common.cancel", role: .cancel) { }
        } message: {
            Text("profile.delete.confirm.message")
        }
        .alert(
            Text("profile.account.errorTitle"),
            isPresented: Binding(
                get: { account.lastError != nil && !account.needsReauthForDeletion },
                set: { if !$0 { account.lastError = nil } }
            )
        ) {
            Button("common.ok", role: .cancel) {
                account.lastError = nil
            }
        } message: {
            Text(account.lastError ?? "")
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
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    (account.account?.method == .apple ? StepperPalette.emerald : StepperPalette.wayfinderBlue).opacity(0.14),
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
        let estMeters = dailyGoal * 0.74
        let estMin = Int((dailyGoal / 112.0).rounded())

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("profile.goal.title")
                        .font(.subheadline.weight(.heavy))
                        .fontDesign(.rounded)
                        .foregroundStyle(p.primaryText)
                    Text("profile.goal.estimate \(settings.distanceUnit.format(meters: estMeters)) \(settings.distanceUnit.symbol(locale: locale)) \(estMin)")
                        .font(.footnote)
                        .foregroundStyle(p.secondaryText)
                }
                Spacer()
                Text(Int(dailyGoal).formatted())
                    .font(.title3.weight(.heavy))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(StepperPalette.coral)
            }

            HStack(spacing: 8) {
                ForEach(goalPresets, id: \.self) { target in
                    let selected = Int(dailyGoal.rounded()) == target
                    Button {
                        StepperHaptics.selection()
                        if reduceMotion {
                            userProfile.dailyStepGoal = Double(target)
                        } else {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                userProfile.dailyStepGoal = Double(target)
                            }
                        }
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
        }
        .stepperCard(cornerRadius: 24, padding: 16)
    }

    private func navigationRowsCard(palette p: StepperPalette) -> some View {
        VStack(spacing: 0) {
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
                            .fill(p.subtleSurface)
                            .frame(width: 40, height: 40)
                        Sneaker3DView(mode: .mini, isVisible: isTabVisible)
                            .frame(width: 40, height: 40)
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
        subtitleKey: LocalizedStringKey,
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
                    Text(subtitleKey)
                        .font(.footnote)
                        .foregroundStyle(p.secondaryText)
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

    private func preferencesCard(palette p: StepperPalette) -> some View {
        @Bindable var settings = settings

        return VStack(alignment: .leading, spacing: 14) {
            Text("profile.preferences.title")
                .font(.subheadline.weight(.heavy))
                .fontDesign(.rounded)
                .foregroundStyle(p.primaryText)

            // Appearance Picker
            HStack(spacing: 6) {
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
                .frame(width: 140)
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
                            .frame(minWidth: 76, minHeight: 36)
                    } else {
                        Text(healthActionKey)
                            .font(.footnote.weight(.bold))
                            .fontDesign(.rounded)
                            .foregroundStyle(StepperPalette.coral)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(
                                StepperPalette.coral.opacity(colorScheme == .dark ? 0.18 : 0.11),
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

            Toggle(
                isOn: Binding(
                    get: { settings.notificationsEnabled },
                    set: { newValue in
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
                )
            ) {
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

            if notifications.isSystemDenied {
                Button {
                    openAppSettings()
                } label: {
                    Text("permission.cta.openSettings")
                        .font(.caption.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(StepperPalette.coral)
                }
                .buttonStyle(.plain)
            }
        }
        .stepperCard(cornerRadius: 24, padding: 16)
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

            if account.account == nil || account.isGuest {
                SignInWithAppleButton(.signIn) { request in
                    account.configureAppleRequest(request)
                } onCompletion: { result in
                    Task { await account.handleAppleResult(result) }
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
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
                    .frame(height: 48)
                    .clipShape(.rect(cornerRadius: 14))
                    .disabled(account.isAuthorizing || isDeleting)
                }
                .padding(12)
                .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 46)
                                .background(Color.red.opacity(0.11), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(isDeleting)
                }
            }

            Divider()

            HStack(spacing: 16) {
                Button("settings.legal.privacyPolicy") { legalSheet = .privacy }
                Button("settings.legal.termsOfService") { legalSheet = .terms }
                Button("settings.legal.support") { legalSheet = .support }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(p.secondaryText)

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
}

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
                                .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
