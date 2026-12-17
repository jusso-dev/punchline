import Foundation

public enum SearchScope: String, CaseIterable, Identifiable, Sendable {
    case smart = "Smart"
    case words = "Words"
    case themes = "Themes (ML)"

    public var id: String { rawValue }
}

public enum SearchMatchReason: Hashable, Sendable {
    case wordMatch
    case tagMatch(String)
    case themeMatch(String)
    case semanticTheme(confidence: Int)

    public var label: String {
        switch self {
        case .wordMatch:
            return "Word match"
        case .tagMatch(let tag):
            return "#\(tag)"
        case .themeMatch(let theme):
            return theme
        case .semanticTheme(let confidence):
            return "ML theme · \(confidence)%"
        }
    }
}

public struct JokeSearchSnapshot: Identifiable, Sendable {
    public let id: UUID
    public let title: String
    public let body: String
    public let setup: String
    public let punchline: String
    public let themes: [String]
    public let tagNames: [String]
    public let sourceNote: String?
    public let isFavorite: Bool
    public let embeddingVector: [Double]?

    public init(
        id: UUID,
        title: String,
        body: String,
        setup: String,
        punchline: String,
        themes: [String],
        tagNames: [String],
        sourceNote: String? = nil,
        isFavorite: Bool = false,
        embeddingVector: [Double]? = nil
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.setup = setup
        self.punchline = punchline
        self.themes = themes
        self.tagNames = tagNames
        self.sourceNote = sourceNote
        self.isFavorite = isFavorite
        self.embeddingVector = embeddingVector
    }

    public init(joke: Joke) {
        self.id = joke.id
        self.title = joke.title
        self.body = joke.body
        self.setup = joke.setup
        self.punchline = joke.punchline
        self.themes = joke.themes
        self.tagNames = joke.tagList.map(\.name)
        self.sourceNote = joke.sourceNote
        self.isFavorite = joke.isFavorite
        self.embeddingVector = joke.embeddingVector
    }

