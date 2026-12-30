//
//  OnboardingMetricsView.swift
//  Stepper
//
//  Unified Daylight/OLED Kinetic Coral metrics & activity onboarding.
//  Uses SF Symbols (no emoji cards), saves directly to `UserProfileStore`,
//  and transitions immediately with zero fake calibration delays.
//

import SwiftData
import SwiftUI

enum UserActivityLevel: String, CaseIterable, Identifiable {
    case none = "Не выбрано"
    case office = "Офисный режим"
    case light = "Легкая активность"
    case active = "Активный"
    case beast = "Кибер-Атлет"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .none: return "questionmark.circle"
        case .office: return "desktopcomputer"
        case .light: return "figure.walk"
        case .active: return "figure.run"
        case .beast: return "flame.fill"
        }
    }

    var localizedTitleKey: LocalizedStringKey {
        switch self {
        case .none: return "activityLevel.none.title"
        case .office: return "activityLevel.office.title"
        case .light: return "activityLevel.light.title"
        case .active: return "activityLevel.active.title"
        case .beast: return "activityLevel.athlete.title"
        }
    }

    var localizedDescriptionKey: LocalizedStringKey {
        switch self {
        case .none: return "activityLevel.none.desc"
        case .office: return "activityLevel.office.desc"
        case .light: return "activityLevel.light.desc"
        case .active: return "activityLevel.active.desc"
        case .beast: return "activityLevel.athlete.desc"
        }
    }

    var suggestedDailyGoal: Double {
        switch self {
        case .none, .office: return 6_000
        case .light: return 8_000
        case .active: return 10_000
        case .beast: return 12_000
        }
    }
}

struct UserMetrics {
    var age: Int = 25
    var height: Int = 175
    var weight: Int = 75
    var activityLevel: UserActivityLevel = .none
}

struct OnboardingMetricsView: View {
    var onComplete: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(UserProfileStore.self) private var userProfile
    @Environment(EcosystemSyncManager.self) private var ecosystemSync
    @Environment(SettingsStore.self) private var settings
    @Environment(HealthKitManager.self) private var health
    @Environment(PedometerService.self) private var pedometer

    enum Step {
        case metrics
        case activity
    }

    @State private var step: Step = .metrics
    @State private var metrics = UserMetrics()

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        ZStack {
            p.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                // Step indicator
                HStack(spacing: 8) {
                    Capsule()
                        .fill(StepperPalette.coral)
                        .frame(height: 5)
                    Capsule()
                        .fill(step == .activity ? StepperPalette.coral : p.subtleSurface)
                        .frame(height: 5)
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("onboarding.step.accessibility \(step == .metrics ? 1 : 2) \(2)"))

                Group {
                    switch step {
                    case .metrics:
                        MetricsInputStepView(metrics: $metrics) {
                            navigate(to: .activity)
                        }
                        .transition(stepTransition)

                    case .activity:
                        ActivityLevelStepView(
                            metrics: $metrics,
                            onBack: { navigate(to: .metrics) },
                            onFinish: {
                                userProfile.apply(metrics: metrics)
                                if metrics.activityLevel != .none {
                                    userProfile.dailyStepGoal = metrics.activityLevel.suggestedDailyGoal
                                }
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
                                StepperHaptics.notification(.success)
                                onComplete()
                            }
                        )
                        .transition(stepTransition)
                    }
                }
            }
            .frame(maxWidth: 480)
            .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.84), value: step)
        }
        .onAppear {
            #if DEBUG
            if AppRouter.debugLaunchRoute == .metrics2 {
                step = .activity
            }
            #endif
            metrics = UserMetrics(
                age: userProfile.age,
                height: userProfile.heightCm,
                weight: Int(userProfile.weightKg.rounded()),
                activityLevel: userProfile.activityLevel
            )
        }
    }

    private var stepTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .move(edge: .leading).combined(with: .opacity)
        )
    }

    private func navigate(to nextStep: Step) {
        StepperHaptics.impact(.light)
        step = nextStep
    }
}

// MARK: - Step 1: Physical Parameters

private struct MetricsInputStepView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Binding var metrics: UserMetrics
    let onNext: () -> Void

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        VStack(spacing: 0) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("onboarding.metrics.title")
                            .font(.largeTitle.weight(.heavy))
                            .fontDesign(.rounded)
                            .foregroundStyle(p.primaryText)

                        Text("onboarding.metrics.subtitle")
                            .font(.subheadline)
                            .foregroundStyle(p.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 20)

                    HStack(spacing: 4) {
                        MetricWheelColumn(
                            headerText: "\(LocalizedUnits.localized("onboarding.metrics.age", locale: locale, defaultValue: "Age")), \(LocalizedUnits.yearsSymbol(locale: locale))",
                            range: 14...100,
                            selection: $metrics.age
                        )
                        MetricWheelColumn(
                            headerText: "\(LocalizedUnits.localized("onboarding.metrics.height", locale: locale, defaultValue: "Height")), \(LocalizedUnits.lengthSymbol(locale: locale))",
                            range: 120...230,
                            selection: $metrics.height
                        )
                        MetricWheelColumn(
                            headerText: "\(LocalizedUnits.localized("onboarding.metrics.weight", locale: locale, defaultValue: "Weight")), \(LocalizedUnits.weightSymbol(locale: locale))",
                            range: 30...250,
                            selection: $metrics.weight
                        )
                    }
                    .frame(height: 224)
                    .stepperCard(cornerRadius: 24, padding: 10)

                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "figure.walk.circle.fill")
                            .font(.title3)
                            .foregroundStyle(StepperPalette.coral)
                            .accessibilityHidden(true)

                        Text("onboarding.metrics.note")
                            .font(.footnote)
                            .foregroundStyle(p.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .stepperCard(cornerRadius: 18, padding: 14)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }

            Button {
                onNext()
            } label: {
                Text("onboarding.metrics.continue")
                    .font(.headline.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 52)
                    .background(StepperPalette.coralFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
    }
}

