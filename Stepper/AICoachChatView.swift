//
//  AICoachChatView.swift
//  Stepper
//
//  Daylight / OLED Kinetic Coral AI Coach chat surface powered by
//  `AICoachService` (SSE OpenRouter proxy `1A`), real voice dictation via
//  `SpeechManager`, Apple Guideline 5.1.3(i) opt-in activity context sharing,
//  Markdown rendering, copy context menu, local-time quota reset messaging,
//  embedded Sign in with Apple for guests, and jitter-free SSE auto-scroll.
//

import AuthenticationServices
import SwiftData
import SwiftUI
import UIKit

struct AICoachChatView: View {
    @Environment(AICoachService.self) private var coach
    @Environment(HealthKitManager.self) private var health
    @Environment(PedometerService.self) private var pedometer
    @Environment(SettingsStore.self) private var settings
    @Environment(UserProfileStore.self) private var userProfile
    @Environment(AccountManager.self) private var account
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Query(sort: \WorkoutSession.startedAt, order: .reverse)
    private var recentSessions: [WorkoutSession]

    @State private var draft: String = ""
    @State private var dictationPrefix: String = ""
    @State private var speech = SpeechManager()
    @State private var isConsentExpanded: Bool = false
    @State private var isNearBottom: Bool = true
    @State private var lastStreamScrollAt: Date = .distantPast
    @State private var showNewChatConfirm: Bool = false
    @FocusState private var inputFocused: Bool

    private var isRussian: Bool {
        LocalizedUnits.isRussian(locale)
    }

    private var localeCode: String {
        isRussian ? "ru" : "en"
    }

    private var isAuthLocked: Bool {
        account.requiresAppleSignInForCloud
    }

    private var isQuotaLocked: Bool {
        coach.quotaLimitReached != nil
    }

    private var isCoachDisabled: Bool {
        !coach.isCoachEnabled
    }

    private var isInputLocked: Bool {
        isAuthLocked || isQuotaLocked || isCoachDisabled
    }

    private var showFullConsentCard: Bool {
        coach.transcript.isEmpty || isConsentExpanded
    }

