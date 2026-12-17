import SwiftUI
import SwiftData
import UIKit
import UserNotifications
import PunchlineKit

extension Notification.Name {
    static let punchlineOpenImportedJoke = Notification.Name("dev.jusso.punchline.openImportedJoke")
    static let punchlineOpenImportURL = Notification.Name("dev.jusso.punchline.openImportURL")
}

final class PunchlineAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, @unchecked Sendable {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        guard identifier == SharedAppGroup.backgroundSessionIdentifier else {
            completionHandler()
            return
        }
        nonisolated(unsafe) let systemCompletion = completionHandler
        BackgroundVideoImportManager.shared.reconnectBackgroundSession {
            systemCompletion()
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let userInfo = response.notification.request.content.userInfo
        let jokeID = (userInfo["jokeID"] as? String).flatMap(UUID.init(uuidString:))
        let importURL = userInfo["importURL"] as? String

        Task { @MainActor in
            if let jokeID {
                NotificationCenter.default.post(name: .punchlineOpenImportedJoke, object: jokeID)
            } else if let importURL, !importURL.isEmpty {
                NotificationCenter.default.post(name: .punchlineOpenImportURL, object: importURL)
            }
        }
        completionHandler()
    }
}

@main
struct PunchlineApp: App {
    @UIApplicationDelegateAdaptor(PunchlineAppDelegate.self) private var appDelegate

    private let modelContainer: ModelContainer
    @State private var pendingImportURL: String?
    @State private var pendingJokeID: UUID?

    init() {
        do {
            let container = try SharedModelContainer.makeShared()
            SampleJokes.seedStarterCollectionOnFirstLaunch(into: container.mainContext)
            self.modelContainer = container
        } catch {
            fatalError("Failed to initialize Punchline SwiftData store: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(pendingImportURL: $pendingImportURL, pendingJokeID: $pendingJokeID)
                .onOpenURL { url in
                    handleIncomingDeepLink(url)
                }
                .onReceive(NotificationCenter.default.publisher(for: .punchlineOpenImportedJoke)) { note in
                    if let jokeID = note.object as? UUID {
                        pendingJokeID = jokeID
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .punchlineOpenImportURL)) { note in
                    if let importURL = note.object as? String, !importURL.isEmpty {
                        pendingImportURL = importURL
                    }
                }
        }
        .modelContainer(modelContainer)
    }

    private func handleIncomingDeepLink(_ url: URL) {
        guard let deepLink = PunchlineDeepLink.parse(url) else { return }
        switch deepLink {
        case .importVideo(let rawTarget):
            pendingImportURL = rawTarget
        case .openJoke(let jokeID):
            pendingJokeID = jokeID
        }
    }
}
