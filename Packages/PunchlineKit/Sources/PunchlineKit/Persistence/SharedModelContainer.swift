import Foundation
import SwiftData

public enum SharedAppGroup {
    public static let identifier = "group.dev.jusso.punchline"
    public static let urlScheme = "punchline"
    public static let backendURLDefaultsKey = "punchline.videoBackendURL"
    public static let backendTokenDefaultsKey = "punchline.videoBackendToken"
    public static let didSeedStarterJokesKey = "punchline.didSeedStarterJokes.v1"

    public static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    public static var storeURL: URL {
        if let groupURL = containerURL {
            return groupURL.appendingPathComponent("Punchline.store")
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: appSupport, withIntermediateDirectories: true)
        return appSupport.appendingPathComponent("Punchline.store")
    }

    public static var userDefaults: UserDefaults {
        UserDefaults(suiteName: identifier) ?? .standard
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
