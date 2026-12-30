//
//  StepperAIProxyClient.swift
//  Stepper
//
//  Cost-safe Server-Sent Events (SSE) client for the `stepperAiProxy` Cloud Function
//  on `serzhanovich-ecosystem-ce700`. Authenticates every request with a Firebase ID
//  token (`Authorization: Bearer ...`) and an attested Firebase App Check token
//  (`X-Firebase-AppCheck`), streaming `data: {"delta":"..."}` frames via
//  `URLSession.shared.bytes(for:)` into an `AsyncThrowingStream<String, Error>`.
//

import Foundation

nonisolated struct StepperAIProxyMessage: Codable, Equatable, Sendable {
    let role: String
    let content: String
}

nonisolated struct StepperAIProxyRequest: Encodable, Sendable {
    let messages: [StepperAIProxyMessage]
    let contextSummary: String?
    let locale: String
}

nonisolated enum StepperAIProxyError: Error, LocalizedError, Equatable, Sendable {
    case authenticationRequired
    case appCheckUnavailable
    case dailyQuotaReached(limit: Int, resetAt: Date?)
    case serviceUnavailable
    case streamInterrupted
    case httpStatus(code: Int, message: String?)
    case emptyResponse

    var errorDescription: String? {
        localizedDescription(locale: LocalizedUnits.resolvedAppLocale())
    }

    func localizedDescription(locale: Locale) -> String {
        switch self {
        case .authenticationRequired:
            return LocalizedUnits.localized(
                "ai.coach.error.authRequired",
                locale: locale,
                defaultValue: "Sign in with Apple to chat with AI Coach."
            )
        case .appCheckUnavailable:
            return LocalizedUnits.localized(
                "ai.coach.error.appCheckUnavailable",
                locale: locale,
                defaultValue: "Device verification is temporarily unavailable. Please try again."
            )
        case .dailyQuotaReached(let limit, _):
            return Self.localizedDailyQuotaMessage(limit: limit, locale: locale)
        case .serviceUnavailable:
            return LocalizedUnits.localized(
                "ai.coach.error.serviceUnavailable",
                locale: locale,
                defaultValue: "AI Coach is temporarily unavailable. Please try again later."
            )
        case .streamInterrupted:
            return LocalizedUnits.localized(
                "ai.coach.error.streamInterrupted",
                locale: locale,
                defaultValue: "The response stream was interrupted. Tap Retry to try again."
            )
        case .httpStatus(_, let message):
            if let message, !message.isEmpty {
                return message
            }
            return LocalizedUnits.localized(
                "ai.coach.error.httpStatus",
                locale: locale,
                defaultValue: "AI Coach could not complete your request."
            )
        case .emptyResponse:
            return LocalizedUnits.localized(
                "ai.coach.error.emptyResponse",
                locale: locale,
                defaultValue: "AI Coach returned an empty response. Please try again."
            )
        }
    }

    private static func localizedDailyQuotaMessage(limit: Int, locale: Locale) -> String {
        let key = "ai.coach.error.dailyQuotaReached %lld"
        let formatted = LocalizedUnits.localizedFormat(key, locale: locale, arguments: [Int64(limit)])
        if formatted == key || formatted.hasPrefix("ai.coach.error.dailyQuotaReached ") || formatted.isEmpty {
            if LocalizedUnits.isRussian(locale) {
                return "Достигнут дневной лимит (\(limit)). Попробуйте снова завтра."
            }
            return limit == 1
                ? "Daily limit reached (1 message). Try again tomorrow."
                : "Daily limit reached (\(limit) messages). Try again tomorrow."
        }
        return formatted
    }
}

nonisolated enum StepperSSEFrame: Equatable, Sendable {
    case delta(String)
    case done
}

nonisolated struct StepperAIProxyAuth: Sendable {
    let idToken: String
    let appCheckToken: String
}

