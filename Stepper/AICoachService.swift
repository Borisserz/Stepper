//
//  AICoachService.swift
//  Stepper
//
//  Streaming AI Coach backed by the cost-safe `stepperAiProxy` OpenRouter Cloud
//  Function (`1A`) and `StepperRemoteConfig`. Enforces Apple Guideline 5.1.3(i)
//  opt-in consent before sharing non-PII fitness summaries, streams responses
//  live into `transcript`, and surfaces errors / daily quota limits via dedicated
//  state instead of polluting conversation history.
//

import Foundation
import Observation

/// Non-PII, non-medical activity snapshot shared with AI Coach ONLY when the user
/// has explicitly enabled activity context sharing (Apple Guideline 5.1.3(i)).
nonisolated struct CoachContextSnapshot: Equatable, Sendable {
    struct WorkoutSummary: Equatable, Sendable {
        let activityRaw: String
        let distanceMeters: Double
        let elapsedSeconds: Double
        let startedAt: Date
    }

    let todaySteps: Int?
    let dailyStepGoal: Int
    let sevenDayAverageSteps: Int?
    let streakDays: Int
    let recentWorkouts: [WorkoutSummary]
    let distanceUnit: DistanceUnit

    init(
        todaySteps: Int?,
        dailyStepGoal: Int,
        sevenDayAverageSteps: Int?,
        streakDays: Int,
        recentWorkouts: [WorkoutSummary],
        distanceUnit: DistanceUnit = .kilometres
    ) {
        self.todaySteps = todaySteps
        self.dailyStepGoal = dailyStepGoal
        self.sevenDayAverageSteps = sevenDayAverageSteps
        self.streakDays = streakDays
        self.recentWorkouts = recentWorkouts
        self.distanceUnit = distanceUnit
    }

    func formattedSummary(localeCode: String) -> String? {
        var lines: [String] = []
        if let todaySteps {
            lines.append("Today steps: \(todaySteps) / \(dailyStepGoal) goal")
        } else {
            lines.append("Daily step goal: \(dailyStepGoal)")
        }
        if let avg = sevenDayAverageSteps, avg > 0 {
            lines.append("7-day average steps: \(avg)/day")
        }
        if streakDays > 0 {
            lines.append("Current goal streak: \(streakDays) days")
        }
        if !recentWorkouts.isEmpty {
            let unitSuffix = distanceUnit == .miles ? "mi" : "km"
            let divisor = distanceUnit == .miles ? 1_609.344 : 1_000.0
            let workoutParts = recentWorkouts.prefix(3).map { item -> String in
                let dateText = item.startedAt.formatted(.iso8601.year().month().day())
                let dist = String(format: "%.2f", max(0, item.distanceMeters) / divisor)
                let mins = Int((max(0, item.elapsedSeconds) / 60.0).rounded())
                return "\(dateText) \(item.activityRaw) \(dist)\(unitSuffix) \(mins)min"
            }
            lines.append("Recent Stepper workouts: \(workoutParts.joined(separator: "; "))")
        }
        guard !lines.isEmpty else { return nil }
        let joined = lines.joined(separator: "\n")
        return String(joined.prefix(StepperAIProxyClient.maxContextSummaryChars))
    }
}

nonisolated struct QuotaLimitInfo: Equatable, Sendable {
    let dailyLimit: Int
    let resetAt: Date?
}

@MainActor
@Observable
final class AICoachService: AICoachServing {
    static let activityContextConsentKey = "stepper.aiCoach.activityContextConsent"

    /// Conversation turns rendered by `AICoachChatView`. Error strings are never appended here.
    private(set) var transcript: [Turn] = []

    /// True while connecting to the proxy or streaming a response.
    private(set) var isThinking: Bool = false

    /// True once SSE tokens have started arriving for the active assistant turn.
    private(set) var isStreaming: Bool = false

    /// Descriptive error shown in a dedicated banner (never inside chat bubbles).
    var lastError: String?

    /// Populated when the server returns HTTP 429 (free fair-use daily quota reached).
    private(set) var quotaLimitReached: QuotaLimitInfo?

    /// Last user prompt that failed so the UI can offer one-tap Retry without duplicating turns.
    private(set) var retryablePrompt: String?

    /// Apple Guideline 5.1.3(i): defaults to `false`. Activity summary context is ONLY sent
    /// when the user explicitly opts in.
    var hasConsentedToActivityContext: Bool {
        didSet {
            defaults.set(hasConsentedToActivityContext, forKey: Self.activityContextConsentKey)
        }
    }

    @ObservationIgnored private let client: StepperAIProxyClient
    @ObservationIgnored private let remoteConfig: StepperRemoteConfig
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var activeTask: Task<String, Never>?
    @ObservationIgnored private var activeRequestID: UUID?