    public var combinedText: String {
        var parts = [title, body, setup, punchline]
        parts.append(contentsOf: themes)
        parts.append(contentsOf: tagNames)
        if let sourceNote, !sourceNote.isEmpty { parts.append(sourceNote) }
        return parts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

public struct JokeSearchResult: Identifiable, Sendable {
    public let id: UUID
    public let score: Double
    public let reasons: [SearchMatchReason]

    public init(id: UUID, score: Double, reasons: [SearchMatchReason]) {
        self.id = id
        self.score = score
        self.reasons = reasons
    }
}

/// Hybrid lexical + on-device ML semantic search engine for jokes.
public struct ThemeSearchEngine: Sendable {
    private let embedder: SemanticEmbedder

    public init(embedder: SemanticEmbedder = .shared) {
        self.embedder = embedder
    }

    /// Searches joke snapshots by exact words, tags, explicit themes, and on-device ML semantic similarity.
    /// Optionally accepts extra expanded theme terms (e.g. from Apple Intelligence query expansion).
    public func search(
        query: String,
        in snapshots: [JokeSearchSnapshot],
        scope: SearchScope = .smart,
        favoritesOnly: Bool = false,
        expandedTerms: [String] = []
    ) -> [JokeSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = favoritesOnly ? snapshots.filter(\.isFavorite) : snapshots

        guard !trimmed.isEmpty else {
            return filtered.map { JokeSearchResult(id: $0.id, score: 1.0, reasons: []) }
        }

        let foldedQuery = Self.fold(trimmed)
        let queryTokens = SemanticEmbedder.lemmatizedTokens(from: trimmed)
        let expandedSet = Set(expandedTerms.map(Self.fold).filter { !$0.isEmpty })

        // Compute query embedding for semantic theme matching
        let enrichedQuery = expandedTerms.isEmpty
            ? trimmed
            : ([trimmed] + expandedTerms).joined(separator: " ")
        let queryVector = (scope == .words) ? nil : embedder.embed(text: enrichedQuery)

        // Identify matching themes from ThemeCatalog for concept-bridging
        let inferredCatalogThemes = (scope == .words)
            ? []
            : embedder.classifyThemes(for: enrichedQuery, maxCount: 3)
        let inferredThemeScores = Dictionary(
            uniqueKeysWithValues: inferredCatalogThemes.map { ($0.theme.lowercased(), $0.score) }
        )

        var results: [JokeSearchResult] = []

        for item in filtered {
            var score = 0.0
            var reasons: [SearchMatchReason] = []

            let foldedTitle = Self.fold(item.title)
            let foldedContent = Self.fold([item.title, item.body, item.setup, item.punchline, item.sourceNote ?? ""].joined(separator: " "))
            let itemTokens = Set(SemanticEmbedder.lemmatizedTokens(from: item.combinedText))

            // 1. Word / lexical matching
            if scope == .smart || scope == .words {
                var lexicalScore = 0.0
                if foldedContent.contains(foldedQuery) {
                    lexicalScore += foldedTitle.contains(foldedQuery) ? 1.0 : 0.85
                } else if !queryTokens.isEmpty {
                    let matchedCount = queryTokens.filter { token in
                        itemTokens.contains(token) || foldedContent.contains(token)
                    }.count
                    if matchedCount > 0 {
                        let ratio = Double(matchedCount) / Double(queryTokens.count)
                        lexicalScore += 0.35 + ratio * 0.45
                    }
                }

                if lexicalScore > 0 {
                    score += lexicalScore
                    reasons.append(.wordMatch)
                }

                // Tag matches
                for tag in item.tagNames {
                    let foldedTag = Self.fold(tag)
                    if foldedTag == foldedQuery || foldedTag.contains(foldedQuery) || queryTokens.contains(foldedTag) {
                        score += 0.75
                        reasons.append(.tagMatch(tag))
                    }
                }
            }

            // 2. Explicit theme matches
            for theme in item.themes {
                let foldedTheme = Self.fold(theme)
                if foldedTheme.contains(foldedQuery) || queryTokens.contains(where: { foldedTheme.contains($0) }) {
                    score += 0.80
                    reasons.append(.themeMatch(theme))
                } else if scope != .words, let catalogBoost = inferredThemeScores[foldedTheme], catalogBoost >= 0.40 {
                    score += catalogBoost * 0.65
                    reasons.append(.themeMatch(theme))
                }
            }

            // 3. Expanded terms (from Apple Intelligence or theme synonyms)
            if scope != .words && !expandedSet.isEmpty {
                let expansionHits = expandedSet.filter { term in
                    itemTokens.contains(term) || foldedContent.contains(term)
                }.count
                if expansionHits > 0 {
                    let boost = min(0.75, 0.30 + Double(expansionHits) * 0.15)
                    score += boost
                    if !reasons.contains(where: {
                        if case .semanticTheme = $0 { return true }
                        return false
                    }) {
                        reasons.append(.semanticTheme(confidence: min(96, Int((0.55 + boost * 0.4) * 100))))
                    }
                }
            }

            // 4. On-device ML embedding cosine similarity
            if scope != .words, let queryVector {
                let jokeVector = item.embeddingVector ?? embedder.embed(text: item.combinedText)
                if let jokeVector {
                    let similarity = SemanticEmbedder.cosineSimilarity(queryVector, jokeVector)
                    let threshold = (scope == .themes) ? 0.28 : 0.34
                    if similarity >= threshold {
                        score += similarity * 0.90
                        let confidence = min(99, max(45, Int(similarity * 100)))
                        reasons.append(.semanticTheme(confidence: confidence))
                    }
                }
            }

            if score >= 0.25 {
                let deduplicated = Self.deduplicate(reasons)
                results.append(JokeSearchResult(id: item.id, score: score, reasons: deduplicated))
            }
        }

        return results.sorted { lhs, rhs in
            if abs(lhs.score - rhs.score) > 0.001 {
                return lhs.score > rhs.score
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    private static func deduplicate(_ reasons: [SearchMatchReason]) -> [SearchMatchReason] {
        var seen = Set<SearchMatchReason>()
        var output: [SearchMatchReason] = []
        for reason in reasons {
            if seen.insert(reason).inserted {
                output.append(reason)
            }
        }
        return output
    }
}
