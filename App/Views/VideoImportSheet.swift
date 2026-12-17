import PhotosUI
import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import PunchlineKit

struct VideoImportSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Tag.name) private var allTags: [Tag]

    enum ImportTab: String, CaseIterable, Identifiable {
        case link = "Video Link"
        case localFile = "Video File"
        case transcript = "Transcript"
        var id: String { rawValue }
    }

    @State private var activeTab: ImportTab = .link
    @State private var urlInput: String
    @State private var pastedTranscript = ""
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showingFileImporter = false
    @State private var coordinator = VideoImportCoordinator()
    @State private var savedDraftIDs: Set<String> = []
    @State private var showTranscriptDisclosure = false

    private var backendURL: String {
        SharedAppGroup.userDefaults.string(forKey: SharedAppGroup.backendURLDefaultsKey) ?? ""
    }

    private var backendToken: String {
        SharedAppGroup.userDefaults.string(forKey: SharedAppGroup.backendTokenDefaultsKey) ?? ""
    }

    init(initialURL: String = "") {
        _urlInput = State(initialValue: initialURL)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Input Source", selection: $activeTab) {
                        ForEach(ImportTab.allCases) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                switch activeTab {
                case .link:
                    linkInputSection
                case .localFile:
                    localFileSection
                case .transcript:
                    transcriptInputSection
                }

                phaseStatusSection
            }
            .navigationTitle("Import from Video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .fileImporter(
                isPresented: $showingFileImporter,
                allowedContentTypes: [.movie, .audio, .mpeg4Movie, .quickTimeMovie],
                allowsMultipleSelection: false
            ) { result in
                handlePickedFile(result)
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task { await handlePickedPhotoVideo(newItem) }
            }
            .task {
                if !urlInput.isEmpty {
                    await coordinator.importFromURL(
                        urlInput,
                        backendEndpoint: backendURL,
                        backendToken: backendToken
                    )
                }
            }
        }
    }

    private var linkInputSection: some View {
        Section {
            TextField("https://youtube.com/watch?v=... or .mp4 URL", text: $urlInput)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            if !urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                classificationBadge(for: VideoURLClassifier.classify(urlInput))
            }

            Button {
                Task {
                    await coordinator.importFromURL(
                        urlInput,
                        backendEndpoint: backendURL,
                        backendToken: backendToken
                    )
                }
            } label: {
                Label("Fetch, Transcribe & Find Joke", systemImage: "wand.and.stars")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isBusy)
        } footer: {
            Text("Supports direct video/audio URLs (.mp4/.mov/.m4a) via on-device iOS 27 SpeechAnalyzer and best-effort YouTube captions. For TikTok/Reels/X, use Video File, Transcript, or configure a companion backend in Settings.")
        }
    }

    private var localFileSection: some View {
        Section {
            PhotosPicker(selection: $selectedPhotoItem, matching: .videos) {
                Label("Pick Video from Photos", systemImage: "photo.on.rectangle.angled")
            }
            .disabled(isBusy)

            Button {
                showingFileImporter = true
            } label: {
                Label("Choose Video or Audio from Files", systemImage: "folder")
            }
            .disabled(isBusy)
        } footer: {
            Text("Audio is extracted and transcribed 100% on-device using AVFoundation + iOS 27 SpeechAnalyzer.")
        }
    }

    private var transcriptInputSection: some View {
        Section {
            TextField("Paste a video transcript or stand-up clip text...", text: $pastedTranscript, axis: .vertical)
                .lineLimit(5...12)

            Button {
                Task {
                    await coordinator.importFromTranscript(pastedTranscript, sourceURL: urlInput.isEmpty ? nil : urlInput)
                }
            } label: {
                Label("Find Joke in Transcript", systemImage: "sparkles")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(pastedTranscript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isBusy)
        }
    }

    @ViewBuilder
    private var phaseStatusSection: some View {
        switch coordinator.phase {
        case .idle:
            EmptyView()

        case .fetching(let status):
            Section("Progress") {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(status)
                }
            }

        case .transcribing:
            Section("Progress") {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Transcribing audio on-device with SpeechAnalyzer...")
                }
            }

        case .extractingJokes:
            Section("Progress") {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Extracting joke & suggesting themes...")
                }
            }

        case .failed(let message, let suggestsBackend):
            Section("Could Not Import Automatically") {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .font(.subheadline)

                if suggestsBackend {
                    Button("Switch to Paste Transcript") {
                        activeTab = .transcript
                    }
                    Button("Switch to Local Video File") {
                        activeTab = .localFile
                    }
                }
            }

        case .ready(let transcript, let drafts, let sourceURL):
            Section("Found \(drafts.count) Joke\(drafts.count == 1 ? "" : "s")") {
                ForEach(drafts) { draft in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(draft.title.isEmpty ? "Extracted Joke" : draft.title)
                            .font(.headline)

                        if !draft.setup.isEmpty && !draft.punchline.isEmpty {
                            Text(draft.setup)
                                .font(.subheadline)
                            Text(draft.punchline)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.orange)
                        } else {
                            Text(draft.fullText)
                                .font(.subheadline)
                        }

                        if !draft.themes.isEmpty || !draft.tags.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(draft.themes, id: \.self) { theme in
                                        Text(theme)
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Color.orange.opacity(0.14), in: Capsule())
                                            .foregroundStyle(.orange)
                                    }
                                    ForEach(draft.tags, id: \.self) { tag in
                                        Text("#\(Tag.normalize(tag))")
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(Color.indigo.opacity(0.14), in: Capsule())
                                            .foregroundStyle(.indigo)
                                    }
                                }
                            }
                        }

                        let alreadySaved = savedDraftIDs.contains(draft.id)
                        Button {
                            saveDraft(draft, sourceURL: sourceURL)
                        } label: {
                            Label(
                                alreadySaved ? "Saved to Punchline" : "Save Joke",
                                systemImage: alreadySaved ? "checkmark.circle.fill" : "plus.circle.fill"
                            )
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(alreadySaved)
                    }
                    .padding(.vertical, 6)
                }
            }

            if !transcript.isEmpty {
                Section {
                    DisclosureGroup("View Raw Transcript", isExpanded: $showTranscriptDisclosure) {
                        Text(transcript)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }

    private var isBusy: Bool {
        switch coordinator.phase {
        case .fetching, .transcribing, .extractingJokes:
            return true
        default:
            return false
        }
    }

    @ViewBuilder
    private func classificationBadge(for classification: VideoLinkClassification) -> some View {
        let hasBackend = !backendURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        switch classification {
        case .youtube(let id, _):
            if hasBackend {
                Label("YouTube video (\(id)) — captions on-device with backend Whisper fallback", systemImage: "play.rectangle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
            } else {
                Label("YouTube video (\(id)) — best-effort captions (connect backend for PO-token or caption-less videos)", systemImage: "play.rectangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        case .directMedia:
            Label("Direct media file — will transcribe 100% on-device", systemImage: "waveform")
                .font(.caption)
                .foregroundStyle(.green)
        case .unsupportedSocial(let platform, _):
            if hasBackend {
                Label("\(platform) link — will transcribe via companion backend", systemImage: "server.rack")
                    .font(.caption)
                    .foregroundStyle(.green)
            } else {
                Label("\(platform) link — needs backend extractor or Video File / Transcript", systemImage: "server.rack")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        case .unknownWeb:
            Label("Web URL — requires companion extractor backend", systemImage: "globe")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .invalid:
            Label("Not a valid URL", systemImage: "xmark.circle")
                .font(.caption)
                .foregroundStyle(.red)
        }
    }

    private func handlePickedFile(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let pickedURL = urls.first else { return }
        Task {
            let accessed = pickedURL.startAccessingSecurityScopedResource()
            defer { if accessed { pickedURL.stopAccessingSecurityScopedResource() } }
            let tempCopy = FileManager.default.temporaryDirectory
                .appendingPathComponent("picked-\(UUID().uuidString).\(pickedURL.pathExtension)")
            try? FileManager.default.copyItem(at: pickedURL, to: tempCopy)
            await coordinator.importFromLocalVideo(tempCopy)
            try? FileManager.default.removeItem(at: tempCopy)
        }
    }

    private func handlePickedPhotoVideo(_ item: PhotosPickerItem) async {
        do {
            if let data = try await item.loadTransferable(type: Data.self) {
                let tempURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("photos-video-\(UUID().uuidString).mov")
                try data.write(to: tempURL)
                await coordinator.importFromLocalVideo(tempURL)
                try? FileManager.default.removeItem(at: tempURL)
            }
        } catch {
            coordinator.phase = .failed(message: "Could not load selected video: \(error.localizedDescription)", suggestsBackend: false)
        }
    }

    private func saveDraft(_ draft: ExtractedJokeDraft, sourceURL: String?) {
        let resolvedTags: [Tag] = draft.tags
            .map(Tag.normalize)
            .filter { !$0.isEmpty }
            .map { name in
                if let existing = allTags.first(where: { $0.name == name }) {
                    return existing
                }
                let created = Tag(name: name, colorName: TagColorPalette.suggestedColor(for: name))
                modelContext.insert(created)
                return created
            }

        let hasSplit = !draft.setup.isEmpty && !draft.punchline.isEmpty
        let joke = Joke(
            title: draft.title,
            body: hasSplit ? "" : draft.fullText,
            setup: hasSplit ? draft.setup : "",
            punchline: hasSplit ? draft.punchline : "",
            themes: draft.themes,
            isFavorite: false,
            sourceURL: sourceURL,
            sourceNote: "Imported from video",
            tags: resolvedTags
        )
        joke.embeddingVector = SemanticEmbedder.shared.embed(text: joke.searchableText)
        modelContext.insert(joke)
        try? modelContext.save()
        savedDraftIDs.insert(draft.id)
    }
}
