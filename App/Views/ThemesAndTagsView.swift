import SwiftUI
import SwiftData
import PunchlineKit

struct ThemesAndTagsView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Joke.createdAt, order: .reverse) private var jokes: [Joke]
    @Query(sort: \Tag.name) private var tags: [Tag]

    @State private var newTagName = ""
    @State private var selectedNewTagColor = TagColorPalette.defaultColor
    @State private var showingNewTagSheet = false

    private var themeSummaries: [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        for def in ThemeCatalog.all {
            counts[def.name] = 0
        }
        for joke in jokes {
            for theme in joke.themes {
                counts[theme, default: 0] += 1
            }
        }
        return counts
            .filter { $0.value > 0 || ThemeCatalog.definition(named: $0.key) != nil }
            .sorted { lhs, rhs in
                if lhs.value != rhs.value { return lhs.value > rhs.value }
                return lhs.key < rhs.key
            }
            .map { (name: $0.key, count: $0.value) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Themes") {
                    ForEach(themeSummaries, id: \.name) { item in
                        NavigationLink {
                            FilteredJokesCollectionView(
                                title: item.name,
                                jokes: jokes.filter { $0.themes.contains(item.name) }
                            )
                        } label: {
                            HStack(spacing: 12) {
                                let accent = PunchlinePalette.color(named: ThemeCatalog.accent(for: item.name))
                                Image(systemName: ThemeCatalog.symbol(for: item.name))
                                    .font(.body)
                                    .foregroundStyle(accent)
                                    .frame(width: 28, height: 28)
                                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

                                Text(item.name)
                                    .font(.body)

                                Spacer()

                                Text("\(item.count)")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section {
                    if tags.isEmpty {
                        Text("No tags yet. Add tags when saving a joke or tap + above.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(tags) { tag in
                            NavigationLink {
                                FilteredJokesCollectionView(
                                    title: "#\(tag.name)",
                                    jokes: tag.jokes.sorted { $0.createdAt > $1.createdAt }
                                )
                            } label: {
                                HStack(spacing: 10) {
                                    Circle()
                                        .fill(PunchlinePalette.color(named: tag.colorName))
                                        .frame(width: 10, height: 10)
                                    Text("#\(tag.name)")
                                    Spacer()
                                    Text("\(tag.jokes.count)")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onDelete(perform: deleteTags)
                    }
                } header: {
                    HStack {
                        Text("Tags")
                        Spacer()
                        Button {
                            showingNewTagSheet = true
                        } label: {
                            Label("New Tag", systemImage: "plus.circle")
                                .font(.caption.weight(.semibold))
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Themes & Tags")
            .navigationDestination(for: Joke.self) { joke in
                JokeDetailView(joke: joke)
            }
            .sheet(isPresented: $showingNewTagSheet) {
                NavigationStack {
                    Form {
                        Section("Tag Name") {
                            TextField("e.g. standup, clean, wedding", text: $newTagName)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }

                        Section("Color") {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 14) {
                                ForEach(TagColorPalette.all, id: \.self) { colorName in
                                    let isSelected = selectedNewTagColor == colorName
                                    Button {
                                        selectedNewTagColor = colorName
                                    } label: {
                                        Circle()
                                            .fill(PunchlinePalette.color(named: colorName))
                                            .frame(width: 34, height: 34)
                                            .overlay {
                                                if isSelected {
                                                    Image(systemName: "checkmark")
                                                        .font(.caption.bold())
                                                        .foregroundStyle(.white)
                                                }
                                            }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 6)
                        }
                    }
                    .navigationTitle("New Tag")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showingNewTagSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Create") {
                                createTag()
                                showingNewTagSheet = false
                            }
                            .disabled(Tag.normalize(newTagName).isEmpty)
                        }
                    }
                }
                .presentationDetents([.medium])
            }
        }
    }

    private func createTag() {
        let normalized = Tag.normalize(newTagName)
        guard !normalized.isEmpty else { return }
        if !tags.contains(where: { $0.name == normalized }) {
            let tag = Tag(name: normalized, colorName: selectedNewTagColor)
            modelContext.insert(tag)
            try? modelContext.save()
        }
        newTagName = ""
    }

    private func deleteTags(at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(tags[index])
        }
        try? modelContext.save()
    }
}

private struct FilteredJokesCollectionView: View {
    @Environment(\.modelContext) private var modelContext
    let title: String
    let jokes: [Joke]

    var body: some View {
        Group {
            if jokes.isEmpty {
                ContentUnavailableView(
                    "No Jokes in \(title)",
                    systemImage: "sparkles",
                    description: Text("Tag or categorize a joke with \(title) to see it here.")
                )
            } else {
                List(jokes) { joke in
                    NavigationLink(value: joke) {
                        JokeCardView(joke: joke) {
                            joke.isFavorite.toggle()
                            joke.updatedAt = .now
                            try? modelContext.save()
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
        .navigationTitle(title)
    }
}
