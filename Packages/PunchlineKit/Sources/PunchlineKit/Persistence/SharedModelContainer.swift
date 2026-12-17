import Foundation
import SwiftData

public enum SharedAppGroup {
    public static let identifier = "group.dev.jusso.punchline"
    public static let urlScheme = "punchline"
    public static let backgroundSessionIdentifier = "dev.jusso.punchline.background-video-extract"
    public static let backendURLDefaultsKey = "punchline.videoBackendURL"
    public static let backendTokenDefaultsKey = "punchline.videoBackendToken"
    public static let didSeedStarterJokesKey = "punchline.didSeedStarterJokes.v1"

    public static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    public static var baseStorageDirectoryURL: URL {
        if let groupURL = containerURL {
            return groupURL
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        return appSupport
    }

    public static var storeURL: URL {
        baseStorageDirectoryURL.appendingPathComponent("Punchline.store")
    }

    public static var backgroundImportsDirectoryURL: URL {
        let dir = baseStorageDirectoryURL.appendingPathComponent("BackgroundImports", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static var userDefaults: UserDefaults {
        UserDefaults(suiteName: identifier) ?? .standard
    }

    public static var configuredBackendURL: URL? {
        guard let raw = userDefaults.string(forKey: backendURLDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty,
            let url = URL(string: raw),
            let scheme = url.scheme?.lowercased(),
            ["http", "https"].contains(scheme),
            let host = url.host,
            !host.isEmpty else {
            return nil
        }
        return url
    }

    public static var configuredBackendToken: String? {
        guard let raw = userDefaults.string(forKey: backendTokenDefaultsKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty else {
            return nil
        }
        return raw
    }
}

public enum PunchlineDeepLink: Sendable, Equatable {
    case importVideo(String)
    case openJoke(UUID)

    public static func parse(_ url: URL) -> PunchlineDeepLink? {
        guard url.scheme?.lowercased() == SharedAppGroup.urlScheme else { return nil }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let host = url.host?.lowercased() ?? ""

        if host == "joke",
           let rawID = components?.queryItems?.first(where: { $0.name == "id" })?.value,
           let uuid = UUID(uuidString: rawID) {
            return .openJoke(uuid)
        }

        if let rawTarget = components?.queryItems?.first(where: { $0.name == "url" })?.value,
           !rawTarget.isEmpty {
            return .importVideo(rawTarget)
        }

        return nil
    }

    public static func makeImportURL(for videoURL: URL) -> URL? {
        var components = URLComponents()
        components.scheme = SharedAppGroup.urlScheme
        components.host = "import"
        components.queryItems = [URLQueryItem(name: "url", value: videoURL.absoluteString)]
        return components.url
    }

    public static func makeJokeURL(for jokeID: UUID) -> URL? {
        var components = URLComponents()
        components.scheme = SharedAppGroup.urlScheme
        components.host = "joke"
        components.queryItems = [URLQueryItem(name: "id", value: jokeID.uuidString)]
        return components.url
    }
}

public enum SharedModelContainer {
    public static let schema = Schema([
        Joke.self,
        Tag.self
    ])

    public static func makeShared(inMemory: Bool = false) throws -> ModelContainer {
        if inMemory {
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            return try ModelContainer(for: schema, configurations: [config])
        }

        let config = ModelConfiguration(
            "Punchline",
            schema: schema,
            url: SharedAppGroup.storeURL,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [config])
    }
}
