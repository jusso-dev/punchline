import Foundation
import SwiftData

@Model
public final class Joke {
    public var id: UUID = UUID()
    public var title: String = ""
    public var body: String = ""
    public var setup: String = ""
    public var punchline: String = ""
    public var themes: [String] = []
    public var isFavorite: Bool = false
    public var sourceURL: String?
    public var sourceNote: String?
    public var embeddingVector: [Double]?
    public var createdAt: Date = Date()
    public var updatedAt: Date = Date()

    @Relationship(inverse: \Tag.jokes)
    public var tags: [Tag]? = []

    public init(
        id: UUID = UUID(),
        title: String = "",
        body: String = "",
        setup: String = "",
        punchline: String = "",
        themes: [String] = [],
        isFavorite: Bool = false,
        sourceURL: String? = nil,
        sourceNote: String? = nil,
        embeddingVector: [Double]? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now,
        tags: [Tag] = []
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.setup = setup
        self.punchline = punchline
        self.themes = themes
        self.isFavorite = isFavorite
        self.sourceURL = sourceURL
        self.sourceNote = sourceNote
        self.embeddingVector = embeddingVector
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.tags = tags
    }

    /// Non-optional convenience accessor for the CloudKit-compatible optional `tags` relationship.
    public var tagList: [Tag] {
        tags ?? []
    }

    public var hasStructuredPunchline: Bool {
        !setup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !punchline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let previewSource = hasStructuredPunchline ? setup : body
        let firstLine = previewSource
            .components(separatedBy: .newlines)
            .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) ?? "Untitled Joke"
        if firstLine.count <= 48 { return firstLine }
        return String(firstLine.prefix(45)) + "..."
    }

    public var fullText: String {
        let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if hasStructuredPunchline {
            let trimmedSetup = setup.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedPunchline = punchline.trimmingCharacters(in: .whitespacesAndNewlines)
            return "\(trimmedSetup)\n\n\(trimmedPunchline)"
        }
        return trimmedBody
    }

    public var previewText: String {
        if hasStructuredPunchline {
            return setup.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return body.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var searchableText: String {
        var parts: [String] = [title, body, setup, punchline]
        parts.append(contentsOf: themes)
        parts.append(contentsOf: tagList.map(\.name))
        if let sourceNote, !sourceNote.isEmpty {
            parts.append(sourceNote)
        }
        return parts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
