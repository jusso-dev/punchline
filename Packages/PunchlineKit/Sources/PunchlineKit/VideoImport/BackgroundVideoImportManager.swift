import Foundation
import SwiftData
import UserNotifications

public struct PendingBackgroundImport: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let sourceURL: String
    public let preferredTitle: String
    public let selectedThemes: [String]
    public let selectedTagNames: [String]
    public let isFavorite: Bool
    public let payloadFileName: String
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        sourceURL: String,
        preferredTitle: String = "",
        selectedThemes: [String] = [],
        selectedTagNames: [String] = [],
        isFavorite: Bool = false,
        payloadFileName: String,
        createdAt: Date = .now
    ) {
        self.id = id
        self.sourceURL = sourceURL
        self.preferredTitle = preferredTitle
        self.selectedThemes = selectedThemes
        self.selectedTagNames = selectedTagNames
        self.isFavorite = isFavorite
        self.payloadFileName = payloadFileName
        self.createdAt = createdAt
    }
}

public struct BackgroundImportNotification: Sendable, Equatable {
    public let identifier: String
    public let title: String
    public let body: String
    public let jokeID: UUID?
    public let importURL: String?

    public init(
        identifier: String,
        title: String,
        body: String,
        jokeID: UUID? = nil,
        importURL: String? = nil
    ) {
        self.identifier = identifier
        self.title = title
        self.body = body
        self.jokeID = jokeID
        self.importURL = importURL
    }
}

public protocol BackgroundImportNotificationPoster: Sendable {
    func requestAuthorizationIfNeeded() async
    func post(_ notification: BackgroundImportNotification) async
}

public struct UserNotificationImportPoster: BackgroundImportNotificationPoster {
    public init() {}

    public func requestAuthorizationIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    public func post(_ notification: BackgroundImportNotification) async {
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.sound = .default

        var userInfo: [String: String] = [:]
        if let jokeID = notification.jokeID {
            userInfo["jokeID"] = jokeID.uuidString
            if let deepLink = PunchlineDeepLink.makeJokeURL(for: jokeID) {
                userInfo["deepLink"] = deepLink.absoluteString
            }
        }
        if let importURL = notification.importURL {
            userInfo["importURL"] = importURL
        }
        content.userInfo = userInfo

        let request = UNNotificationRequest(
            identifier: notification.identifier,
            content: content,
            trigger: nil
        )
        try? await center.add(request)
    }
}

public enum BackgroundVideoImportError: LocalizedError, Sendable, Equatable {
    case backendNotConfigured
    case invalidBackendEndpoint
    case failedToPreparePayload

    public var errorDescription: String? {
        switch self {
        case .backendNotConfigured:
            return "Configure a companion video-extractor backend in Settings to use background transcription."
        case .invalidBackendEndpoint:
            return "The configured video-extractor backend URL is invalid."
        case .failedToPreparePayload:
            return "Could not prepare the background extraction request payload."
        }
    }
}

