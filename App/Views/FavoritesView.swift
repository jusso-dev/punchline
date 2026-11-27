import SwiftUI
import SwiftData
import PunchlineKit

struct FavoritesView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Query(
        filter: #Predicate<Joke> { $0.isFavorite == true },
        sort: \Joke.updatedAt,
        order: .reverse
    ) private var favoriteJokes: [Joke]

    let onAddJoke: () -> Void
    @State private var tellModeJoke: Joke?
    @State private var selectedJokeID: UUID?

    private var selectedJoke: Joke? {
        guard let selectedJokeID else { return favoriteJokes.first }
        return favoriteJokes.first(where: { $0.id == selectedJokeID }) ?? favoriteJokes.first
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                NavigationSplitView {
                    favoritesContent(isSplitView: true)
                        .navigationTitle("Favorites")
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
                    favoritesContent(isSplitView: false)
                        .navigationTitle("Favorites")
                        .navigationDestination(for: Joke.self) { joke in
                            JokeDetailView(joke: joke)
                        }
                }
            }
        }
        .sheet(item: $tellModeJoke) { joke in
            TellModeSheet(joke: joke)
        }
    }

    @ViewBuilder
    private func favoritesContent(isSplitView: Bool) -> some View {
        if favoriteJokes.isEmpty {
            ContentUnavailableView {
                Label("No Favorite Jokes Yet", systemImage: "star")
            } description: {
                Text("Star your best material so you can pull it up fast when telling a joke.")
            } actions: {
                Button("Add a Joke", systemImage: "plus", action: onAddJoke)
                    .buttonStyle(.borderedProminent)
            }
        } else if isSplitView {
            List(selection: $selectedJokeID) {
                favoriteRows(isSplitView: true)
            }
            .listStyle(.insetGrouped)
        } else {
            List {
                favoriteRows(isSplitView: false)
            }
            .listStyle(.insetGrouped)
        }
    }

    @ViewBuilder
    private func favoriteRows(isSplitView: Bool) -> some View {
        ForEach(favoriteJokes) { joke in
            Group {
                if isSplitView {
                    JokeCardView(joke: joke) {
                        joke.isFavorite = false
                        joke.updatedAt = .now
                        try? modelContext.save()
                    }
                    .tag(joke.id)
                } else {
                    NavigationLink(value: joke) {
                        JokeCardView(joke: joke) {
                            joke.isFavorite = false
                            joke.updatedAt = .now
                            try? modelContext.save()
                        }
                    }
                }
            }
            .swipeActions(edge: .leading) {
                Button {
                    tellModeJoke = joke
                } label: {
                    Label("Tell Mode", systemImage: "mic.fill")
                }
                .tint(.indigo)
            }
        }
    }
}
