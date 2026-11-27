import SwiftUI
import SwiftData
import PunchlineKit

struct JokesListView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Joke.createdAt, order: .reverse) private var jokes: [Joke]

    let onAddJoke: () -> Void
    let onImportVideo: () -> Void
    let onOpenSettings: () -> Void

    @State private var selectedTheme: String?
    @State private var sortOrder: SortOrderOption = .newest

    enum SortOrderOption: String, CaseIterable, Identifiable {
        case newest = "Newest First"
        case recentlyUpdated = "Recently Updated"
        case alphabetical = "A to Z"
        var id: String { rawValue }
    }

    private var availableThemes: [String] {
        var counts: [String: Int] = [:]
        for joke in jokes {
            for theme in joke.themes {
                counts[theme, default: 0] += 1
            }
        }
        return counts
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
            .map(\.key)
    }

    private var displayedJokes: [Joke] {
        let filtered: [Joke]
        if let selectedTheme {
            filtered = jokes.filter { $0.themes.contains(selectedTheme) }
        } else {
            filtered = jokes
        }

        switch sortOrder {
        case .newest:
            return filtered.sorted { $0.createdAt > $1.createdAt }
        case .recentlyUpdated:
            return filtered.sorted { $0.updatedAt > $1.updatedAt }
        case .alphabetical:
            return filtered.sorted { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                if jokes.isEmpty {
                    emptyStateView
                } else {
                    List {
                        if !availableThemes.isEmpty {
                            Section {
                                ThemeChipBar(availableThemes: availableThemes, selectedTheme: $selectedTheme)
                                    .listRowInsets(EdgeInsets())
                                    .listRowBackground(Color.clear)
                            }
                        }

                        Section {
                            ForEach(displayedJokes) { joke in
                                NavigationLink(value: joke) {
                                    JokeCardView(joke: joke) {
                                        toggleFavorite(joke)
                                    }
                                }
                                .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                    Button {
                                        toggleFavorite(joke)
                                    } label: {
                                        Label(
                                            joke.isFavorite ? "Unfavorite" : "Favorite",
                                            systemImage: joke.isFavorite ? "star.slash" : "star.fill"
                                        )
                                    }
                                    .tint(.orange)
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        deleteJoke(joke)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        } header: {
                            HStack {
                                Text(selectedTheme ?? "All Jokes")
                                Spacer()
                                Text("\(displayedJokes.count)")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Punchline")
            .navigationDestination(for: Joke.self) { joke in
                JokeDetailView(joke: joke)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onOpenSettings) {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort", selection: $sortOrder) {
                            ForEach(SortOrderOption.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                    .accessibilityLabel("Sort Jokes")

                    Button(action: onImportVideo) {
                        Image(systemName: "video.badge.plus")
                    }
                    .accessibilityLabel("Import Joke from Video")

                    Button(action: onAddJoke) {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add Joke")
                }
            }
        }
    }

    private var emptyStateView: some View {
        ContentUnavailableView {
            Label("Your Joke Vault is Empty", systemImage: "face.smiling")
        } description: {
            Text("Save jokes manually, share text from any app via the iOS Share Sheet, or import a joke from a video link.")
        } actions: {
            HStack(spacing: 12) {
                Button("Add Joke", systemImage: "plus", action: onAddJoke)
                    .buttonStyle(.borderedProminent)

                Button("Load Samples", systemImage: "sparkles") {
                    SampleJokes.insertSamples(into: modelContext)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func toggleFavorite(_ joke: Joke) {
        withAnimation {
            joke.isFavorite.toggle()
            joke.updatedAt = .now
            try? modelContext.save()
        }
    }

    private func deleteJoke(_ joke: Joke) {
        withAnimation {
            modelContext.delete(joke)
            try? modelContext.save()
        }
    }
}
