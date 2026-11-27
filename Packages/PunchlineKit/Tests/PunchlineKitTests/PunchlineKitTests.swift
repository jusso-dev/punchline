import Foundation
import SwiftData
import Testing
@testable import PunchlineKit

@Suite("PunchlineKit Core Tests")
struct PunchlineKitTests {

    // MARK: - Tag & Model Tests

    @Test("Tag normalizes hashes, spaces, and casing")
    func tagNormalization() {
        #expect(PunchlineKit.Tag.normalize("  #Dad Jokes  ") == "dad-jokes")
        #expect(PunchlineKit.Tag.normalize("StandUp") == "standup")
        #expect(PunchlineKit.Tag.normalize("clean  humor") == "clean-humor")
    }

    @Test("Joke displayTitle and structured punchline behavior")
    func jokeModelBehavior() {
        let structured = Joke(
            title: "",
            setup: "Why do programmers prefer dark mode?",
            punchline: "Because light attracts bugs."
        )
        #expect(structured.hasStructuredPunchline)
        #expect(structured.displayTitle == "Why do programmers prefer dark mode?")
        #expect(structured.fullText.contains("Because light attracts bugs."))

        let plain = Joke(body: "I told my suitcase there will be no vacations this year. Now I'm dealing with emotional baggage.")
        #expect(!plain.hasStructuredPunchline)
        #expect(plain.displayTitle.hasSuffix("..."))
    }

    @Test("SwiftData in-memory CRUD and starter collection seeding")
    @MainActor
    func swiftDataPersistence() throws {
        let container = try SharedModelContainer.makeShared(inMemory: true)
        let context = container.mainContext

        #expect(SampleJokes.seeds.count == 34)
        SampleJokes.insertSamplesIfNeeded(into: context)
        let jokes = try context.fetch(FetchDescriptor<Joke>())
        #expect(jokes.count == 34)
        #expect(jokes.contains(where: { $0.title == "Paddy the cleaner" }))
        #expect(jokes.allSatisfy { $0.sourceURL?.hasPrefix("https://www.instagram.com/reel/") == true })

        // Re-running insertSamples should be idempotent (0 duplicates added)
        let duplicatesAdded = SampleJokes.insertSamples(into: context)
        #expect(duplicatesAdded == 0)

        let tags = try context.fetch(FetchDescriptor<PunchlineKit.Tag>())
        #expect(tags.contains(where: { $0.name == "landsborough-hotel" }))
    }

    // MARK: - Search & On-Device ML Theme Tests

    @Test("Hybrid search matches exact words, tags, and thematic concepts")
    func hybridThemeAndWordSearch() {
        let embedder = SemanticEmbedder()
        let engine = ThemeSearchEngine(embedder: embedder)

        let officeJoke = JokeSearchSnapshot(
            id: UUID(),
            title: "Performance Review",
            body: "",
            setup: "My boss told me to have a good day...",
            punchline: "...so I went home.",
            themes: ["Work & Office"],
            tagNames: ["boss", "clean"],
            isFavorite: true,
            embeddingVector: embedder.embed(text: "My boss told me to have a good day so I went home Work & Office")
        )
        let penguinJoke = JokeSearchSnapshot(
            id: UUID(),
            title: "Penguin House",
            body: "",
            setup: "How does a penguin build its house?",
            punchline: "Igloos it together.",
            themes: ["Animals", "Clean / Kid-Friendly"],
            tagNames: ["animals", "pun"],
            isFavorite: false,
            embeddingVector: embedder.embed(text: "How does a penguin build its house Igloos it together Animals")
        )
        let coffeeJoke = JokeSearchSnapshot(
            id: UUID(),
            title: "Coffee Police",
            body: "",
            setup: "Why did the coffee file a police report?",
            punchline: "It got mugged.",
            themes: ["Food & Drink", "Wordplay & Puns"],
            tagNames: ["coffee", "morning"],
            isFavorite: false,
            embeddingVector: embedder.embed(text: "Why did the coffee file a police report It got mugged Food & Drink")
        )

        let all = [officeJoke, penguinJoke, coffeeJoke]

        // 1. Exact word match
        let coffeeHits = engine.search(query: "mugged", in: all, scope: .words)
        #expect(coffeeHits.first?.id == coffeeJoke.id)

        // 2. Tag match
        let punHits = engine.search(query: "pun", in: all, scope: .smart)
        #expect(punHits.contains(where: { $0.id == penguinJoke.id }))

        // 3. Thematic concept match ("workplace corporate career" -> should surface officeJoke even though none of those words appear!)
        let themeHits = engine.search(query: "workplace career salary", in: all, scope: .themes)
        #expect(themeHits.first?.id == officeJoke.id)

        // 4. Favorites filter
        let favOnly = engine.search(query: "", in: all, favoritesOnly: true)
        #expect(favOnly.count == 1)
        #expect(favOnly.first?.id == officeJoke.id)
    }

