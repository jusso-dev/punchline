import Foundation
import FoundationModels

@Generable(description: "Suggested metadata, themes, tags, and optional setup/punchline split for a joke")
public struct JokeMetadataSuggestion: Sendable, Equatable {
    @Guide(description: "A short, memorable 2 to 5 word title for this joke")
    public var title: String

    @Guide(description: "1 to 3 high-level comedy themes from standard categories like Dad Jokes, Work & Office, Animals, Tech & Coding, Food & Drink, Relationships, Travel, Wordplay & Puns, Family, Science & Nerdy, Observational, One-Liners, Clean / Kid-Friendly, Sports & Fitness")
    public var themes: [String]

    @Guide(description: "2 to 4 concise lowercase single-word or hyphenated tags describing topics or style")
    public var tags: [String]

    @Guide(description: "If the joke has a clear setup and punchline, provide the setup; otherwise leave empty")
    public var setup: String

    @Guide(description: "If the joke has a clear setup and punchline, provide the punchline; otherwise leave empty")
    public var punchline: String

    public init(
        title: String,
        themes: [String],
        tags: [String],
        setup: String = "",
        punchline: String = ""
    ) {
        self.title = title
        self.themes = themes
        self.tags = tags
        self.setup = setup
        self.punchline = punchline
    }
}

@Generable(description: "Related theme keywords and canonical themes for semantic joke search")
public struct ThemeQueryExpansion: Sendable, Equatable {
    @Guide(description: "4 to 8 closely related concepts, keywords, or situations for this comedy theme")
    public var relatedTerms: [String]

    @Guide(description: "1 to 3 matching high-level themes")
    public var matchedThemes: [String]

    public init(relatedTerms: [String], matchedThemes: [String]) {
        self.relatedTerms = relatedTerms
        self.matchedThemes = matchedThemes
    }
}

@Generable(description: "A single joke extracted from a video or audio transcript")
public struct ExtractedJokeDraft: Identifiable, Sendable, Equatable {
    public var id: String { "\(title)-\(fullText.prefix(24))" }

    @Guide(description: "A short 2 to 5 word title summarizing the joke")
    public var title: String

    @Guide(description: "The clean, complete joke text with video intro/outro filler removed")
    public var fullText: String

    @Guide(description: "The setup line if cleanly separable, otherwise empty")
    public var setup: String

    @Guide(description: "The punchline if cleanly separable, otherwise empty")
    public var punchline: String

    @Guide(description: "1 to 3 relevant comedy themes")
    public var themes: [String]

    @Guide(description: "2 to 4 lowercase tags")
    public var tags: [String]

    public init(
        title: String,
        fullText: String,
        setup: String = "",
        punchline: String = "",
        themes: [String] = [],
        tags: [String] = []
    ) {
        self.title = title
        self.fullText = fullText
        self.setup = setup
        self.punchline = punchline
        self.themes = themes
        self.tags = tags
    }
}

@Generable(description: "List of jokes identified in a transcript")
public struct ExtractedJokesPayload: Sendable, Equatable {
    @Guide(description: "Jokes found in the transcript, ordered by appearance")
    public var jokes: [ExtractedJokeDraft]

    public init(jokes: [ExtractedJokeDraft]) {
        self.jokes = jokes
    }
}

public enum AppleIntelligenceStatus: Sendable, Equatable {
    case available
    case unavailable(reason: String)

    public var isAvailable: Bool {
        if case .available = self { return true }
        return false
    }

    public var displayText: String {
        switch self {
        case .available:
            return "Apple Intelligence Ready (On-Device)"
        case .unavailable(let reason):
            return "On-Device ML Fallback (\(reason))"
        }
    }
}

/// On-device Apple Intelligence (`FoundationModels`) coordinator with deterministic
/// NaturalLanguage ML fallbacks so every feature works on both physical iPhone and Simulator.
public struct JokeIntelligenceService: Sendable {
    private let embedder: SemanticEmbedder

    public init(embedder: SemanticEmbedder = .shared) {
        self.embedder = embedder
    }

