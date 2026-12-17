import Speech
import SwiftUI
import SwiftData
import PunchlineKit

struct SettingsSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var backendURL = SharedAppGroup.userDefaults.string(forKey: SharedAppGroup.backendURLDefaultsKey) ?? ""
    @State private var backendToken = SharedAppGroup.userDefaults.string(forKey: SharedAppGroup.backendTokenDefaultsKey) ?? ""

    private let intelligence = JokeIntelligenceService()

    var body: some View {
        NavigationStack {
            Form {
                Section("On-Device ML & Apple Intelligence") {
                    LabeledContent("FoundationModels") {
                        Text(intelligence.availabilityStatus.displayText)
                            .font(.caption)
                            .foregroundStyle(intelligence.availabilityStatus.isAvailable ? .green : .secondary)
                    }
                    LabeledContent("Theme Embeddings") {
                        Text(SemanticEmbedder.shared.activeBackend.rawValue)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    LabeledContent("SpeechAnalyzer") {
                        Text(SpeechTranscriber.isAvailable ? "Available On-Device" : "Legacy Speech Fallback")
                            .font(.caption)
                            .foregroundStyle(SpeechTranscriber.isAvailable ? .green : .secondary)
                    }
                }

                Section {
                    TextField("https://your-worker.example.com/extract", text: $backendURL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    SecureField("Optional Bearer Token", text: $backendToken)
                } header: {
                    Text("Optional Video Extractor Backend")
                } footer: {
                    Text("Needed only for TikTok, Instagram Reels, X, or bot-gated YouTube links. Endpoint receives POST { \"url\": \"...\" } and returns { \"transcript\": \"...\", \"jokes\": [...] }.")
                }

                Section("Storage & Share Sheet") {
                    LabeledContent("Storage Mode", value: "Local-only SwiftData")
                    LabeledContent("App Group", value: SharedAppGroup.identifier)
                    LabeledContent("App Group Active", value: SharedAppGroup.containerURL != nil ? "Yes" : "Local Fallback")
                }

                Section("Starter Joke Collection") {
                    Button("Restore Paul's Starter Jokes (\(SampleJokes.seeds.count))", systemImage: "sparkles") {
                        SampleJokes.insertSamples(into: modelContext)
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        let trimmedURL = backendURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        SharedAppGroup.userDefaults.set(trimmedURL, forKey: SharedAppGroup.backendURLDefaultsKey)
                        SharedAppGroup.userDefaults.set(backendToken.trimmingCharacters(in: .whitespacesAndNewlines), forKey: SharedAppGroup.backendTokenDefaultsKey)
                        if !trimmedURL.isEmpty {
                            Task {
                                await BackgroundVideoImportManager.shared.requestNotificationAuthorization()
                            }
                        }
                        dismiss()
                    }
                }
            }
        }
    }
}
