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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AccountManager.self) private var account

    @State private var showGuestSheet = false
    @State private var legalSheet: LegalSheetKind?

    var body: some View {
        let p = StepperPalette(isDark: colorScheme == .dark)

        ZStack {
            p.canvas.ignoresSafeArea()

            if horizontalSizeClass == .regular {
                GeometryReader { geo in
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            Spacer(minLength: 32)
                            authContent(palette: p)
                                .frame(maxWidth: 460, alignment: .leading)
                                .padding(.horizontal, 24)
                            Spacer(minLength: 32)
                        }
                        .frame(maxWidth: .infinity, minHeight: geo.size.height)
                    }
                }
            } else {
                ScrollView(showsIndicators: false) {
                    authContent(palette: p)
                        .frame(maxWidth: 460, alignment: .leading)
                        .padding(.horizontal, 24)
                        .padding(.top, 24)
                        .padding(.bottom, 32)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        #if DEBUG
        .onAppear {
            if AppRouter.debugLaunchRoute == .guestSheet {
                showGuestSheet = true
            }
        }
        #endif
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

    private func authContent(palette p: StepperPalette) -> some View {
        VStack(alignment: .leading, spacing: horizontalSizeClass == .regular ? 24 : 20) {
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
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)

                Text("onboarding.auth.subtitle")
                    .font(.body)
                    .foregroundStyle(p.secondaryText)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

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
            .frame(maxWidth: .infinity, alignment: .leading)
            .stepperCard(cornerRadius: 24, padding: 18)

            if let error = account.lastError, !error.isEmpty {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color("StepperDestructive"))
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
                .background(
                    Color("StepperDestructive").opacity(colorScheme == .dark ? 0.14 : 0.07),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
            }

            // Actions: Sign in with Apple + Guest
            VStack(spacing: 12) {
                ZStack {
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
                    .id(colorScheme)
                    .frame(height: 52)
                    .clipShape(.rect(cornerRadius: 16))
                    .disabled(account.isAuthorizing)
                    .opacity(account.isAuthorizing ? 0.55 : 1.0)

                    if account.isAuthorizing {
                        ProgressView()
                            .tint(colorScheme == .dark ? .black : .white)
                            .allowsHitTesting(false)
                    }
                }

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
                .disabled(account.isAuthorizing)
                .opacity(account.isAuthorizing ? 0.55 : 1.0)
            }

            // Tappable Legal Links
            VStack(spacing: 8) {
                Text("onboarding.auth.legal.prefix")
                    .font(.footnote)
                    .foregroundStyle(p.secondaryText)
                    .multilineTextAlignment(.center)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        legalPrivacyButton
                        legalTermsButton
                    }

                    VStack(spacing: 2) {
                        legalPrivacyButton
                        legalTermsButton
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
        }
    }

    private var legalPrivacyButton: some View {
        Button {
            legalSheet = .privacy
        } label: {
            Text("settings.legal.privacyPolicy")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(StepperPalette.coral)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
    }

    private var legalTermsButton: some View {
        Button {
            legalSheet = .terms
        } label: {
            Text("settings.legal.termsOfService")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(StepperPalette.coral)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
    }

    private func featureRow(
        symbol: String,
        color: Color,
        textKey: LocalizedStringKey,
        palette p: StepperPalette
    ) -> some View {
        HStack(alignment: dynamicTypeSize.isAccessibilitySize ? .top : .center, spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(colorScheme == .dark ? 0.18 : 0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)

            Text(textKey)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(p.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct GuestModeSheet: View {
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
                            guestOfflineButton(palette: p, singleLine: true)
                            guestSignInButton(singleLine: true)
                        }

                        VStack(spacing: 10) {
                            guestSignInButton(singleLine: false)
                            guestOfflineButton(palette: p, singleLine: false)
                        }
                    }
                    .padding(.top, 4)
                }
                .padding(24)
            }
        }
    }

    private func guestOfflineButton(palette p: StepperPalette, singleLine: Bool) -> some View {
        Button {
            StepperHaptics.impact(.light)
            onStayGuest()
        } label: {
            Text("onboarding.guest.continueOffline")
                .font(.subheadline.weight(.bold))
                .fontDesign(.rounded)
                .foregroundStyle(p.primaryText)
                .lineLimit(singleLine ? 1 : nil)
                .fixedSize(horizontal: singleLine, vertical: !singleLine)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 48)
                .background(p.subtleSurface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func guestSignInButton(singleLine: Bool) -> some View {
        Button {
            StepperHaptics.impact(.medium)
            onBackToSignIn()
        } label: {
            Text("onboarding.guest.useApple")
                .font(.subheadline.weight(.bold))
                .fontDesign(.rounded)
                .foregroundStyle(.white)
                .lineLimit(singleLine ? 1 : nil)
                .fixedSize(horizontal: singleLine, vertical: !singleLine)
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
