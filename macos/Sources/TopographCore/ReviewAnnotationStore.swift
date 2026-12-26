import Foundation

public enum ReviewTargetKind: String, Codable, Sendable, CaseIterable {
    case diagramElement = "diagram_element"
    case diagramStep = "diagram_step"
    case markdownSection = "markdown_section"
    case codePeek = "code_peek"
    case diffLine = "diff_line"
    case file = "file"

    public var displayName: String {
        switch self {
        case .diagramElement: return "Element"
        case .diagramStep: return "Step"
        case .markdownSection: return "Section"
        case .codePeek: return "Code Peek"
        case .diffLine: return "Diff Line"
        case .file: return "File"
        }
    }
}

public enum ReviewThreadStatus: String, Codable, Sendable, CaseIterable {
    case open
    case resolved
    case dismissed
}

public struct ReviewAnnotationMessage: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let author: String
    public let body: String
    public let createdAt: Double
    public let sessionID: String?

    public init(
        id: String = UUID().uuidString,
        author: String,
        body: String,
        createdAt: Double = Date().timeIntervalSince1970,
        sessionID: String? = nil
    ) {
        self.id = id
        self.author = author
        self.body = body
        self.createdAt = createdAt
        self.sessionID = sessionID
    }

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = [
            "id": id,
            "author": author,
            "body": body,
            "createdAt": createdAt
        ]
        if let sessionID { d["sessionId"] = sessionID }
        return d
    }
}

public struct ReviewAnnotationThread: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public var filePath: String
    public var targetKind: ReviewTargetKind
    public var targetAnchor: String
    public var quoteText: String?
    public var quotePrefix: String?
    public var quoteSuffix: String?
    public var title: String
    public var status: ReviewThreadStatus
    public var isGhostSuggestion: Bool
    public var messages: [ReviewAnnotationMessage]
    public var resolvedCommitSHA: String?
    public let createdAt: Double
    public var updatedAt: Double

    public init(
        id: String = UUID().uuidString,
        filePath: String,
        targetKind: ReviewTargetKind,
        targetAnchor: String,
        quoteText: String? = nil,
        quotePrefix: String? = nil,
        quoteSuffix: String? = nil,
        title: String,
        status: ReviewThreadStatus = .open,
        isGhostSuggestion: Bool = false,
        messages: [ReviewAnnotationMessage] = [],
        resolvedCommitSHA: String? = nil,
        createdAt: Double = Date().timeIntervalSince1970,
        updatedAt: Double = Date().timeIntervalSince1970
    ) {
        self.id = id
        self.filePath = filePath
        self.targetKind = targetKind
        self.targetAnchor = targetAnchor
        self.quoteText = quoteText
        self.quotePrefix = quotePrefix
        self.quoteSuffix = quoteSuffix
        self.title = title
        self.status = status
        self.isGhostSuggestion = isGhostSuggestion
        self.messages = messages
        self.resolvedCommitSHA = resolvedCommitSHA
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = [
            "id": id,
            "filePath": filePath,
            "targetKind": targetKind.rawValue,
            "targetAnchor": targetAnchor,
            "title": title,
            "status": status.rawValue,
            "isGhostSuggestion": isGhostSuggestion,
            "messages": messages.map { $0.toDictionary() },
            "createdAt": createdAt,
            "updatedAt": updatedAt
        ]
        if let quoteText, !quoteText.isEmpty { d["quoteText"] = quoteText }
        if let quotePrefix, !quotePrefix.isEmpty { d["quotePrefix"] = quotePrefix }
        if let quoteSuffix, !quoteSuffix.isEmpty { d["quoteSuffix"] = quoteSuffix }
        if let resolvedCommitSHA { d["resolvedCommitSha"] = resolvedCommitSHA }
        return d
    }
}

public final class ReviewAnnotationStore: @unchecked Sendable {
    public let workspaceURL: URL
    public let storageURL: URL
    private let lock = NSLock()

