import Foundation

public struct BackendExtractResponse: Codable, Sendable {
    public struct BackendJoke: Codable, Sendable {
        public let title: String?
        public let fullText: String
        public let setup: String?
        public let punchline: String?
        public let themes: [String]?
        public let tags: [String]?
    }

    public let transcript: String?
    public let jokes: [BackendJoke]?
}

public enum BackendVideoExtractorError: LocalizedError, Sendable {
    case invalidEndpoint
    case httpError(Int, String)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint:
            return "The configured video extractor backend URL is invalid."
        case .httpError(let code, let body):
            return "Backend returned HTTP \(code): \(body)"
        case .invalidResponse:
            return "Backend response did not match the expected JSON contract."
        }
    }
}

/// Optional pluggable client for a companion server (e.g. FastAPI / Cloudflare Worker
/// running `yt-dlp` + Whisper + LLM) that extracts transcripts/jokes from TikTok,
/// Instagram Reels, X, or bot-gated YouTube links.
///
/// Expected contract:
/// `POST <endpoint>` with JSON `{ "url": "<video-url>" }`
/// Returns `{ "transcript": "...", "jokes": [{ "title": "...", "fullText": "...", "setup": "...", "punchline": "...", "themes": [...], "tags": [...] }] }`
public struct BackendVideoExtractor: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func extract(
        videoURL: URL,
        endpointString: String,
        bearerToken: String? = nil
    ) async throws -> BackendExtractResponse {
        let trimmed = endpointString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let endpointURL = URL(string: trimmed),
              let scheme = endpointURL.scheme?.lowercased(),
              ["http", "https"].contains(scheme) else {
            throw BackendVideoExtractorError.invalidEndpoint
        }

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token = bearerToken?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.timeoutInterval = 60
        request.httpBody = try JSONSerialization.data(withJSONObject: ["url": videoURL.absoluteString])

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw BackendVideoExtractorError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw BackendVideoExtractorError.httpError(http.statusCode, String(text.prefix(160)))
        }

        do {
            return try JSONDecoder().decode(BackendExtractResponse.self, from: data)
        } catch {
            throw BackendVideoExtractorError.invalidResponse
        }
    }
}
