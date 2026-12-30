//
//  PersonalHubView.swift
//  Stepper
//
//  Honest personal records, goal progress, and saved GPS routes backed
//  strictly by real SwiftData `WorkoutSession`s and Apple Health data.
//  Zero mock clubs, zero fabricated quests, zero random numbers.
//

import SwiftData
import SwiftUI

struct PersonalHubView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(HealthKitManager.self) private var health
    @Environment(SettingsStore.self) private var settings
    @Environment(UserProfileStore.self) private var userProfile
    @Environment(PedometerService.self) private var pedometer

    @Query(
        filter: #Predicate<WorkoutSession> { !$0.isInProgress },
        sort: \WorkoutSession.startedAt,
        order: .reverse
    ) private var sessions: [WorkoutSession]

    private var stepsToday: Int {
        max(Int((health.todaySteps ?? 0).rounded()), pedometer.liveTodaySteps)
    }

    private var goalInt: Int {
        max(1_000, Int(userProfile.dailyStepGoal.rounded()))
    }

    private var bestDaySteps: Int {
        let historyMax = Int((health.recentDailySteps.values.max() ?? 0).rounded())
        return max(historyMax, stepsToday)
    }

    private var longestWorkoutMeters: Double {
        sessions.map(\.distanceMeters).max() ?? 0
    }

    private var totalDistanceMeters: Double {
        let sessionsSum = sessions.reduce(0.0) { $0 + $1.distanceMeters }
        return max(health.lifetimeDistanceMeters, sessionsSum)
    }

    private var currentStreakDays: Int {
        health.currentStreakDays(goal: userProfile.dailyStepGoal)
    }

    private var bestStreakDays: Int {
        let cal = Calendar.current
        let goal = userProfile.dailyStepGoal
        let sortedDays = health.recentDailySteps.keys.sorted()
        var best = currentStreakDays
        var run = 0
        var prevDay: Date?

        for day in sortedDays {
            let steps = health.recentDailySteps[day] ?? 0
            if steps >= goal {
                if let prev = prevDay, let expected = cal.date(byAdding: .day, value: 1, to: prev), expected == day {
                    run += 1
                } else {
                    run = 1
                }
                best = max(best, run)
            } else {
                run = 0
            }
            prevDay = day
        }
        return best
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)
        let columns = horizontalSizeClass == .regular
            ? [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
            : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        // Daily Goal Progress Card
                        goalProgressCard(palette: p)

                        // Personal Records Section
                        VStack(alignment: .leading, spacing: 12) {
                            Text("hub.records.title")
                                .font(.title3.weight(.heavy))
                                .fontDesign(.rounded)
                                .foregroundStyle(p.primaryText)

                            LazyVGrid(columns: columns, spacing: 12) {
                                recordCard(
                                    symbol: "shoeprints.fill",
                                    accent: StepperPalette.coral,
                                    titleKey: "hub.records.bestDay",
                                    value: bestDaySteps > 0 ? bestDaySteps.formatted(.number.grouping(.automatic).locale(locale)) : "—",
                                    palette: p
                                )
                                recordCard(
                                    symbol: "map.fill",
                                    accent: StepperPalette.wayfinderBlue,
                                    titleKey: "hub.records.longestRoute",
                                    value: longestWorkoutMeters > 0
                                        ? LocalizedUnits.distance(meters: longestWorkoutMeters, unit: settings.distanceUnit, locale: locale)
                                        : "—",
                                    palette: p
                                )
                                recordCard(
                                    symbol: "flame.fill",
                                    accent: StepperPalette.amber,
                                    titleKey: "hub.records.bestStreak",
                                    value: LocalizedUnits.shortDays(bestStreakDays, locale: locale),
                                    palette: p
                                )
                                recordCard(
                                    symbol: "globe.europe.africa.fill",
                                    accent: StepperPalette.emerald,
                                    titleKey: "hub.records.totalDistance",
                                    value: LocalizedUnits.distance(meters: totalDistanceMeters, unit: settings.distanceUnit, locale: locale),
                                    palette: p
                                )
                            }
                        }

                        // Saved GPS Routes Section
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("hub.routes.title")
                                    .font(.title3.weight(.heavy))
                                    .fontDesign(.rounded)
                                    .foregroundStyle(p.primaryText)
                                Spacer()
                                Text("\(sessions.count)")
                                    .font(.subheadline.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(p.secondaryText)
                            }

                            if sessions.isEmpty {
                                VStack(spacing: 10) {
                                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                                        .font(.largeTitle)
                                        .foregroundStyle(StepperPalette.coral)
                                    Text("hub.routes.empty.title")
                                        .font(.headline.weight(.bold))
                                        .fontDesign(.rounded)
                                        .foregroundStyle(p.primaryText)
                                    Text("hub.routes.empty.subtitle")
                                        .font(.footnote)
                                        .foregroundStyle(p.secondaryText)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .stepperCard(cornerRadius: 22, padding: 24)
                            } else {
                                LazyVStack(spacing: 10) {
                                    ForEach(sessions) { session in
                                        NavigationLink(value: session.id) {
                                            WorkoutRow(session: session)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: 920)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                }
            }
            .navigationTitle(Text("hub.title"))
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: UUID.self) { id in
                if let session = sessions.first(where: { $0.id == id }) {
                    WorkoutDetailView(session: session)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("common.done") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(StepperPalette.coral)
                }
            }
        }
    }

    private func goalProgressCard(palette p: StepperPalette) -> some View {
        let progress = min(1.0, Double(stepsToday) / Double(goalInt))
        let pct = Int((progress * 100).rounded())

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("hub.goal.title")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(p.secondaryText)
                    Text("\(stepsToday.formatted(.number.grouping(.automatic).locale(locale))) / \(goalInt.formatted(.number.grouping(.automatic).locale(locale)))")
                        .font(.title2.weight(.heavy))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(p.primaryText)
                }
                Spacer()
                Text("\(pct)%")
                    .font(.headline.weight(.heavy))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(progress >= 1.0 ? StepperPalette.emerald : StepperPalette.coral)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        (progress >= 1.0 ? StepperPalette.emerald : StepperPalette.coral)
                            .opacity(StepperPalette.pillTintOpacity(for: colorScheme)),
                        in: Capsule()
                    )
            }

            ProgressView(value: progress)
                .progressViewStyle(.linear)
                .tint(progress >= 1.0 ? StepperPalette.emerald : StepperPalette.coral)
                .scaleEffect(x: 1.0, y: 1.75, anchor: .center)
                .padding(.vertical, 3)
                .accessibilityLabel(Text("hub.goal.title"))
                .accessibilityValue("\(pct)%")
        }
        .stepperCard(cornerRadius: 24, padding: 16)
    }

    private func recordCard(
        symbol: String,
        accent: Color,
        titleKey: LocalizedStringKey,
        value: String,
        palette p: StepperPalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(accent)
                .frame(width: 36, height: 36)
                .background(accent.opacity(colorScheme == .dark ? 0.18 : 0.11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.title3.weight(.heavy))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .foregroundStyle(p.primaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(titleKey)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(p.secondaryText)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .stepperCard(cornerRadius: 20, padding: 14)
    }
}
