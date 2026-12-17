import SwiftUI
import SwiftData
import PunchlineKit

struct JokeEditorSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Tag.name) private var allTags: [Tag]

    let editingJoke: Joke?

    @State private var title: String
    @State private var useStructuredFormat: Bool
    @State private var bodyText: String
    @State private var setupText: String
    @State private var punchlineText: String
    @State private var isFavorite: Bool
    @State private var selectedThemes: Set<String>
    @State private var selectedTagNames: Set<String>
    @State private var newTagInput = ""
    @State private var sourceNote: String
    @State private var sourceURL: String
    @State private var isAutoTagging = false

    private let intelligence = JokeIntelligenceService()

    init(editingJoke: Joke? = nil) {
        self.editingJoke = editingJoke
        _title = State(initialValue: editingJoke?.title ?? "")
        _useStructuredFormat = State(initialValue: editingJoke?.hasStructuredPunchline ?? false)
        _bodyText = State(initialValue: editingJoke?.body ?? "")
        _setupText = State(initialValue: editingJoke?.setup ?? "")
        _punchlineText = State(initialValue: editingJoke?.punchline ?? "")
        _isFavorite = State(initialValue: editingJoke?.isFavorite ?? false)
        _selectedThemes = State(initialValue: Set(editingJoke?.themes ?? []))
        _selectedTagNames = State(initialValue: Set(editingJoke?.tagList.map(\.name) ?? []))
        _sourceNote = State(initialValue: editingJoke?.sourceNote ?? "")
        _sourceURL = State(initialValue: editingJoke?.sourceURL ?? "")
    }

    private var combinedInputText: String {
        if useStructuredFormat {
            return "\(setupText)\n\(punchlineText)".trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        if useStructuredFormat {
            return !setupText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                   !punchlineText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title (optional)", text: $title)

                    Toggle("Split Setup & Punchline", isOn: $useStructuredFormat)
                        .tint(.orange)

                    if useStructuredFormat {
                        TextField("Setup...", text: $setupText, axis: .vertical)
                            .lineLimit(2...6)
                        TextField("Punchline...", text: $punchlineText, axis: .vertical)
                            .lineLimit(2...5)
                    } else {
                        TextField("Write or paste your joke...", text: $bodyText, axis: .vertical)
                            .lineLimit(4...10)
                    }

                    Toggle(isOn: $isFavorite) {
                        Label("Favorite", systemImage: isFavorite ? "star.fill" : "star")
                    }
                    .tint(.orange)
                }

                Section {
                    Button {
                        Task { await runAutoTag() }
                    } label: {
                        HStack {
                            Label(
                                intelligence.availabilityStatus.isAvailable
                                    ? "Auto-Tag & Theme with Apple Intelligence"
                                    : "Auto-Tag & Theme (On-Device ML)",
                                systemImage: "sparkles"
                            )
                            Spacer()
                            if isAutoTagging {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(combinedInputText.isEmpty || isAutoTagging)
                }

                Section("Themes") {
                    FlowLayout(spacing: 8) {
                        ForEach(ThemeCatalog.all) { theme in
                            let isSelected = selectedThemes.contains(theme.name)
                            let accent = PunchlinePalette.color(named: theme.accentName)
                            Button {
                                if isSelected {
                                    selectedThemes.remove(theme.name)
                                } else {
                                    selectedThemes.insert(theme.name)
                                }
                            } label: {
                                Label(theme.name, systemImage: theme.symbolName)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(isSelected ? accent : Color(.secondarySystemFill), in: Capsule())
                                    .foregroundStyle(isSelected ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("Tags") {
                    HStack {
                        TextField("Add a tag (e.g. clean, standup)", text: $newTagInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit(addTypedTag)
                        Button("Add", action: addTypedTag)
                            .disabled(Tag.normalize(newTagInput).isEmpty)
                    }

                    let combinedTagNames = Array(Set(allTags.map(\.name)).union(selectedTagNames)).sorted()
                    if !combinedTagNames.isEmpty {
                        FlowLayout(spacing: 8) {
                            ForEach(combinedTagNames, id: \.self) { tagName in
                                let isSelected = selectedTagNames.contains(tagName)
                                Button {
                                    if isSelected {
                                        selectedTagNames.remove(tagName)
                                    } else {
                                        selectedTagNames.insert(tagName)
                                    }
                                } label: {
                                    Text("#\(tagName)")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(isSelected ? Color.indigo : Color(.secondarySystemFill), in: Capsule())
                                        .foregroundStyle(isSelected ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("Source (Optional)") {
                    TextField("Comedian, friend, or context", text: $sourceNote)
                    TextField("Source URL", text: $sourceURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
            .navigationTitle(editingJoke == nil ? "New Joke" : "Edit Joke")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveJoke()
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
    }

    private func addTypedTag() {
        let normalized = Tag.normalize(newTagInput)
        guard !normalized.isEmpty else { return }
        selectedTagNames.insert(normalized)
        newTagInput = ""
    }

    private func runAutoTag() async {
        isAutoTagging = true
        defer { isAutoTagging = false }

        let suggestion = await intelligence.suggestMetadata(for: combinedInputText)
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !suggestion.title.isEmpty {
            title = suggestion.title
        }
        for theme in suggestion.themes {
            selectedThemes.insert(theme)
        }
        for tag in suggestion.tags {
            selectedTagNames.insert(Tag.normalize(tag))
        }
        if !useStructuredFormat && !suggestion.setup.isEmpty && !suggestion.punchline.isEmpty {
            setupText = suggestion.setup
            punchlineText = suggestion.punchline
            useStructuredFormat = true
        }
    }

    private func saveJoke() {
        let resolvedTags: [Tag] = selectedTagNames.sorted().map { name in
            if let existing = allTags.first(where: { $0.name == name }) {
                return existing
            }
            let created = Tag(name: name, colorName: TagColorPalette.suggestedColor(for: name))
            modelContext.insert(created)
            return created
        }

        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBody = useStructuredFormat ? "" : bodyText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSetup = useStructuredFormat ? setupText.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let cleanPunchline = useStructuredFormat ? punchlineText.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let cleanSourceNote = sourceNote.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSourceURL = sourceURL.trimmingCharacters(in: .whitespacesAndNewlines)

        let joke: Joke
        if let editingJoke {
            joke = editingJoke
            joke.title = cleanTitle
            joke.body = cleanBody
            joke.setup = cleanSetup
            joke.punchline = cleanPunchline
            joke.themes = selectedThemes.sorted()
            joke.isFavorite = isFavorite
            joke.sourceNote = cleanSourceNote.isEmpty ? nil : cleanSourceNote
            joke.sourceURL = cleanSourceURL.isEmpty ? nil : cleanSourceURL
            joke.tags = resolvedTags
            joke.updatedAt = .now
        } else {
            joke = Joke(
                title: cleanTitle,
                body: cleanBody,
                setup: cleanSetup,
                punchline: cleanPunchline,
                themes: selectedThemes.sorted(),
                isFavorite: isFavorite,
                sourceURL: cleanSourceURL.isEmpty ? nil : cleanSourceURL,
                sourceNote: cleanSourceNote.isEmpty ? nil : cleanSourceNote,
                tags: resolvedTags
            )
            modelContext.insert(joke)
        }

        joke.embeddingVector = SemanticEmbedder.shared.embed(text: joke.searchableText)
        try? modelContext.save()
    }
}
