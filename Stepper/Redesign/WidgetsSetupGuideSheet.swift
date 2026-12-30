//
//  WidgetsSetupGuideSheet.swift
//  Stepper
//
//  Honest WidgetKit, Control Center, Action Button, and Dynamic Island setup guide:
//  - Renders live `StepperWidgetSnapshot` previews (zero hardcoded numbers)
//  - Reads real `WidgetCenter.shared.getCurrentConfigurations` active widget count
//  - Gives concrete instructions for Home Screen, Lock Screen, Control Center,
//    Action Button, and Dynamic Island Live Activities
//

import SwiftUI
import WidgetKit

struct WidgetsSetupGuideSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(HealthKitManager.self) private var health
    @Environment(UserProfileStore.self) private var userProfile
    @Environment(PedometerService.self) private var pedometer
    @Environment(SettingsStore.self) private var settings
    @Environment(EcosystemSyncManager.self) private var ecosystemSync

    @AppStorage("stepper.activeIslandID") private var activeIslandID: String = "kyoto"

    @State private var installedWidgetCount: Int?
    @State private var isReloadingWidgets: Bool = false

    private var liveSnapshot: StepperWidgetSnapshot {
        if let persisted = StepperWidgetSnapshot.load() {
            return persisted
        }
        let steps = max(Int((health.todaySteps ?? 0).rounded()), pedometer.liveTodaySteps)
        let goal = max(1_000, Int(userProfile.dailyStepGoal.rounded()))
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let points: [StepperWidgetSnapshot.DailyStepPoint] = (0..<7).compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: offset - 6, to: todayStart) else { return nil }
            let val = (day == todayStart) ? steps : Int((health.recentDailySteps[day] ?? 0).rounded())
            return StepperWidgetSnapshot.DailyStepPoint(
                dateKey: EcosystemReadHelper.dateKey(for: day),
                steps: val
            )
        }
        return StepperWidgetSnapshot(
            dateKey: EcosystemReadHelper.dateKey(for: Date()),
            updatedAt: Date(),
            todaySteps: steps,
            stepGoal: goal,
            todayDistanceMeters: health.todayDistanceMeters ?? 0,
            todayActiveCalories: Int((health.todayActiveKilocalories ?? 0).rounded()),
            streakDays: health.currentStreakDays(goal: userProfile.dailyStepGoal),
            last7Days: points,
            activeIslandID: activeIslandID,
            distanceUnitRaw: settings.distanceUnit.rawValue
        )
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)
        let snapshot = liveSnapshot

        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        statusCard(palette: p)

                        sectionHeader("widgets.guide.section.homeScreen", palette: p)
                        homeScreenLivePreview(snapshot: snapshot, palette: p)

                        sectionHeader("widgets.guide.section.lockScreen", palette: p)
                        lockScreenLivePreview(snapshot: snapshot)

                        sectionHeader("widgets.guide.section.liveActivity", palette: p)
                        liveActivityPreviewCard(palette: p)

                        sectionHeader("widgets.guide.section.setup", palette: p)
                        setupStepsCard(palette: p)
                    }
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                    .padding(16)
                }
            }
            .navigationTitle(Text("widgets.guide.navTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("common.done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(StepperPalette.coral)
                }
            }
            .task {
                await refreshWidgetConfigurations()
            }
        }
    }

    // MARK: - Installed Widgets Status Card

    private func statusCard(palette p: StepperPalette) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(StepperPalette.coral.opacity(colorScheme == .dark ? 0.22 : 0.12))
                    .frame(width: 40, height: 40)
                Image(systemName: "square.grid.2x2.fill")
                    .font(.body.weight(.bold))
                    .foregroundStyle(StepperPalette.coral)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(statusHeadlineKey)
                    .font(.subheadline.weight(.heavy))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)
                Text("widgets.guide.status.subtitle")
                    .font(.caption)
                    .foregroundStyle(p.secondaryText)
            }

            Spacer(minLength: 4)

            Button {
                StepperHaptics.impact(.light)
                Task { await reloadAndRefresh() }
            } label: {
                if isReloadingWidgets {
                    ProgressView()
                        .frame(width: 44, height: 44)
                } else {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(StepperPalette.coral)
                        .frame(width: 44, height: 44)
                        .background(
                            StepperPalette.coral.opacity(colorScheme == .dark ? 0.18 : 0.11),
                            in: Circle()
                        )
                }
            }
            .buttonStyle(.plain)
            .disabled(isReloadingWidgets)
            .accessibilityLabel(Text("widgets.guide.action.refresh"))
        }
        .stepperCard(cornerRadius: 22, padding: 14)
    }

    private var statusHeadlineKey: LocalizedStringKey {
        guard let count = installedWidgetCount else {
            return "widgets.guide.status.checking"
        }
        if count == 0 {
            return "widgets.guide.status.none"
        }
        return "widgets.guide.status.installed \(count)"
    }

    // MARK: - Live Previews

    private func homeScreenLivePreview(snapshot: StepperWidgetSnapshot, palette p: StepperPalette) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .stroke(p.subtleSurface, lineWidth: 9)
                if snapshot.progress > 0 {
                    Circle()
                        .trim(from: 0, to: snapshot.progress)
                        .stroke(
                            LinearGradient(
                                colors: [StepperPalette.coral, StepperPalette.coralGlow],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            style: StrokeStyle(lineWidth: 9, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                }
                VStack(spacing: 1) {
                    Text("\(snapshot.completionPercent)%")
                        .font(.headline.weight(.heavy))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(p.primaryText)
                    Text("STEPPER")
                        .font(.caption2.weight(.heavy))
                        .fontDesign(.rounded)
                        .foregroundStyle(StepperPalette.coral)
                }
            }
            .frame(width: 84, height: 84)

            VStack(alignment: .leading, spacing: 4) {
                Text(snapshot.todaySteps.formatted(.number.grouping(.automatic).locale(locale)))
                    .font(.title2.weight(.heavy))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(p.primaryText)

                Text("widgets.preview.goalPct \(snapshot.completionPercent) \(snapshot.stepGoal.formatted(.number.grouping(.automatic).locale(locale)))")
                    .font(.footnote)
                    .foregroundStyle(p.secondaryText)

                Text("\(LocalizedUnits.distance(meters: snapshot.todayDistanceMeters, unit: settings.distanceUnit, locale: locale)) · \(LocalizedUnits.energy(kcal: snapshot.todayActiveCalories, locale: locale))")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(p.secondaryText)

                if ecosystemSync.workoutTrackerCaloriesToday > 0 || (ecosystemSync.sharedWaterLitersToday ?? 0) > 0 {
                    HStack(spacing: 8) {
                        if ecosystemSync.workoutTrackerCaloriesToday > 0 {
                            Label(
                                LocalizedUnits.energy(kcal: ecosystemSync.workoutTrackerCaloriesToday, locale: locale),
                                systemImage: "dumbbell.fill"
                            )
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(StepperPalette.wayfinderBlue)
                        }
                        if let liters = ecosystemSync.sharedWaterLitersToday, liters > 0 {
                            Label(
                                LocalizedUnits.water(liters: liters, locale: locale),
                                systemImage: "drop.fill"
                            )
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(StepperPalette.emerald)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 0)
        }
        .stepperCard(cornerRadius: 24, padding: 16)
    }

    private func lockScreenLivePreview(snapshot: StepperWidgetSnapshot) -> some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.18), lineWidth: 4.5)
                    .frame(width: 54, height: 54)
                if snapshot.progress > 0 {
                    Circle()
                        .trim(from: 0, to: snapshot.progress)
                        .stroke(StepperPalette.coral, style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .frame(width: 54, height: 54)
                }
                Text(snapshot.compactStepsLabel(locale: locale))
                    .font(.caption2.weight(.heavy))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)
                    .padding(.horizontal, 6)
                    .foregroundStyle(Color("StepperTextPrimary"))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("widgets.preview.dailyGoal")
                    .font(.caption.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(Color("StepperTextSecondary"))
                Text("\(snapshot.todaySteps.formatted(.number.grouping(.automatic).locale(locale))) / \(snapshot.stepGoal.formatted(.number.grouping(.automatic).locale(locale)))")
                    .font(.headline.weight(.heavy))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(Color("StepperTextPrimary"))
            }
            Spacer()
        }
        .padding(16)
        .background(Color("StepperSurface"), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(colorScheme == .dark ? Color("StepperBorder") : Color.clear, lineWidth: 1)
        )
        .environment(\.colorScheme, .dark)
    }

    private func liveActivityPreviewCard(palette p: StepperPalette) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(StepperPalette.coral.opacity(0.22))
                    .frame(width: 38, height: 38)
                Image(systemName: "figure.walk")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(StepperPalette.coral)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("widgets.guide.liveActivity.title")
                    .font(.subheadline.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)
                Text("widgets.guide.liveActivity.subtitle")
                    .font(.caption)
                    .foregroundStyle(p.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stepperCard(cornerRadius: 22, padding: 14)
    }

    // MARK: - Setup Instructions

    private func setupStepsCard(palette p: StepperPalette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            guideRow(
                icon: "apps.iphone",
                accent: StepperPalette.coral,
                titleKey: "widgets.guide.step.home.title",
                detailKey: "widgets.guide.step.home.detail",
                palette: p
            )
            Divider()
            guideRow(
                icon: "lock.iphone",
                accent: StepperPalette.wayfinderBlue,
                titleKey: "widgets.guide.step.lock.title",
                detailKey: "widgets.guide.step.lock.detail",
                palette: p
            )
            Divider()
            guideRow(
                icon: "switch.2",
                accent: StepperPalette.emerald,
                titleKey: "widgets.guide.step.control.title",
                detailKey: "widgets.guide.step.control.detail",
                palette: p
            )
            Divider()
            guideRow(
                icon: "button.vertical.left.press",
                accent: StepperPalette.amber,
                titleKey: "widgets.guide.step.actionButton.title",
                detailKey: "widgets.guide.step.actionButton.detail",
                palette: p
            )
        }
        .stepperCard(cornerRadius: 24, padding: 16)
    }

    private func guideRow(
        icon: String,
        accent: Color,
        titleKey: LocalizedStringKey,
        detailKey: LocalizedStringKey,
        palette p: StepperPalette
    ) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(accent)
                .frame(width: 30, height: 30)
                .background(accent.opacity(colorScheme == .dark ? 0.18 : 0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(titleKey)
                    .font(.subheadline.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)
                Text(detailKey)
                    .font(.footnote)
                    .foregroundStyle(p.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func sectionHeader(_ key: LocalizedStringKey, palette p: StepperPalette) -> some View {
        Text(key)
            .font(.caption.weight(.heavy))
            .fontDesign(.rounded)
            .foregroundStyle(p.secondaryText)
    }

    // MARK: - WidgetCenter Queries

    private func refreshWidgetConfigurations() async {
        let count: Int = await withCheckedContinuation { continuation in
            WidgetCenter.shared.getCurrentConfigurations { result in
                switch result {
                case .success(let infos):
                    continuation.resume(returning: infos.count)
                case .failure:
                    continuation.resume(returning: 0)
                }
            }
        }
        installedWidgetCount = count
    }

    private func reloadAndRefresh() async {
        isReloadingWidgets = true
        defer { isReloadingWidgets = false }
        WidgetCenter.shared.reloadAllTimelines()
        await refreshWidgetConfigurations()
    }
}