    public var availabilityStatus: AppleIntelligenceStatus {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                return .unavailable(reason: "Device not eligible")
            case .appleIntelligenceNotEnabled:
                return .unavailable(reason: "Apple Intelligence disabled in Settings")
            case .modelNotReady:
                return .unavailable(reason: "On-device model downloading")
            @unknown default:
                return .unavailable(reason: "Unavailable on this runtime")
            }
        }
    }

    /// Auto-suggests title, themes, tags, and optional setup/punchline split for a joke.
    public func suggestMetadata(for jokeText: String) async -> JokeMetadataSuggestion {
        let cleaned = jokeText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            return JokeMetadataSuggestion(title: "", themes: [], tags: [])
        }

        if availabilityStatus.isAvailable {
            do {
                let themeNames = ThemeCatalog.all.map(\.name).joined(separator: ", ")
                let session = LanguageModelSession(instructions: """
                    You organize jokes in a personal comedy vault.
                    Prefer themes from this list when relevant: \(themeNames).
                    Keep tags concise, lowercase, and useful for searching.
                    Only fill setup and punchline when the joke clearly splits into two parts.
                    """)
                let response = try await session.respond(
                    to: "Analyze this joke and suggest structured metadata:\n\n\(cleaned)",
                    generating: JokeMetadataSuggestion.self
                )
                let content = response.content
                return JokeMetadataSuggestion(
                    title: content.title.trimmingCharacters(in: .whitespacesAndNewlines),
                    themes: content.themes.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty },
                    tags: Array(Set(content.tags.map(Tag.normalize).filter { !$0.isEmpty })).sorted(),
                    setup: content.setup.trimmingCharacters(in: .whitespacesAndNewlines),
                    punchline: content.punchline.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            } catch {
                // Fall through cleanly to on-device NaturalLanguage fallback
            }
        }

        return heuristicMetadataSuggestion(for: cleaned)
    }

    /// Expands a natural-language theme query into related terms and themes using Apple Intelligence,
    /// or returns related keywords from `ThemeCatalog` when running in fallback mode.
    public func expandThemeQuery(_ query: String) async -> ThemeQueryExpansion {
        let cleaned = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            return ThemeQueryExpansion(relatedTerms: [], matchedThemes: [])
        }

        if availabilityStatus.isAvailable {
            do {
                let themeNames = ThemeCatalog.all.map(\.name).joined(separator: ", ")
                let session = LanguageModelSession(instructions: """
                    You expand comedy theme search queries to help find matching jokes in a personal library.
                    Return related everyday nouns, scenarios, and matching themes from: \(themeNames).
                    """)
                let response = try await session.respond(
                    to: "Expand this joke theme search query: \"\(cleaned)\"",
                    generating: ThemeQueryExpansion.self
                )
                return response.content
            } catch {
                // Fall through to local catalog expansion
            }
        }

        let classified = embedder.classifyThemes(for: cleaned, maxCount: 2)
        let matchedThemes = classified.map(\.theme)
        let relatedTerms = matchedThemes.flatMap { name in
            ThemeCatalog.definition(named: name)?.keywords.prefix(5) ?? []
        }
        return ThemeQueryExpansion(
            relatedTerms: Array(Set(relatedTerms)).sorted(),
            matchedThemes: matchedThemes
        )
    }

    /// Extracts one or more jokes from a raw video/audio transcript.
    public func extractJokes(fromTranscript transcript: String) async -> [ExtractedJokeDraft] {
        let cleaned = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return [] }

        if availabilityStatus.isAvailable {
            do {
                let truncated = cleaned.count > 6000 ? String(cleaned.prefix(6000)) : cleaned
                let themeNames = ThemeCatalog.all.map(\.name).joined(separator: ", ")
                let session = LanguageModelSession(instructions: """
                    You extract jokes from spoken video transcripts (such as stand-up clips, reels, or podcasts).
                    Remove filler like "hey guys", "welcome back", "like and subscribe", laughter cues, and timestamps.
                    Preserve the comic timing and wording of each joke.
                    Suggest themes from: \(themeNames).
                    """)
                let response = try await session.respond(
                    to: "Find and extract the joke(s) from this transcript:\n\n\(truncated)",
                    generating: ExtractedJokesPayload.self
                )
                let valid: [ExtractedJokeDraft] = response.content.jokes.compactMap { draft in
                    let trimmedFull = draft.fullText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmedFull.isEmpty else { return nil }
                    var setup = draft.setup.trimmingCharacters(in: .whitespacesAndNewlines)
                    var punchline = draft.punchline.trimmingCharacters(in: .whitespacesAndNewlines)
                    if setup.isEmpty || punchline.isEmpty {
                        let split = splitSetupAndPunchline(from: trimmedFull)
                        if !split.0.isEmpty && !split.1.isEmpty {
                            setup = split.0
                            punchline = split.1
                        }
                    }
                    return ExtractedJokeDraft(
                        title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
                        fullText: trimmedFull,
                        setup: setup,
                        punchline: punchline,
                        themes: draft.themes.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty },
                        tags: Array(Set(draft.tags.map(Tag.normalize).filter { !$0.isEmpty })).sorted()
                    )
                }
                if !valid.isEmpty {
                    return valid
                }
            } catch {
                // Fall through cleanly to deterministic heuristic extraction
            }
        }

        return heuristicExtractJokes(from: cleaned)
    }

    // MARK: - Deterministic / NaturalLanguage Fallbacks

    public func heuristicMetadataSuggestion(for text: String) -> JokeMetadataSuggestion {
        let predictedThemes = embedder.classifyThemes(for: text, maxCount: 2).map(\.theme)
        let themes = predictedThemes.isEmpty ? ["Observational"] : predictedThemes

        let (setup, punchline) = splitSetupAndPunchline(from: text)
        let tokens = SemanticEmbedder.lemmatizedTokens(from: text)
        var tagCounts: [String: Int] = [:]
        for token in tokens where token.count >= 3 {
            tagCounts[token, default: 0] += 1
        }
        var suggestedTags = tagCounts
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
            .prefix(3)
            .map { Tag.normalize($0.key) }

        if suggestedTags.isEmpty, let firstTheme = themes.first {
            suggestedTags = [Tag.normalize(firstTheme.components(separatedBy: " ").first ?? "joke")]
        }

        let titleSource = setup.isEmpty ? text : setup
        let titleWords = titleSource
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .prefix(5)
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet.punctuationCharacters)
        let title = titleWords.isEmpty ? "Saved Joke" : titleWords

        return JokeMetadataSuggestion(
            title: title,
            themes: themes,
            tags: Array(Set(suggestedTags)).sorted(),
            setup: setup,
            punchline: punchline
        )
    }

    public func heuristicExtractJokes(from transcript: String) -> [ExtractedJokeDraft] {
        // Strip common video boilerplate lines and bracketed captions like [Laughter], [Music]
        let withoutBrackets = transcript.replacingOccurrences(
            of: "\\[[^\\]]*\\]|\\([^)]*laugh[^)]*\\)",
            with: " ",
            options: [.regularExpression, .caseInsensitive]
        )

        let boilerplatePatterns = [
            "^(hey guys|what'?s up guys|welcome back|don'?t forget to|like and subscribe|follow for more|hit the bell|link in bio)[^.!?]*[.!?]?\\s*"
        ]
        var cleaned = withoutBrackets
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        for pattern in boilerplatePatterns {
            cleaned = cleaned.replacingOccurrences(
                of: pattern,
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
            .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // Remove trailing CTA sentences
        let trailingPatterns = [
            "(like and subscribe|follow for more|comment below|share this with)[^.!?]*[.!?]?$"
        ]
        for pattern in trailingPatterns {
            cleaned = cleaned.replacingOccurrences(
                of: pattern,
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
            .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard !cleaned.isEmpty else { return [] }

        let suggestion = heuristicMetadataSuggestion(for: cleaned)
        return [
            ExtractedJokeDraft(
                title: suggestion.title,
                fullText: cleaned,
                setup: suggestion.setup,
                punchline: suggestion.punchline,
                themes: suggestion.themes,
                tags: suggestion.tags
            )
        ]
    }

    private func splitSetupAndPunchline(from text: String) -> (String, String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Explicit question mark split (classic Q&A joke)
        if let qIndex = trimmed.firstIndex(of: "?") {
            let afterQ = trimmed.index(after: qIndex)
            let setup = String(trimmed[...qIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            let punchline = String(trimmed[afterQ...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !setup.isEmpty && !punchline.isEmpty {
                return (setup, punchline)
            }
        }

        // 2. Two-line or two-paragraph split
        let lines = trimmed
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if lines.count == 2 {
            return (lines[0], lines[1])
        }

        return ("", "")
    }
}
