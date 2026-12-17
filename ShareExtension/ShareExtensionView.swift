import SwiftData
import SwiftUI
import PunchlineKit

struct SharedIncomingPayload: Sendable {
    let text: String
    let sharedURL: URL?

    var isLikelyVideoURL: Bool {
        guard let sharedURL else { return false }
        switch VideoURLClassifier.classify(sharedURL.absoluteString) {
        case .youtube, .directMedia, .unsupportedSocial:
            return true
        case .unknownWeb, .invalid:
            return false
        }
    }
}

struct ShareExtensionView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.openURL) private var openURL
    @Query(sort: \Tag.name) private var existingTags: [Tag]

    let payload: SharedIncomingPayload
    let onCancel: () -> Void
    let onComplete: () -> Void

    @State private var title = ""
    @State private var jokeText: String
    @State private var isFavorite = false
    @State private var selectedThemes: Set<String> = []
    @State private var selectedTagNames: Set<String> = []
    @State private var newTagInput = ""
    @State private var isSubmittingBackground = false
    @State private var backgroundStatusMessage: String?
    @State private var backgroundErrorMessage: String?

    private var hasConfiguredBackend: Bool {
        SharedAppGroup.configuredBackendURL != nil
    }

    init(payload: SharedIncomingPayload, onCancel: @escaping () -> Void, onComplete: @escaping () -> Void) {
        self.payload = payload
        self.onCancel = onCancel
        self.onComplete = onComplete
        let initialText = payload.text.isEmpty ? (payload.sharedURL?.absoluteString ?? "") : payload.text
        _jokeText = State(initialValue: initialText)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let url = payload.sharedURL, payload.isLikelyVideoURL || hasConfiguredBackend {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Label(
                                payload.isLikelyVideoURL ? "Video link detected" : "Web link detected",
                                systemImage: "video.badge.plus"
                            )
                            .font(.headline)
                            .foregroundStyle(.orange)

                            if hasConfiguredBackend {
                                Text("Transcribe in the background via your companion backend and receive a notification when the joke draft is ready to review.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                Button {
                                    startBackgroundTranscription(videoURL: url)
                                } label: {
                                    HStack {
                                        if isSubmittingBackground {
                                            ProgressView()
                                                .tint(.white)
                                        } else {
                                            Image(systemName: "waveform.badge.plus")
                                        }
                                        Text(isSubmittingBackground ? "Queueing..." : "Transcribe in Background")
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(isSubmittingBackground)

                                Button {
                                    openInMainApp(videoURL: url)
                                } label: {
                                    Label("Open in Punchline Now", systemImage: "arrow.up.forward.app")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .disabled(isSubmittingBackground)
                            } else {
                                Text("Open Punchline to fetch captions or transcribe and extract the joke automatically. Configure a companion backend in Settings to enable background Share Sheet transcription.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)

                                Button {
                                    openInMainApp(videoURL: url)
                                } label: {
                                    Label("Import Video in Punchline", systemImage: "arrow.up.forward.app")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                            }

                            if let backgroundStatusMessage {
                                Label(backgroundStatusMessage, systemImage: "checkmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.green)
                            }

                            if let backgroundErrorMessage {
                                Label(backgroundErrorMessage, systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.red)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("Joke") {
                    TextField("Title (optional)", text: $title)
                    TextField("Joke text...", text: $jokeText, axis: .vertical)
                        .lineLimit(3...8)
                    Toggle(isOn: $isFavorite) {
                        Label("Favorite", systemImage: isFavorite ? "star.fill" : "star")
                    }
                    .tint(.orange)
                }

                Section("Quick Themes") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ThemeCatalog.all.prefix(8)) { theme in
                                let isSelected = selectedThemes.contains(theme.name)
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
                                        .background(isSelected ? Color.orange : Color(.secondarySystemFill), in: Capsule())
                                        .foregroundStyle(isSelected ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section("Tags") {
                    HStack {
                        TextField("Add tag...", text: $newTagInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit(addTypedTag)
                        Button("Add", action: addTypedTag)
                            .disabled(Tag.normalize(newTagInput).isEmpty)
                    }

                    let allNames = Array(Set(existingTags.map(\.name)).union(selectedTagNames)).sorted()
                    if !allNames.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(allNames, id: \.self) { name in
                                    let isSelected = selectedTagNames.contains(name)
                                    Button {
                                        if isSelected {
                                            selectedTagNames.remove(name)
                                        } else {
                                            selectedTagNames.insert(name)
                                        }
                                    } label: {
                                        Text("#\(name)")
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 6)
                                            .background(isSelected ? Color.indigo : Color(.secondarySystemFill), in: Capsule())
                                            .foregroundStyle(isSelected ? .white : .primary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Save to Punchline")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        saveSharedJoke()
                        onComplete()
                    }
                    .disabled(jokeText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                preselectSuggestedThemes()
            }
        }
        .tint(.orange)
    }

    private func preselectSuggestedThemes() {
        guard selectedThemes.isEmpty, !jokeText.isEmpty else { return }
        let predicted = SemanticEmbedder.shared.classifyThemes(for: jokeText, maxCount: 2)
        for match in predicted {
            selectedThemes.insert(match.theme)
        }
    }

    private func addTypedTag() {
        let normalized = Tag.normalize(newTagInput)
        guard !normalized.isEmpty else { return }
        selectedTagNames.insert(normalized)
        newTagInput = ""
    }

    private func saveSharedJoke() {
        let resolvedTags: [Tag] = selectedTagNames.sorted().map { name in
            if let existing = existingTags.first(where: { $0.name == name }) {
                return existing
            }
            let created = Tag(name: name, colorName: TagColorPalette.suggestedColor(for: name))
            modelContext.insert(created)
            return created
        }

        let cleanedText = jokeText.trimmingCharacters(in: .whitespacesAndNewlines)
        let joke = Joke(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            body: cleanedText,
            themes: selectedThemes.sorted(),
            isFavorite: isFavorite,
            sourceURL: payload.sharedURL?.absoluteString,
            sourceNote: "Shared via iOS Share Sheet",
            tags: resolvedTags
        )
        joke.embeddingVector = SemanticEmbedder.shared.embed(text: joke.searchableText)
        modelContext.insert(joke)
        try? modelContext.save()
    }

    private func startBackgroundTranscription(videoURL: URL) {
        isSubmittingBackground = true
        backgroundErrorMessage = nil
        backgroundStatusMessage = nil

        Task {
            await BackgroundVideoImportManager.shared.requestNotificationAuthorization()
            do {
                _ = try BackgroundVideoImportManager.shared.enqueueBackgroundExtraction(
                    videoURL: videoURL,
                    title: title,
                    themes: selectedThemes.sorted(),
                    tagNames: selectedTagNames.sorted(),
                    isFavorite: isFavorite
                )
                backgroundStatusMessage = "Queued in background! You'll be notified when ready."
                try? await Task.sleep(for: .milliseconds(650))
                onComplete()
            } catch {
                backgroundErrorMessage = error.localizedDescription
                isSubmittingBackground = false
            }
        }
    }

    private func openInMainApp(videoURL: URL) {
        if let deepLink = PunchlineDeepLink.makeImportURL(for: videoURL) {
            openURL(deepLink)
        }
        onComplete()
    }
}
