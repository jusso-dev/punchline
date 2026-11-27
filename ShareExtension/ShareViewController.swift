import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import PunchlineKit

@MainActor
final class ShareViewController: UIViewController {
    private var modelContainer: ModelContainer?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground

        do {
            self.modelContainer = try SharedModelContainer.makeShared()
        } catch {
            self.modelContainer = try? SharedModelContainer.makeShared(inMemory: true)
        }

        Task {
            let payload = await extractSharedPayload()
            presentShareUI(with: payload)
        }
    }

    private func presentShareUI(with payload: SharedIncomingPayload) {
        guard let modelContainer else {
            cancelExtension()
            return
        }

        let rootView = ShareExtensionView(
            payload: payload,
            onCancel: { [weak self] in
                self?.cancelExtension()
            },
            onComplete: { [weak self] in
                self?.completeExtension()
            }
        )
        .modelContainer(modelContainer)

        let hostingController = UIHostingController(rootView: rootView)
        addChild(hostingController)
        hostingController.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hostingController.view)

        NSLayoutConstraint.activate([
            hostingController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hostingController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hostingController.view.topAnchor.constraint(equalTo: view.topAnchor),
            hostingController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        hostingController.didMove(toParent: self)
    }

    private func extractSharedPayload() async -> SharedIncomingPayload {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            return SharedIncomingPayload(text: "", sharedURL: nil)
        }

        var extractedText = ""
        var extractedURL: URL?

        for item in items {
            if let attributed = item.attributedContentText?.string,
               !attributed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               extractedText.isEmpty {
                extractedText = attributed
            }

            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier), extractedText.isEmpty {
                    if let text = await loadString(from: provider, typeIdentifier: UTType.plainText.identifier) {
                        extractedText = text
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier), extractedURL == nil {
                    if let url = await loadURL(from: provider) {
                        extractedURL = url
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.text.identifier), extractedText.isEmpty {
                    if let text = await loadString(from: provider, typeIdentifier: UTType.text.identifier) {
                        extractedText = text
                    }
                }
            }
        }

        // If the shared text itself is just a URL, treat it as a shared URL as well
        let trimmedText = extractedText.trimmingCharacters(in: .whitespacesAndNewlines)
        if extractedURL == nil,
           let candidateURL = URL(string: trimmedText),
           let scheme = candidateURL.scheme?.lowercased(),
           ["http", "https"].contains(scheme),
           !trimmedText.contains(" ") {
            extractedURL = candidateURL
        }

        return SharedIncomingPayload(text: trimmedText, sharedURL: extractedURL)
    }

    private func loadString(from provider: NSItemProvider, typeIdentifier: String) async -> String? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, _ in
                if let str = item as? String {
                    continuation.resume(returning: str)
                } else if let attributed = item as? NSAttributedString {
                    continuation.resume(returning: attributed.string)
                } else if let data = item as? Data, let str = String(data: data, encoding: .utf8) {
                    continuation.resume(returning: str)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func loadURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                if let url = item as? URL {
                    continuation.resume(returning: url)
                } else if let str = item as? String, let url = URL(string: str) {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func completeExtension() {
        extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
    }

    private func cancelExtension() {
        extensionContext?.cancelRequest(withError: NSError(domain: "dev.jusso.punchline.share", code: 0))
    }
}