    public static let relativeStoragePath = ".topograph/reviews.json"

    public init(workspaceURL: URL) {
        self.workspaceURL = workspaceURL.standardizedFileURL
        self.storageURL = workspaceURL.standardizedFileURL.appendingPathComponent(Self.relativeStoragePath, isDirectory: false)
    }

    public func loadAll() -> [ReviewAnnotationThread] {
        lock.lock()
        defer { lock.unlock() }
        return loadAllUnlocked()
    }

    private func loadAllUnlocked() -> [ReviewAnnotationThread] {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([ReviewAnnotationThread].self, from: data) else {
            return []
        }
        return decoded.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func saveAllUnlocked(_ threads: [ReviewAnnotationThread]) throws {
        let fm = FileManager.default
        let dir = storageURL.deletingLastPathComponent()
        if threads.isEmpty {
            if fm.fileExists(atPath: storageURL.path) {
                try fm.removeItem(at: storageURL)
            }
            if let contents = try? fm.contentsOfDirectory(atPath: dir.path), contents.isEmpty {
                try? fm.removeItem(at: dir)
            }
            return
        }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(threads)
        try data.write(to: storageURL, options: .atomic)
    }

    public func relativePath(for fileURL: URL) -> String {
        let wsCanon = WorkspaceScanner.canonicalPath(for: workspaceURL)
        let fileCanon = WorkspaceScanner.canonicalPath(for: fileURL)
        let prefix = wsCanon.hasSuffix("/") ? wsCanon : wsCanon + "/"
        if fileCanon.hasPrefix(prefix) {
            return String(fileCanon.dropFirst(prefix.count))
        }
        return fileURL.lastPathComponent
    }

    public func threads(
        forFile filePath: String? = nil,
        status: ReviewThreadStatus? = nil,
        includeGhosts: Bool = true
    ) -> [ReviewAnnotationThread] {
        let all = loadAll()
        return all.filter { thread in
            if !includeGhosts && thread.isGhostSuggestion { return false }
            if let status, thread.status != status { return false }
            if let filePath, !filePath.isEmpty {
                let normFilter = normalizeRelative(filePath)
                let normThread = normalizeRelative(thread.filePath)
                if normThread != normFilter { return false }
            }
            return true
        }
    }

    @discardableResult
    public func addThread(
        filePath: String,
        targetKind: ReviewTargetKind,
        targetAnchor: String,
        body: String,
        author: String = "reviewer",
        title: String? = nil,
        isGhost: Bool = false,
        sessionID: String? = nil,
        quoteText: String? = nil,
        quotePrefix: String? = nil,
        quoteSuffix: String? = nil
    ) throws -> ReviewAnnotationThread {
        lock.lock()
        defer { lock.unlock() }
        var all = loadAllUnlocked()
        let now = Date().timeIntervalSince1970
        let cleanRel = normalizeRelative(filePath)
        let derivedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? title!.trimmingCharacters(in: .whitespacesAndNewlines)
            : (targetAnchor.isEmpty ? "Review comment" : targetAnchor)
        let msg = ReviewAnnotationMessage(author: author, body: body, createdAt: now, sessionID: sessionID)
        let thread = ReviewAnnotationThread(
            filePath: cleanRel,
            targetKind: targetKind,
            targetAnchor: targetAnchor,
            quoteText: quoteText,
            quotePrefix: quotePrefix,
            quoteSuffix: quoteSuffix,
            title: derivedTitle,
            status: .open,
            isGhostSuggestion: isGhost,
            messages: [msg],
            createdAt: now,
            updatedAt: now
        )
        all.insert(thread, at: 0)
        try saveAllUnlocked(all)
        return thread
    }

    @discardableResult
    public func addReply(
        threadID: String,
        author: String,
        body: String,
        sessionID: String? = nil
    ) throws -> ReviewAnnotationThread? {
        lock.lock()
        defer { lock.unlock() }
        var all = loadAllUnlocked()
        guard let idx = all.firstIndex(where: { $0.id == threadID }) else { return nil }
        let now = Date().timeIntervalSince1970
        all[idx].messages.append(ReviewAnnotationMessage(author: author, body: body, createdAt: now, sessionID: sessionID))
        all[idx].updatedAt = now
        let updated = all[idx]
        try saveAllUnlocked(all)
        return updated
    }

    @discardableResult
    public func acceptGhost(threadID: String) throws -> ReviewAnnotationThread? {
        lock.lock()
        defer { lock.unlock() }
        var all = loadAllUnlocked()
        guard let idx = all.firstIndex(where: { $0.id == threadID }) else { return nil }
        all[idx].isGhostSuggestion = false
        all[idx].status = .open
        all[idx].updatedAt = Date().timeIntervalSince1970
        let updated = all[idx]
        try saveAllUnlocked(all)
        return updated
    }

    @discardableResult
    public func dismissGhost(threadID: String) throws -> ReviewAnnotationThread? {
        lock.lock()
        defer { lock.unlock() }
        var all = loadAllUnlocked()
        guard let idx = all.firstIndex(where: { $0.id == threadID }) else { return nil }
        all[idx].status = .dismissed
        all[idx].updatedAt = Date().timeIntervalSince1970
        let updated = all[idx]
        try saveAllUnlocked(all)
        return updated
    }

    @discardableResult
    public func resolveThread(
        threadID: String,
        resolutionNote: String? = nil,
        commitSHA: String? = nil,
        sessionID: String? = nil
    ) throws -> ReviewAnnotationThread? {
        lock.lock()
        defer { lock.unlock() }
        var all = loadAllUnlocked()
        guard let idx = all.firstIndex(where: { $0.id == threadID }) else { return nil }
        let now = Date().timeIntervalSince1970
        if let note = resolutionNote?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            all[idx].messages.append(ReviewAnnotationMessage(
                author: sessionID != nil ? "agent" : "reviewer",
                body: note,
                createdAt: now,
                sessionID: sessionID
            ))
        }
        all[idx].status = .resolved
        all[idx].isGhostSuggestion = false
        if let commitSHA, !commitSHA.isEmpty {
            all[idx].resolvedCommitSHA = commitSHA
        }
        all[idx].updatedAt = now
        let updated = all[idx]
        try saveAllUnlocked(all)
        return updated
    }

