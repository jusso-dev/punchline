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

    // MARK: - YouTube PO-Token & Caption-less Fallback Tests

    @Test("Detects YouTube PO-token exp=xpe gating and prefers non-gated manual tracks")
    func youtubePOTokenDetectionAndOrdering() {
        let poTrack = YouTubeCaptionTrack(
            baseURL: URL(string: "https://www.youtube.com/api/timedtext?v=abc12345678&exp=xpe&lang=en")!,
            languageCode: "en",
            isAutoGenerated: false
        )
        let openAutoTrack = YouTubeCaptionTrack(
            baseURL: URL(string: "https://www.youtube.com/api/timedtext?v=abc12345678&lang=en&kind=asr")!,
            languageCode: "en",
            isAutoGenerated: true
        )
        #expect(poTrack.isPOTokenGated == true)
        #expect(openAutoTrack.isPOTokenGated == false)

        let ordered = YouTubeTranscriptFetcher.orderedTracks(from: [poTrack, openAutoTrack], preferredLanguage: "en")
        #expect(ordered.first == openAutoTrack)
    }

    @Test("YouTube empty timedtext HTTP 200 triggers poTokenRequired and falls back to companion backend")
    @MainActor
    func youtubePOTokenFallsBackToBackend() async {
        let session = StubURLProtocol.makeSession { request in
            let urlString = request.url?.absoluteString ?? ""
            if urlString.contains("youtube.com/watch") {
                let html = """
                var ytInitialPlayerResponse = {"captions":{"playerCaptionsTracklistRenderer":{"captionTracks":[{"baseUrl":"/api/timedtext?v=dQw4w9WgXcQ\\u0026exp=xpe\\u0026lang=en","languageCode":"en","kind":"asr"}]}}};
                """
                return (200, html.data(using: .utf8)!)
            }
            if urlString.contains("youtube.com/api/timedtext") {
                // PO-token enforcement: HTTP 200 with empty body
                return (200, Data())
            }
            if urlString.contains("youtubei/v1/player") {
                // Unauthenticated Android Innertube returns HTTP 400
                return (400, Data())
            }
            if urlString == "https://extractor.example.com/extract" {
                let json = """
                {"transcript": "Why did the coffee file a police report? It got mugged."}
                """
                return (200, json.data(using: .utf8)!)
            }
            return (404, Data())
        }

        let fetcher = YouTubeTranscriptFetcher(session: session)
        await #expect(throws: YouTubeTranscriptError.poTokenRequired) {
            _ = try await fetcher.fetchTranscript(videoID: "dQw4w9WgXcQ")
        }

        // Without backend -> fails with suggestsBackend = true
        let coordinatorNoBackend = VideoImportCoordinator(
            youtubeFetcher: fetcher,
            backendExtractor: BackendVideoExtractor(session: session)
        )
        await coordinatorNoBackend.importFromURL("https://www.youtube.com/watch?v=dQw4w9WgXcQ")
        if case .failed(let message, let suggestsBackend) = coordinatorNoBackend.phase {
            #expect(suggestsBackend == true)
            #expect(message.contains("PO-token"))
        } else {
            Issue.record("Expected failure suggesting backend, got \(coordinatorNoBackend.phase)")
        }

        // With backend -> seamlessly falls back to companion backend and extracts joke on-device
        let coordinatorWithBackend = VideoImportCoordinator(
            youtubeFetcher: fetcher,
            backendExtractor: BackendVideoExtractor(session: session)
        )
        await coordinatorWithBackend.importFromURL(
            "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            backendEndpoint: "https://extractor.example.com/extract",
            backendToken: "test-token"
        )
        if case .ready(let transcript, let drafts, let sourceURL) = coordinatorWithBackend.phase {
            #expect(transcript.contains("mugged"))
            #expect(drafts.count == 1)
            #expect(drafts[0].setup.contains("coffee"))
            #expect(drafts[0].punchline.contains("mugged"))
            #expect(sourceURL == "https://www.youtube.com/watch?v=dQw4w9WgXcQ")
        } else {
            Issue.record("Expected backend fallback to reach .ready, got \(coordinatorWithBackend.phase)")
        }
    }

    @Test("Caption-less YouTube video triggers noCaptionsAvailable and falls back to backend jokes")
    @MainActor
    func youtubeCaptionlessFallsBackToBackend() async {
        let session = StubURLProtocol.makeSession { request in
            let urlString = request.url?.absoluteString ?? ""
            if urlString.contains("youtube.com/watch") {
                let html = "var ytInitialPlayerResponse = {\"videoDetails\":{\"videoId\":\"abcDEF_1234\"}};"
                return (200, html.data(using: .utf8)!)
            }
            if urlString.contains("youtubei/v1/player") {
                return (200, "{}".data(using: .utf8)!)
            }
            if urlString == "https://extractor.example.com/extract" {
                let json = """
                {
                  "transcript": "How does a penguin build its house? Igloos it together.",
                  "jokes": [{
                    "title": "Penguin House",
                    "fullText": "How does a penguin build its house? Igloos it together.",
                    "setup": "How does a penguin build its house?",
                    "punchline": "Igloos it together.",
                    "themes": ["Animals"],
                    "tags": ["pun"]
                  }]
                }
                """
                return (200, json.data(using: .utf8)!)
            }
            return (404, Data())
        }

        let fetcher = YouTubeTranscriptFetcher(session: session)
        await #expect(throws: YouTubeTranscriptError.noCaptionsAvailable) {
            _ = try await fetcher.fetchTranscript(videoID: "abcDEF_1234")
        }

        let coordinator = VideoImportCoordinator(
            youtubeFetcher: fetcher,
            backendExtractor: BackendVideoExtractor(session: session)
        )
        await coordinator.importFromURL(
            "https://youtu.be/abcDEF_1234",
            backendEndpoint: "https://extractor.example.com/extract"
        )
        if case .ready(_, let drafts, _) = coordinator.phase {
            #expect(drafts.count == 1)
            #expect(drafts[0].title == "Penguin House")
            #expect(drafts[0].punchline == "Igloos it together.")
        } else {
            Issue.record("Expected caption-less YouTube video to fall back to backend, got \(coordinator.phase)")
        }
    }

    // MARK: - Share Sheet Background Import & Deep Link Tests

    @Test("Parses import and joke deep links cleanly")
    func deepLinkParsing() {
        let videoURL = URL(string: "https://www.tiktok.com/@comedian/video/12345")!
        let importLink = PunchlineDeepLink.makeImportURL(for: videoURL)!
        #expect(PunchlineDeepLink.parse(importLink) == .importVideo(videoURL.absoluteString))

        let jokeID = UUID()
        let jokeLink = PunchlineDeepLink.makeJokeURL(for: jokeID)!
        #expect(PunchlineDeepLink.parse(jokeLink) == .openJoke(jokeID))

        #expect(PunchlineDeepLink.parse(URL(string: "https://example.com")!) == nil)
    }

    @Test("BackgroundVideoImportManager prepares jobs, saves backend jokes to SwiftData, and posts notifications")
    @MainActor
    func backgroundImportSavesJokesAndNotifies() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("punchline-bg-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let poster = RecordingNotificationPoster()
        let manager = BackgroundVideoImportManager(
            storageDirectory: tempDir,
            notificationPoster: poster
        )
        let container = try SharedModelContainer.makeShared(inMemory: true)

        let videoURL = URL(string: "https://www.tiktok.com/@comic/video/987654")!
        let (job, payloadFile) = try manager.prepareJob(
            videoURL: videoURL,
            title: "Shared Standup",
            themes: ["Observational"],
            tagNames: ["reel", "StandUp"],
            isFavorite: true
        )

        #expect(FileManager.default.fileExists(atPath: payloadFile.path))
        #expect(manager.pendingJobs().count == 1)

        // Simulate backend returning transcript-only (triggers on-device extraction)
        let responseJSON = """
        {"transcript": "Hey guys! Why did the coffee file a police report? It got mugged. Follow for more!"}
        """.data(using: .utf8)!

        let savedIDs = await manager.processCompletedResponse(
            data: responseJSON,
            statusCode: 200,
            for: job,
            modelContainer: container
        )

        #expect(savedIDs.count == 1)
        #expect(manager.pendingJobs().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: payloadFile.path))

        let fetched = try container.mainContext.fetch(FetchDescriptor<Joke>())
        #expect(fetched.count == 1)
        let saved = try #require(fetched.first)
        #expect(saved.id == savedIDs[0])
        #expect(saved.title == "Shared Standup")
        #expect(saved.isFavorite == true)
        #expect(saved.sourceURL == videoURL.absoluteString)
        #expect(saved.themes.contains("Observational"))
        #expect(saved.tagList.map(\.name).contains("reel"))
        #expect(saved.tagList.map(\.name).contains("standup"))

        let notifications = await poster.recorded()
        #expect(notifications.count == 1)
        #expect(notifications[0].jokeID == saved.id)
        #expect(notifications[0].title == "Joke Ready to Review")
    }

    @Test("BackgroundVideoImportManager posts failure notification and cleans up on HTTP error")
    @MainActor
    func backgroundImportFailureNotifiesAndCleansUp() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("punchline-bg-err-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let poster = RecordingNotificationPoster()
        let manager = BackgroundVideoImportManager(
            storageDirectory: tempDir,
            notificationPoster: poster
        )
        let container = try SharedModelContainer.makeShared(inMemory: true)

        let videoURL = URL(string: "https://www.instagram.com/reel/C99999/")!
        let (job, payloadFile) = try manager.prepareJob(videoURL: videoURL)

        let savedIDs = await manager.processCompletedResponse(
            data: "Unauthorized".data(using: .utf8)!,
            statusCode: 401,
            for: job,
            modelContainer: container
        )

        #expect(savedIDs.isEmpty)
        #expect(manager.pendingJobs().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: payloadFile.path))

        let notifications = await poster.recorded()
        #expect(notifications.count == 1)
        #expect(notifications[0].title == "Video Import Failed")
        #expect(notifications[0].jokeID == nil)
        #expect(notifications[0].importURL == videoURL.absoluteString)
    }

    // MARK: - Optional iCloud / CloudKit Sync Schema & Configuration Tests

    @Test("CloudKit sync defaults to local-only and builds valid CloudKit-compatible schema")
    @MainActor
    func cloudKitSyncConfigurationAndOptionalRelationships() throws {
        let suiteName = "dev.jusso.punchline.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(SharedAppGroup.cloudKitContainerIdentifier == "iCloud.dev.jusso.punchline")
        #expect(SharedAppGroup.isICloudSyncEnabled(in: defaults) == false)

        SharedAppGroup.setICloudSyncEnabled(true, in: defaults)
        #expect(SharedAppGroup.isICloudSyncEnabled(in: defaults) == true)

        SharedAppGroup.setICloudSyncEnabled(false, in: defaults)
        #expect(SharedAppGroup.isICloudSyncEnabled(in: defaults) == false)

        let localConfig = SharedModelContainer.makeConfiguration(inMemory: false, iCloudSyncEnabled: false)
        #expect(localConfig.cloudKitContainerIdentifier == nil)

        let cloudConfig = SharedModelContainer.makeConfiguration(inMemory: false, iCloudSyncEnabled: true)
        #expect(cloudConfig.cloudKitContainerIdentifier == SharedAppGroup.cloudKitContainerIdentifier)

        // Verify optional relationships work cleanly in SwiftData without unique-constraint conflicts
        let container = try SharedModelContainer.makeShared(inMemory: true)
        let context = container.mainContext

        let tag = PunchlineKit.Tag(name: "cloudkit-ready")
        context.insert(tag)

        let jokeWithNilTags = Joke(title: "No Tags Yet", body: "Just a clean one-liner.")
        jokeWithNilTags.tags = nil
        context.insert(jokeWithNilTags)

        let jokeWithTag = Joke(title: "Tagged Joke", body: "Synced across devices.", tags: [tag])
        context.insert(jokeWithTag)
        try context.save()

        #expect(jokeWithNilTags.tagList.isEmpty)
        #expect(jokeWithTag.tagList.map(\.name) == ["cloudkit-ready"])
        #expect(tag.jokeList.contains(where: { $0.id == jokeWithTag.id }))
    }
}

private actor RecordingNotificationPoster: BackgroundImportNotificationPoster {
    private var items: [BackgroundImportNotification] = []

    func requestAuthorizationIfNeeded() async {}

    func post(_ notification: BackgroundImportNotification) async {
        items.append(notification)
    }

    func recorded() -> [BackgroundImportNotification] {
        items
    }
}

private final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) -> (Int, Data)

    private static let lock = NSLock()
    private nonisolated(unsafe) static var handlers: [String: Handler] = [:]

    static func makeSession(handler: @escaping Handler) -> URLSession {
        let token = UUID().uuidString
        lock.lock()
        handlers[token] = handler
        lock.unlock()

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        config.httpAdditionalHeaders = ["X-Punchline-Stub-ID": token]
        return URLSession(configuration: config)
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let token = request.value(forHTTPHeaderField: "X-Punchline-Stub-ID") ?? ""
        Self.lock.lock()
        let handler = Self.handlers[token]
        Self.lock.unlock()

        let (statusCode, data) = handler?(request) ?? (500, Data())
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.com")!,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
