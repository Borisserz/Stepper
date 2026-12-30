//
//  OnboardingAuthView.swift
//  Stepper
//
//  Unified Daylight/OLED Kinetic Coral sign-in screen.
//  Supports Sign in with Apple + Local Guest mode, with tappable Privacy Policy
//  and Terms of Service sheets.
//

import AuthenticationServices
import SwiftUI

struct OnboardingAuthView: View {
    var onComplete: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(AccountManager.self) private var account

    @State private var showGuestSheet = false
    @State private var legalSheet: LegalSheetKind?

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        ZStack {
            p.canvas.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    Spacer(minLength: horizontalSizeClass == .regular ? 48 : 24)

                    // Brand emblem
                    ZStack {
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .fill(StepperPalette.coral.opacity(colorScheme == .dark ? 0.20 : 0.12))
                            .frame(width: 72, height: 72)
                        Image(systemName: "figure.walk.motion")
                            .font(.largeTitle.weight(.bold))
                            .foregroundStyle(StepperPalette.coral)
                    }
                    .accessibilityHidden(true)

                    // Hero copy
                    VStack(alignment: .leading, spacing: 10) {
                        Text("onboarding.auth.title")
                            .font(.largeTitle.weight(.heavy))
                            .fontDesign(.rounded)
                            .foregroundStyle(p.primaryText)

                        Text("onboarding.auth.subtitle")
                            .font(.body)
                            .foregroundStyle(p.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // Key capabilities (honest, concrete facts)
                    VStack(alignment: .leading, spacing: 12) {
                        featureRow(
                            symbol: "heart.fill",
                            color: StepperPalette.coral,
                            textKey: "onboarding.auth.feature.health",
                            palette: p
                        )
                        featureRow(
                            symbol: "map.fill",
                            color: StepperPalette.wayfinderBlue,
                            textKey: "onboarding.auth.feature.gps",
                            palette: p
                        )
                        featureRow(
                            symbol: "icloud.fill",
                            color: StepperPalette.emerald,
                            textKey: "onboarding.auth.feature.sync",
                            palette: p
                        )
                    }
                    .stepperCard(cornerRadius: 24, padding: 18)

                    if let error = account.lastError, !error.isEmpty {
                        HStack(alignment: .center, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                                .accessibilityHidden(true)
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(p.primaryText)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            Button {
                                account.lastError = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(p.secondaryText)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("common.close"))
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, 4)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    // Actions: Sign in with Apple + Guest
                    VStack(spacing: 12) {
                        SignInWithAppleButton(.signIn) { request in
                            account.configureAppleRequest(request)
                        } onCompletion: { result in
                            Task {
                                await account.handleAppleResult(result)
                                if account.isSignedIn {
                                    onComplete()
                                }
                            }
                        }
                        .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                        .frame(height: 52)
                        .clipShape(.rect(cornerRadius: 16))
                        .disabled(account.isAuthorizing)

                        Button {
                            StepperHaptics.impact(.light)
                            showGuestSheet = true
                        } label: {
                            Text("onboarding.auth.guest")
                                .font(.headline.weight(.semibold))
                                .fontDesign(.rounded)
                                .foregroundStyle(p.primaryText)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 50)
                                .background(p.cardSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(p.cardBorder, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    // Tappable Legal Links
                    VStack(spacing: 8) {
                        Text("onboarding.auth.legal.prefix")
                            .font(.footnote)
                            .foregroundStyle(p.secondaryText)
                            .multilineTextAlignment(.center)

                        HStack(spacing: 16) {
                            Button {
                                legalSheet = .privacy
                            } label: {
                                Text("settings.legal.privacyPolicy")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(StepperPalette.coral)
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)

                            Button {
                                legalSheet = .terms
                            } label: {
                                Text("settings.legal.termsOfService")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(StepperPalette.coral)
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
                }
                .frame(maxWidth: 460, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
        }
        .onChange(of: account.lastError) { _, newError in
            if let message = newError, !message.isEmpty {
                AccessibilityNotification.Announcement(message).post()
            }
        }
        .sheet(isPresented: $showGuestSheet) {
            GuestModeSheet(
                onStayGuest: {
                    showGuestSheet = false
                    account.continueAsGuest()
                    onComplete()
                },
                onBackToSignIn: {
                    showGuestSheet = false
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $legalSheet) { kind in
            LegalSheet(kind: kind)
        }
    }

    private func featureRow(
        symbol: String,
        color: Color,
        textKey: LocalizedStringKey,
        palette p: StepperPalette
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(colorScheme == .dark ? 0.18 : 0.11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)

            Text(textKey)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(p.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct GuestModeSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    let onStayGuest: () -> Void
    let onBackToSignIn: () -> Void

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        ZStack {
            p.canvas.ignoresSafeArea()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("onboarding.guest.title")
                        .font(.title2.weight(.heavy))
                        .fontDesign(.rounded)
                        .foregroundStyle(p.primaryText)

                    Text("onboarding.guest.message")
                        .font(.subheadline)
                        .foregroundStyle(p.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 10) {
                        bulletRow("onboarding.guest.bullet.local", symbol: "iphone", palette: p)
                        bulletRow("onboarding.guest.bullet.noCloud", symbol: "icloud.slash", palette: p)
                        bulletRow("onboarding.guest.bullet.upgradeLater", symbol: "person.badge.plus", palette: p)
                    }
                    .stepperCard(cornerRadius: 18, padding: 14)

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            guestOfflineButton(palette: p)
                            guestSignInButton
                        }

                        VStack(spacing: 10) {
                            guestSignInButton
                            guestOfflineButton(palette: p)
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(24)
            }
        }
    }

    private func guestOfflineButton(palette p: StepperPalette) -> some View {
        Button {
            StepperHaptics.impact(.light)
            onStayGuest()
        } label: {
            Text("onboarding.guest.continueOffline")
                .font(.subheadline.weight(.bold))
                .fontDesign(.rounded)
                .foregroundStyle(p.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 48)
                .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var guestSignInButton: some View {
        Button {
            StepperHaptics.impact(.medium)
            onBackToSignIn()
        } label: {
            Text("onboarding.guest.useApple")
                .font(.subheadline.weight(.bold))
                .fontDesign(.rounded)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 48)
                .background(StepperPalette.coralFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func bulletRow(_ key: LocalizedStringKey, symbol: String, palette p: StepperPalette) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(StepperPalette.coral)
                .frame(width: 24)
                .accessibilityHidden(true)
            Text(key)
                .font(.footnote)
                .foregroundStyle(p.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
