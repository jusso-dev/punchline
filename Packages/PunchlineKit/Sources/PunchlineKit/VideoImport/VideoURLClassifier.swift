import Foundation

public enum VideoLinkClassification: Sendable, Equatable {
    case directMedia(URL)
    case youtube(videoID: String, url: URL)
    case unsupportedSocial(platform: String, url: URL)
    case unknownWeb(URL)
    case invalid
}

public enum VideoURLClassifier {
    private static let mediaExtensions: Set<String> = [
        "mp4", "mov", "m4v", "m4a", "mp3", "wav", "aac", "caf", "aiff", "webm"
    ]

    public static func classify(_ rawString: String) -> VideoLinkClassification {
        let trimmed = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .invalid }

        let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: normalized),
              let scheme = url.scheme?.lowercased(),
              ["http", "https", "file"].contains(scheme),
              (scheme == "file" || (url.host != nil && !url.host!.isEmpty)) else {
            return .invalid
        }

        if scheme == "file" || mediaExtensions.contains(url.pathExtension.lowercased()) {
            return .directMedia(url)
        }

        if let videoID = extractYouTubeVideoID(from: url) {
            return .youtube(videoID: videoID, url: url)
        }

        let host = (url.host ?? "").lowercased()
        if host.contains("tiktok.com") {
            return .unsupportedSocial(platform: "TikTok", url: url)
        }
        if host.contains("instagram.com") || host.contains("instagr.am") {
            return .unsupportedSocial(platform: "Instagram", url: url)
        }
        if host.contains("x.com") || host.contains("twitter.com") {
            return .unsupportedSocial(platform: "X / Twitter", url: url)
        }
        if host.contains("facebook.com") || host.contains("fb.watch") {
            return .unsupportedSocial(platform: "Facebook", url: url)
        }
        if host.contains("vimeo.com") {
            return .unsupportedSocial(platform: "Vimeo", url: url)
        }
        if host.contains("reddit.com") || host.contains("redd.it") {
            return .unsupportedSocial(platform: "Reddit", url: url)
        }

        return .unknownWeb(url)
    }

    public static func extractYouTubeVideoID(from url: URL) -> String? {
        guard let host = url.host?.lowercased() else { return nil }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let pathParts = url.pathComponents.filter { $0 != "/" }

        if host == "youtu.be" || host == "www.youtu.be" {
            return pathParts.first.flatMap(validatedYouTubeID)
        }

        if host.contains("youtube.com") || host.contains("youtube-nocookie.com") {
            if let vParam = components?.queryItems?.first(where: { $0.name == "v" })?.value {
                return validatedYouTubeID(vParam)
            }
            if pathParts.count >= 2, ["shorts", "embed", "live", "v"].contains(pathParts[0].lowercased()) {
                return validatedYouTubeID(pathParts[1])
            }
        }

        return nil
    }

    private static func validatedYouTubeID(_ candidate: String) -> String? {
        let cleaned = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count == 11 else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard cleaned.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return cleaned
    }
}
