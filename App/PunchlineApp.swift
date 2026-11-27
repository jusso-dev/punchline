import SwiftUI
import SwiftData
import PunchlineKit

@main
struct PunchlineApp: App {
    private let modelContainer: ModelContainer
    @State private var pendingImportURL: String?

    init() {
        do {
            self.modelContainer = try SharedModelContainer.makeShared()
        } catch {
            fatalError("Failed to initialize Punchline SwiftData store: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(pendingImportURL: $pendingImportURL)
                .onOpenURL { url in
                    handleIncomingDeepLink(url)
                }
        }
        .modelContainer(modelContainer)
    }

    private func handleIncomingDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == SharedAppGroup.urlScheme else { return }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if let rawTarget = components?.queryItems?.first(where: { $0.name == "url" })?.value,
           !rawTarget.isEmpty {
            pendingImportURL = rawTarget
        }
    }
}
