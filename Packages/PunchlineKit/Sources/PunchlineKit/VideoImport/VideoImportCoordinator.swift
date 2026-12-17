import Foundation
import Observation

public enum VideoImportPhase: Sendable, Equatable {
    case idle
    case fetching(String)
    case transcribing
    case extractingJokes
    case ready(transcript: String, drafts: [ExtractedJokeDraft], sourceURL: String?)
    case failed(message: String, suggestsBackend: Bool)
}

@Observable
@MainActor
public final class VideoImportCoordinator {
    public var phase: VideoImportPhase = .idle

    private let youtubeFetcher: YouTubeTranscriptFetcher
    private let mediaTranscriber: OnDeviceMediaTranscriber
    private let backendExtractor: BackendVideoExtractor
    private let intelligence: JokeIntelligenceService

    public init(
        youtubeFetcher: YouTubeTranscriptFetcher = YouTubeTranscriptFetcher(),
        mediaTranscriber: OnDeviceMediaTranscriber = OnDeviceMediaTranscriber(),
        backendExtractor: BackendVideoExtractor = BackendVideoExtractor(),
        intelligence: JokeIntelligenceService = JokeIntelligenceService()
    ) {
        self.youtubeFetcher = youtubeFetcher
        self.mediaTranscriber = mediaTranscriber
        self.backendExtractor = backendExtractor
        self.intelligence = intelligence
    }

    public func reset() {
        phase = .idle
    }

    public func importFromURL(
        _ rawURL: String,
        backendEndpoint: String? = nil,
        backendToken: String? = nil
    ) async {
        let classification = VideoURLClassifier.classify(rawURL)
        let configuredBackend = backendEndpoint?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasBackend = !(configuredBackend ?? "").isEmpty

        switch classification {
        case .invalid:
            phase = .failed(
                message: "Please enter a valid video URL (e.g. YouTube link or direct .mp4/.mov media link).",
                suggestsBackend: false
            )

        case .directMedia(let url):
            phase = .fetching("Downloading media file...")
            do {
                phase = .transcribing
                let transcript = try await mediaTranscriber.transcribe(mediaURL: url)
                await extractAndFinish(transcript: transcript, sourceURL: url.absoluteString)
            } catch {
                phase = .failed(message: error.localizedDescription, suggestsBackend: false)
            }

        case .youtube(let videoID, let url):
            phase = .fetching("Fetching YouTube captions...")
            do {
                let transcript = try await youtubeFetcher.fetchTranscript(videoID: videoID)
                await extractAndFinish(transcript: transcript, sourceURL: url.absoluteString)
            } catch {
                if hasBackend, let endpoint = configuredBackend {
                    let statusMessage = Self.youtubeFallbackStatusMessage(for: error)
                    await runBackendExtraction(
                        url: url,
                        endpoint: endpoint,
                        token: backendToken,
                        statusMessage: statusMessage
                    )
                } else {
                    phase = .failed(message: error.localizedDescription, suggestsBackend: true)
                }
            }

        case .unsupportedSocial(let platform, let url):
            if hasBackend, let endpoint = configuredBackend {
                await runBackendExtraction(url: url, endpoint: endpoint, token: backendToken)
            } else {
                phase = .failed(
                    message: "\(platform) doesn't expose raw audio or captions directly to iOS apps. Save/screen-record the clip and import via Video File, paste its transcript, or connect a companion yt-dlp + Whisper backend in Settings.",
                    suggestsBackend: true
                )
            }

        case .unknownWeb(let url):
            if hasBackend, let endpoint = configuredBackend {
                await runBackendExtraction(url: url, endpoint: endpoint, token: backendToken)
            } else {
                phase = .failed(
                    message: "This link isn't a direct video file (.mp4/.mov) or recognized YouTube link. Paste the transcript, import a local video file, or configure a custom video-extractor backend in Settings.",
                    suggestsBackend: true
                )
            }
        }
    }

    public func importFromLocalVideo(_ fileURL: URL) async {
        phase = .transcribing
        do {
            let transcript = try await mediaTranscriber.transcribe(mediaURL: fileURL)
            await extractAndFinish(transcript: transcript, sourceURL: nil)
        } catch {
            phase = .failed(message: error.localizedDescription, suggestsBackend: false)
        }
    }

    public func importFromTranscript(_ transcript: String, sourceURL: String? = nil) async {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            phase = .failed(message: "Paste a transcript first so Punchline can extract the joke.", suggestsBackend: false)
            return
        }
        await extractAndFinish(transcript: trimmed, sourceURL: sourceURL)
    }

    private func runBackendExtraction(
        url: URL,
        endpoint: String,
        token: String?,
        statusMessage: String = "Sending link to your extractor backend..."
    ) async {
        phase = .fetching(statusMessage)
        do {
            let response = try await backendExtractor.extract(
                videoURL: url,
                endpointString: endpoint,
                bearerToken: token
            )
            if let backendJokes = response.jokes, !backendJokes.isEmpty {
                let drafts = backendJokes.map { item in
                    ExtractedJokeDraft(
                        title: item.title ?? "",
                        fullText: item.fullText,
                        setup: item.setup ?? "",
                        punchline: item.punchline ?? "",
                        themes: item.themes ?? [],
                        tags: item.tags ?? []
                    )
                }
                phase = .ready(
                    transcript: response.transcript ?? "",
                    drafts: drafts,
                    sourceURL: url.absoluteString
                )
            } else if let transcript = response.transcript, !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                await extractAndFinish(transcript: transcript, sourceURL: url.absoluteString)
            } else {
                phase = .failed(message: "Backend returned neither jokes nor a transcript.", suggestsBackend: false)
            }
        } catch {
            phase = .failed(message: error.localizedDescription, suggestsBackend: false)
        }
    }

    private static func youtubeFallbackStatusMessage(for error: Error) -> String {
        switch error as? YouTubeTranscriptError {
        case .poTokenRequired:
            return "YouTube captions require a PO token — falling back to companion backend..."
        case .noCaptionsAvailable:
            return "No YouTube captions found — transcribing audio via companion backend..."
        case .blockedOrConsentRequired:
            return "YouTube blocked direct captions — falling back to companion backend..."
        default:
            return "Falling back to companion extractor backend..."
        }
    }

    private func extractAndFinish(transcript: String, sourceURL: String?) async {
        phase = .extractingJokes
        let drafts = await intelligence.extractJokes(fromTranscript: transcript)
        if drafts.isEmpty {
            phase = .failed(message: "Couldn't find a joke in that transcript.", suggestsBackend: false)
        } else {
            phase = .ready(transcript: transcript, drafts: drafts, sourceURL: sourceURL)
        }
    }
}