    init(
        client: StepperAIProxyClient = StepperAIProxyClient(),
        remoteConfig: StepperRemoteConfig? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.client = client
        self.remoteConfig = remoteConfig ?? StepperRemoteConfig.shared
        self.defaults = defaults
        self.hasConsentedToActivityContext = defaults.bool(forKey: Self.activityContextConsentKey)
    }

    var isCoachEnabled: Bool {
        remoteConfig.aiCoachEnabled
    }

    var dailyLimit: Int {
        remoteConfig.aiDailyLimit
    }

    // MARK: - AICoachServing

    @discardableResult
    func ask(_ prompt: String) async -> String {
        await ask(prompt, context: nil, localeCode: nil)
    }

    /// Sends a prompt through `stepperAiProxy` and streams tokens live into the assistant bubble.
    @discardableResult
    func ask(
        _ prompt: String,
        context: CoachContextSnapshot?,
        localeCode: String?
    ) async -> String {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isThinking else { return "" }

        // Avoid consecutive unanswered user turns when the user sends a new prompt
        // after a failure instead of tapping Retry.
        if retryablePrompt != nil, transcript.last?.role == .user {
            transcript.removeLast()
        }
        transcript.append(Turn(role: .user, text: trimmed))
        trimTranscriptIfNeeded()
        return await performRequest(
            promptForRetry: trimmed,
            context: context,
            localeCode: localeCode
        )
    }

    /// Retries the most recent failed prompt without adding a duplicate user turn.
    @discardableResult
    func retryLastFailedPrompt(
        context: CoachContextSnapshot?,
        localeCode: String?
    ) async -> String {
        guard let prompt = retryablePrompt, !isThinking else { return "" }
        if transcript.last?.role != .user {
            transcript.append(Turn(role: .user, text: prompt))
        }
        return await performRequest(
            promptForRetry: prompt,
            context: context,
            localeCode: localeCode
        )
    }

    /// Stops the active AI request/stream cleanly while keeping any text already received.
    func cancelActiveRequest() {
        activeRequestID = nil
        activeTask?.cancel()
        activeTask = nil
        if let lastIndex = transcript.indices.last, transcript[lastIndex].isStreaming {
            transcript[lastIndex].isStreaming = false
        }
        isThinking = false
        isStreaming = false
    }

    /// Clears a cached daily quota banner once the server-provided reset time has passed.
    func clearExpiredQuotaIfNeeded(now: Date = Date()) {
        guard let quota = quotaLimitReached,
              let resetAt = quota.resetAt,
              now >= resetAt else {
            return
        }
        quotaLimitReached = nil
    }

    /// Test/debug helper to seed a quota state without making a network request.
    func setQuotaLimitForTesting(_ info: QuotaLimitInfo?) {
        quotaLimitReached = info
    }

    /// Test/debug helper to simulate an active in-flight stream turn for cancellation tests.
    func seedStreamingTurnForTesting(text: String = "Partial reply") {
        transcript.append(Turn(role: .assistant, text: text, isStreaming: true))
        isThinking = true
        isStreaming = true
    }

    func resetConversation() {
        activeRequestID = nil
        activeTask?.cancel()
        activeTask = nil
        transcript.removeAll()
        isThinking = false
        isStreaming = false
        lastError = nil
        quotaLimitReached = nil
        retryablePrompt = nil
    }

    // MARK: - Streaming Execution

