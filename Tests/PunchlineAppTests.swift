import Foundation
import SwiftData
import Testing
@testable import PunchlineKit

@Suite("Punchline App Integration Tests")
struct PunchlineAppTests {

    @Test("App Group, CloudKit container, and deep link scheme are configured")
    func appGroupConfiguration() {
        #expect(SharedAppGroup.identifier == "group.dev.jusso.punchline")
        #expect(SharedAppGroup.cloudKitContainerIdentifier == "iCloud.dev.jusso.punchline")
        #expect(SharedAppGroup.urlScheme == "punchline")
    }

    @Test("Saving a joke with tags and embedding makes it immediately searchable by theme")
    @MainActor
    func saveAndSearchWorkflow() throws {
        let container = try SharedModelContainer.makeShared(inMemory: true)
        let context = container.mainContext

        let tag = PunchlineKit.Tag(name: "standup", colorName: "orange")
        context.insert(tag)

        let joke = Joke(
            title: "Airport Security",
            setup: "Airport security asked if I packed my own bag.",
            punchline: "I said no, my anxiety packed it at 2 AM.",
            themes: ["Travel"],
            isFavorite: true,
            sourceNote: "Shared via iOS Share Sheet",
            tags: [tag]
        )
        joke.embeddingVector = SemanticEmbedder.shared.embed(text: joke.searchableText)
        context.insert(joke)
        try context.save()

        let fetched = try context.fetch(FetchDescriptor<Joke>())
        let snapshots = fetched.map(JokeSearchSnapshot.init(joke:))
        let engine = ThemeSearchEngine()

        let flightResults = engine.search(query: "vacation flight luggage", in: snapshots, scope: .themes)
        #expect(flightResults.first?.id == joke.id)

        let wordResults = engine.search(query: "anxiety", in: snapshots, scope: .words)
        #expect(wordResults.first?.id == joke.id)
    }

    @Test("VideoImportCoordinator processes a pasted transcript end-to-end")
    @MainActor
    func transcriptImportCoordinator() async {
        let coordinator = VideoImportCoordinator()
        await coordinator.importFromTranscript(
            "Hey guys welcome back! Why did the coffee file a police report? It got mugged. Follow for more!",
            sourceURL: "https://example.com/clip"
        )

        if case .ready(let transcript, let drafts, let sourceURL) = coordinator.phase {
            #expect(!transcript.isEmpty)
            #expect(drafts.count == 1)
            #expect(drafts[0].fullText.lowercased().contains("coffee"))
            #expect(drafts[0].fullText.lowercased().contains("mugged"))
            #expect(drafts[0].setup.lowercased().contains("coffee"))
            #expect(drafts[0].punchline.lowercased().contains("mugged"))
            #expect(sourceURL == "https://example.com/clip")
        } else {
            Issue.record("Expected coordinator phase to be .ready, got \(coordinator.phase)")
        }
    }
}