    @discardableResult
    public func reopenThread(threadID: String) throws -> ReviewAnnotationThread? {
        lock.lock()
        defer { lock.unlock() }
        var all = loadAllUnlocked()
        guard let idx = all.firstIndex(where: { $0.id == threadID }) else { return nil }
        all[idx].status = .open
        all[idx].updatedAt = Date().timeIntervalSince1970
        let updated = all[idx]
        try saveAllUnlocked(all)
        return updated
    }

    @discardableResult
    public func deleteThread(threadID: String) throws -> Bool {
        lock.lock()
        defer { lock.unlock() }
        var all = loadAllUnlocked()
        let before = all.count
        all.removeAll { $0.id == threadID }
        guard all.count != before else { return false }
        try saveAllUnlocked(all)
        return true
    }

    @discardableResult
    public func pruneResolvedThreads() throws -> Int {
        lock.lock()
        defer { lock.unlock() }
        var all = loadAllUnlocked()
        let before = all.count
        all.removeAll { $0.status == .resolved || $0.status == .dismissed }
        let removed = before - all.count
        if removed > 0 {
            try saveAllUnlocked(all)
        }
        return removed
    }

    private func normalizeRelative(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("/") {
            return relativePath(for: URL(fileURLWithPath: trimmed))
        }
        var rel = trimmed
        while rel.hasPrefix("./") { rel = String(rel.dropFirst(2)) }
        return rel
    }
}
