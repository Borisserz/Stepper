//
//  AICoachChatView.swift
//  Stepper
//
//  Daylight / OLED Kinetic Coral AI Coach chat surface powered by
//  `AICoachService` (SSE OpenRouter proxy `1A`), real voice dictation via
//  `SpeechManager`, Apple Guideline 5.1.3(i) opt-in activity context sharing,
//  honest 100%-free fair-use quota messaging, and non-intrusive retry banners.
//

import SwiftData
import SwiftUI
import UIKit

struct AICoachChatView: View {
    @Environment(AICoachService.self) private var coach
    @Environment(HealthKitManager.self) private var health
    @Environment(UserProfileStore.self) private var userProfile
    @Environment(AccountManager.self) private var account
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Query(sort: \WorkoutSession.startedAt, order: .reverse)
    private var recentSessions: [WorkoutSession]

    @State private var draft: String = ""
    @State private var speech = SpeechManager()
    @FocusState private var inputFocused: Bool

    private var isRussian: Bool {
        locale.language.languageCode?.identifier.lowercased() == "ru"
    }

    private var localeCode: String {
        isRussian ? "ru" : "en"
    }

    var body: some View {
        VStack(spacing: 0) {
            consentHeader
            statusBanners
            transcriptList
            composerBar
        }
        .background(Color("StepperCanvas").ignoresSafeArea())
        .onAppear {
            speech.updateLocale(locale)
        }
        .onChange(of: locale) { _, newLocale in
            speech.updateLocale(newLocale)
        }
        .onChange(of: speech.recognizedText) { _, spoken in
            if !spoken.isEmpty {
                draft = spoken
            }
        }
        .onDisappear {
            if speech.isRecording {
                speech.stopRecording()
            }
        }
        .alert(
            NSLocalizedString("ai.coach.mic.denied.title", value: "Microphone Access Needed", comment: ""),
            isPresented: $speech.permissionDenied
        ) {
            Button(isRussian ? "Открыть настройки" : "Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button(isRussian ? "Отмена" : "Cancel", role: .cancel) {}
        } message: {
            Text(NSLocalizedString(
                "ai.coach.mic.denied.message",
                value: "Enable Microphone and Speech Recognition in Settings to dictate to AI Coach.",
                comment: ""
            ))
        }
    }

    // MARK: - Guideline 5.1.3(i) Opt-In Activity Context Toggle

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

                VStack(alignment: .leading, spacing: 2) {
                    Text(isRussian ? "Делиться сводкой активности" : "Share Activity Summary")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color("StepperTextPrimary"))
                    Text(
                        isRussian
                            ? "Шаги, цель, серия и 3 последние прогулки. Без медданных. Можно отключить в любой момент."
                            : "Today's steps, goal, streak, and last 3 walks only. No medical records. Toggle anytime."
                    )
                    .font(.caption)
                    .foregroundStyle(Color("StepperTextSecondary"))
                    .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Toggle("", isOn: $coach.hasConsentedToActivityContext)
                    .labelsHidden()
                    .tint(Color("StepperCoral"))
                    .accessibilityLabel(
                        isRussian ? "Делиться сводкой активности с ИИ-тренером" : "Share activity summary with AI Coach"
                    )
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
            if account.isGuest {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "person.badge.key.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color("StepperAmber"))
                    Text(
                        isRussian
                            ? "Войдите через Apple в профиле, чтобы пользоваться бесплатным ИИ-тренером."
                            : "Sign in with Apple in Profile to chat with the free AI Coach."
                    )
                    .font(.caption)
                    .foregroundStyle(Color("StepperTextPrimary"))
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(Color("StepperSurfaceElevated"), in: .rect(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color("StepperBorder"), lineWidth: 1)
                )
            }

            if let quota = coach.quotaLimitReached {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "hourglass.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Color("StepperAmber"))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(
                            isRussian
                                ? "Дневной бесплатный лимит (\(quota.dailyLimit)) исчерпан"
                                : "Daily free limit (\(quota.dailyLimit) messages) reached"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color("StepperTextPrimary"))
                        Text(
                            isRussian
                                ? "Stepper полностью бесплатен. Лимит обновится в 00:00 UTC."
                                : "Stepper is 100% free. Your daily messages reset at 00:00 UTC."
                        )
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
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(Color("StepperCoral"))

                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(Color("StepperTextPrimary"))
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 4)

