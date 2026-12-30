//
//  SpeechManager.swift
//  Stepper
//
//  Observable voice-to-text manager with a thread-safe audio render tap bridge
//  (zero @MainActor capture on the real-time audio thread) and dynamic Locale support.
//

import AVFoundation
import Foundation
import Observation
import os
@preconcurrency import Speech

/// Safety invariant: `SFSpeechAudioBufferRecognitionRequest.append(_:)` is explicitly
/// designed by Apple to be called on AVAudioEngine's real-time audio render thread.
private nonisolated struct SpeechRequestBox: @unchecked Sendable {
    let request: SFSpeechAudioBufferRecognitionRequest?
}

/// Bridges AVAudioEngine's real-time render thread to `SFSpeechAudioBufferRecognitionRequest`
/// without capturing `@MainActor`-isolated state on the audio thread.
private nonisolated final class AudioTapBridge: @unchecked Sendable {
    private let requestLock = OSAllocatedUnfairLock<SpeechRequestBox>(initialState: SpeechRequestBox(request: nil))

    func setRequest(_ request: SFSpeechAudioBufferRecognitionRequest?) {
        let box = SpeechRequestBox(request: request)
        requestLock.withLock { $0 = box }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        let box = requestLock.withLock { $0 }
        box.request?.append(buffer)
    }

    func installTap(on inputNode: AVAudioInputNode, format: AVAudioFormat) {
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.append(buffer)
        }
    }
}

@MainActor
@Observable
final class SpeechManager {
    var recognizedText: String = ""
    private(set) var isRecording: Bool = false
    /// Set when the user denied either Speech Recognition or Microphone permission.
    var permissionDenied: Bool = false
    var lastError: String?

    private var defaultLocale: Locale
    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let audioEngine = AVAudioEngine()
    private let tapBridge = AudioTapBridge()

    init(locale: Locale = .current) {
        self.defaultLocale = locale
        self.speechRecognizer = SFSpeechRecognizer(locale: locale)
    }

    func updateLocale(_ locale: Locale) {
        defaultLocale = locale
        if !isRecording {
            speechRecognizer = SFSpeechRecognizer(locale: locale)
        }
    }

    func startRecording(locale: Locale? = nil) {
        let activeLocale = locale ?? defaultLocale
        if speechRecognizer?.locale != activeLocale {
            speechRecognizer = SFSpeechRecognizer(locale: activeLocale)
        }
        lastError = nil

        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch status {
                case .authorized:
                    self.requestMicrophoneAndBegin()
                case .denied, .restricted:
                    self.permissionDenied = true
                case .notDetermined:
                    break
                @unknown default:
                    self.permissionDenied = true
                }
            }
        }
    }

    func stopRecording() {
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)
        tapBridge.setRequest(nil)
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Internals

    private func requestMicrophoneAndBegin() {
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if granted {
                    self.setupRecording()
                } else {
                    self.permissionDenied = true
                }
            }
        }
    }

    private func setupRecording() {
        if audioEngine.isRunning {
            stopRecording()
            return
        }

        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            lastError = LocalizedUnits.localized(
                "ai.coach.mic.speechUnavailable",
                locale: defaultLocale,
                defaultValue: "Speech recognition is currently unavailable. Please try again later or type your message."
            )
            return
        }

        recognizedText = ""
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            lastError = error.localizedDescription
            return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        recognitionRequest = request
        tapBridge.setRequest(request)

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        guard recordingFormat.sampleRate > 0 && recordingFormat.channelCount > 0 else {
            tapBridge.setRequest(nil)
            recognitionRequest = nil
            try? audioSession.setActive(false, options: .notifyOthersOnDeactivation)
            lastError = LocalizedUnits.localized(
                "ai.coach.mic.unavailable",
                locale: defaultLocale,
                defaultValue: "Microphone input is currently unavailable. Check your audio device and try again."
            )
            return
        }
        tapBridge.installTap(on: inputNode, format: recordingFormat)

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            lastError = error.localizedDescription
            stopRecording()
            return
        }
        isRecording = true

        recognitionTask = speechRecognizer?.recognitionTask(with: request) { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let errorMessage = error?.localizedDescription
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let text {
                    self.recognizedText = text
                }
                if let errorMessage {
                    self.lastError = errorMessage
                }
                if errorMessage != nil || isFinal {
                    self.stopRecording()
                }
            }
        }
    }
}