    // MARK: - Video URL Classifier & Transcript Parsers

    @Test("Classifies YouTube, direct media, and social video URLs accurately")
    func videoURLClassification() {
        if case .youtube(let id, _) = VideoURLClassifier.classify("https://www.youtube.com/watch?v=dQw4w9WgXcQ") {
            #expect(id == "dQw4w9WgXcQ")
        } else {
            Issue.record("Expected standard YouTube watch URL to classify as .youtube")
        }

        if case .youtube(let id, _) = VideoURLClassifier.classify("https://youtu.be/abcDEF_1234") {
            #expect(id == "abcDEF_1234")
        } else {
            Issue.record("Expected youtu.be URL to classify as .youtube")
        }

        if case .youtube(let id, _) = VideoURLClassifier.classify("https://youtube.com/shorts/xyz98765432") {
            #expect(id == "xyz98765432")
        } else {
            Issue.record("Expected YouTube Shorts URL to classify as .youtube")
        }

        if case .directMedia = VideoURLClassifier.classify("https://cdn.example.com/clips/standup.mp4") {
            // pass
        } else {
            Issue.record("Expected .mp4 URL to classify as .directMedia")
        }

        if case .unsupportedSocial(let platform, _) = VideoURLClassifier.classify("https://www.tiktok.com/@comedian/video/12345") {
            #expect(platform == "TikTok")
        } else {
            Issue.record("Expected TikTok URL to classify as .unsupportedSocial")
        }

        if case .unsupportedSocial(let platform, _) = VideoURLClassifier.classify("https://www.instagram.com/reel/C123456/") {
            #expect(platform == "Instagram")
        } else {
            Issue.record("Expected Instagram Reel URL to classify as .unsupportedSocial")
        }

        #expect(VideoURLClassifier.classify("not a url") == .invalid)
    }

    @Test("Parses YouTube watch HTML captionTracks, JSON3, and XML timedtext")
    func youtubeTranscriptParsers() {
        let sampleHTML = """
        var ytInitialPlayerResponse = {"captions":{"playerCaptionsTracklistRenderer":{"captionTracks":[{"baseUrl":"/api/timedtext?v=abc12345678\\u0026lang=en","languageCode":"en","kind":"asr"}]}}};
        """
        let tracks = YouTubeTranscriptFetcher.parseCaptionTracks(fromWatchHTML: sampleHTML)
        #expect(tracks.count == 1)
        #expect(tracks.first?.languageCode == "en")
        #expect(tracks.first?.isAutoGenerated == true)
        #expect(tracks.first?.baseURL.absoluteString.hasPrefix("https://www.youtube.com/api/timedtext") == true)
        #expect(tracks.first?.baseURL.absoluteString.contains("&lang=en") == true)

        let json3 = """
        {"events":[{"segs":[{"utf8":"Why did the chicken "}]},{"segs":[{"utf8":"cross the road?"},{"utf8":" To get to the other side."}]}]}
        """.data(using: .utf8)!
        let parsedJSON3 = YouTubeTranscriptFetcher.parseJSON3Transcript(json3)
        #expect(parsedJSON3 == "Why did the chicken cross the road? To get to the other side.")

        let xml = """
        <transcript><text start="0.5" dur="2.1">Hey &amp; welcome!</text><text start="2.6" dur="3.0">It&#39;s a great pun.</text></transcript>
        """
        let parsedXML = YouTubeTranscriptFetcher.parseXMLTimedText(xml)
        #expect(parsedXML == "Hey & welcome! It's a great pun.")
    }

    @Test("Heuristic transcript extractor strips boilerplate and separates setup/punchline")
    func heuristicJokeExtraction() {
        let intelligence = JokeIntelligenceService()
        let rawTranscript = "Hey guys welcome back! [Laughter] Why do programmers prefer dark mode? Because light attracts bugs. Like and subscribe for more!"
        let drafts = intelligence.heuristicExtractJokes(from: rawTranscript)

        #expect(drafts.count == 1)
        let first = drafts[0]
        #expect(!first.fullText.lowercased().contains("welcome back"))
        #expect(!first.fullText.lowercased().contains("like and subscribe"))
        #expect(first.setup == "Why do programmers prefer dark mode?")
        #expect(first.punchline == "Because light attracts bugs.")
        #expect(first.themes.contains("Tech & Coding"))
    }
}
