import Speech
import SwiftUI
import SwiftData
import PunchlineKit

struct SettingsSheet: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var backendURL = SharedAppGroup.userDefaults.string(forKey: SharedAppGroup.backendURLDefaultsKey) ?? ""
    @State private var backendToken = SharedAppGroup.userDefaults.string(forKey: SharedAppGroup.backendTokenDefaultsKey) ?? ""
    @State private var iCloudSyncEnabled = SharedAppGroup.isICloudSyncEnabled
    @State private var initialICloudSyncEnabled = SharedAppGroup.isICloudSyncEnabled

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
                    Text("Needed only for TikTok, Instagram Reels, X, Reddit, or PO-token/caption-less YouTube links, and enables one-tap background transcription from the iOS Share Sheet.")
                }

                Section {
                    Toggle(isOn: $iCloudSyncEnabled) {
                        Label("iCloud Sync", systemImage: "icloud")
                    }
                    .tint(.orange)
                    .onChange(of: iCloudSyncEnabled) { _, newValue in
                        SharedAppGroup.isICloudSyncEnabled = newValue
                    }

                    LabeledContent("Active Storage", value: SharedModelContainer.activeSyncStatus.displayText)
                    LabeledContent("iCloud Container", value: SharedAppGroup.cloudKitContainerIdentifier)
                    LabeledContent("App Group", value: SharedAppGroup.identifier)
                    LabeledContent("App Group Active", value: SharedAppGroup.containerURL != nil ? "Yes" : "Local Fallback")

                    if iCloudSyncEnabled != initialICloudSyncEnabled {
                        Label(
                            "Relaunch Punchline to switch between Local-only and iCloud CloudKit sync.",
                            systemImage: "arrow.clockwise.circle"
                        )
                        .font(.caption)
                        .foregroundStyle(.orange)
                    }

                    if case .iCloudFallbackToLocal(let reason) = SharedModelContainer.activeSyncStatus {
                        Label("iCloud unavailable (\(reason)). Running in local-only mode.", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("iCloud Sync & Share Sheet")
                } footer: {
                    Text("Disabled by default so local-only and unsigned developer builds run cleanly. Enable with a signed CloudKit build to sync jokes and tags privately via \(SharedAppGroup.cloudKitContainerIdentifier).")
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
                        SharedAppGroup.isICloudSyncEnabled = iCloudSyncEnabled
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
