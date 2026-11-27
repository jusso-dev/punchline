import Foundation
import NaturalLanguage

/// On-device ML semantic embedding engine powered by Apple's NaturalLanguage framework.
/// Uses `NLEmbedding.sentenceEmbedding` when available, with automatic fallback to
/// lemmatized `NLEmbedding.wordEmbedding` averaging so semantic theme search works
/// reliably across both physical devices and iOS Simulator.
public final class SemanticEmbedder: @unchecked Sendable {
    public static let shared = SemanticEmbedder()

    private let lock = NSLock()
    private var cachedSentenceEmbedding: NLEmbedding?
    private var sentenceEmbeddingChecked = false
    private var cachedWordEmbedding: NLEmbedding?
    private var wordEmbeddingChecked = false
    private var themeVectors: [String: [Double]] = [:]

    public init() {}

    public enum BackendKind: String, Sendable {
        case sentenceEmbedding = "NLEmbedding (Sentence)"
        case wordEmbeddingAverage = "NLEmbedding (Word Average)"
        case lexicalFallback = "Lexical Tokenizer Fallback"
    }

    public var activeBackend: BackendKind {
        lock.lock()
        defer { lock.unlock() }
        if loadSentenceEmbeddingLocked() != nil {
            return .sentenceEmbedding
        }
        if loadWordEmbeddingLocked() != nil {
            return .wordEmbeddingAverage
        }
        return .lexicalFallback
    }

    /// Computes a normalized embedding vector for arbitrary text on-device.
    public func embed(text: String) -> [Double]? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }

        lock.lock()
        defer { lock.unlock() }

        if let sentenceEmb = loadSentenceEmbeddingLocked(),
           let vec = sentenceEmb.vector(for: cleaned),
           !vec.isEmpty {
            return Self.normalize(vec)
        }

        if let wordEmb = loadWordEmbeddingLocked() {
            let tokens = Self.lemmatizedTokens(from: cleaned)
            var sum: [Double] = []
            var count = 0

            for token in tokens {
                if let vec = wordEmb.vector(for: token), !vec.isEmpty {
                    if sum.isEmpty {
                        sum = Array(repeating: 0.0, count: vec.count)
                    }
                    if vec.count == sum.count {
                        for i in 0..<vec.count {
                            sum[i] += vec[i]
                        }
                        count += 1
                    }
                }
            }

            if count > 0 {
                let avg = sum.map { $0 / Double(count) }
                return Self.normalize(avg)
            }
        }

        return nil
    }

    /// Computes cosine similarity in [-1, 1] between two normalized vectors.
    public static func cosineSimilarity(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var dot = 0.0
        var normA = 0.0
        var normB = 0.0
        for i in 0..<a.count {
            dot += a[i] * b[i]
            normA += a[i] * a[i]
            normB += b[i] * b[i]
        }
        let denom = sqrt(normA) * sqrt(normB)
        guard denom > 0 else { return 0 }
        return dot / denom
    }

    /// Predicts the most relevant themes for a piece of text using on-device embeddings + keyword signals.
    public func classifyThemes(for text: String, maxCount: Int = 3) -> [(theme: String, score: Double)] {
        let lowered = text.lowercased()
        let textTokens = Set(Self.lemmatizedTokens(from: text))
        let textVector = embed(text: text)

        var scored: [(theme: String, score: Double)] = []
        for def in ThemeCatalog.all {
            var score = 0.0

            // Keyword & lemma hits
            var keywordHits = 0
            for kw in def.keywords {
                if lowered.contains(kw) || textTokens.contains(kw) {
                    keywordHits += 1
                }
            }
            if keywordHits > 0 {
                score += min(0.75, 0.35 + Double(keywordHits - 1) * 0.15)
            }

            // On-device semantic similarity against theme concept vector
            if let textVector, let themeVec = themeVector(for: def) {
                let sim = Self.cosineSimilarity(textVector, themeVec)
                if sim > 0.25 {
                    score += sim * 0.65
                }
            }

            if score >= 0.32 {
                scored.append((def.name, min(1.0, score)))
            }
        }

        return scored
            .sorted { $0.score > $1.score }
            .prefix(maxCount)
            .map { $0 }
    }

    public static func lemmatizedTokens(from text: String) -> [String] {
        let tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = text
        var tokens: [String] = []
        let options: NLTagger.Options = [.omitPunctuation, .omitWhitespace, .omitOther]
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lemma, options: options) { tag, range in
            let raw = String(text[range]).lowercased()
            let lemma = tag?.rawValue.lowercased() ?? raw
            let candidate = lemma.isEmpty ? raw : lemma
            if candidate.count >= 2 && !stopWords.contains(candidate) {
                tokens.append(candidate)
            }
            return true
        }
        return tokens
    }

    private func themeVector(for definition: JokeThemeDefinition) -> [Double]? {
        lock.lock()
        if let cached = themeVectors[definition.name] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let computed = embed(text: "\(definition.name) \(definition.conceptDescription)")
        if let computed {
            lock.lock()
            themeVectors[definition.name] = computed
            lock.unlock()
        }
        return computed
    }

    private func loadSentenceEmbeddingLocked() -> NLEmbedding? {
        if !sentenceEmbeddingChecked {
            cachedSentenceEmbedding = NLEmbedding.sentenceEmbedding(for: .english)
            sentenceEmbeddingChecked = true
        }
        return cachedSentenceEmbedding
    }

    private func loadWordEmbeddingLocked() -> NLEmbedding? {
        if !wordEmbeddingChecked {
            cachedWordEmbedding = NLEmbedding.wordEmbedding(for: .english)
            wordEmbeddingChecked = true
        }
        return cachedWordEmbedding
    }

    private static func normalize(_ vector: [Double]) -> [Double] {
        let norm = sqrt(vector.reduce(0.0) { $0 + $1 * $1 })
        guard norm > 0 else { return vector }
        return vector.map { $0 / norm }
    }

    private static let stopWords: Set<String> = [
        "the", "and", "for", "that", "this", "with", "from", "have", "what", "why",
        "how", "who", "when", "where", "your", "you", "are", "was", "were", "but",
        "not", "all", "can", "had", "her", "his", "one", "our", "out", "day", "get",
        "has", "him", "did", "its", "into", "about", "just", "they", "them", "then",
        "there", "their", "been", "being", "will", "would", "could", "should", "joke", "jokes"
    ]
}
