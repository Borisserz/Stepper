//
//  ConnectedEcosystemCard.swift
//  Stepper
//
//  Daylight/OLED card displaying strictly READ-ONLY telemetry from sibling
//  ecosystem apps (`WorkoutTracker` gym calories, streak, and shared water L)
//  plus quick-launch actions for installed sister apps. Zero fake numbers.
//

import SwiftUI

struct ConnectedEcosystemCard: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @Environment(EcosystemSyncManager.self) private var ecosystemSync

    private var gymCalories: Int {
        ecosystemSync.workoutTrackerCaloriesToday
    }

    private var waterLiters: Double? {
        guard let liters = ecosystemSync.sharedWaterLitersToday, liters > 0 else { return nil }
        return liters
    }

    private var gymStreak: Int? {
        guard let streak = ecosystemSync.workoutTrackerWidgetSummary?.streak, streak > 0 else { return nil }
        return streak
    }

    private var hasAnyLiveMetric: Bool {
        gymCalories > 0 || waterLiters != nil || gymStreak != nil
    }

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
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
                        .fixedSize(horizontal: false, vertical: true)
                    Text("ecosystem.card.subtitle")
                        .font(.caption)
                        .foregroundStyle(p.secondaryText)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                if hasAnyLiveMetric {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(StepperPalette.emerald)
                            .frame(width: 6, height: 6)
                        Text("ecosystem.status.synced")
                            .font(.caption2.weight(.bold))
                            .fontDesign(.rounded)
                            .foregroundStyle(StepperPalette.emerald)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        StepperPalette.emerald.opacity(colorScheme == .dark ? 0.18 : 0.12),
                        in: Capsule()
                    )
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityElement(children: .combine)
                }
            }

            if hasAnyLiveMetric {
                if dynamicTypeSize.isAccessibilitySize {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 120), spacing: 8)],
                        spacing: 8
                    ) {
                        ecosystemMetricTiles(palette: p)
                    }
                } else {
                    HStack(spacing: 8) {
                        ecosystemMetricTiles(palette: p)
                    }
                }
            } else {
                Text("ecosystem.card.emptyState")
                    .font(.footnote)
                    .foregroundStyle(p.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            VStack(spacing: 8) {
                ForEach(SisterAppsCatalog.all) { app in
                    sisterAppRow(app, palette: p)
                }
            }
        }
        .stepperCard(cornerRadius: 24, padding: 16)
    }

    @ViewBuilder
    private func ecosystemMetricTiles(palette p: StepperPalette) -> some View {
        if gymCalories > 0 {
            ecosystemMetricTile(
                icon: "dumbbell.fill",
                accent: StepperPalette.wayfinderBlue,
                labelKey: "ecosystem.metric.gymKcal",
                value: LocalizedUnits.energy(kcal: gymCalories, locale: locale),
                palette: p
            )
        }

        if let waterLiters {
            ecosystemMetricTile(
                icon: "drop.fill",
                accent: StepperPalette.emerald,
                labelKey: "ecosystem.metric.water",
                value: LocalizedUnits.water(liters: waterLiters, locale: locale),
                palette: p
            )
        }

        if let gymStreak {
            ecosystemMetricTile(
                icon: "flame.fill",
                accent: StepperPalette.coral,
                labelKey: "ecosystem.metric.gymStreak",
                value: LocalizedUnits.shortDays(gymStreak, locale: locale),
                palette: p
            )
        }
    }

    private func hasLiveData(for app: SisterAppInfo) -> Bool {
        switch app.id {
        case SisterAppsCatalog.workoutTracker.id:
            return gymCalories > 0 || gymStreak != nil
        case SisterAppsCatalog.foodTracker.id:
            return waterLiters != nil
        default:
            return false
        }
    }

    private func ecosystemMetricTile(
        icon: String,
        accent: Color,
        labelKey: LocalizedStringKey,
        value: String,
        palette p: StepperPalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(accent)
                Text(labelKey)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(p.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Text(value)
                .font(.subheadline.weight(.heavy))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(p.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func sisterAppRow(_ app: SisterAppInfo, palette p: StepperPalette) -> some View {
        let installed = SisterAppsCatalog.isInstalled(app)

        return HStack(spacing: 10) {
            Image(systemName: app.iconName)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(app.accentColor)
                .frame(width: 32, height: 32)
                .background(app.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(app.name)
                        .font(.footnote.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(p.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    if hasLiveData(for: app) {
                        Circle()
                            .fill(app.accentColor)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                    }
                }
                Text(app.subtitleKey)
                    .font(.caption)
                    .foregroundStyle(p.secondaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            if installed {
                Button {
                    StepperHaptics.impact(.light)
                    SisterAppsCatalog.open(app)
                } label: {
                    Text("ecosystem.action.open")
                        .font(.caption.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(StepperPalette.coral)
                        .lineLimit(1)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(
                            StepperPalette.coral.opacity(StepperPalette.pillTintOpacity(for: colorScheme)),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
            } else {
                Button {
                    StepperHaptics.impact(.light)
                    SisterAppsCatalog.open(app)
                } label: {
                    HStack(spacing: 4) {
                        Text("ecosystem.action.getApp")
                            .lineLimit(1)
                        Image(systemName: "arrow.up.right")
                            .font(.caption2.weight(.bold))
                    }
                    .font(.caption.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(p.subtleSurface, in: Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(p.subtleSurface.opacity(colorScheme == .dark ? 0.75 : 0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
