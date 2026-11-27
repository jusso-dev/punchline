import SwiftUI
import PunchlineKit

struct TellModeSheet: View {
    @Environment(\.dismiss) private var dismiss
    let joke: Joke

    @State private var revealed = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 32) {
                Spacer()

                if joke.hasStructuredPunchline {
                    Text(joke.setup)
                        .font(.largeTitle.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)

                    if revealed {
                        Text(joke.punchline)
                            .font(.title.weight(.bold))
                            .foregroundStyle(.orange)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                            .transition(.scale.combined(with: .opacity))
                    } else {
                        Button {
                            withAnimation(.spring(duration: 0.35)) {
                                revealed = true
                            }
                        } label: {
                            Label("Drop the Punchline", systemImage: "sparkles")
                                .font(.title3.weight(.semibold))
                                .padding(.horizontal, 24)
                                .padding(.vertical, 14)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                } else {
                    ScrollView {
                        Text(joke.fullText)
                            .font(.title2.weight(.medium))
                            .lineSpacing(6)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: 620, alignment: .leading)
                            .padding(.horizontal)
                    }
                }

                Spacer()

                if joke.hasStructuredPunchline && revealed {
                    Button("Hide Punchline") {
                        withAnimation { revealed = false }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }
            .padding()
            .navigationTitle("Tell Mode")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
