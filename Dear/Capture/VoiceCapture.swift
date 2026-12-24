import AVFoundation
import Foundation
import Observation
import Speech

enum VoiceCaptureError: LocalizedError, Equatable {
    case microphoneDenied
    case speechPermissionDenied
    case onDeviceUnavailable
    case recordingFailed(String)
    case transcriptionFailed(String)
    case emptyTranscript

    var errorDescription: String? {
        switch self {
        case .microphoneDenied:
            return "Microphone access is off. Allow Dear in System Settings to record voice notes."
        case .speechPermissionDenied:
            return "Speech recognition access is off. Allow Dear in System Settings to transcribe on this device."
        case .onDeviceUnavailable:
            return "On-device speech recognition is not available for this language on this device."
        case .recordingFailed(let detail):
            return "Could not record audio: \(detail)"
        case .transcriptionFailed(let detail):
            return "Could not transcribe audio: \(detail)"
        case .emptyTranscript:
            return "No speech was detected in the recording."
        }
    }
}

protocol VoiceTranscriber: Sendable {
    func transcribe(audioURL: URL) async throws -> String
}

/// Converts a recorded audio clip into an Inbox note on device and drops the temporary audio file
/// so notes stay plain Markdown well below the 1 MB CloudKit record limit.
enum VoiceCaptureNote {
    static func formatBody(transcript: String) -> String {
        transcript.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @MainActor
    @discardableResult
    static func save(
        audioURL: URL,
        transcriber: any VoiceTranscriber,
        actions: NoteActions,
        deleteAudio: Bool = true
    ) async throws -> LibraryNote {
        defer {
            if deleteAudio {
                try? FileManager.default.removeItem(at: audioURL)
            }
        }
        let raw = try await transcriber.transcribe(audioURL: audioURL)
        let body = formatBody(transcript: raw)
        guard !body.isEmpty else { throw VoiceCaptureError.emptyTranscript }
        let title = NoteEdits.fallbackTitle(body)
        return try actions.create(title: title, body: body, folder: NoteActions.inboxFolder)
    }
}

/// On-device transcription backed by Apple's Speech framework.
/// Always sets `requiresOnDeviceRecognition = true` so audio never leaves the device.
struct AppleSpeechTranscriber: VoiceTranscriber {
    let locale: Locale

    init(locale: Locale = .current) {
        self.locale = locale
    }

    static func requestAuthorization() async -> Bool {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current == .authorized { return true }
        if current == .denied || current == .restricted { return false }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    func transcribe(audioURL: URL) async throws -> String {
        guard await Self.requestAuthorization() else {
            throw VoiceCaptureError.speechPermissionDenied
        }
        guard let recognizer = SFSpeechRecognizer(locale: locale),
              recognizer.isAvailable,
              recognizer.supportsOnDeviceRecognition else {
            throw VoiceCaptureError.onDeviceUnavailable
        }

        let request = SFSpeechURLRecognitionRequest(url: audioURL)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        if #available(macOS 15.0, iOS 18.0, *) {
            request.addsPunctuation = true
        }

        return try await withCheckedThrowingContinuation { continuation in
            var resumed = false
            var task: SFSpeechRecognitionTask?
            task = recognizer.recognitionTask(with: request) { result, error in
                guard !resumed else { return }
                if let error {
                    resumed = true
                    task?.cancel()
                    continuation.resume(throwing: VoiceCaptureError.transcriptionFailed(error.localizedDescription))
                    return
                }
                if let result, result.isFinal {
                    resumed = true
                    continuation.resume(returning: result.bestTranscription.formattedString)
                }
            }
        }
    }
}

@MainActor
@Observable
final class VoiceRecorder {
    private(set) var isRecording = false
    private(set) var isTranscribing = false
    private(set) var elapsed: TimeInterval = 0
    var errorMessage: String?

    private var engine: AVAudioEngine?
    private var audioFile: AVAudioFile?
    private var recordingURL: URL?
    private var timerTask: Task<Void, Never>?

    var formattedElapsed: String {
        let total = Int(elapsed)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    func start() async {
        guard !isRecording, !isTranscribing else { return }
        errorMessage = nil

        let micAllowed = await AVAudioApplication.requestRecordPermission()
        guard micAllowed else {
            errorMessage = VoiceCaptureError.microphoneDenied.localizedDescription
            return
        }

        let speechAllowed = await AppleSpeechTranscriber.requestAuthorization()
        guard speechAllowed else {
            errorMessage = VoiceCaptureError.speechPermissionDenied.localizedDescription
            return
        }

        #if os(iOS)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .duckOthers])
            try session.setActive(true)
        } catch {
            errorMessage = VoiceCaptureError.recordingFailed(error.localizedDescription).localizedDescription
            return
        }
        #endif

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dear-voice-\(UUID().uuidString)")
            .appendingPathExtension("caf")

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else {
            errorMessage = VoiceCaptureError.recordingFailed("No active microphone input.").localizedDescription
            return
        }

        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                try? file.write(from: buffer)
            }
            engine.prepare()
            try engine.start()

            self.engine = engine
            self.audioFile = file
            self.recordingURL = url
            self.elapsed = 0
            self.isRecording = true

            timerTask = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard let self, self.isRecording else { break }
                    self.elapsed += 0.25
                }
            }
        } catch {
            input.removeTap(onBus: 0)
            try? FileManager.default.removeItem(at: url)
            errorMessage = VoiceCaptureError.recordingFailed(error.localizedDescription).localizedDescription
        }
    }

    func stopAndTranscribe(transcriber: any VoiceTranscriber = AppleSpeechTranscriber()) async -> String? {
        guard isRecording else { return nil }
        let url = finishRecording()
        guard let url else { return nil }

        isTranscribing = true
        defer {
            isTranscribing = false
            try? FileManager.default.removeItem(at: url)
        }

        do {
            let raw = try await transcriber.transcribe(audioURL: url)
            let cleaned = VoiceCaptureNote.formatBody(transcript: raw)
            guard !cleaned.isEmpty else {
                errorMessage = VoiceCaptureError.emptyTranscript.localizedDescription
                return nil
            }
            return cleaned
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func cancel() {
        if let url = finishRecording() {
            try? FileManager.default.removeItem(at: url)
        }
        errorMessage = nil
    }

    private func finishRecording() -> URL? {
        timerTask?.cancel()
        timerTask = nil
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        audioFile = nil
        isRecording = false
        let url = recordingURL
        recordingURL = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
        return url
    }
}
