//
//  WorkoutRecoverySheet.swift
//  Stepper
//
//  Presented on cold launch if a checkpointed `isInProgress == true` WorkoutSession
//  was interrupted by a crash or OS termination. Lets the user cleanly resume or discard it.
//

import SwiftUI

struct WorkoutRecoverySheet: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(SettingsStore.self) private var settings

    let session: WorkoutSession
    let onResume: () -> Void
    let onDiscard: () -> Void

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()

                VStack(spacing: 20) {
                    ZStack {
                        Circle()
                            .fill(StepperPalette.coral.opacity(0.15))
                            .frame(width: 76, height: 76)
                        Image(systemName: session.activityType.icon)
                            .font(.system(size: 34, weight: .bold))
                            .foregroundStyle(StepperPalette.coral)
                    }
                    .padding(.top, 12)

                    VStack(spacing: 6) {
                        Text("Незавершённая тренировка")
                            .font(.system(size: 22, weight: .heavy, design: .rounded))
                            .foregroundStyle(p.primaryText)
                            .multilineTextAlignment(.center)
                        Text("Приложение закрылось во время записи. Продолжить маршрут с последней сохранённой точки?")
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(p.secondaryText)
                            .multilineTextAlignment(.center)
                    }

                    HStack(spacing: 12) {
                        statTile(
                            title: "Дистанция",
                            value: "\(settings.distanceUnit.format(meters: session.distanceMeters)) \(settings.distanceUnit.symbol)",
                            palette: p
                        )
                        statTile(
                            title: "Время",
                            value: formatDuration(session.elapsedSeconds),
                            palette: p
                        )
                        statTile(
                            title: "Начало",
                            value: session.startedAt.formatted(date: .omitted, time: .shortened),
                            palette: p
                        )
                    }
                    .stepperCard(cornerRadius: 20, padding: 14)

                    Spacer(minLength: 8)

                    VStack(spacing: 10) {
                        Button {
                            StepperHaptics.impact(.medium)
                            onResume()
                        } label: {
                            Text("Восстановить и продолжить")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 15)
                                .background(StepperPalette.coral, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }

                        Button(role: .destructive) {
                            StepperHaptics.impact(.light)
                            onDiscard()
                        } label: {
                            Text("Удалить черновик")
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                    .padding(.bottom, 12)
                }
                .padding(.horizontal, 20)
            }
            .navigationTitle("Восстановление")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func statTile(title: String, value: String, palette p: StepperPalette) -> some View {
        VStack(spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(p.secondaryText)
            Text(value)
                .font(.system(size: 15, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(p.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = Int(max(0, seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}