private struct MetricWheelColumn: View {
    @Environment(\.colorScheme) private var colorScheme
    let headerText: String
    let range: ClosedRange<Int>
    @Binding var selection: Int

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        VStack(spacing: 2) {
            Text(headerText)
                .font(.caption.weight(.bold))
                .fontDesign(.rounded)
                .foregroundStyle(p.secondaryText)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.8)

            Picker(headerText, selection: $selection) {
                ForEach(range, id: \.self) { value in
                    Text("\(value)")
                        .monospacedDigit()
                        .font(.body.weight(.semibold))
                        .fontDesign(.rounded)
                        .tag(value)
                }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            .accessibilityLabel(Text(headerText))
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Step 2: Activity Level

private struct ActivityLevelStepView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var metrics: UserMetrics
    let onBack: () -> Void
    let onFinish: () -> Void

    private let levels: [UserActivityLevel] = [.office, .light, .active, .beast]

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("onboarding.activity.title")
                    .font(.largeTitle.weight(.heavy))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)

                Text("onboarding.activity.subtitle")
                    .font(.subheadline)
                    .foregroundStyle(p.secondaryText)
            }
            .padding(.top, 20)

            ScrollView(showsIndicators: false) {
                VStack(spacing: 12) {
                    ForEach(levels) { level in
                        let isSelected = metrics.activityLevel == level
                        Button {
                            StepperHaptics.selection()
                            if reduceMotion {
                                metrics.activityLevel = level
                            } else {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                    metrics.activityLevel = level
                                }
                            }
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: level.symbolName)
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(isSelected ? .white : StepperPalette.coral)
                                    .frame(width: 46, height: 46)
                                    .background(
                                        isSelected
                                            ? StepperPalette.coralFill
                                            : StepperPalette.coral.opacity(colorScheme == .dark ? 0.16 : 0.10),
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    )
                                    .accessibilityHidden(true)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text(level.localizedTitleKey)
                                        .font(.headline.weight(.bold))
                                        .fontDesign(.rounded)
                                        .foregroundStyle(p.primaryText)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(level.localizedDescriptionKey)
                                        .font(.footnote)
                                        .foregroundStyle(p.secondaryText)
                                        .fixedSize(horizontal: false, vertical: true)
                                    let goalLabel = LocalizedUnits.compactStepGoal(level.suggestedDailyGoal, locale: locale)
                                    Text("onboarding.activity.goalBadge \(goalLabel)")
                                        .font(.caption.weight(.bold))
                                        .fontDesign(.rounded)
                                        .monospacedDigit()
                                        .foregroundStyle(StepperPalette.coral)
                                        .lineLimit(1)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 3)
                                        .background(
                                            StepperPalette.coral.opacity(StepperPalette.pillTintOpacity(for: colorScheme)),
                                            in: Capsule()
                                        )
                                        .padding(.top, 2)
                                }

                                Spacer(minLength: 4)

                                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(isSelected ? StepperPalette.coral : p.secondaryText.opacity(0.4))
                            }
                            .frame(minHeight: 56)
                            .padding(14)
                            .background(p.cardSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                    .strokeBorder(
                                        isSelected ? StepperPalette.coral : p.cardBorder,
                                        lineWidth: isSelected ? 2 : 1
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            }

            HStack(spacing: 12) {
                Button {
                    onBack()
                } label: {
                    Text("common.back")
                        .font(.headline.weight(.semibold))
                        .fontDesign(.rounded)
                        .foregroundStyle(p.primaryText)
                        .frame(minWidth: 92, minHeight: 52)
                        .padding(.horizontal, 14)
                        .background(p.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(p.cardBorder, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    onFinish()
                } label: {
                    let isDisabled = metrics.activityLevel == .none
                    Text("onboarding.activity.start")
                        .font(.headline.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(isDisabled ? p.secondaryText : .white)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 52)
                        .background(
                            isDisabled
                                ? p.subtleSurface
                                : StepperPalette.coralFill,
                            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
                .disabled(metrics.activityLevel == .none)
            }
            .padding(.bottom, 24)
        }
        .padding(.horizontal, 24)
    }
}