    private func performRequest(
        promptForRetry: String,
        context: CoachContextSnapshot?,
        localeCode: String?
    ) async -> String {
        lastError = nil
        quotaLimitReached = nil
        retryablePrompt = nil

        let resolvedLocale = resolveLocaleCode(explicit: localeCode)
        let activeLocale = Locale(identifier: resolvedLocale)

        guard remoteConfig.aiCoachEnabled else {
            lastError = StepperAIProxyError.serviceUnavailable.localizedDescription(locale: activeLocale)
            retryablePrompt = promptForRetry
            return ""
        }
        let contextSummary: String? = hasConsentedToActivityContext
            ? context?.formattedSummary(localeCode: resolvedLocale)
            : nil

        let historyPayload: [StepperAIProxyMessage] = transcript
            .suffix(StepperAIProxyClient.maxMessages)
            .map { turn in
                StepperAIProxyMessage(
                    role: turn.role == .user ? "user" : "assistant",
                    content: turn.text
                )
            }

        activeTask?.cancel()
        let requestID = UUID()
        activeRequestID = requestID

        isThinking = true
        isStreaming = false

        let task = Task<String, Never> { @MainActor [weak self] in
            guard let self else { return "" }
            defer {
                if self.activeRequestID == requestID {
                    self.isThinking = false
                    self.isStreaming = false
                    self.activeTask = nil
                    self.activeRequestID = nil
                }
            }

            var assistantTurnIndex: Int?
            var accumulated = ""

            do {
                let idToken = try await FirebaseAuthBridge.idToken()
                guard !Task.isCancelled, self.activeRequestID == requestID else { return "" }
                let appCheckToken = try await FirebaseAuthBridge.appCheckToken()
                guard !Task.isCancelled, self.activeRequestID == requestID else { return "" }
                let endpoint = self.remoteConfig.aiProxyURL

                let stream = self.client.streamReply(
                    messages: historyPayload,
                    contextSummary: contextSummary,
                    localeCode: resolvedLocale,
                    endpointURL: endpoint,
                    auth: StepperAIProxyAuth(idToken: idToken, appCheckToken: appCheckToken)
                )

                for try await delta in stream {
                    guard !Task.isCancelled, self.activeRequestID == requestID else { return accumulated }
                    if assistantTurnIndex == nil {
                        self.transcript.append(Turn(role: .assistant, text: delta, isStreaming: true))
                        assistantTurnIndex = self.transcript.count - 1
                        self.isStreaming = true
                    } else if let idx = assistantTurnIndex, self.transcript.indices.contains(idx) {
                        self.transcript[idx].text += delta
                    }
                    accumulated += delta
                }

                guard !Task.isCancelled, self.activeRequestID == requestID else { return accumulated }
                if let idx = assistantTurnIndex, self.transcript.indices.contains(idx) {
                    self.transcript[idx].isStreaming = false
                }

                if accumulated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if let idx = assistantTurnIndex, self.transcript.indices.contains(idx) {
                        self.transcript.remove(at: idx)
                    }
                    throw StepperAIProxyError.emptyResponse
                }

                self.trimTranscriptIfNeeded()
                return accumulated
            } catch is CancellationError {
                return accumulated
            } catch let proxyError as StepperAIProxyError {
                guard !Task.isCancelled, self.activeRequestID == requestID else { return accumulated }
                self.cleanupIncompleteAssistantTurn(at: assistantTurnIndex, accumulated: accumulated)
                self.handleProxyError(proxyError, prompt: promptForRetry, locale: activeLocale)
                return accumulated
            } catch let bridgeError as FirebaseBridgeError {
                guard !Task.isCancelled, self.activeRequestID == requestID else { return accumulated }
                self.cleanupIncompleteAssistantTurn(at: assistantTurnIndex, accumulated: accumulated)
                switch bridgeError {
                case .notAuthenticated:
                    self.lastError = StepperAIProxyError.authenticationRequired.localizedDescription(locale: activeLocale)
                case .missingAppCheckToken:
                    self.lastError = StepperAIProxyError.appCheckUnavailable.localizedDescription(locale: activeLocale)
                case .notConfigured, .invalidIdentityToken:
                    self.lastError = bridgeError.localizedDescription
                }
                self.retryablePrompt = promptForRetry
                return accumulated
            } catch {
                guard !Task.isCancelled, self.activeRequestID == requestID else { return accumulated }
                self.cleanupIncompleteAssistantTurn(at: assistantTurnIndex, accumulated: accumulated)
                self.lastError = error.localizedDescription
                self.retryablePrompt = promptForRetry
                return accumulated
            }
        }

        activeTask = task
        return await task.value
    }

    private func cleanupIncompleteAssistantTurn(at index: Int?, accumulated: String) {
        guard let index, transcript.indices.contains(index) else { return }
        if accumulated.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            transcript.remove(at: index)
        } else {
            transcript[index].isStreaming = false
        }
    }

    private func handleProxyError(_ error: StepperAIProxyError, prompt: String, locale: Locale) {
        switch error {
        case .dailyQuotaReached(let limit, let resetAt):
            quotaLimitReached = QuotaLimitInfo(dailyLimit: limit, resetAt: resetAt)
            lastError = nil
            retryablePrompt = nil
        default:
            lastError = error.localizedDescription(locale: locale)
            retryablePrompt = prompt
        }
    }

    private func trimTranscriptIfNeeded() {
        if transcript.count > 24 {
            transcript.removeFirst(transcript.count - 24)
        }
    }

    private func resolveLocaleCode(explicit: String?) -> String {
        if let explicit, !explicit.isEmpty {
            return explicit.lowercased().hasPrefix("ru") ? "ru" : "en"
        }
        let resolved = LocalizedUnits.resolvedAppLocale(defaults: defaults)
        return LocalizedUnits.isRussian(resolved) ? "ru" : "en"
    }

    // MARK: - Types

    struct Turn: Identifiable, Equatable, Sendable {
        let id: UUID
        let role: Role
        var text: String
        var isStreaming: Bool

        init(
            id: UUID = UUID(),
            role: Role,
            text: String,
            isStreaming: Bool = false
        ) {
            self.id = id
            self.role = role
            self.text = text
            self.isStreaming = isStreaming
        }

        enum Role: Sendable { case user, assistant }
    }
}
