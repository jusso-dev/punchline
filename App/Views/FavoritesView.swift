import SwiftUI
import SwiftData
import PunchlineKit

struct FavoritesView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(
        filter: #Predicate<Joke> { $0.isFavorite == true },
        sort: \Joke.updatedAt,
        order: .reverse
    ) private var favoriteJokes: [Joke]

    let onAddJoke: () -> Void
    @State private var tellModeJoke: Joke?

    var body: some View {
        NavigationStack {
            Group {
                if favoriteJokes.isEmpty {
                    ContentUnavailableView {
                        Label("No Favorite Jokes Yet", systemImage: "star")
                    } description: {
                        Text("Star your best material so you can pull it up fast when telling a joke.")
                    } actions: {
                        Button("Add a Joke", systemImage: "plus", action: onAddJoke)
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    List {
                        ForEach(favoriteJokes) { joke in
                            NavigationLink(value: joke) {
                                JokeCardView(joke: joke) {
                                    joke.isFavorite = false
                                    joke.updatedAt = .now
                                    try? modelContext.save()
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
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Favorites")
            .navigationDestination(for: Joke.self) { joke in
                JokeDetailView(joke: joke)
            }
            .sheet(item: $tellModeJoke) { joke in
                TellModeSheet(joke: joke)
            }
        }
    }
}