nonisolated struct StepperAIProxyClient: Sendable {
    static let maxMessages = 12
    static let maxMessageChars = 1_500
    static let maxContextSummaryChars = 1_200

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// Streams assistant text deltas from `stepperAiProxy`.
    func streamReply(
        messages: [StepperAIProxyMessage],
        contextSummary: String?,
        localeCode: String,
        endpointURL: URL,
        auth: StepperAIProxyAuth
    ) -> AsyncThrowingStream<String, Error> {
        let normalizedMessages = Self.normalizeMessages(messages)
        let normalizedContext = Self.normalizeContextSummary(contextSummary)
        let normalizedLocale = localeCode.lowercased().hasPrefix("ru") ? "ru" : "en"

        let payload = StepperAIProxyRequest(
            messages: normalizedMessages,
            contextSummary: normalizedContext,
            locale: normalizedLocale
        )

        let session = self.session

        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var request = URLRequest(url: endpointURL)
                    request.httpMethod = "POST"
                    request.timeoutInterval = 65
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    request.setValue("Bearer \(auth.idToken)", forHTTPHeaderField: "Authorization")
                    request.setValue(auth.appCheckToken, forHTTPHeaderField: "X-Firebase-AppCheck")
                    request.httpBody = try JSONEncoder().encode(payload)

                    let (bytes, response) = try await session.bytes(for: request)
                    guard let httpResponse = response as? HTTPURLResponse else {
                        throw StepperAIProxyError.httpStatus(code: 0, message: nil)
                    }

                    if !(200...299).contains(httpResponse.statusCode) {
                        var errorData = Data()
                        for try await byte in bytes {
                            errorData.append(byte)
                            if errorData.count >= 8_192 { break }
                        }
                        throw Self.mapHTTPError(statusCode: httpResponse.statusCode, body: errorData)
                    }

                    var yieldedAny = false
                    for try await line in bytes.lines {
                        if Task.isCancelled {
                            continuation.finish()
                            return
                        }
                        if let frame = try Self.parseSSELine(line) {
                            switch frame {
                            case .delta(let text):
                                yieldedAny = true
                                continuation.yield(text)
                            case .done:
                                if !yieldedAny {
                                    continuation.finish(throwing: StepperAIProxyError.emptyResponse)
                                } else {
                                    continuation.finish()
                                }
                                return
                            }
                        }
                    }

                    if !yieldedAny {
                        continuation.finish(throwing: StepperAIProxyError.emptyResponse)
                    } else {
                        continuation.finish()
                    }
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    // MARK: - SSE & Error Parsing

    static func parseSSELine(_ rawLine: String) throws -> StepperSSEFrame? {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix(":"), trimmed.hasPrefix("data:") else {
            return nil
        }
        let payload = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
        guard !payload.isEmpty else { return nil }
        if payload == "[DONE]" {
            return .done
        }

        guard let data = payload.data(using: .utf8),
              let envelope = try? JSONDecoder().decode(SSEDataEnvelope.self, from: data) else {
            return nil
        }

        if envelope.error != nil {
            throw StepperAIProxyError.streamInterrupted
        }
        if let delta = envelope.delta, !delta.isEmpty {
            return .delta(delta)
        }
        return nil
    }

    private static func mapHTTPError(statusCode: Int, body: Data) -> StepperAIProxyError {
        let parsed = try? JSONDecoder().decode(ProxyErrorEnvelope.self, from: body)

        switch statusCode {
        case 401:
            if parsed?.error == "missing_app_check"
                || parsed?.error == "invalid_app_check"
                || parsed?.error == "invalid_app_check_app" {
                return .appCheckUnavailable
            }
            return .authenticationRequired

        case 429:
            let limit = parsed?.limit ?? StepperRemoteConfig.defaultAIDailyLimit
            let resetAt = parsed?.resetAt.flatMap(Self.parseISO8601Date)
            return .dailyQuotaReached(limit: limit, resetAt: resetAt)

        case 503:
            return .serviceUnavailable

        default:
            return .httpStatus(code: statusCode, message: parsed?.message)
        }
    }

    static func parseISO8601Date(_ raw: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: raw)
    }

    private static func normalizeMessages(_ messages: [StepperAIProxyMessage]) -> [StepperAIProxyMessage] {
        let filtered = messages.compactMap { item -> StepperAIProxyMessage? in
            let role = item.role == "assistant" ? "assistant" : "user"
            let trimmed = item.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            return StepperAIProxyMessage(
                role: role,
                content: String(trimmed.prefix(maxMessageChars))
            )
        }
        return Array(filtered.suffix(maxMessages))
    }

    private static func normalizeContextSummary(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(maxContextSummaryChars))
    }

    // MARK: - Private Envelopes

    private struct SSEDataEnvelope: Decodable {
        let delta: String?
        let model: String?
        let error: String?
    }

    private struct ProxyErrorEnvelope: Decodable {
        let error: String?
        let message: String?
        let limit: Int?
        let used: Int?
        let retryAfter: Int?
        let resetAt: String?
    }
}
