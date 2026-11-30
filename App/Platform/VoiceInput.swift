import AVFoundation
import EponaKit
import Speech
import SwiftUI

/// Dictation for "ask your business": on-device recognition only (`requiresOnDeviceRecognition`),
/// so the audio never leaves the phone. Starts only from a tap; stops on silence or a second tap.
@MainActor
@Observable
final class VoiceInput {
    enum State: Equatable { case idle, listening, unavailable, denied }

    private(set) var state: State = .idle
    private(set) var transcript = ""
    private var session: SpeechSession?

    func toggle(locale: AppLocale) async {
        if state == .listening {
            stop()
            return
        }
        guard await Self.authorize() else {
            state = .denied
            return
        }
        let identifier = locale == .en ? "en-US" : "he-IL"
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: identifier)),
              recognizer.isAvailable, recognizer.supportsOnDeviceRecognition
        else {
            state = .unavailable
            return
        }
        transcript = ""
        let session = SpeechSession(recognizer: recognizer) { [weak self] text, done in
            Task { @MainActor in
                guard let self else { return }
                if let text { self.transcript = text }
                if done { self.stop() }
            }
        }
        do {
            try session.start()
            self.session = session
            state = .listening
        } catch {
            state = .unavailable
        }
    }

    func stop() {
        session?.stop()
        session = nil
        if state == .listening { state = .idle }
    }

    private static func authorize() async -> Bool {
        let speech = await withCheckedContinuation { (cont: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
        guard speech == .authorized else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }
}

/// The audio engine and recognition task. Not actor-isolated on purpose: the tap and the result
/// handler run on audio/recognition queues; only the `onUpdate` callback crosses to the UI.
private final class SpeechSession: @unchecked Sendable {
    private let recognizer: SFSpeechRecognizer
    private let engine = AVAudioEngine()
    private let request = SFSpeechAudioBufferRecognitionRequest()
    private var task: SFSpeechRecognitionTask?
    private let onUpdate: @Sendable (String?, Bool) -> Void

    init(recognizer: SFSpeechRecognizer, onUpdate: @escaping @Sendable (String?, Bool) -> Void) {
        self.recognizer = recognizer
        self.onUpdate = onUpdate
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
    }

    func start() throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .measurement, options: .duckOthers)
        try audio.setActive(true, options: .notifyOthersOnDeactivation)
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        // The request is fed only from the audio tap and ended in `stop()`, after the tap is gone.
        nonisolated(unsafe) let request = self.request
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        engine.prepare()
        try engine.start()
        let onUpdate = self.onUpdate
        task = recognizer.recognitionTask(with: request) { result, error in
            let done = error != nil || (result?.isFinal ?? false)
            onUpdate(result?.bestTranscription.formattedString, done)
        }
    }

    func stop() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request.endAudio()
        task?.finish()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
