import Foundation
import SwiftData

public struct SampleJokeSeed: Codable, Sendable {
    public let title: String
    public let body: String
    public let setup: String?
    public let punchline: String?
    public let themes: [String]
    public let tags: [String]
    public let isFavorite: Bool
    public let sourceURL: String?
    public let sourceNote: String?
    public let createdAtISO8601: String?
}

public enum SampleJokes {
    public static let seeds: [SampleJokeSeed] = loadBundledSeeds()

    private static func loadBundledSeeds() -> [SampleJokeSeed] {
        guard let url = Bundle.module.url(forResource: "starter_jokes", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([SampleJokeSeed].self, from: data) else {
            return []
        }
        return decoded
    }

    /// Seeds the starter joke collection automatically once on first launch.
    @MainActor
    public static func seedStarterCollectionOnFirstLaunch(
        into context: ModelContext,
        defaults: UserDefaults = SharedAppGroup.userDefaults,
        embedder: SemanticEmbedder = .shared
    ) {
        guard !defaults.bool(forKey: SharedAppGroup.didSeedStarterJokesKey) else { return }
        insertSamplesIfNeeded(into: context, embedder: embedder)
        defaults.set(true, forKey: SharedAppGroup.didSeedStarterJokesKey)
    }

    @MainActor
    public static func insertSamplesIfNeeded(into context: ModelContext, embedder: SemanticEmbedder = .shared) {
        let existingDescriptor = FetchDescriptor<Joke>()
        let existingCount = (try? context.fetchCount(existingDescriptor)) ?? 0
        guard existingCount == 0 else { return }
        insertSamples(into: context, embedder: embedder)
    }

    /// Inserts starter jokes while skipping any joke that already exists (by sourceURL or title).
    @MainActor
    @discardableResult
    public static func insertSamples(into context: ModelContext, embedder: SemanticEmbedder = .shared) -> Int {
        var tagCache: [String: Tag] = [:]
        if let existingTags = try? context.fetch(FetchDescriptor<Tag>()) {
            for tag in existingTags {
                tagCache[tag.name] = tag
            }
        }

        let existingJokes = (try? context.fetch(FetchDescriptor<Joke>())) ?? []
        var existingURLs = Set(existingJokes.compactMap(\.sourceURL))
        var existingTitles = Set(existingJokes.map { $0.title.lowercased() })

        let isoFormatter = ISO8601DateFormatter()
        var insertedCount = 0

        for seed in seeds {
            if let url = seed.sourceURL, existingURLs.contains(url) { continue }
            if !seed.title.isEmpty, existingTitles.contains(seed.title.lowercased()) { continue }

            var resolvedTags: [Tag] = []
            for rawTag in seed.tags {
                let normalized = Tag.normalize(rawTag)
                guard !normalized.isEmpty else { continue }
                if let existing = tagCache[normalized] {
                    resolvedTags.append(existing)
                } else {
                    let created = Tag(
                        name: normalized,
                        colorName: TagColorPalette.suggestedColor(for: normalized)
                    )
                    context.insert(created)
                    tagCache[normalized] = created
                    resolvedTags.append(created)
                }
            }

            let createdDate = seed.createdAtISO8601.flatMap { isoFormatter.date(from: $0) } ?? .now

            let joke = Joke(
                title: seed.title,
                body: seed.body,
                setup: seed.setup ?? "",
                punchline: seed.punchline ?? "",
                themes: seed.themes,
                isFavorite: seed.isFavorite,
                sourceURL: seed.sourceURL,
                sourceNote: seed.sourceNote,
                createdAt: createdDate,
                updatedAt: createdDate,
                tags: resolvedTags
            )
            joke.embeddingVector = embedder.embed(text: joke.searchableText)
            context.insert(joke)

            if let url = seed.sourceURL { existingURLs.insert(url) }
            if !seed.title.isEmpty { existingTitles.insert(seed.title.lowercased()) }
            insertedCount += 1
        }

        try? context.save()
        return insertedCount
    }
}