                    if coach.retryablePrompt != nil {
                        Button {
                            retryLastPrompt()
                        } label: {
                            Text(isRussian ? "Повторить" : "Retry")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 36)
                                .background(Color("StepperCoral"), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(coach.isThinking)
                        .accessibilityLabel(isRussian ? "Повторить запрос" : "Retry request")
                    }

                    Button {
                        coach.lastError = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color("StepperTextSecondary"))
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isRussian ? "Скрыть ошибку" : "Dismiss error")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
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
                        CoachTurnBubble(turn: turn, reduceMotion: reduceMotion)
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
            .onChange(of: coach.transcript.count) { _, _ in
                scrollToBottom(proxy: proxy)
            }
            .onChange(of: coach.transcript.last?.text) { _, _ in
                scrollToBottom(proxy: proxy)
            }
            .onChange(of: coach.isThinking) { _, thinking in
                if thinking {
                    scrollToBottom(proxy: proxy)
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

            Text(NSLocalizedString("ai.coach.empty.title", value: "AI Running & Walking Coach", comment: ""))
                .font(.title3.weight(.bold))
                .foregroundStyle(Color("StepperTextPrimary"))
                .multilineTextAlignment(.center)

            Text(NSLocalizedString(
                "ai.coach.empty.subtitle",
                value: "Ask about pacing, step goals, warm-ups, or post-walk recovery. Not medical advice.",
                comment: ""
            ))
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
                        .disabled(coach.isThinking)
                    }
                }
                .padding(.horizontal, 4)
            }
            .padding(.top, 4)
        }
        .padding(.vertical, 24)
    }

    private var connectingBubble: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
                .tint(Color("StepperCoral"))
            Text(isRussian ? "Тренер отвечает…" : "Coach is thinking…")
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
                            speech.isRecording ? Color("StepperCoral") : Color("StepperSurface"),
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
                .disabled(coach.isThinking)
                .accessibilityLabel(
                    speech.isRecording
                        ? (isRussian ? "Остановить диктовку" : "Stop voice input")
                        : (isRussian ? "Голосовой ввод" : "Voice input")
                )

                TextField(
                    NSLocalizedString("ai.coach.placeholder", value: "Ask your coach…", comment: ""),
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
                .focused($inputFocused)

                Button {
                    send()
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(canSend ? .white : Color("StepperTextSecondary"))
                        .frame(width: 44, height: 44)
                        .background(
                            canSend ? Color("StepperCoral") : Color("StepperSurface"),
                            in: Circle()
                        )
                        .overlay(
                            Circle()
                                .strokeBorder(canSend ? Color.clear : Color("StepperBorder"), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .accessibilityLabel(isRussian ? "Отправить сообщение" : "Send message")
            }

            if !coach.transcript.isEmpty {
                HStack {
                    Text(
                        isRussian
                            ? "Советы носят информационный характер и не заменяют врача."
                            : "Fitness guidance only — not medical advice."
                    )
                    .font(.caption2)
                    .foregroundStyle(Color("StepperTextSecondary"))

                    Spacer()

                    Button {
                        coach.resetConversation()
                    } label: {
                        Text(isRussian ? "Новый чат" : "New chat")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color("StepperCoral"))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 4)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
        .background(Color("StepperCanvas"))
    }

    // MARK: - Actions & Context Builder

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !coach.isThinking
    }

    private var suggestions: [String] {
        if isRussian {
            return [
                "Как держать ровный темп на прогулке?",
                "Разминка на 5 минут перед пробежкой",
                "Как восстановиться после 10 000 шагов?"
            ]
        }
        return [
            "How do I pace a brisk 30-min walk?",
            "5-minute warm-up before a run",
            "Recovery tips after 10,000 steps"
        ]
    }

    private func toggleMicrophone() {
        if speech.isRecording {
            speech.stopRecording()
        } else {
            inputFocused = false
            speech.startRecording(locale: locale)
        }
    }

    private func send() {
        if speech.isRecording {
            speech.stopRecording()
        }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        inputFocused = false

        let snapshot = buildContextSnapshotIfConsented()
        let code = localeCode
        Task {
            await coach.ask(text, context: snapshot, localeCode: code)
        }
    }

    private func retryLastPrompt() {
        let snapshot = buildContextSnapshotIfConsented()
        let code = localeCode
        Task {
            await coach.retryLastFailedPrompt(context: snapshot, localeCode: code)
        }
    }

    private func buildContextSnapshotIfConsented() -> CoachContextSnapshot? {
        guard coach.hasConsentedToActivityContext else { return nil }

        let goal = Int(userProfile.dailyStepGoal.rounded())
        let todaySteps = health.todaySteps.map { Int($0.rounded()) }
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
            recentWorkouts: workoutSummaries
        )
    }

    private func scrollToBottom(proxy: ScrollViewProxy) {
        let targetID: AnyHashable?
        if let last = coach.transcript.last {
            targetID = last.id
        } else if coach.isThinking {
            targetID = "__coach_connecting"
        } else {
            targetID = nil
        }
        guard let targetID else { return }
        if reduceMotion {
            proxy.scrollTo(targetID, anchor: .bottom)
        } else {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo(targetID, anchor: .bottom)
            }
        }
    }
}

// MARK: - Message Bubble

private struct CoachTurnBubble: View {
    let turn: AICoachService.Turn
    let reduceMotion: Bool

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if turn.role == .user {
                Spacer(minLength: 32)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(turn.text)
                    .font(.callout)
                    .foregroundStyle(turn.role == .user ? Color.white : Color("StepperTextPrimary"))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                if turn.isStreaming {
                    HStack(spacing: 4) {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(Color("StepperCoral"))
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                turn.role == .user ? Color("StepperCoral") : Color("StepperSurface"),
                in: .rect(cornerRadius: 18, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        turn.role == .user ? Color.clear : Color("StepperBorder"),
                        lineWidth: 1
                    )
            )

            if turn.role == .assistant {
                Spacer(minLength: 32)
            }
        }
    }
}
