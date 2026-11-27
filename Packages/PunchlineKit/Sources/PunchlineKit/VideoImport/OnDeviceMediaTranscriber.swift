import AVFoundation
import Foundation
import Speech

public enum OnDeviceTranscriptionError: LocalizedError, Sendable {
    case downloadFailed(String)
    case audioExtractionFailed(String)
    case speechPermissionDenied
    case speechRecognizerUnavailable
    case emptyTranscript

    public var errorDescription: String? {
        switch self {
        case .downloadFailed(let detail):
            return "Could not download media file: \(detail)"
        case .audioExtractionFailed(let detail):
            return "Could not extract audio track from video: \(detail)"
        case .speechPermissionDenied:
            return "Speech Recognition permission is required to transcribe videos on-device. Enable it in Settings."
        case .speechRecognizerUnavailable:
            return "On-device speech transcription is currently unavailable for this locale."
        case .emptyTranscript:
            return "No spoken words were detected in this audio track."
        }
    }
}

/// Extracts audio from direct media URLs or local video files and transcribes
/// on-device using iOS 26+/27 `SpeechAnalyzer` + `SpeechTranscriber`, with
/// `SFSpeechRecognizer` fallback when needed.
public struct OnDeviceMediaTranscriber: Sendable {
    public init() {}

    public func transcribe(mediaURL: URL, locale: Locale = .current) async throws -> String {
        let localURL: URL
        var tempFiles: [URL] = []

        defer {
            for file in tempFiles {
                try? FileManager.default.removeItem(at: file)
            }
        }

        if mediaURL.isFileURL {
            localURL = mediaURL
        } else {
            let downloaded = try await downloadRemoteMedia(mediaURL)
            tempFiles.append(downloaded)
            localURL = downloaded
        }

        let audioURL = try await ensureAudioFile(from: localURL)
        if audioURL != localURL {
            tempFiles.append(audioURL)
        }

        // Primary: Modern iOS 26/27 SpeechAnalyzer + SpeechTranscriber
        if SpeechTranscriber.isAvailable {
            do {
                let transcript = try await transcribeWithSpeechAnalyzer(audioURL: audioURL, locale: locale)
                if !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return transcript
                }
            } catch {
                // Fall back cleanly to SFSpeechRecognizer if SpeechAnalyzer asset isn't ready
            }
        }

        // Secondary: Classic SFSpeechURLRecognitionRequest
        return try await transcribeWithLegacySpeechRecognizer(audioURL: audioURL, locale: locale)
    }

    private func downloadRemoteMedia(_ url: URL) async throws -> URL {
        let (tempURL, response): (URL, URLResponse)
        do {
            (tempURL, response) = try await URLSession.shared.download(from: url)
        } catch {
            throw OnDeviceTranscriptionError.downloadFailed(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw OnDeviceTranscriptionError.downloadFailed("Server returned a non-success status.")
        }

        let ext = url.pathExtension.isEmpty ? "mp4" : url.pathExtension
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("punchline-media-\(UUID().uuidString).\(ext)")
        try FileManager.default.moveItem(at: tempURL, to: destination)
        return destination
    }

    private func ensureAudioFile(from mediaURL: URL) async throws -> URL {
        let audioExtensions: Set<String> = ["m4a", "mp3", "wav", "aac", "caf", "aiff"]
        if audioExtensions.contains(mediaURL.pathExtension.lowercased()) {
            return mediaURL
        }

        let asset = AVURLAsset(url: mediaURL)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        guard !audioTracks.isEmpty else {
            throw OnDeviceTranscriptionError.audioExtractionFailed("This video has no audio track.")
        }

        guard let exportSession = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw OnDeviceTranscriptionError.audioExtractionFailed("Unable to initialize audio exporter.")
        }

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("punchline-audio-\(UUID().uuidString).m4a")
        try? FileManager.default.removeItem(at: outputURL)

        do {
            try await exportSession.export(to: outputURL, as: .m4a)
            return outputURL
        } catch {
            throw OnDeviceTranscriptionError.audioExtractionFailed(error.localizedDescription)
        }
    }

    private func transcribeWithSpeechAnalyzer(audioURL: URL, locale: Locale) async throws -> String {
        let resolvedLocale: Locale
        if let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
            resolvedLocale = supported
        } else if let english = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en_US")) {
            resolvedLocale = english
        } else {
            throw OnDeviceTranscriptionError.speechRecognizerUnavailable
        }

        let transcriber = SpeechTranscriber(locale: resolvedLocale, preset: .transcription)

        let status = await AssetInventory.status(forModules: [transcriber])
        if status == .supported {
            if let installer = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                try await installer.downloadAndInstall()
            }
        }

        let audioFile = try AVAudioFile(forReading: audioURL)
        let analyzer = SpeechAnalyzer(modules: [transcriber])

        let readerTask = Task<String, Error> {
            var segments: [String] = []
            for try await result in transcriber.results {
                let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty {
                    segments.append(text)
                }
            }
            return segments.joined(separator: " ")
        }

        if let lastSample = try await analyzer.analyzeSequence(from: audioFile) {
            try await analyzer.finalizeAndFinish(through: lastSample)
        } else {
            await analyzer.cancelAndFinishNow()
        }

        let transcript = try await readerTask.value
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !transcript.isEmpty else {
            throw OnDeviceTranscriptionError.emptyTranscript
        }
        return transcript
    }

    private func transcribeWithLegacySpeechRecognizer(audioURL: URL, locale: Locale) async throws -> String {
        let authStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
        guard authStatus == .authorized else {
            throw OnDeviceTranscriptionError.speechPermissionDenied
        }

        guard let recognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable else {
            throw OnDeviceTranscriptionError.speechRecognizerUnavailable
        }

        let request = SFSpeechURLRecognitionRequest(url: audioURL)
        request.shouldReportPartialResults = false
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        return try await withCheckedThrowingContinuation { continuation in
            var didResume = false
            recognizer.recognitionTask(with: request) { result, error in
                guard !didResume else { return }
                if let error {
                    didResume = true
                    continuation.resume(throwing: error)
                    return
                }
                if let result, result.isFinal {
                    didResume = true
                    let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    if text.isEmpty {
                        continuation.resume(throwing: OnDeviceTranscriptionError.emptyTranscript)
                    } else {
                        continuation.resume(returning: text)
                    }
                }
            }
        }
    }
}
