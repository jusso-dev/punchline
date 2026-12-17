import Foundation
import SwiftData

public enum SharedAppGroup {
    public static let identifier = "group.dev.jusso.punchline"
    public static let cloudKitContainerIdentifier = "iCloud.dev.jusso.punchline"
    public static let urlScheme = "punchline"
    public static let backgroundSessionIdentifier = "dev.jusso.punchline.background-video-extract"
    public static let backendURLDefaultsKey = "punchline.videoBackendURL"
    public static let backendTokenDefaultsKey = "punchline.videoBackendToken"
    public static let iCloudSyncEnabledDefaultsKey = "punchline.iCloudSyncEnabled"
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

    /// Optional iCloud / CloudKit sync preference. Defaults to `false` (local-only) so
    /// unsigned or free developer builds always build and run cleanly out of the box.
    public static var isICloudSyncEnabled: Bool {
        get { isICloudSyncEnabled(in: userDefaults) }
        set { setICloudSyncEnabled(newValue, in: userDefaults) }
    }

    public static func isICloudSyncEnabled(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: iCloudSyncEnabledDefaultsKey)
    }

    public static func setICloudSyncEnabled(_ enabled: Bool, in defaults: UserDefaults) {
        defaults.set(enabled, forKey: iCloudSyncEnabledDefaultsKey)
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

public enum StorageSyncStatus: Sendable, Equatable {
    case localOnly
    case iCloudCloudKit
    case iCloudFallbackToLocal(reason: String)

    public var displayText: String {
        switch self {
        case .localOnly:
            return "Local-only SwiftData"
        case .iCloudCloudKit:
            return "iCloud Sync (CloudKit)"
        case .iCloudFallbackToLocal:
            return "Local Fallback (iCloud unavailable)"
        }
    }

    public var isCloudKitActive: Bool {
        if case .iCloudCloudKit = self { return true }
        return false
    }
}

public enum SharedModelContainer {
    public static let schema = Schema([
        Joke.self,
        Tag.self
    ])

    private static let statusLock = NSLock()
    private nonisolated(unsafe) static var _activeSyncStatus: StorageSyncStatus = .localOnly

    public static var activeSyncStatus: StorageSyncStatus {
        statusLock.lock()
        defer { statusLock.unlock() }
        return _activeSyncStatus
    }

    private static func setActiveSyncStatus(_ status: StorageSyncStatus) {
        statusLock.lock()
        _activeSyncStatus = status
        statusLock.unlock()
    }

    public static func makeConfiguration(
        inMemory: Bool = false,
        iCloudSyncEnabled: Bool? = nil,
        storeURL: URL = SharedAppGroup.storeURL
    ) -> ModelConfiguration {
        if inMemory {
            return ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
        }

        let useCloudKit = iCloudSyncEnabled ?? SharedAppGroup.isICloudSyncEnabled
        if useCloudKit {
            return ModelConfiguration(
                "Punchline",
                schema: schema,
                url: storeURL,
                cloudKitDatabase: .private(SharedAppGroup.cloudKitContainerIdentifier)
            )
        }

        return ModelConfiguration(
            "Punchline",
            schema: schema,
            url: storeURL,
            cloudKitDatabase: .none
        )
    }

    public static func makeShared(
        inMemory: Bool = false,
        iCloudSyncEnabled: Bool? = nil
    ) throws -> ModelContainer {
        if inMemory {
            let config = makeConfiguration(inMemory: true)
            return try ModelContainer(for: schema, configurations: [config])
        }

        let useCloudKit = iCloudSyncEnabled ?? SharedAppGroup.isICloudSyncEnabled
        if useCloudKit {
            let cloudConfig = makeConfiguration(inMemory: false, iCloudSyncEnabled: true)
            do {
                let container = try ModelContainer(for: schema, configurations: [cloudConfig])
                setActiveSyncStatus(.iCloudCloudKit)
                return container
            } catch {
                // Gracefully fall back to local-only storage on unsigned/free builds or
                // devices without CloudKit entitlements/account so Punchline never crashes.
                let localConfig = makeConfiguration(inMemory: false, iCloudSyncEnabled: false)
                let fallbackContainer = try ModelContainer(for: schema, configurations: [localConfig])
                setActiveSyncStatus(.iCloudFallbackToLocal(reason: error.localizedDescription))
                return fallbackContainer
            }
        }

        let localConfig = makeConfiguration(inMemory: false, iCloudSyncEnabled: false)
        let container = try ModelContainer(for: schema, configurations: [localConfig])
        setActiveSyncStatus(.localOnly)
        return container
    }
}