    var body: some View {
        VStack(spacing: 0) {
            consentSection
            statusBanners
            transcriptList
            composerBar
        }
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
        .background(Color("StepperCanvas").ignoresSafeArea())
        .onAppear {
            speech.updateLocale(locale)
            coach.clearExpiredQuotaIfNeeded()
        }
        .onChange(of: locale) { _, newLocale in
            speech.updateLocale(newLocale)
        }
        .onChange(of: speech.recognizedText) { _, spoken in
            if !spoken.isEmpty {
                draft = dictationPrefix.isEmpty ? spoken : "\(dictationPrefix) \(spoken)"
            }
        }
        .onChange(of: speech.isRecording) { _, recording in
            if !recording {
                dictationPrefix = ""
            }
        }
        .onChange(of: coach.transcript.isEmpty) { _, isEmpty in
            if !isEmpty {
                isConsentExpanded = false
            }
        }
        .onDisappear {
            if speech.isRecording {
                speech.stopRecording()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background && speech.isRecording {
                speech.stopRecording()
            }
        }
        .alert(
            Text("ai.coach.mic.denied.title"),
            isPresented: $speech.permissionDenied
        ) {
            Button("permission.cta.openSettings") {
                openAppSettings()
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("ai.coach.mic.denied.message")
        }
        .confirmationDialog(
            Text("ai.coach.newChat.confirm.title"),
            isPresented: $showNewChatConfirm,
            titleVisibility: .visible
        ) {
            Button("ai.coach.newChat.confirm.action", role: .destructive) {
                coach.resetConversation()
                isConsentExpanded = false
                isNearBottom = true
            }
            Button("common.cancel", role: .cancel) {}
        } message: {
            Text("ai.coach.newChat.confirm.message")
        }
    }

    // MARK: - Guideline 5.1.3(i) Opt-In Activity Context Toggle

    @ViewBuilder
    private var consentSection: some View {
        if showFullConsentCard {
            consentHeader
        } else {
            compactConsentPill
        }
    }

    private var compactConsentPill: some View {
        HStack(spacing: 8) {
            Button {
                StepperHaptics.impact(.light)
                if reduceMotion {
                    isConsentExpanded = true
                } else {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        isConsentExpanded = true
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: coach.hasConsentedToActivityContext ? "figure.walk.circle.fill" : "lock.shield")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(
                            coach.hasConsentedToActivityContext
                                ? StepperPalette.emerald
                                : Color("StepperTextSecondary")
                        )
                    Text(
                        coach.hasConsentedToActivityContext
                            ? "ai.coach.consent.pill.on"
                            : "ai.coach.consent.pill.off"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color("StepperTextPrimary"))
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color("StepperTextSecondary"))
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Color("StepperSurface"), in: Capsule())
                .overlay(Capsule().strokeBorder(Color("StepperBorder"), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("ai.coach.consent.accessibility"))

            Button {
                StepperHaptics.impact(.light)
                showNewChatConfirm = true
            } label: {
                Label("ai.coach.newChat", systemImage: "square.and.pencil")
                    .font(.caption.weight(.bold))
                    .fontDesign(.rounded)
                    .foregroundStyle(StepperPalette.coral)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(Color("StepperSurface"), in: Capsule())
                    .overlay(Capsule().strokeBorder(Color("StepperBorder"), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    private var consentHeader: some View {
        @Bindable var coach = coach

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: coach.hasConsentedToActivityContext ? "figure.walk.circle.fill" : "lock.shield")
                    .font(.title3)
                    .foregroundStyle(
                        coach.hasConsentedToActivityContext
                            ? Color("StepperEmerald")
                            : Color("StepperTextSecondary")
                    )
                    .accessibilityHidden(true)

                Toggle(isOn: $coach.hasConsentedToActivityContext) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ai.coach.consent.title")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color("StepperTextPrimary"))
                        Text("ai.coach.consent.subtitle")
                            .font(.caption)
                            .foregroundStyle(Color("StepperTextSecondary"))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.trailing, 8)
                }
                .tint(Color("StepperCoral"))
                .accessibilityLabel(Text("ai.coach.consent.accessibility"))
            }

            if !coach.transcript.isEmpty {
                Button {
                    if reduceMotion {
                        isConsentExpanded = false
                    } else {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                            isConsentExpanded = false
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("ai.coach.consent.collapse")
                        Image(systemName: "chevron.up")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(StepperPalette.coral)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color("StepperSurface"), in: .rect(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color("StepperBorder"), lineWidth: 1)
        )
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 6)
    }

    // MARK: - Quota / Auth / Error Banners

    @ViewBuilder
    private var statusBanners: some View {
        VStack(spacing: 8) {
            if isAuthLocked {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "person.badge.key.fill")
                            .font(.subheadline)
                            .foregroundStyle(Color("StepperAmber"))
                            .accessibilityHidden(true)
                        Text("ai.coach.guest.banner")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color("StepperTextPrimary"))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }

                    if let authError = account.lastError, !authError.isEmpty {
                        HStack(alignment: .center, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(Color("StepperDestructive"))
                                .accessibilityHidden(true)
                            Text(authError)
                                .font(.caption)
                                .foregroundStyle(Color("StepperTextPrimary"))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            Button {
                                account.lastError = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Color("StepperTextSecondary"))
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text("ai.coach.dismissError.accessibility"))
                        }
                        .padding(.leading, 10)
                        .padding(.trailing, 2)
                        .background(
                            Color("StepperDestructive").opacity(colorScheme == .dark ? 0.14 : 0.08),
                            in: .rect(cornerRadius: 10, style: .continuous)
                        )
                    }

                    SignInWithAppleButton(.signIn) { request in
                        account.configureAppleRequest(request)
                    } onCompletion: { result in
                        Task { await account.handleAppleResult(result) }
                    }
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                    .id(colorScheme)
                    .frame(height: 46)
                    .clipShape(.rect(cornerRadius: 12))
                    .disabled(account.isAuthorizing)
                }
                .padding(12)
                .background(Color("StepperSurfaceElevated"), in: .rect(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color("StepperBorder"), lineWidth: 1)
                )
            }

            if isCoachDisabled {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "pause.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color("StepperAmber"))
                        .accessibilityHidden(true)
                    Text("ai.coach.error.serviceUnavailable")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color("StepperTextPrimary"))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(Color("StepperSurfaceElevated"), in: .rect(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color("StepperAmber").opacity(0.45), lineWidth: 1)
                )
            }

