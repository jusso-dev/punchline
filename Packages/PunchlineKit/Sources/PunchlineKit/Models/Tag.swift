import Foundation
import SwiftData

@Model
public final class Tag {
    public var id: UUID = UUID()
    public var name: String = ""
    public var colorName: String = TagColorPalette.defaultColor
    public var createdAt: Date = Date()
    public var jokes: [Joke]? = []

    public init(
        id: UUID = UUID(),
        name: String,
        colorName: String = TagColorPalette.defaultColor,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = Tag.normalize(name)
        self.colorName = colorName
        self.createdAt = createdAt
    }

    /// Non-optional convenience accessor for the CloudKit-compatible optional `jokes` relationship.
    public var jokeList: [Joke] {
        jokes ?? []
    }

    public static func normalize(_ raw: String) -> String {
        raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "#", with: "")
            .replacingOccurrences(of: "\\s+", with: "-", options: .regularExpression)
    }
}

public enum TagColorPalette {
    public static let defaultColor = "indigo"
    public static let all: [String] = [
        "indigo", "orange", "teal", "pink", "purple", "green", "blue", "red", "amber"
    ]

    public static func suggestedColor(for name: String) -> String {
        let hash = abs(name.lowercased().utf8.reduce(5381) { (($0 << 5) &+ $0) &+ Int($1) })
        return all[hash % all.count]
    }
}