/// Manages background `URLSession` video-URL extraction requests shared between
/// `PunchlineShareExtension` and the main `Punchline` app via the App Group container.
public final class BackgroundVideoImportManager: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    public static let shared = BackgroundVideoImportManager()

    private let storageDirectory: URL
    private let sessionIdentifier: String
    private let sharedContainerIdentifier: String?
    private let notificationPoster: any BackgroundImportNotificationPoster
    private let intelligence: JokeIntelligenceService
    private let embedder: SemanticEmbedder

    private let lock = NSLock()
    private var responseBuffers: [String: Data] = [:]
    private var backgroundEventsCompletionHandler: (@Sendable () -> Void)?
    private var activeCompletionCount = 0
    private var _backgroundSession: URLSession?

    public init(
        storageDirectory: URL = SharedAppGroup.backgroundImportsDirectoryURL,
        sessionIdentifier: String = SharedAppGroup.backgroundSessionIdentifier,
        sharedContainerIdentifier: String? = SharedAppGroup.identifier,
        notificationPoster: any BackgroundImportNotificationPoster = UserNotificationImportPoster(),
        intelligence: JokeIntelligenceService = JokeIntelligenceService(),
        embedder: SemanticEmbedder = .shared
    ) {
        self.storageDirectory = storageDirectory
        self.sessionIdentifier = sessionIdentifier
        self.sharedContainerIdentifier = sharedContainerIdentifier
        self.notificationPoster = notificationPoster
        self.intelligence = intelligence
        self.embedder = embedder
        super.init()
        try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
    }

    private var backgroundSession: URLSession {
        lock.lock()
        defer { lock.unlock() }
        if let existing = _backgroundSession {
            return existing
        }
        let config = URLSessionConfiguration.background(withIdentifier: sessionIdentifier)
        config.sharedContainerIdentifier = sharedContainerIdentifier
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        config.waitsForConnectivity = true
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 300
        let created = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        _backgroundSession = created
        return created
    }

    public func requestNotificationAuthorization() async {
        await notificationPoster.requestAuthorizationIfNeeded()
    }

    /// Called by `UIApplicationDelegate.application(_:handleEventsForBackgroundURLSession:completionHandler:)`
    /// when iOS wakes the main app to receive results from a Share Extension background upload task.
    public func reconnectBackgroundSession(completionHandler: @escaping @Sendable () -> Void) {
        lock.lock()
        backgroundEventsCompletionHandler = completionHandler
        lock.unlock()
        _ = backgroundSession
    }

    /// Prepares a persisted payload file + pending job record inside the App Group container.
    public func prepareJob(
        videoURL: URL,
        title: String = "",
        themes: [String] = [],
        tagNames: [String] = [],
        isFavorite: Bool = false
    ) throws -> (job: PendingBackgroundImport, payloadFileURL: URL) {
        try FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)

        let jobID = UUID()
        let fileName = "\(jobID.uuidString).request.json"
        let payloadFileURL = storageDirectory.appendingPathComponent(fileName)

        guard let bodyData = try? JSONSerialization.data(withJSONObject: ["url": videoURL.absoluteString]) else {
            throw BackgroundVideoImportError.failedToPreparePayload
        }
        do {
            try bodyData.write(to: payloadFileURL, options: .atomic)
        } catch {
            throw BackgroundVideoImportError.failedToPreparePayload
        }

        let job = PendingBackgroundImport(
            id: jobID,
            sourceURL: videoURL.absoluteString,
            preferredTitle: title.trimmingCharacters(in: .whitespacesAndNewlines),
            selectedThemes: themes.sorted(),
            selectedTagNames: Array(Set(tagNames.map(Tag.normalize).filter { !$0.isEmpty })).sorted(),
            isFavorite: isFavorite,
            payloadFileName: fileName
        )
        persistPendingJob(job)
        return (job, payloadFileURL)
    }

    /// Submits a video URL to the configured companion backend via a background `URLSessionUploadTask`.
    @discardableResult
    public func enqueueBackgroundExtraction(
        videoURL: URL,
        endpointString: String? = nil,
        bearerToken: String? = nil,
        title: String = "",
        themes: [String] = [],
        tagNames: [String] = [],
        isFavorite: Bool = false
    ) throws -> PendingBackgroundImport {
        let resolvedEndpoint: URL
        if let explicit = endpointString?.trimmingCharacters(in: .whitespacesAndNewlines), !explicit.isEmpty {
            guard let url = URL(string: explicit),
                  let scheme = url.scheme?.lowercased(),
                  ["http", "https"].contains(scheme),
                  let host = url.host, !host.isEmpty else {
                throw BackgroundVideoImportError.invalidBackendEndpoint
            }
            resolvedEndpoint = url
        } else if let saved = SharedAppGroup.configuredBackendURL {
            resolvedEndpoint = saved
        } else {
            throw BackgroundVideoImportError.backendNotConfigured
        }

        let token = bearerToken?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? SharedAppGroup.configuredBackendToken

        let (job, payloadFileURL) = try prepareJob(
            videoURL: videoURL,
            title: title,
            themes: themes,
            tagNames: tagNames,
            isFavorite: isFavorite
        )

        var request = URLRequest(url: resolvedEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let task = backgroundSession.uploadTask(with: request, fromFile: payloadFileURL)
        task.taskDescription = job.id.uuidString
        task.resume()
        return job
    }

    /// Processes a completed backend response, persists extracted joke draft(s) into the shared
    /// App Group SwiftData store, cleans up temporary files, and posts a local notification.
    @discardableResult
    public func processCompletedResponse(
        data: Data,
        statusCode: Int,
        for job: PendingBackgroundImport,
        modelContainer: ModelContainer? = nil
    ) async -> [UUID] {
        defer { cleanupJob(job) }

        guard (200...299).contains(statusCode) else {
            let detail = String(data: data, encoding: .utf8)?.prefix(120) ?? "HTTP \(statusCode)"
            await notificationPoster.post(
                BackgroundImportNotification(
                    identifier: "punchline.import.failed.\(job.id.uuidString)",
                    title: "Video Import Failed",
                    body: "Backend returned HTTP \(statusCode): \(detail). Tap to retry in Punchline.",
                    importURL: job.sourceURL
                )
            )
            return []
        }

        guard let response = try? JSONDecoder().decode(BackendExtractResponse.self, from: data) else {
            await notificationPoster.post(
                BackgroundImportNotification(
                    identifier: "punchline.import.failed.\(job.id.uuidString)",
                    title: "Video Import Failed",
                    body: "Could not parse the extractor backend response. Tap to retry in Punchline.",
                    importURL: job.sourceURL
                )
            )
            return []
        }

        let drafts: [ExtractedJokeDraft]
        if let backendJokes = response.jokes, !backendJokes.isEmpty {
            drafts = backendJokes.map { item in
                ExtractedJokeDraft(
                    title: item.title ?? "",
                    fullText: item.fullText,
                    setup: item.setup ?? "",
                    punchline: item.punchline ?? "",
                    themes: item.themes ?? [],
                    tags: item.tags ?? []
                )
            }
        } else if let transcript = response.transcript?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !transcript.isEmpty {
            drafts = await intelligence.extractJokes(fromTranscript: transcript)
        } else {
            drafts = []
        }

        guard !drafts.isEmpty else {
            await notificationPoster.post(
                BackgroundImportNotification(
                    identifier: "punchline.import.empty.\(job.id.uuidString)",
                    title: "No Joke Found in Video",
                    body: "Punchline couldn't find a joke in that clip. Tap to inspect or paste the transcript.",
                    importURL: job.sourceURL
                )
            )
            return []
        }

        let savedResults = await saveDrafts(drafts, for: job, modelContainer: modelContainer)
        guard let firstSaved = savedResults.first else {
            await notificationPoster.post(
                BackgroundImportNotification(
                    identifier: "punchline.import.store-error.\(job.id.uuidString)",
                    title: "Could Not Save Imported Joke",
                    body: "Tap to open Punchline and retry the video import.",
                    importURL: job.sourceURL
                )
            )
            return []
        }

        let count = savedResults.count
        let notifTitle = count == 1 ? "Joke Ready to Review" : "\(count) Jokes Ready to Review"
        let notifBody = "\"\(firstSaved.displayTitle)\" — Tap to review or edit in Punchline."
        await notificationPoster.post(
            BackgroundImportNotification(
                identifier: "punchline.import.ready.\(firstSaved.id.uuidString)",
                title: notifTitle,
                body: notifBody,
                jokeID: firstSaved.id,
                importURL: job.sourceURL
            )
        )
        return savedResults.map(\.id)
    }

    @MainActor
    private func saveDrafts(
        _ drafts: [ExtractedJokeDraft],
        for job: PendingBackgroundImport,
        modelContainer: ModelContainer?
    ) -> [(id: UUID, displayTitle: String)] {
        guard let container = modelContainer ?? (try? SharedModelContainer.makeShared()) else {
            return []
        }

        let context = container.mainContext
        var tagCache: [String: Tag] = [:]
        if let existingTags = try? context.fetch(FetchDescriptor<Tag>()) {
            for tag in existingTags {
                tagCache[tag.name] = tag
            }
        }

        var saved: [(id: UUID, displayTitle: String)] = []
        for (index, draft) in drafts.enumerated() {
            let mergedTagNames = Array(
                Set(draft.tags.map(Tag.normalize) + job.selectedTagNames)
                    .filter { !$0.isEmpty }
            ).sorted()

            let resolvedTags: [Tag] = mergedTagNames.map { name in
                if let existing = tagCache[name] {
                    return existing
                }
                let created = Tag(name: name, colorName: TagColorPalette.suggestedColor(for: name))
                context.insert(created)
                tagCache[name] = created
                return created
            }

            let mergedThemes = Array(Set(draft.themes + job.selectedThemes)).sorted()
            let hasSplit = !draft.setup.isEmpty && !draft.punchline.isEmpty
            let resolvedTitle: String
            if index == 0, !job.preferredTitle.isEmpty {
                resolvedTitle = job.preferredTitle
            } else {
                resolvedTitle = draft.title
            }

            let joke = Joke(
                title: resolvedTitle,
                body: hasSplit ? "" : draft.fullText,
                setup: hasSplit ? draft.setup : "",
                punchline: hasSplit ? draft.punchline : "",
                themes: mergedThemes,
                isFavorite: job.isFavorite,
                sourceURL: job.sourceURL,
                sourceNote: "Imported in background from Share Sheet",
                tags: resolvedTags
            )
            joke.embeddingVector = embedder.embed(text: joke.searchableText)
            context.insert(joke)
            saved.append((id: joke.id, displayTitle: joke.displayTitle))
        }

        do {
            try context.save()
            return saved
        } catch {
            return []
        }
    }

    // MARK: - Pending Job Store

    private var jobsFileURL: URL {
        storageDirectory.appendingPathComponent("pending-jobs.json")
    }

    public func pendingJobs() -> [PendingBackgroundImport] {
        lock.lock()
        defer { lock.unlock() }
        return loadPendingJobsUnlocked()
    }

    private func loadPendingJobsUnlocked() -> [PendingBackgroundImport] {
        guard let data = try? Data(contentsOf: jobsFileURL),
              let jobs = try? JSONDecoder().decode([PendingBackgroundImport].self, from: data) else {
            return []
        }
        return jobs
    }

    private func savePendingJobsUnlocked(_ jobs: [PendingBackgroundImport]) {
        guard let data = try? JSONEncoder().encode(jobs) else { return }
        try? data.write(to: jobsFileURL, options: .atomic)
    }

    private func persistPendingJob(_ job: PendingBackgroundImport) {
        lock.lock()
        defer { lock.unlock() }
        var jobs = loadPendingJobsUnlocked()
        jobs.removeAll { $0.id == job.id }
        jobs.append(job)
        savePendingJobsUnlocked(jobs)
    }

    private func pendingJob(withID id: UUID) -> PendingBackgroundImport? {
        lock.lock()
        defer { lock.unlock() }
        return loadPendingJobsUnlocked().first { $0.id == id }
    }

    private func cleanupJob(_ job: PendingBackgroundImport) {
        lock.lock()
        var jobs = loadPendingJobsUnlocked()
        jobs.removeAll { $0.id == job.id }
        savePendingJobsUnlocked(jobs)
        responseBuffers.removeValue(forKey: job.id.uuidString)
        lock.unlock()

        let payloadFile = storageDirectory.appendingPathComponent(job.payloadFileName)
        try? FileManager.default.removeItem(at: payloadFile)
    }

    private func finishCompletionWorkAndNotifyIfNeeded() {
        lock.lock()
        activeCompletionCount = max(0, activeCompletionCount - 1)
        let handler: (@Sendable () -> Void)?
        if activeCompletionCount == 0 {
            handler = backgroundEventsCompletionHandler
            backgroundEventsCompletionHandler = nil
        } else {
            handler = nil
        }
        lock.unlock()

        if let handler {
            Task { @MainActor in
                handler()
            }
        }
    }

    // MARK: - URLSessionDataDelegate

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let taskID = dataTask.taskDescription else { return }
        lock.lock()
        var existing = responseBuffers[taskID] ?? Data()
        existing.append(data)
        responseBuffers[taskID] = existing
        lock.unlock()
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let taskID = task.taskDescription, let uuid = UUID(uuidString: taskID) else { return }

        lock.lock()
        let responseData = responseBuffers.removeValue(forKey: taskID) ?? Data()
        activeCompletionCount += 1
        lock.unlock()

        let job = pendingJob(withID: uuid) ?? PendingBackgroundImport(
            id: uuid,
            sourceURL: "",
            payloadFileName: "\(uuid.uuidString).request.json"
        )

        let statusCode = (task.response as? HTTPURLResponse)?.statusCode ?? 0

        Task {
            defer { self.finishCompletionWorkAndNotifyIfNeeded() }
            if let error {
                self.cleanupJob(job)
                await self.notificationPoster.post(
                    BackgroundImportNotification(
                        identifier: "punchline.import.error.\(job.id.uuidString)",
                        title: "Video Import Failed",
                        body: "\(error.localizedDescription) Tap to retry in Punchline.",
                        importURL: job.sourceURL.isEmpty ? nil : job.sourceURL
                    )
                )
                return
            }
            _ = await self.processCompletedResponse(
                data: responseData,
                statusCode: statusCode,
                for: job
            )
        }
    }

    public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        lock.lock()
        let handler: (@Sendable () -> Void)?
        if activeCompletionCount == 0 {
            handler = backgroundEventsCompletionHandler
            backgroundEventsCompletionHandler = nil
        } else {
            handler = nil
        }
        lock.unlock()

        if let handler {
            Task { @MainActor in
                handler()
            }
        }
    }
}
