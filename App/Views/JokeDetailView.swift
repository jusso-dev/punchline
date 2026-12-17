import SwiftUI
import SwiftData
import PunchlineKit

struct JokeDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Bindable var joke: Joke

    @State private var showingEditor = false
    @State private var showingTellMode = false
    @State private var punchlineRevealed = true
    @State private var copiedFeedback = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 14) {
                    if joke.hasStructuredPunchline {
                        Text(joke.setup)
                            .font(.title3.weight(.medium))
                            .foregroundStyle(.primary)

                        Divider()

                        if punchlineRevealed {
                            Text(joke.punchline)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.orange)
                        } else {
                            Button {
                                withAnimation(.snappy) {
                                    punchlineRevealed = true
                                }
                            } label: {
                                Label("Reveal Punchline", systemImage: "eye.fill")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    } else {
                        Text(joke.fullText)
                            .font(.title3)
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))

                HStack(spacing: 12) {
                    Button {
                        showingTellMode = true
                    } label: {
                        Label("Tell Mode", systemImage: "mic.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        UIPasteboard.general.string = joke.fullText
                        copiedFeedback = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            copiedFeedback = false
                        }
                    } label: {
                        Label(copiedFeedback ? "Copied!" : "Copy", systemImage: copiedFeedback ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                if !joke.themes.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Themes")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)

                        FlowLayout(spacing: 8) {
                            ForEach(joke.themes, id: \.self) { theme in
                                let accent = PunchlinePalette.color(named: ThemeCatalog.accent(for: theme))
                                Label(theme, systemImage: ThemeCatalog.symbol(for: theme))
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(accent.opacity(0.14), in: Capsule())
                                    .foregroundStyle(accent)
                            }
                        }
                    }
                }

                if !joke.tagList.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tags")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)

                        FlowLayout(spacing: 8) {
                            ForEach(joke.tagList.sorted(by: { $0.name < $1.name }), id: \.id) { tag in
                                let color = PunchlinePalette.color(named: tag.colorName)
                                Text("#\(tag.name)")
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(color.opacity(0.14), in: Capsule())
                                    .foregroundStyle(color)
                            }
                        }
                    }
                }

                if let sourceNote = joke.sourceNote, !sourceNote.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Source Note")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                        Text(sourceNote)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                    }
                }

                if let rawURL = joke.sourceURL, let url = URL(string: rawURL) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Original Link")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(.uppercase)
                        Link(destination: url) {
                            Label(rawURL, systemImage: "link")
                                .font(.subheadline)
                                .lineLimit(2)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Saved \(joke.createdAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(joke.displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    joke.isFavorite.toggle()
                    joke.updatedAt = .now
                    try? modelContext.save()
                } label: {
                    Image(systemName: joke.isFavorite ? "star.fill" : "star")
                        .foregroundStyle(joke.isFavorite ? .orange : .secondary)
                }

                ShareLink(item: joke.fullText) {
                    Image(systemName: "square.and.arrow.up")
                }

                Button("Edit") {
                    showingEditor = true
                }
            }
        }
        .sheet(isPresented: $showingEditor) {
            JokeEditorSheet(editingJoke: joke)
        }
        .sheet(isPresented: $showingTellMode) {
            TellModeSheet(joke: joke)
        }
    }
}
