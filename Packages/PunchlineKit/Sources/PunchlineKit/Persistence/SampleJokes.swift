import Foundation
import SwiftData

public struct SampleJokeSeed: Sendable {
    public let title: String
    public let body: String
    public let setup: String
    public let punchline: String
    public let themes: [String]
    public let tags: [String]
    public let isFavorite: Bool
    public let sourceNote: String?
}

public enum SampleJokes {
    public static let seeds: [SampleJokeSeed] = [
        SampleJokeSeed(
            title: "Spreadsheet Performance Review",
            body: "",
            setup: "My boss told me to have a good day...",
            punchline: "...so I went home.",
            themes: ["Work & Office", "One-Liners"],
            tags: ["boss", "short", "clean"],
            isFavorite: true,
            sourceNote: "Classic office one-liner"
        ),
        SampleJokeSeed(
            title: "Scarecrow Promotion",
            body: "",
            setup: "Why did the scarecrow win an award?",
            punchline: "Because he was outstanding in his field.",
            themes: ["Dad Jokes", "Wordplay & Puns", "Clean / Kid-Friendly"],
            tags: ["pun", "classic", "clean"],
            isFavorite: true,
            sourceNote: "Timeless dad joke"
        ),
        SampleJokeSeed(
            title: "Dark Mode Developers",
            body: "",
            setup: "Why do programmers prefer dark mode?",
            punchline: "Because light attracts bugs.",
            themes: ["Tech & Coding", "Wordplay & Puns"],
            tags: ["coding", "bugs", "nerdy"],
            isFavorite: true,
            sourceNote: "Developer standup favorite"
        ),
        SampleJokeSeed(
            title: "Trustworthy Atoms",
            body: "",
            setup: "Why don't scientists trust atoms?",
            punchline: "Because they make up everything.",
            themes: ["Science & Nerdy", "Dad Jokes", "Clean / Kid-Friendly"],
            tags: ["science", "pun", "clean"],
            isFavorite: false,
            sourceNote: nil
        ),
        SampleJokeSeed(
            title: "Coffee Police Report",
            body: "",
            setup: "Why did the coffee file a police report?",
            punchline: "It got mugged.",
            themes: ["Food & Drink", "Dad Jokes", "Wordplay & Puns"],
            tags: ["coffee", "pun", "morning"],
            isFavorite: false,
            sourceNote: nil
        ),
        SampleJokeSeed(
            title: "Penguin House",
            body: "",
            setup: "How does a penguin build its house?",
            punchline: "Igloos it together.",
            themes: ["Animals", "Clean / Kid-Friendly", "Wordplay & Puns"],
            tags: ["animals", "kids", "pun"],
            isFavorite: false,
            sourceNote: nil
        ),
        SampleJokeSeed(
            title: "Procrastination Club",
            body: "I was going to tell a joke about time travel, procrastination, and my to-do list, but you didn't like it yet and I'll finish writing it tomorrow.",
            setup: "",
            punchline: "",
            themes: ["Observational", "One-Liners"],
            tags: ["relatable", "standup"],
            isFavorite: false,
            sourceNote: "Open mic draft"
        ),
        SampleJokeSeed(
            title: "Wedding Toast Advice",
            body: "",
            setup: "What's the secret to a happy marriage?",
            punchline: "Two simple words: \"You're right.\"",
            themes: ["Relationships", "Clean / Kid-Friendly"],
            tags: ["wedding", "marriage", "toast"],
            isFavorite: true,
            sourceNote: "Great for a toast"
        )
    ]

    @MainActor
    public static func insertSamplesIfNeeded(into context: ModelContext, embedder: SemanticEmbedder = .shared) {
        let existingDescriptor = FetchDescriptor<Joke>()
        let existingCount = (try? context.fetchCount(existingDescriptor)) ?? 0
        guard existingCount == 0 else { return }
        insertSamples(into: context, embedder: embedder)
    }

    @MainActor
    public static func insertSamples(into context: ModelContext, embedder: SemanticEmbedder = .shared) {
        var tagCache: [String: Tag] = [:]
        if let existingTags = try? context.fetch(FetchDescriptor<Tag>()) {
            for tag in existingTags {
                tagCache[tag.name] = tag
            }
        }

        for seed in seeds {
            var resolvedTags: [Tag] = []
            for rawTag in seed.tags {
                let normalized = Tag.normalize(rawTag)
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

            let joke = Joke(
                title: seed.title,
                body: seed.body,
                setup: seed.setup,
                punchline: seed.punchline,
                themes: seed.themes,
                isFavorite: seed.isFavorite,
                sourceNote: seed.sourceNote,
                tags: resolvedTags
            )
            joke.embeddingVector = embedder.embed(text: joke.searchableText)
            context.insert(joke)
        }
        try? context.save()
    }
}
