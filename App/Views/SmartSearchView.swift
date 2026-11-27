import SwiftUI
import SwiftData
import PunchlineKit

struct SmartSearchView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Query(sort: \Joke.createdAt, order: .reverse) private var jokes: [Joke]

    @State private var query = ""
    @State private var scope: SearchScope = .smart
    @State private var favoritesOnly = false
    @State private var expandedTerms: [String] = []
    @State private var isExpandingTheme = false
    @State private var selectedJokeID: UUID?

    private let searchEngine = ThemeSearchEngine()
    private let intelligence = JokeIntelligenceService()

    private var jokesByID: [UUID: Joke] {
        Dictionary(uniqueKeysWithValues: jokes.map { ($0.id, $0) })
    }

    private var searchResults: [JokeSearchResult] {
        let snapshots = jokes.map(JokeSearchSnapshot.init(joke:))
        return searchEngine.search(
            query: query,
            in: snapshots,
            scope: scope,
            favoritesOnly: favoritesOnly,
            expandedTerms: expandedTerms
        )
    }

    private var selectedJoke: Joke? {
        if let selectedJokeID, let match = jokesByID[selectedJokeID] {
            return match
        }
        if let firstID = searchResults.first?.id {
            return jokesByID[firstID]
        }
        return nil
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                NavigationSplitView {
                    searchList(isSplitView: true)
                        .navigationTitle("Search")
                        .searchable(text: $query, prompt: "Search words, tags, or themes (e.g. pub, golf, doctor)")
                } detail: {
                    if let joke = selectedJoke {
                        NavigationStack {
                            JokeDetailView(joke: joke)
                        }
                    } else {
                        AdaptiveEmptyDetailView()
                    }
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack {
                    searchList(isSplitView: false)
                        .navigationTitle("Search")
                        .searchable(text: $query, prompt: "Search words, tags, or themes (e.g. pub, golf, doctor)")
                        .navigationDestination(for: Joke.self) { joke in
                            JokeDetailView(joke: joke)
                        }
                }
            }
        }
        .onChange(of: query) { _, _ in
            expandedTerms = []
        }
    }

    @ViewBuilder
    private func searchList(isSplitView: Bool) -> some View {
        if isSplitView {
            List(selection: $selectedJokeID) {
                searchSections(isSplitView: true)
            }
            .listStyle(.insetGrouped)
        } else {
            List {
                searchSections(isSplitView: false)
            }
            .listStyle(.insetGrouped)
        }
    }

    @ViewBuilder
    private func searchSections(isSplitView: Bool) -> some View {
        Section {
            Picker("Search Mode", selection: $scope) {
                ForEach(SearchScope.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Toggle(isOn: $favoritesOnly) {
                Label("Favorites Only", systemImage: "star.fill")
            }
            .tint(.orange)

            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && scope != .words {
                Button {
                    Task { await runThemeExpansion() }
                } label: {
                    HStack {
                        Label(
                            intelligence.availabilityStatus.isAvailable
                                ? "Deepen Theme Search with Apple Intelligence"
                                : "Expand Theme Concepts (On-Device ML)",
                            systemImage: "sparkles"
                        )
                        Spacer()
                        if isExpandingTheme {
                            ProgressView()
                        }
                    }
                }
                .disabled(isExpandingTheme)
            }

            if !expandedTerms.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Expanded theme concepts")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(expandedTerms, id: \.self) { term in
                                Text(term)
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.purple.opacity(0.14), in: Capsule())
                                    .foregroundStyle(.purple)
                            }
                        }
                    }
                }
            }
        } footer: {
            Text(footerDescription)
        }

        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Section("Try Searching by Theme or Word") {
                let suggestions = [
                    ("pub beer drinking", "ML theme"),
                    ("paddy", "Exact word / tag"),
                    ("marriage wedding", "ML theme"),
                    ("doctor hospital", "ML theme"),
                    ("golf racing sports", "ML theme")
                ]
                ForEach(suggestions, id: \.0) { suggestion, kind in
                    Button {
                        query = suggestion
                    } label: {
                        HStack {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(.secondary)
                            Text(suggestion)
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(kind)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        } else if searchResults.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            Section("Matches (\(searchResults.count))") {
                ForEach(searchResults) { result in
                    if let joke = jokesByID[result.id] {
                        if isSplitView {
                            JokeCardView(joke: joke, matchReasons: result.reasons) {
                                joke.isFavorite.toggle()
                                joke.updatedAt = .now
                                try? modelContext.save()
                            }
                            .tag(joke.id)
                        } else {
                            NavigationLink(value: joke) {
                                JokeCardView(joke: joke, matchReasons: result.reasons) {
                                    joke.isFavorite.toggle()
                                    joke.updatedAt = .now
                                    try? modelContext.save()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var footerDescription: String {
        switch scope {
        case .smart:
            return "Combines exact word & tag matching with on-device NaturalLanguage embeddings (\(SemanticEmbedder.shared.activeBackend.rawValue))."
        case .words:
            return "Matches exact words, lemmatized terms, tags, and explicit theme names."
        case .themes:
            return "Ranks jokes by on-device ML semantic similarity — finds related jokes even when your exact words aren't in the text."
        }
    }

    private func runThemeExpansion() async {
        isExpandingTheme = true
        defer { isExpandingTheme = false }
        let expansion = await intelligence.expandThemeQuery(query)
        expandedTerms = expansion.relatedTerms
    }
}
