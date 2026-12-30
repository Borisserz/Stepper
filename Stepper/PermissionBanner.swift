//
//  PermissionBanner.swift
//  Stepper
//
//  Daylight/OLED Kinetic Coral permission banner for HealthKit & CoreLocation
//  denied or undetermined states. Opens iOS Settings when denied.
//

import SwiftUI

struct PermissionBanner: View {
    enum Kind {
        case healthDenied
        case healthNotAsked
        case locationDenied
        case locationNotAsked

        var iconName: String {
            switch self {
            case .healthDenied, .healthNotAsked: return "heart.text.square.fill"
            case .locationDenied, .locationNotAsked: return "location.slash.fill"
            }
        }

        var titleKey: LocalizedStringKey {
            switch self {
            case .healthDenied: return "permission.health.denied.title"
            case .healthNotAsked: return "permission.health.notAsked.title"
            case .locationDenied: return "permission.location.denied.title"
            case .locationNotAsked: return "permission.location.notAsked.title"
            }
        }

        var subtitleKey: LocalizedStringKey {
            switch self {
            case .healthDenied: return "permission.health.denied.subtitle"
            case .healthNotAsked: return "permission.health.notAsked.subtitle"
            case .locationDenied: return "permission.location.denied.subtitle"
            case .locationNotAsked: return "permission.location.notAsked.subtitle"
            }
        }

        var ctaKey: LocalizedStringKey {
            switch self {
            case .healthDenied, .locationDenied:
                return "permission.cta.openSettings"
            case .healthNotAsked, .locationNotAsked:
                return "permission.cta.allow"
            }
        }

        var accent: Color {
            switch self {
            case .healthDenied, .healthNotAsked: return StepperPalette.coral
            case .locationDenied, .locationNotAsked: return StepperPalette.wayfinderBlue
            }
        }

        var fillAccent: Color {
            switch self {
            case .healthDenied, .healthNotAsked: return StepperPalette.coralFill
            case .locationDenied, .locationNotAsked: return StepperPalette.wayfinderBlueFill
            }
        }
    }

    @Environment(\.colorScheme) private var colorScheme

    let kind: Kind
    let onAction: () -> Void

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                bannerHeader(palette: p)
                Spacer(minLength: 8)
                actionButton(fullWidth: false)
            }

            VStack(alignment: .leading, spacing: 12) {
                bannerHeader(palette: p)
                actionButton(fullWidth: true)
            }
        }
        .stepperCard(cornerRadius: 20, padding: 14)
    }

    private func bannerHeader(palette p: StepperPalette) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(kind.accent.opacity(colorScheme == .dark ? 0.20 : 0.12))
                    .frame(width: 44, height: 44)
                Image(systemName: kind.iconName)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(kind.accent)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(kind.titleKey)
                    .font(.subheadline.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(p.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(kind.subtitleKey)
                    .font(.footnote)
                    .foregroundStyle(p.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func actionButton(fullWidth: Bool) -> some View {
        Button {
            StepperHaptics.impact(.light)
            onAction()
        } label: {
            Text(kind.ctaKey)
                .font(.footnote.weight(.bold))
                .fontDesign(.rounded)
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .frame(minHeight: 44)
                .background(kind.fillAccent, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Opens iOS Settings → Stepper entry when permission was denied and cannot be re-prompted.
@MainActor
func openAppSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
    UIApplication.shared.open(url)
}