            if let speechError = speech.lastError, !speechError.isEmpty {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "mic.slash.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color("StepperCoral"))
                        .accessibilityHidden(true)
                    Text(speechError)
                        .font(.caption)
                        .foregroundStyle(Color("StepperTextPrimary"))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button {
                        speech.lastError = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color("StepperTextSecondary"))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("ai.coach.dismissError.accessibility"))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color("StepperSurfaceElevated"), in: .rect(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color("StepperCoral").opacity(0.4), lineWidth: 1)
                )
            }

            if let quota = coach.quotaLimitReached {
                let resetTime = LocalizedUnits.localResetTime(from: quota.resetAt, locale: locale)
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "hourglass.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color("StepperAmber"))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("ai.coach.quota.title \(quota.dailyLimit)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color("StepperTextPrimary"))
                        Text("ai.coach.quota.resetLocal \(resetTime)")
                            .font(.caption)
                            .foregroundStyle(Color("StepperTextSecondary"))
                    }
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(Color("StepperSurfaceElevated"), in: .rect(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color("StepperAmber").opacity(0.45), lineWidth: 1)
                )
            }

            if let errorMessage = coach.lastError {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color("StepperCoral"))
                        .accessibilityHidden(true)

                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(Color("StepperTextPrimary"))
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 4)

                    if coach.retryablePrompt != nil {
                        Button {
                            retryLastPrompt()
                        } label: {
                            Text("ai.coach.retry")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .background(StepperPalette.coralFill, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(coach.isThinking || isInputLocked)
                        .accessibilityLabel(Text("ai.coach.retry.accessibility"))
                    }

                    Button {
                        coach.lastError = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color("StepperTextSecondary"))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("ai.coach.dismissError.accessibility"))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color("StepperSurfaceElevated"), in: .rect(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color("StepperCoral").opacity(0.4), lineWidth: 1)
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    // MARK: - Transcript

    private var transcriptList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 12) {
                    if coach.transcript.isEmpty {
                        emptyState
                    }

                    ForEach(coach.transcript) { turn in
                        CoachTurnBubble(
                            turn: turn,
                            reduceMotion: reduceMotion,
                            locale: locale
                        )
                        .id(turn.id)
                    }

                    if coach.isThinking && !coach.isStreaming {
                        connectingBubble
                            .id("__coach_connecting")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .onScrollGeometryChange(for: Bool.self) { geo in
                let maxY = geo.contentOffset.y + geo.containerSize.height
                return maxY >= geo.contentSize.height - 64
            } action: { _, nearBottom in
                isNearBottom = nearBottom
            }
            .onChange(of: coach.transcript.count) { _, _ in
                isNearBottom = true
                scrollToBottom(proxy: proxy, animated: !reduceMotion)
            }
            .onChange(of: coach.transcript.last?.text) { _, _ in
                guard isNearBottom else { return }
                let now = Date()
                guard now.timeIntervalSince(lastStreamScrollAt) >= 0.12 else { return }
                lastStreamScrollAt = now
                scrollToBottom(proxy: proxy, animated: false)
            }
            .onChange(of: coach.isThinking) { _, thinking in
                if thinking && isNearBottom {
                    scrollToBottom(proxy: proxy, animated: !reduceMotion)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color("StepperCoral").opacity(0.14))
                    .frame(width: 64, height: 64)
                Image(systemName: "figure.run")
                    .font(.title.weight(.semibold))
                    .foregroundStyle(Color("StepperCoral"))
            }
            .accessibilityHidden(true)

            Text("ai.coach.empty.title")
                .font(.title3.weight(.bold))
                .foregroundStyle(Color("StepperTextPrimary"))
                .multilineTextAlignment(.center)

            Text("ai.coach.empty.subtitle")
                .font(.subheadline)
                .foregroundStyle(Color("StepperTextSecondary"))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(suggestions, id: \.self) { suggestion in
                        Button {
                            draft = suggestion
                            send()
                        } label: {
                            Text(suggestion)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Color("StepperTextPrimary"))
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .background(Color("StepperSurface"), in: Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color("StepperBorder"), lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(coach.isThinking || isInputLocked)
                        .opacity(isInputLocked ? 0.45 : 1.0)
                    }
                }
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .padding(.horizontal, -16)
            .padding(.top, 4)
        }
        .padding(.vertical, 24)
    }

    private var connectingBubble: some View {
        HStack(spacing: 8) {
            if !reduceMotion {
                ProgressView()
                    .controlSize(.small)
                    .tint(Color("StepperCoral"))
            }
            Text("ai.coach.thinking")
                .font(.footnote)
                .foregroundStyle(Color("StepperTextSecondary"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color("StepperSurface"), in: .rect(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color("StepperBorder"), lineWidth: 1)
        )
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Composer Bar (TextField + SpeechManager Mic + Send)

    private var composerBar: some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                Button {
                    toggleMicrophone()
                } label: {
                    Image(systemName: speech.isRecording ? "stop.circle.fill" : "mic.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(speech.isRecording ? .white : Color("StepperTextPrimary"))
                        .frame(width: 44, height: 44)
                        .background(
                            speech.isRecording ? StepperPalette.coralFill : Color("StepperSurface"),
                            in: Circle()
                        )
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    speech.isRecording ? Color.clear : Color("StepperBorder"),
                                    lineWidth: 1
                                )
                        )
                }
                .buttonStyle(.plain)
                .disabled(coach.isThinking || isInputLocked)
                .opacity(isInputLocked ? 0.45 : 1.0)
                .accessibilityLabel(
                    Text(speech.isRecording ? "ai.coach.mic.stop.accessibility" : "ai.coach.mic.start.accessibility")
                )

                TextField(
                    isAuthLocked ? "ai.coach.guest.placeholder" : "ai.coach.placeholder",
                    text: $draft,
                    axis: .vertical
                )
                .textFieldStyle(.plain)
                .font(.body)
                .lineLimit(1...4)
                .foregroundStyle(Color("StepperTextPrimary"))
                .tint(Color("StepperCoral"))
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: 44)
                .background(Color("StepperSurface"), in: .rect(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color("StepperBorder"), lineWidth: 1)
                )
                .disabled(isInputLocked)
                .opacity(isInputLocked ? 0.55 : 1.0)
                .focused($inputFocused)

                if coach.isThinking {
                    Button {
                        StepperHaptics.impact(.light)
                        coach.cancelActiveRequest()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 44, height: 44)
                            .background(StepperPalette.coralFill, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("ai.coach.stop.accessibility"))
                } else {
                    Button {
                        send()
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.headline.weight(.bold))
                            .foregroundStyle(canSend ? .white : Color("StepperTextSecondary"))
                            .frame(width: 44, height: 44)
                            .background(
                                canSend ? StepperPalette.coralFill : Color("StepperSurface"),
                                in: Circle()
                            )
                            .overlay(
                                Circle()
                                    .strokeBorder(canSend ? Color.clear : Color("StepperBorder"), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .accessibilityLabel(Text("ai.coach.send.accessibility"))
                }
            }

            Text("ai.coach.disclaimer")
                .font(.caption)
                .foregroundStyle(Color("StepperTextSecondary"))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(Color("StepperCanvas"))
    }

    // MARK: - Actions & Context Builder

    private var canSend: Bool {
        !isInputLocked
            && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !coach.isThinking
    }

    private var suggestions: [String] {
        [
            LocalizedUnits.localized("ai.coach.suggestion.1", locale: locale, defaultValue: "How do I pace a brisk 30-min walk?"),
            LocalizedUnits.localized("ai.coach.suggestion.2", locale: locale, defaultValue: "5-minute warm-up before a run"),
            LocalizedUnits.localized("ai.coach.suggestion.3", locale: locale, defaultValue: "Recovery tips after 10,000 steps")
        ]
    }

    private func toggleMicrophone() {
        guard !isInputLocked else { return }
        if speech.isRecording {
            speech.stopRecording()
            dictationPrefix = ""
        } else {
            inputFocused = false
            dictationPrefix = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            speech.startRecording(locale: locale)
        }
    }

    private func send() {
        guard !isInputLocked else { return }
        if speech.isRecording {
            speech.stopRecording()
        }
        dictationPrefix = ""
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        inputFocused = false
        isNearBottom = true

        let snapshot = buildContextSnapshotIfConsented()
        let code = localeCode
        Task {
            await coach.ask(text, context: snapshot, localeCode: code)
        }
    }

    private func retryLastPrompt() {
        guard !isInputLocked else { return }
        let snapshot = buildContextSnapshotIfConsented()
        let code = localeCode
        Task {
            await coach.retryLastFailedPrompt(context: snapshot, localeCode: code)
        }
    }

    private func buildContextSnapshotIfConsented() -> CoachContextSnapshot? {
        guard coach.hasConsentedToActivityContext else { return nil }

        let goal = Int(userProfile.dailyStepGoal.rounded())
        let hkSteps = health.todaySteps.map { Int($0.rounded()) }
        let liveSteps = pedometer.liveTodaySteps
        let todaySteps: Int? = (hkSteps == nil && liveSteps == 0) ? nil : max(hkSteps ?? 0, liveSteps)
        let streak = health.currentStreakDays(goal: userProfile.dailyStepGoal)

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let last7Values: [Double] = (0..<7).compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today),
                  let val = health.recentDailySteps[day], val > 0 else {
                return nil
            }
            return val
        }
        let sevenDayAvg: Int? = last7Values.isEmpty
            ? nil
            : Int((last7Values.reduce(0, +) / Double(last7Values.count)).rounded())

        let workoutSummaries: [CoachContextSnapshot.WorkoutSummary] = recentSessions
            .filter { !$0.isInProgress }
            .prefix(3)
            .map { session in
                CoachContextSnapshot.WorkoutSummary(
                    activityRaw: session.activityRaw,
                    distanceMeters: session.distanceMeters,
                    elapsedSeconds: session.elapsedSeconds,
                    startedAt: session.startedAt
                )
            }

        return CoachContextSnapshot(
            todaySteps: todaySteps,
            dailyStepGoal: goal,
            sevenDayAverageSteps: sevenDayAvg,
            streakDays: streak,
            recentWorkouts: workoutSummaries,
            distanceUnit: settings.distanceUnit
        )
    }

    private func scrollToBottom(proxy: ScrollViewProxy, animated: Bool) {
        let targetID: AnyHashable?
        if let last = coach.transcript.last {
            targetID = last.id
        } else if coach.isThinking {
            targetID = "__coach_connecting"
        } else {
            targetID = nil
        }
        guard let targetID else { return }
        if animated {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo(targetID, anchor: .bottom)
            }
        } else {
            proxy.scrollTo(targetID, anchor: .bottom)
        }
    }
}

