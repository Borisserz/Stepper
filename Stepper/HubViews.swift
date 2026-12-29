//
//  HubViews.swift
//  Stepper
//
//  Transitional hub view using real SwiftData workouts.
//  Will be replaced by PersonalHubView in Wave B1.
//

import MapKit
import SwiftData
import SwiftUI

struct RoutesAndChallengesHub: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(HealthKitManager.self) private var health
    @Environment(SettingsStore.self) private var settings
    @Query(
        filter: #Predicate<WorkoutSession> { !$0.isInProgress },
        sort: \WorkoutSession.startedAt,
        order: .reverse
    ) private var sessions: [WorkoutSession]

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 16) {
                        HStack(spacing: 12) {
                            summaryTile(
                                title: "Тренировки",
                                value: "\(sessions.count)",
                                palette: p
                            )
                            summaryTile(
                                title: "Дистанция",
                                value: "\(settings.distanceUnit.format(meters: sessions.reduce(0) { $0 + $1.distanceMeters })) \(settings.distanceUnit.symbol)",
                                palette: p
                            )
                            summaryTile(
                                title: "Шаги сегодня",
                                value: "\(Int((health.todaySteps ?? 0).rounded()))",
                                palette: p
                            )
                        }

                        if sessions.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: "figure.walk.motion")
                                    .font(.system(size: 40))
                                    .foregroundStyle(StepperPalette.coral)
                                Text("Пока нет сохранённых маршрутов")
                                    .font(.headline)
                                    .foregroundStyle(p.primaryText)
                                Text("Запиши первую GPS-прогулку во вкладке «Прогулка», чтобы она появилась здесь.")
                                    .font(.subheadline)
                                    .foregroundStyle(p.secondaryText)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .stepperCard(cornerRadius: 22, padding: 20)
                        } else {
                            VStack(spacing: 10) {
                                ForEach(sessions) { session in
                                    NavigationLink {
                                        WorkoutDetailView(session: session)
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: session.activityType.icon)
                                                .font(.title3.bold())
                                                .foregroundStyle(StepperPalette.coral)
                                                .frame(width: 40, height: 40)
                                                .background(StepperPalette.coral.opacity(0.14), in: Circle())
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(session.title)
                                                    .font(.subheadline.bold())
                                                    .foregroundStyle(p.primaryText)
                                                    .lineLimit(1)
                                                Text("\(settings.distanceUnit.format(meters: session.distanceMeters)) \(settings.distanceUnit.symbol) · \(Int(session.caloriesKcal.rounded())) ккал")
                                                    .font(.caption)
                                                    .foregroundStyle(p.secondaryText)
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.caption.bold())
                                                .foregroundStyle(p.secondaryText)
                                        }
                                        .stepperCard(cornerRadius: 18, padding: 12)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Маршруты и рекорды")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .foregroundStyle(StepperPalette.coral)
                }
            }
        }
    }

    private func summaryTile(title: String, value: String, palette p: StepperPalette) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.caption2.bold())
                .foregroundStyle(p.secondaryText)
            Text(value)
                .font(.headline.monospacedDigit())
                .foregroundStyle(p.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .stepperCard(cornerRadius: 18, padding: 12)
    }
}
