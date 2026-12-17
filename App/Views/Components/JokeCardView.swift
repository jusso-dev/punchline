import SwiftUI
import PunchlineKit

struct JokeCardView: View {
    let joke: Joke
    var matchReasons: [SearchMatchReason] = []
    var onToggleFavorite: () -> Void

    @State private var revealPunchline = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Text(joke.displayTitle)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                Spacer(minLength: 4)

                Button(action: onToggleFavorite) {
                    Image(systemName: joke.isFavorite ? "star.fill" : "star")
                        .font(.body)
                        .foregroundStyle(joke.isFavorite ? .orange : .secondary)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(joke.isFavorite ? "Remove from Favorites" : "Add to Favorites")
            }

            if joke.hasStructuredPunchline {
                Text(joke.setup)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(3)

                if revealPunchline {
                    Text(joke.punchline)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.orange)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                } else {
                    Button {
                        withAnimation(.snappy) {
                            revealPunchline = true
                        }
                    } label: {
                        Label("Tap to reveal punchline", systemImage: "eye")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.orange)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text(joke.previewText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            if !matchReasons.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(matchReasons, id: \.self) { reason in
                            Label(reason.label, systemImage: icon(for: reason))
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(badgeColor(for: reason).opacity(0.14), in: Capsule())
                                .foregroundStyle(badgeColor(for: reason))
                        }
                    }
                }
            }

            if !joke.themes.isEmpty || !joke.tagList.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(joke.themes, id: \.self) { theme in
                            let accent = PunchlinePalette.color(named: ThemeCatalog.accent(for: theme))
                            Label(theme, systemImage: ThemeCatalog.symbol(for: theme))
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(accent.opacity(0.12), in: Capsule())
                                .foregroundStyle(accent)
                        }

                        ForEach(joke.tagList.sorted(by: { $0.name < $1.name }), id: \.id) { tag in
                            let color = PunchlinePalette.color(named: tag.colorName)
                            Text("#\(tag.name)")
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(color.opacity(0.10), in: Capsule())
                                .foregroundStyle(color)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func icon(for reason: SearchMatchReason) -> String {
        switch reason {
        case .wordMatch: return "text.magnifyingglass"
        case .tagMatch: return "number"
        case .themeMatch: return "sparkles"
        case .semanticTheme: return "brain"
        }
    }

    private func badgeColor(for reason: SearchMatchReason) -> Color {
        switch reason {
        case .wordMatch: return .blue
        case .tagMatch: return .teal
        case .themeMatch: return .orange
        case .semanticTheme: return .purple
        }
    }
}
