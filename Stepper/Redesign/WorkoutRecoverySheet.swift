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
    @Environment(\.locale) private var locale
    @Environment(SettingsStore.self) private var settings

    let session: WorkoutSession
    let onResume: () -> Void
    let onDiscard: () -> Void

    @State private var showDiscardConfirm: Bool = false

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        NavigationStack {
            ZStack {
                p.canvas.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 20) {
                        ZStack {
                            Circle()
                                .fill(StepperPalette.coral.opacity(0.15))
                                .frame(width: 76, height: 76)
                            Image(systemName: session.activityType.icon)
                                .font(.largeTitle.weight(.bold))
                                .foregroundStyle(StepperPalette.coral)
                        }
                        .padding(.top, 12)
                        .accessibilityHidden(true)

                        VStack(spacing: 6) {
                            Text("recovery.title")
                                .font(.title2.weight(.heavy))
                                .fontDesign(.rounded)
                                .foregroundStyle(p.primaryText)
                                .multilineTextAlignment(.center)
                            Text("recovery.message")
                                .font(.subheadline)
                                .foregroundStyle(p.secondaryText)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        HStack(spacing: 12) {
                            statTile(
                                titleKey: "metric.distance",
                                value: LocalizedUnits.distance(
                                    meters: session.distanceMeters,
                                    unit: settings.distanceUnit,
                                    locale: locale
                                ),
                                palette: p
                            )
                            statTile(
                                titleKey: "metric.time",
                                value: formatDuration(session.elapsedSeconds),
                                palette: p
                            )
                            statTile(
                                titleKey: "recovery.started",
                                value: session.startedAt.formatted(
                                    Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
                                ),
                                palette: p
                            )
                        }
                        .stepperCard(cornerRadius: 20, padding: 14)

                        VStack(spacing: 10) {
                            Button {
                                StepperHaptics.impact(.medium)
                                onResume()
                            } label: {
                                Text("recovery.resume")
                                    .font(.headline.weight(.bold))
                                    .fontDesign(.rounded)
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(minHeight: 52)
                                    .background(StepperPalette.coralFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(.plain)

                            Button(role: .destructive) {
                                StepperHaptics.impact(.light)
                                showDiscardConfirm = true
                            } label: {
                                Text("recovery.discard")
                                    .font(.subheadline.weight(.semibold))
                                    .fontDesign(.rounded)
                                    .foregroundStyle(Color("StepperDestructive"))
                                    .frame(maxWidth: .infinity)
                                    .frame(minHeight: 48)
                                    .background(
                                        Color("StepperDestructive").opacity(colorScheme == .dark ? 0.14 : 0.07),
                                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 4)
                        .padding(.bottom, 16)
                    }
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20)
                }
            }
            .navigationTitle(Text("recovery.navTitle"))
            .navigationBarTitleDisplayMode(.inline)
            .alert(Text("recovery.discard.confirm.title"), isPresented: $showDiscardConfirm) {
                Button("common.cancel", role: .cancel) { }
                Button("recovery.discard.confirm.action", role: .destructive) {
                    onDiscard()
                }
            } message: {
                Text("recovery.discard.confirm.message")
            }
        }
        .presentationDetents([.fraction(0.68), .large])
        .presentationDragIndicator(.visible)
    }

    private func statTile(titleKey: LocalizedStringKey, value: String, palette p: StepperPalette) -> some View {
        VStack(spacing: 4) {
            Text(titleKey)
                .font(.caption.weight(.semibold))
                .fontDesign(.rounded)
                .foregroundStyle(p.secondaryText)
            Text(value)
                .font(.subheadline.weight(.heavy))
                .fontDesign(.rounded)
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
