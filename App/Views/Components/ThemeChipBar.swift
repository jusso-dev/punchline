import SwiftUI
import PunchlineKit

struct ThemeChipBar: View {
    let availableThemes: [String]
    @Binding var selectedTheme: String?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterPill(
                    title: "All",
                    symbol: "square.grid.2x2",
                    isSelected: selectedTheme == nil,
                    accent: .orange
                ) {
                    selectedTheme = nil
                }

                ForEach(availableThemes, id: \.self) { theme in
                    FilterPill(
                        title: theme,
                        symbol: ThemeCatalog.symbol(for: theme),
                        isSelected: selectedTheme == theme,
                        accent: PunchlinePalette.color(named: ThemeCatalog.accent(for: theme))
                    ) {
                        selectedTheme = (selectedTheme == theme) ? nil : theme
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
        }
    }
}

private struct FilterPill: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    let accent: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    isSelected ? accent : Color(.secondarySystemFill),
                    in: Capsule()
                )
                .foregroundStyle(isSelected ? .white : .primary)
        }
        .buttonStyle(.plain)
    }
}
