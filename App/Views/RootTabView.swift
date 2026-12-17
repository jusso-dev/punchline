import SwiftUI
import SwiftData
import PunchlineKit

struct RootTabView: View {
    @Environment(\.modelContext) private var modelContext

    @Binding var pendingImportURL: String?
    @Binding var pendingJokeID: UUID?

    @State private var selectedTab: AppTab = .jokes
    @State private var showingNewJoke = false
    @State private var showingVideoImport = false
    @State private var showingSettings = false
    @State private var videoImportPrefillURL = ""
    @State private var reviewedImportedJoke: Joke?

    enum AppTab: Hashable {
        case jokes
        case favorites
        case themes
        case search
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            Tab("Jokes", systemImage: "face.smiling", value: AppTab.jokes) {
                JokesListView(
                    onAddJoke: { showingNewJoke = true },
                    onImportVideo: {
                        videoImportPrefillURL = ""
                        showingVideoImport = true
                    },
                    onOpenSettings: { showingSettings = true }
                )
            }

            Tab("Favorites", systemImage: "star.fill", value: AppTab.favorites) {
                FavoritesView(onAddJoke: { showingNewJoke = true })
            }

            Tab("Themes", systemImage: "sparkles.rectangle.stack", value: AppTab.themes) {
                ThemesAndTagsView()
            }

            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search, role: .search) {
                SmartSearchView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tint(.orange)
        .sheet(isPresented: $showingNewJoke) {
            JokeEditorSheet()
        }
        .sheet(isPresented: $showingVideoImport) {
            VideoImportSheet(initialURL: videoImportPrefillURL)
        }
        .sheet(isPresented: $showingSettings) {
            SettingsSheet()
        }
        .sheet(item: $reviewedImportedJoke) { joke in
            NavigationStack {
                JokeDetailView(joke: joke)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") {
                                reviewedImportedJoke = nil
                            }
                        }
                    }
            }
        }
        .onChange(of: pendingImportURL) { _, newValue in
            guard let newValue, !newValue.isEmpty else { return }
            videoImportPrefillURL = newValue
            showingVideoImport = true
            pendingImportURL = nil
        }
        .onChange(of: pendingJokeID) { _, newID in
            guard let newID else { return }
            openImportedJoke(withID: newID)
            pendingJokeID = nil
        }
    }

    private func openImportedJoke(withID id: UUID) {
        selectedTab = .jokes
        let descriptor = FetchDescriptor<Joke>(
            predicate: #Predicate { $0.id == id }
        )
        if let found = try? modelContext.fetch(descriptor).first {
            reviewedImportedJoke = found
        }
    }
}