// MARK: - Message Bubble

private struct CoachTurnBubble: View {
    let turn: AICoachService.Turn
    let reduceMotion: Bool
    let locale: Locale

    private var speakerPrefix: String {
        if turn.role == .user {
            return LocalizedUnits.localized(
                "ai.coach.speaker.user",
                locale: locale,
                defaultValue: LocalizedUnits.isRussian(locale) ? "Вы" : "You"
            )
        }
        return LocalizedUnits.localized(
            "ai.coach.speaker.coach",
            locale: locale,
            defaultValue: LocalizedUnits.isRussian(locale) ? "Тренер" : "Coach"
        )
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if turn.role == .user {
                Spacer(minLength: 32)
            }

            VStack(alignment: .leading, spacing: 6) {
                if turn.role == .assistant {
                    MarkdownDocumentView(blocks: MarkdownBlocksParser.parse(turn.text), compact: true)
                        .textSelection(.enabled)
                } else {
                    Text(turn.text)
                        .font(.callout)
                        .foregroundStyle(Color.white)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if turn.isStreaming {
                    HStack(spacing: 4) {
                        if reduceMotion {
                            Text("ai.coach.streaming.static")
                                .font(.caption)
                                .foregroundStyle(Color("StepperTextSecondary"))
                        } else {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(Color("StepperCoral"))
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                turn.role == .user ? StepperPalette.coralFill : Color("StepperSurface"),
                in: .rect(cornerRadius: 18, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        turn.role == .user ? Color.clear : Color("StepperBorder"),
                        lineWidth: 1
                    )
            )
            .contextMenu {
                Button {
                    UIPasteboard.general.string = turn.text
                    StepperHaptics.impact(.light)
                } label: {
                    Label("ai.coach.action.copy", systemImage: "doc.on.doc")
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(speakerPrefix): \(turn.text)")

            if turn.role == .assistant {
                Spacer(minLength: 32)
            }
        }
    }
}
