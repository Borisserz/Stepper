//
//  AICoachService.swift
//  Stepper
//
//  Injectable AI Coach service (zero singleton). Keeps `#if canImport(FirebaseAI)`
//  guards compiling cleanly in Wave 1 until the OpenRouter Cloud Function proxy
//  and Firebase SPM linking land in Wave B2.
//

import Foundation
import Observation

#if canImport(FirebaseAI)
import FirebaseAI
#endif

@MainActor
@Observable
final class AICoachService: AICoachServing {
    init() {}

    /// Last few exchanges so the model has continuity inside a session.
    private(set) var transcript: [Turn] = []

    /// True while a request is in flight.
    private(set) var isThinking: Bool = false

    var lastError: String?

    /// Sends a user message and returns the assistant reply.
    @discardableResult
    func ask(_ prompt: String) async -> String {
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        transcript.append(.init(role: .user, text: trimmed))

        let reply = await sendThroughBackend(history: transcript)
        transcript.append(.init(role: .assistant, text: reply))

        if transcript.count > 24 {
            transcript.removeFirst(transcript.count - 24)
        }
        return reply
    }

    func resetConversation() {
        transcript.removeAll()
        lastError = nil
    }

    // MARK: - Backend

    private func sendThroughBackend(history: [Turn]) async -> String {
        #if canImport(FirebaseAI)
        guard FirebaseBootstrap.isConfigured else {
            return Self.offlineFallback
        }
        isThinking = true
        defer { isThinking = false }

        let ai = FirebaseAI.firebaseAI(backend: .vertexAI())
        let model = ai.generativeModel(
            modelName: "gemini-2.5-flash",
            systemInstruction: ModelContent(role: "system", parts: [TextPart(Self.systemPrompt)])
        )

        let contents: [ModelContent] = history.map { turn in
            let role = turn.role == .user ? "user" : "model"
            return ModelContent(role: role, parts: [TextPart(turn.text)])
        }

        do {
            let response = try await model.generateContent(contents)
            let text = response.text ?? ""
            if text.isEmpty {
                lastError = "Empty response"
                return Self.offlineFallback
            }
            lastError = nil
            return text
        } catch {
            lastError = error.localizedDescription
            return Self.offlineFallback
        }
        #else
        _ = history
        return Self.offlineFallback
        #endif
    }

    // MARK: - Prompts & fallbacks

    private static let systemPrompt = """
    You are Stepper's AI Coach — an in-app fitness coach for runners
    and walkers. Be concise (2-4 sentences max), motivating, and specific.
    Reply in the same language as the user. Never invent metrics that the
    user didn't share. Refuse anything unrelated to fitness, recovery,
    nutrition, or running form. Never give medical advice — defer to a
    professional for injuries.
    """

    private static let offlineFallback = "AI Coach пока недоступен — попробуй позже."

    // MARK: - Types

    struct Turn: Identifiable, Equatable, Sendable {
        let id = UUID()
        let role: Role
        let text: String

        enum Role: Sendable { case user, assistant }
    }
}
