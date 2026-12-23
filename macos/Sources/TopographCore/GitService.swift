import Foundation

public enum GitChangeStatus: String, Sendable, Equatable, Codable {
    case modified
    case added
    case deleted
    case renamed
    case untracked
    case conflicted

    public var badgeLetter: String {
        switch self {
        case .modified: return "M"
        case .added: return "A"
        case .deleted: return "D"
        case .renamed: return "R"
        case .untracked: return "U"
        case .conflicted: return "!"
        }
    }

    public var displayName: String {
        switch self {
        case .modified: return "Modified"
        case .added: return "Added"
        case .deleted: return "Deleted"
        case .renamed: return "Renamed"
        case .untracked: return "Untracked"
        case .conflicted: return "Conflicted"
        }
    }
}

public struct GitChangedFile: Identifiable, Sendable, Equatable {
    public let id: String
    public let relativePath: String
    public let originalRelativePath: String?
    public let fullURL: URL
    public let canonicalPath: String
    public let stagedStatus: GitChangeStatus?
    public let unstagedStatus: GitChangeStatus?
    public let effectiveStatus: GitChangeStatus
    public let isDiagramFile: Bool
    public let isBPMNFile: Bool
    public let isPlantUMLFile: Bool

    public var isStaged: Bool { stagedStatus != nil }

    public var fileName: String {
        (relativePath as NSString).lastPathComponent
    }

    public var directoryPath: String {
        let dir = (relativePath as NSString).deletingLastPathComponent
        return dir == "." ? "" : dir
    }

    public init(
        relativePath: String,
        originalRelativePath: String? = nil,
        fullURL: URL,
        canonicalPath: String,
        stagedStatus: GitChangeStatus?,
        unstagedStatus: GitChangeStatus?,
        effectiveStatus: GitChangeStatus,
        isPlantUMLFile: Bool,
        isBPMNFile: Bool
    ) {
        self.id = canonicalPath
        self.relativePath = relativePath
        self.originalRelativePath = originalRelativePath
        self.fullURL = fullURL
        self.canonicalPath = canonicalPath
        self.stagedStatus = stagedStatus
        self.unstagedStatus = unstagedStatus
        self.effectiveStatus = effectiveStatus
        self.isPlantUMLFile = isPlantUMLFile
        self.isBPMNFile = isBPMNFile
        self.isDiagramFile = isPlantUMLFile || isBPMNFile
    }
}

public struct GitCommitEntry: Identifiable, Sendable, Equatable {
    public let id: String
    public let hash: String
    public let shortHash: String
    public let authorName: String
    public let timestamp: Int64
    public let relativeDate: String
    public let subject: String
    public let refs: [String]

    public var isPromoteCommit: Bool {
        subject.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("promote(")
    }

    public var isoDate: String {
        guard timestamp > 0 else { return "" }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
    }

    public init(
        hash: String,
        shortHash: String,
        authorName: String,
        timestamp: Int64,
        relativeDate: String,
        subject: String,
        refs: [String]
    ) {
        self.id = hash
        self.hash = hash
        self.shortHash = shortHash
        self.authorName = authorName
        self.timestamp = timestamp
        self.relativeDate = relativeDate
        self.subject = subject
        self.refs = refs
    }
}

public struct GitCommitFileChange: Identifiable, Sendable, Equatable {
    public let id: String
    public let status: GitChangeStatus
    public let relativePath: String
    public let originalRelativePath: String?
    public let fullURL: URL
    public let isDiagramFile: Bool
    public let isBPMNFile: Bool
    public let isPlantUMLFile: Bool

    public var fileName: String {
        (relativePath as NSString).lastPathComponent
    }

    public var directoryPath: String {
        let dir = (relativePath as NSString).deletingLastPathComponent
        return dir == "." ? "" : dir
    }

    public init(
        status: GitChangeStatus,
        relativePath: String,
        originalRelativePath: String? = nil,
        fullURL: URL,
        isPlantUMLFile: Bool,
        isBPMNFile: Bool
    ) {
        self.id = "\(status.rawValue):\(relativePath)"
        self.status = status
        self.relativePath = relativePath
        self.originalRelativePath = originalRelativePath
        self.fullURL = fullURL
        self.isPlantUMLFile = isPlantUMLFile
        self.isBPMNFile = isBPMNFile
        self.isDiagramFile = isPlantUMLFile || isBPMNFile
    }
}

public struct GitCommandResult: Sendable, Equatable {
    public let succeeded: Bool
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String

    public init(succeeded: Bool, exitCode: Int32, stdout: String, stderr: String) {
        self.succeeded = succeeded
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }

    public var displayMessage: String {
        let err = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if !err.isEmpty { return err }
        let out = stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if !out.isEmpty { return out }
        return succeeded ? "Done" : "Git command failed (exit \(exitCode))"
    }
}

public struct GitFileLastCommit: Sendable, Equatable {
    public let hash: String
    public let shortHash: String
    public let authorName: String
    public let timestamp: Int64
    public let relativeDate: String
    public let subject: String
    public let isPromoteCommit: Bool

    public var isoDate: String {
        guard timestamp > 0 else { return "" }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
    }

    public init(
        hash: String = "",
        shortHash: String = "",
        authorName: String = "",
        timestamp: Int64,
        relativeDate: String,
        subject: String
    ) {
        self.hash = hash
        self.shortHash = shortHash.isEmpty ? String(hash.prefix(7)) : shortHash
        self.authorName = authorName
        self.timestamp = timestamp
        self.relativeDate = relativeDate
        self.subject = subject
        self.isPromoteCommit = subject.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("promote(")
    }
}

public struct GitDetailedCommit: Sendable, Equatable {
    public let hash: String
    public let shortHash: String
    public let authorName: String
    public let timestamp: Int64
    public let isoDate: String
    public let relativeDate: String
    public let subject: String
    public let body: String
    public let promotedFrom: String?
    public let isPromoteCommit: Bool

    public init(
        hash: String,
        shortHash: String,
        authorName: String,
        timestamp: Int64,
        relativeDate: String,
        subject: String,
        body: String
    ) {
        self.hash = hash
        self.shortHash = shortHash
        self.authorName = authorName
        self.timestamp = timestamp
        if timestamp > 0 {
            let fmt = ISO8601DateFormatter()
            fmt.formatOptions = [.withInternetDateTime]
            self.isoDate = fmt.string(from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
        } else {
            self.isoDate = ""
        }
        self.relativeDate = relativeDate
        self.subject = subject
        self.body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        var detectedFrom: String?
        for line in self.body.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("promoted-from:") {
                let val = String(trimmed.dropFirst("promoted-from:".count)).trimmingCharacters(in: .whitespaces)
                if !val.isEmpty {
                    detectedFrom = val
                    break
                }
            }
        }
        self.promotedFrom = detectedFrom
        self.isPromoteCommit = subject.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("promote(") || detectedFrom != nil
    }
}

public struct GitFileProvenance: Sendable, Equatable {
    public let relativePath: String
    public let workingStatus: GitChangeStatus?
    public let latestCommit: GitDetailedCommit?
    public let latestPromoteCommit: GitDetailedCommit?
    public let isPromotedAhead: Bool
    public let recentCommits: [GitDetailedCommit]

    public init(
        relativePath: String,
        workingStatus: GitChangeStatus?,
        latestCommit: GitDetailedCommit?,
        latestPromoteCommit: GitDetailedCommit?,
        recentCommits: [GitDetailedCommit]
    ) {
        self.relativePath = relativePath
        self.workingStatus = workingStatus
        self.latestCommit = latestCommit
        self.latestPromoteCommit = latestPromoteCommit
        self.isPromotedAhead = latestCommit?.isPromoteCommit == true
        self.recentCommits = recentCommits
    }
}

public struct GitPromotedFilePair: Sendable, Equatable {
    public let sourceRelativePath: String
    public let destinationRelativePath: String
    public let sourceURL: URL
    public let destinationURL: URL
    public let moduleName: String
    public let replacedExistingBaseline: Bool

    public init(
        sourceRelativePath: String,
        destinationRelativePath: String,
        sourceURL: URL,
        destinationURL: URL,
        moduleName: String,
        replacedExistingBaseline: Bool
    ) {
        self.sourceRelativePath = sourceRelativePath
        self.destinationRelativePath = destinationRelativePath
        self.sourceURL = sourceURL
        self.destinationURL = destinationURL
        self.moduleName = moduleName
        self.replacedExistingBaseline = replacedExistingBaseline
    }
}

public struct GitPromotionResult: Sendable, Equatable {
    public let promotedFiles: [GitPromotedFilePair]
    public let commitHash: String?
    public let commitShortHash: String?
    public let commitSubject: String?
    public let commitTimestamp: Int64?
    public let warnings: [String]

    public init(
        promotedFiles: [GitPromotedFilePair],
        commitHash: String?,
        commitShortHash: String?,
        commitSubject: String?,
        commitTimestamp: Int64?,
        warnings: [String] = []
    ) {
        self.promotedFiles = promotedFiles
        self.commitHash = commitHash
        self.commitShortHash = commitShortHash
        self.commitSubject = commitSubject
        self.commitTimestamp = commitTimestamp
        self.warnings = warnings
    }
}

public enum GitPromotionError: LocalizedError, Sendable {
    case emptySelection
    case invalidSandboxPath(String)
    case fileOperationFailed(String)
    case gitCommitFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptySelection:
            return "No sandbox files were selected to promote."
        case .invalidSandboxPath(let path):
            return "'\(path)' is not inside a module sandbox folder (<module>/<sandbox>/<file>)."
        case .fileOperationFailed(let detail):
            return "Failed to promote file: \(detail)"
        case .gitCommitFailed(let detail):
            return "Files were promoted, but creating the Git commit failed: \(detail)"
        }
    }
}

public struct GitRepositorySnapshot: Sendable, Equatable {
    public let isGitRepo: Bool
    public let repoRootURL: URL?
    public let branchName: String
    public let isDetachedHead: Bool
    public let aheadCount: Int
    public let behindCount: Int
    public let hasUpstream: Bool
    public let hasRemote: Bool
    public let localBranches: [String]
    public let changes: [GitChangedFile]
    public let statusByCanonicalPath: [String: GitChangeStatus]
    public let recentCommits: [GitCommitEntry]
    public let fileLastCommitByCanonicalPath: [String: GitFileLastCommit]

    public static let notAGitRepo = GitRepositorySnapshot(
        isGitRepo: false,
        repoRootURL: nil,
        branchName: "",
        isDetachedHead: false,
        aheadCount: 0,
        behindCount: 0,
        hasUpstream: false,
        hasRemote: false,
        localBranches: [],
        changes: [],
        statusByCanonicalPath: [:],
        recentCommits: [],
        fileLastCommitByCanonicalPath: [:]
    )

    public init(
        isGitRepo: Bool,
        repoRootURL: URL?,
        branchName: String,
        isDetachedHead: Bool,
        aheadCount: Int,
        behindCount: Int,
        hasUpstream: Bool = false,
        hasRemote: Bool = false,
        localBranches: [String] = [],
        changes: [GitChangedFile],
        statusByCanonicalPath: [String: GitChangeStatus],
        recentCommits: [GitCommitEntry],
        fileLastCommitByCanonicalPath: [String: GitFileLastCommit] = [:]
    ) {
        self.isGitRepo = isGitRepo
        self.repoRootURL = repoRootURL
        self.branchName = branchName
        self.isDetachedHead = isDetachedHead
        self.aheadCount = aheadCount
        self.behindCount = behindCount
        self.hasUpstream = hasUpstream
        self.hasRemote = hasRemote
        self.localBranches = localBranches
        self.changes = changes
        self.statusByCanonicalPath = statusByCanonicalPath
        self.recentCommits = recentCommits
        self.fileLastCommitByCanonicalPath = fileLastCommitByCanonicalPath
    }
}

public enum GitService {
    private static let logFormat = "%H%x1f%h%x1f%an%x1f%at%x1f%ar%x1f%D%x1f%s"

    public static func inspectRepository(workspaceURL: URL, maxCommits: Int = 40) -> GitRepositorySnapshot {
        let topResult = runGit(["rev-parse", "--show-toplevel"], workingDirectory: workspaceURL)
        guard topResult.exitCode == 0,
              let rootRaw = String(data: topResult.stdout, encoding: .utf8)?
                  .trimmingCharacters(in: .whitespacesAndNewlines),
              !rootRaw.isEmpty else {
            return .notAGitRepo
        }

        let repoRootURL = URL(fileURLWithPath: rootRaw, isDirectory: true).standardizedFileURL

        // Branch name / detached state
        var branchName = "main"
        var isDetachedHead = false
        let symRes = runGit(["symbolic-ref", "--quiet", "--short", "HEAD"], workingDirectory: repoRootURL)
        if symRes.exitCode == 0,
           let branch = String(data: symRes.stdout, encoding: .utf8)?
               .trimmingCharacters(in: .whitespacesAndNewlines),
           !branch.isEmpty {
            branchName = branch
        } else {
            let headRes = runGit(["rev-parse", "--short", "HEAD"], workingDirectory: repoRootURL)
            if headRes.exitCode == 0,
               let sha = String(data: headRes.stdout, encoding: .utf8)?
                   .trimmingCharacters(in: .whitespacesAndNewlines),
               !sha.isEmpty {
                branchName = sha
                isDetachedHead = true
            }
        }

        // Upstream & remotes (optional, fail gracefully)
        let upstreamRes = runGit(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}"], workingDirectory: repoRootURL)
        let hasUpstream = upstreamRes.exitCode == 0

        let remotesRes = runGit(["remote"], workingDirectory: repoRootURL)
        let remoteNames = (String(data: remotesRes.stdout, encoding: .utf8) ?? "")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let hasRemote = !remoteNames.isEmpty

        var aheadCount = 0
        var behindCount = 0
        if hasUpstream {
            let abRes = runGit(["rev-list", "--left-right", "--count", "HEAD...@{upstream}"], workingDirectory: repoRootURL)
            if abRes.exitCode == 0,
               let abStr = String(data: abRes.stdout, encoding: .utf8)?
                   .trimmingCharacters(in: .whitespacesAndNewlines) {
                let parts = abStr.split(whereSeparator: \.isWhitespace)
                if parts.count >= 2 {
                    aheadCount = Int(parts[0]) ?? 0
                    behindCount = Int(parts[1]) ?? 0
                }
            }
        }

        let branchesRes = runGit(["for-each-ref", "--format=%(refname:short)", "refs/heads"], workingDirectory: repoRootURL)
        let localBranches = (String(data: branchesRes.stdout, encoding: .utf8) ?? "")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }

        // Working tree changes
        let statusRes = runGit(["status", "--porcelain=v1", "-z", "-uall"], workingDirectory: repoRootURL)
        let changes = parsePorcelainStatus(statusRes.stdout, repoRootURL: repoRootURL)
        var statusMap: [String: GitChangeStatus] = [:]
        statusMap.reserveCapacity(changes.count)
        for item in changes {
            statusMap[item.canonicalPath] = item.effectiveStatus
        }

        // Recent repository commits
        let logRes = runGit(["log", "-n", "\(maxCommits)", "--format=\(logFormat)"], workingDirectory: repoRootURL)
        let recentCommits = logRes.exitCode == 0 ? parseCommitLog(logRes.stdout) : []
        let fileLastCommits = fetchFileLastCommits(repoRootURL: repoRootURL, maxCommits: 500)

        return GitRepositorySnapshot(
            isGitRepo: true,
            repoRootURL: repoRootURL,
            branchName: branchName,
            isDetachedHead: isDetachedHead,
            aheadCount: aheadCount,
            behindCount: behindCount,
            hasUpstream: hasUpstream,
            hasRemote: hasRemote,
            localBranches: localBranches,
            changes: changes,
            statusByCanonicalPath: statusMap,
            recentCommits: recentCommits,
            fileLastCommitByCanonicalPath: fileLastCommits
        )
    }

    /// Fetches the most recent commit hash, author, date & subject for every tracked file using a single `git log` pass.
    public static func fetchFileLastCommits(repoRootURL: URL, maxCommits: Int = 500) -> [String: GitFileLastCommit] {
        let logRes = runGit(
            ["log", "-m", "--first-parent", "-n", "\(maxCommits)", "--name-only", "-z", "--format=%x1e%H%x1f%h%x1f%an%x1f%at%x1f%ar%x1f%s%x1f"],
            workingDirectory: repoRootURL
        )
        guard logRes.exitCode == 0, !logRes.stdout.isEmpty else { return [:] }

        let canonicalRoot = WorkspaceScanner.canonicalPath(for: repoRootURL)
        let rootPrefix = canonicalRoot.hasSuffix("/") ? canonicalRoot : canonicalRoot + "/"
        var result: [String: GitFileLastCommit] = [:]

        let records = logRes.stdout.split(separator: 0x1e, omittingEmptySubsequences: true)
        for recordSlice in records {
            let tokens = recordSlice.split(separator: 0x00, omittingEmptySubsequences: false)
            guard let headerData = tokens.first,
                  let headerStr = String(data: Data(headerData), encoding: .utf8) else { continue }
            let fields = headerStr.split(separator: "\u{001F}", omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 6 else { continue }
            let hash = fields[0]
            let shortHash = fields[1]
            let authorName = fields[2]
            let timestamp = Int64(fields[3]) ?? 0
            let relativeDate = fields[4]
            let subject = fields[5]
            let commitInfo = GitFileLastCommit(
                hash: hash,
                shortHash: shortHash,
                authorName: authorName,
                timestamp: timestamp,
                relativeDate: relativeDate,
                subject: subject
            )

            for pathSlice in tokens.dropFirst() where !pathSlice.isEmpty {
                guard let rawPath = String(data: Data(pathSlice), encoding: .utf8) else { continue }
                let relPath = rawPath.trimmingCharacters(in: .newlines)
                guard !relPath.isEmpty else { continue }
                let canonical = rootPrefix + relPath
                if result[canonical] == nil {
                    result[canonical] = commitInfo
                }
            }
        }
        return result
    }

    public static func fileProvenance(fileURL: URL, repoRootURL: URL, maxCommits: Int = 20) -> GitFileProvenance? {
        guard let relPath = relativePath(for: fileURL, repoRootURL: repoRootURL), !relPath.isEmpty else {
            return nil
        }

        let statusRes = runGit(["status", "--porcelain=v1", "-z", "--", relPath], workingDirectory: repoRootURL)
        let workingStatus = parsePorcelainStatus(statusRes.stdout, repoRootURL: repoRootURL).first?.effectiveStatus

        let detailedFormat = "%x1e%H%x1f%h%x1f%an%x1f%at%x1f%ar%x1f%s%x1f%b"
        let logRes = runGit(
            ["log", "--follow", "-n", "\(max(1, maxCommits))", "--format=\(detailedFormat)", "--", relPath],
            workingDirectory: repoRootURL
        )
        let recent = logRes.exitCode == 0 ? parseDetailedCommitLog(logRes.stdout) : []
        var latestPromote = recent.first(where: { $0.isPromoteCommit })

        if latestPromote == nil {
            let promoteRes = runGit(
                ["log", "--follow", "--grep=^promote(\\|Promoted-From:", "-i", "-n", "1", "--format=\(detailedFormat)", "--", relPath],
                workingDirectory: repoRootURL
            )
            if promoteRes.exitCode == 0 {
                latestPromote = parseDetailedCommitLog(promoteRes.stdout).first
            }
        }

        return GitFileProvenance(
            relativePath: relPath,
            workingStatus: workingStatus,
            latestCommit: recent.first,
            latestPromoteCommit: latestPromote,
            recentCommits: recent
        )
    }

    /// Promotes files from `<module>/<sandboxFolderName>/<subpath>` to `<module>/<subpath>`,
    /// removing the sandbox source copy while preserving the sandbox folder itself,
    /// and optionally creates an atomic Git `promote(<module>): ...` commit with `Promoted-From:` trailers.
    public static func promoteSandboxFiles(
        sandboxFileURLs: [URL],
        workspaceRoot: URL,
        sandboxFolderName: String = "sandbox",
        summary: String? = nil,
        createCommit: Bool = true
    ) throws -> GitPromotionResult {
        guard !sandboxFileURLs.isEmpty else {
            throw GitPromotionError.emptySelection
        }

        let cleanSandboxName = sandboxFolderName.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let effectiveSandboxName = cleanSandboxName.isEmpty ? "sandbox" : cleanSandboxName
        let wsRoot = workspaceRoot.standardizedFileURL
        let wsCanonical = WorkspaceScanner.canonicalPath(for: wsRoot)
        let wsPrefix = wsCanonical.hasSuffix("/") ? wsCanonical : wsCanonical + "/"
        let fm = FileManager.default

        // Expand directories if any were passed
        var expandedFiles: [URL] = []
        var seenCanon = Set<String>()
        for rawURL in sandboxFileURLs {
            let std = rawURL.standardizedFileURL
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: std.path, isDirectory: &isDir) else {
                throw GitPromotionError.fileOperationFailed("File does not exist: \(std.path)")
            }
            if isDir.boolValue {
                if let enumerator = fm.enumerator(at: std, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) {
                    for case let child as URL in enumerator {
                        var childIsDir: ObjCBool = false
                        if fm.fileExists(atPath: child.path, isDirectory: &childIsDir), !childIsDir.boolValue {
                            let c = WorkspaceScanner.canonicalPath(for: child)
                            if seenCanon.insert(c).inserted {
                                expandedFiles.append(child.standardizedFileURL)
                            }
                        }
                    }
                }
            } else {
                let c = WorkspaceScanner.canonicalPath(for: std)
                if seenCanon.insert(c).inserted {
                    expandedFiles.append(std)
                }
            }
        }

        guard !expandedFiles.isEmpty else {
            throw GitPromotionError.emptySelection
        }

        var pairs: [GitPromotedFilePair] = []
        for srcURL in expandedFiles {
            let srcCanonical = WorkspaceScanner.canonicalPath(for: srcURL)
            guard srcCanonical.hasPrefix(wsPrefix) else {
                throw GitPromotionError.invalidSandboxPath(srcURL.path)
            }
            let rel = String(srcCanonical.dropFirst(wsPrefix.count))
            let parts = rel.split(separator: "/").map(String.init)
            // Must be <module>/<sandbox>/<subpath...> (at least 3 segments; top-level sandbox/<file> has no module)
            guard parts.count >= 3, parts[1] == effectiveSandboxName else {
                throw GitPromotionError.invalidSandboxPath(rel)
            }
            let moduleName = parts[0]
            let subParts = Array(parts.dropFirst(2))
            let dstRel = ([moduleName] + subParts).joined(separator: "/")
            let dstURL = wsRoot.appendingPathComponent(dstRel).standardizedFileURL
            let replaced = fm.fileExists(atPath: dstURL.path)
            pairs.append(GitPromotedFilePair(
                sourceRelativePath: rel,
                destinationRelativePath: dstRel,
                sourceURL: srcURL,
                destinationURL: dstURL,
                moduleName: moduleName,
                replacedExistingBaseline: replaced
            ))
        }

        // Perform atomic write to destination and remove source sandbox file
        for pair in pairs {
            do {
                let data = try Data(contentsOf: pair.sourceURL)
                try fm.createDirectory(at: pair.destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: pair.destinationURL, options: .atomic)
                try fm.removeItem(at: pair.sourceURL)
            } catch {
                throw GitPromotionError.fileOperationFailed("\(pair.sourceRelativePath) → \(pair.destinationRelativePath): \(error.localizedDescription)")
            }
        }

        // Optional atomic Git commit
        guard createCommit else {
            return GitPromotionResult(
                promotedFiles: pairs,
                commitHash: nil,
                commitShortHash: nil,
                commitSubject: nil,
                commitTimestamp: nil
            )
        }

        let topRes = runGit(["rev-parse", "--show-toplevel"], workingDirectory: wsRoot)
        guard topRes.exitCode == 0,
              let rootStr = String(data: topRes.stdout, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rootStr.isEmpty else {
            return GitPromotionResult(
                promotedFiles: pairs,
                commitHash: nil,
                commitShortHash: nil,
                commitSubject: nil,
                commitTimestamp: nil,
                warnings: ["Workspace is not a Git repository; files promoted without creating a commit."]
            )
        }
        let repoRoot = URL(fileURLWithPath: rootStr, isDirectory: true).standardizedFileURL

        let uniqueModules = Array(Set(pairs.map(\.moduleName))).sorted()
        let scope = uniqueModules.count == 1 ? uniqueModules[0] : "workspace"
        let trimmedSummary = summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let subjectText: String
        if !trimmedSummary.isEmpty {
            if trimmedSummary.lowercased().hasPrefix("promote(") {
                subjectText = trimmedSummary
            } else {
                subjectText = "promote(\(scope)): \(trimmedSummary)"
            }
        } else if pairs.count == 1 {
            let action = pairs[0].replacedExistingBaseline ? "update" : "add"
            let fileName = pairs[0].destinationURL.lastPathComponent
            subjectText = "promote(\(scope)): \(action) \(fileName)"
        } else {
            subjectText = "promote(\(scope)): promote \(pairs.count) file(s) from \(effectiveSandboxName)"
        }

        var pathArgs: [String] = []
        for pair in pairs {
            if let dstRepoRel = relativePath(for: pair.destinationURL, repoRootURL: repoRoot) {
                pathArgs.append(dstRepoRel)
            }
            // Source was already removed; compute relative path directly from repo root
            let srcCanonical = WorkspaceScanner.canonicalPath(for: pair.sourceURL)
            let repoCanonical = WorkspaceScanner.canonicalPath(for: repoRoot)
            let repoPrefix = repoCanonical.hasSuffix("/") ? repoCanonical : repoCanonical + "/"
            if srcCanonical.hasPrefix(repoPrefix) {
                pathArgs.append(String(srcCanonical.dropFirst(repoPrefix.count)))
            }
        }

        let stageRes = runGit(["add", "-A", "--"] + pathArgs, workingDirectory: repoRoot)
        guard stageRes.exitCode == 0 else {
            let err = String(data: stageRes.stderr, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "git add failed"
            throw GitPromotionError.gitCommitFailed(err)
        }

        let trailerLines = pairs.map { "Promoted-From: \($0.sourceRelativePath)" }.joined(separator: "\n")
        let fullMessage = "\(subjectText)\n\n\(trailerLines)"
        let commitRes = runGit(["commit", "-m", fullMessage, "--"] + pathArgs, workingDirectory: repoRoot)
        guard commitRes.exitCode == 0 else {
            let err = String(data: commitRes.stderr, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? String(data: commitRes.stdout, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? "git commit failed"
            throw GitPromotionError.gitCommitFailed(err)
        }

        let hashRes = runGit(["rev-parse", "HEAD"], workingDirectory: repoRoot)
        let shortRes = runGit(["rev-parse", "--short", "HEAD"], workingDirectory: repoRoot)
        let tsRes = runGit(["log", "-1", "--format=%at"], workingDirectory: repoRoot)
        let fullHash = (String(data: hashRes.stdout, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let shortHash = (String(data: shortRes.stdout, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let ts = Int64((String(data: tsRes.stdout, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines))

        return GitPromotionResult(
            promotedFiles: pairs,
            commitHash: fullHash.isEmpty ? nil : fullHash,
            commitShortHash: shortHash.isEmpty ? nil : shortHash,
            commitSubject: subjectText,
            commitTimestamp: ts
        )
    }

    public static func fileCommits(fileURL: URL, repoRootURL: URL, maxCommits: Int = 30) -> [GitCommitEntry] {
        guard let relPath = relativePath(for: fileURL, repoRootURL: repoRootURL), !relPath.isEmpty else {
            return []
        }
        let logRes = runGit(
            ["log", "--follow", "-n", "\(maxCommits)", "--format=\(logFormat)", "--", relPath],
            workingDirectory: repoRootURL
        )
        guard logRes.exitCode == 0 else { return [] }
        return parseCommitLog(logRes.stdout)
    }

    public static func commitFiles(hash: String, repoRootURL: URL) -> [GitCommitFileChange] {
        let res = runGit(
            ["diff-tree", "--no-commit-id", "--name-status", "-r", "-M", "-m", "--first-parent", "-z", "--root", hash],
            workingDirectory: repoRootURL
        )
        guard res.exitCode == 0 else { return [] }
        return parseDiffTree(res.stdout, repoRootURL: repoRootURL)
    }

    public static func fileContentAtRevision(revision: String, relativePath: String, repoRootURL: URL) -> String? {
        let normalized = relativePath.replacingOccurrences(of: "\\", with: "/")
        let res = runGit(["show", "\(revision):\(normalized)"], workingDirectory: repoRootURL)
        guard res.exitCode == 0 else { return nil }
        return String(data: res.stdout, encoding: .utf8) ?? String(decoding: res.stdout, as: UTF8.self)
    }

    public static func parentRevision(for hash: String, repoRootURL: URL) -> String? {
        let res = runGit(["rev-parse", "--verify", "--quiet", "\(hash)^"], workingDirectory: repoRootURL)
        guard res.exitCode == 0 else { return nil }
        let trimmed = String(data: res.stdout, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    public static func relativePath(for fileURL: URL, repoRootURL: URL) -> String? {
        let canonicalFile = WorkspaceScanner.canonicalPath(for: fileURL)
        let canonicalRoot = WorkspaceScanner.canonicalPath(for: repoRootURL)
        let prefix = canonicalRoot.hasSuffix("/") ? canonicalRoot : canonicalRoot + "/"
        guard canonicalFile.hasPrefix(prefix) else { return nil }
        let rel = String(canonicalFile.dropFirst(prefix.count))
        return rel.isEmpty ? nil : rel
    }

    // MARK: - Write, Branch & Remote Commands

    public static func stageFiles(_ relativePaths: [String], repoRootURL: URL) -> GitCommandResult {
        let cleaned = relativePaths.map { $0.replacingOccurrences(of: "\\", with: "/") }.filter { !$0.isEmpty }
        guard !cleaned.isEmpty else {
            return GitCommandResult(succeeded: true, exitCode: 0, stdout: "", stderr: "")
        }
        return makeCommandResult(runGit(["add", "--"] + cleaned, workingDirectory: repoRootURL))
    }

    public static func stageAll(repoRootURL: URL) -> GitCommandResult {
        makeCommandResult(runGit(["add", "-A"], workingDirectory: repoRootURL))
    }

    public static func unstageFiles(_ relativePaths: [String], repoRootURL: URL) -> GitCommandResult {
        let cleaned = relativePaths.map { $0.replacingOccurrences(of: "\\", with: "/") }.filter { !$0.isEmpty }
        guard !cleaned.isEmpty else {
            return GitCommandResult(succeeded: true, exitCode: 0, stdout: "", stderr: "")
        }
        let hasHead = runGit(["rev-parse", "--verify", "--quiet", "HEAD"], workingDirectory: repoRootURL).exitCode == 0
        if hasHead {
            return makeCommandResult(runGit(["reset", "HEAD", "--"] + cleaned, workingDirectory: repoRootURL))
        }
        return makeCommandResult(runGit(["rm", "--cached", "-f", "--"] + cleaned, workingDirectory: repoRootURL))
    }

    public static func unstageAll(repoRootURL: URL) -> GitCommandResult {
        let hasHead = runGit(["rev-parse", "--verify", "--quiet", "HEAD"], workingDirectory: repoRootURL).exitCode == 0
        if hasHead {
            return makeCommandResult(runGit(["reset", "HEAD"], workingDirectory: repoRootURL))
        }
        return makeCommandResult(runGit(["rm", "--cached", "-r", "-f", "."], workingDirectory: repoRootURL))
    }

    public static func discardFileChanges(_ change: GitChangedFile, repoRootURL: URL) -> GitCommandResult {
        if change.effectiveStatus == .untracked && !change.isStaged {
            let canonicalTarget = WorkspaceScanner.canonicalPath(for: change.fullURL)
            let canonicalRoot = WorkspaceScanner.canonicalPath(for: repoRootURL)
            let rootPrefix = canonicalRoot.hasSuffix("/") ? canonicalRoot : canonicalRoot + "/"
            guard canonicalTarget.hasPrefix(rootPrefix) else {
                return GitCommandResult(succeeded: false, exitCode: 1, stdout: "", stderr: "Refused to delete file outside repository root.")
            }
            do {
                if FileManager.default.fileExists(atPath: change.fullURL.path) {
                    try FileManager.default.removeItem(at: change.fullURL)
                }
                return GitCommandResult(succeeded: true, exitCode: 0, stdout: "Removed \(change.relativePath)", stderr: "")
            } catch {
                return GitCommandResult(succeeded: false, exitCode: 1, stdout: "", stderr: error.localizedDescription)
            }
        }
        let normalized = change.relativePath.replacingOccurrences(of: "\\", with: "/")
        return makeCommandResult(runGit(["checkout", "--", normalized], workingDirectory: repoRootURL))
    }

    public static func commit(
        message: String,
        stageAllIfNoneStaged: Bool = false,
        repoRootURL: URL
    ) -> GitCommandResult {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return GitCommandResult(succeeded: false, exitCode: 1, stdout: "", stderr: "Commit message cannot be empty.")
        }

        if stageAllIfNoneStaged {
            let diffCheck = runGit(["diff", "--cached", "--quiet"], workingDirectory: repoRootURL)
            if diffCheck.exitCode == 0 {
                let stageResult = stageAll(repoRootURL: repoRootURL)
                if !stageResult.succeeded {
                    return stageResult
                }
            }
        }

        return makeCommandResult(runGit(["commit", "-m", trimmed], workingDirectory: repoRootURL))
    }

    public static func push(
        repoRootURL: URL,
        branchName: String? = nil,
        setUpstreamIfNeeded: Bool = true
    ) -> GitCommandResult {
        let upstreamCheck = runGit(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}"], workingDirectory: repoRootURL)
        if upstreamCheck.exitCode == 0 {
            return makeCommandResult(runGit(["push"], workingDirectory: repoRootURL))
        }

        guard setUpstreamIfNeeded else {
            return makeCommandResult(runGit(["push"], workingDirectory: repoRootURL))
        }

        let remotesRes = runGit(["remote"], workingDirectory: repoRootURL)
        let remotes = (String(data: remotesRes.stdout, encoding: .utf8) ?? "")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard let remote = remotes.contains("origin") ? "origin" : remotes.first else {
            return GitCommandResult(succeeded: false, exitCode: 1, stdout: "", stderr: "No Git remote is configured for this repository.")
        }

        let resolvedBranch: String
        if let branchName, !branchName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            resolvedBranch = branchName.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            let symRes = runGit(["symbolic-ref", "--quiet", "--short", "HEAD"], workingDirectory: repoRootURL)
            let sym = (String(data: symRes.stdout, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard symRes.exitCode == 0, !sym.isEmpty else {
                return GitCommandResult(succeeded: false, exitCode: 1, stdout: "", stderr: "Cannot push from a detached HEAD.")
            }
            resolvedBranch = sym
        }

        return makeCommandResult(runGit(["push", "-u", remote, resolvedBranch], workingDirectory: repoRootURL))
    }

    public static func pull(repoRootURL: URL) -> GitCommandResult {
        makeCommandResult(runGit(["pull"], workingDirectory: repoRootURL))
    }

    public static func fetch(repoRootURL: URL) -> GitCommandResult {
        makeCommandResult(runGit(["fetch", "--prune"], workingDirectory: repoRootURL))
    }

    public static func checkoutBranch(
        _ branchName: String,
        createNew: Bool = false,
        repoRootURL: URL
    ) -> GitCommandResult {
        let trimmed = branchName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return GitCommandResult(succeeded: false, exitCode: 1, stdout: "", stderr: "Branch name cannot be empty.")
        }
        let args = createNew ? ["checkout", "-b", trimmed] : ["checkout", trimmed]
        return makeCommandResult(runGit(args, workingDirectory: repoRootURL))
    }

    private static func makeCommandResult(_ raw: (exitCode: Int32, stdout: Data, stderr: Data)) -> GitCommandResult {
        let out = String(data: raw.stdout, encoding: .utf8) ?? String(decoding: raw.stdout, as: UTF8.self)
        let err = String(data: raw.stderr, encoding: .utf8) ?? String(decoding: raw.stderr, as: UTF8.self)
        return GitCommandResult(succeeded: raw.exitCode == 0, exitCode: raw.exitCode, stdout: out, stderr: err)
    }

    // MARK: - Parsers

    private static func classifyExtension(_ relativePath: String) -> (isPlantUML: Bool, isBPMN: Bool) {
        let ext = ((relativePath as NSString).pathExtension).lowercased()
        let isPlant = WorkspaceScanner.plantUMLExtensions.contains(ext)
        let isBpmn = WorkspaceScanner.bpmnExtensions.contains(ext)
        return (isPlant, isBpmn)
    }

    private static func parsePorcelainStatus(_ data: Data, repoRootURL: URL) -> [GitChangedFile] {
        guard !data.isEmpty else { return [] }
        let tokens = splitNullTerminated(data)
        var results: [GitChangedFile] = []
        var i = 0
        while i < tokens.count {
            let token = tokens[i]
            guard token.count >= 4 else {
                i += 1
                continue
            }
            let xChar = token[token.startIndex]
            let yChar = token[token.index(after: token.startIndex)]
            let pathStart = token.index(token.startIndex, offsetBy: 3)
            let relPath = String(token[pathStart...])

            var origPath: String?
            if xChar == "R" || xChar == "C" || yChar == "R" || yChar == "C" {
                if i + 1 < tokens.count {
                    origPath = tokens[i + 1]
                    i += 2
                } else {
                    i += 1
                }
            } else {
                i += 1
            }

            guard let mapped = mapPorcelainCodes(x: xChar, y: yChar) else { continue }
            let fullURL = repoRootURL.appendingPathComponent(relPath).standardizedFileURL
            let canonical = WorkspaceScanner.canonicalPath(for: fullURL)
            let (isPuml, isBpmn) = classifyExtension(relPath)

            results.append(GitChangedFile(
                relativePath: relPath,
                originalRelativePath: origPath,
                fullURL: fullURL,
                canonicalPath: canonical,
                stagedStatus: mapped.staged,
                unstagedStatus: mapped.unstaged,
                effectiveStatus: mapped.effective,
                isPlantUMLFile: isPuml,
                isBPMNFile: isBpmn
            ))
        }

        return results.sorted { lhs, rhs in
            if lhs.isDiagramFile != rhs.isDiagramFile {
                return lhs.isDiagramFile && !rhs.isDiagramFile
            }
            return lhs.relativePath.localizedStandardCompare(rhs.relativePath) == .orderedAscending
        }
    }

    private static func mapPorcelainCodes(
        x: Character,
        y: Character
    ) -> (staged: GitChangeStatus?, unstaged: GitChangeStatus?, effective: GitChangeStatus)? {
        if x == "?" && y == "?" {
            return (nil, .untracked, .untracked)
        }
        if x == "!" && y == "!" {
            return nil
        }
        if x == "U" || y == "U" || (x == "A" && y == "A") || (x == "D" && y == "D") {
            return (.conflicted, .conflicted, .conflicted)
        }
        let staged = singleCodeStatus(x)
        let unstaged = singleCodeStatus(y)
        guard let effective = unstaged ?? staged else { return nil }
        return (staged, unstaged, effective)
    }

    private static func singleCodeStatus(_ code: Character) -> GitChangeStatus? {
        switch code {
        case "M", "T": return .modified
        case "A": return .added
        case "D": return .deleted
        case "R", "C": return .renamed
        case "U": return .conflicted
        case "?": return .untracked
        default: return nil
        }
    }

    private static func parseDiffTree(_ data: Data, repoRootURL: URL) -> [GitCommitFileChange] {
        guard !data.isEmpty else { return [] }
        let tokens = splitNullTerminated(data)
        var results: [GitCommitFileChange] = []
        var i = 0
        while i < tokens.count {
            let statusToken = tokens[i]
            guard let first = statusToken.first else {
                i += 1
                continue
            }
            if first == "R" || first == "C" {
                guard i + 2 < tokens.count else { break }
                let oldPath = tokens[i + 1]
                let newPath = tokens[i + 2]
                i += 3
                let fullURL = repoRootURL.appendingPathComponent(newPath).standardizedFileURL
                let (isPuml, isBpmn) = classifyExtension(newPath)
                results.append(GitCommitFileChange(
                    status: .renamed,
                    relativePath: newPath,
                    originalRelativePath: oldPath,
                    fullURL: fullURL,
                    isPlantUMLFile: isPuml,
                    isBPMNFile: isBpmn
                ))
            } else {
                guard i + 1 < tokens.count else { break }
                let path = tokens[i + 1]
                i += 2
                let status = singleCodeStatus(first) ?? .modified
                let fullURL = repoRootURL.appendingPathComponent(path).standardizedFileURL
                let (isPuml, isBpmn) = classifyExtension(path)
                results.append(GitCommitFileChange(
                    status: status,
                    relativePath: path,
                    originalRelativePath: nil,
                    fullURL: fullURL,
                    isPlantUMLFile: isPuml,
                    isBPMNFile: isBpmn
                ))
            }
        }

        // Deduplicate paths (e.g., from multi-parent diff-tree) while prioritizing diagram files
        var seen = Set<String>()
        var unique: [GitCommitFileChange] = []
        for item in results where seen.insert(item.relativePath).inserted {
            unique.append(item)
        }
        return unique.sorted { lhs, rhs in
            if lhs.isDiagramFile != rhs.isDiagramFile {
                return lhs.isDiagramFile && !rhs.isDiagramFile
            }
            return lhs.relativePath.localizedStandardCompare(rhs.relativePath) == .orderedAscending
        }
    }

    private static func parseCommitLog(_ data: Data) -> [GitCommitEntry] {
        guard let raw = String(data: data, encoding: .utf8), !raw.isEmpty else { return [] }
        var entries: [GitCommitEntry] = []
        for line in raw.components(separatedBy: .newlines) where !line.isEmpty {
            let fields = line.split(separator: "\u{001F}", omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 7 else { continue }
            let refs = fields[5]
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            entries.append(GitCommitEntry(
                hash: fields[0],
                shortHash: fields[1],
                authorName: fields[2],
                timestamp: Int64(fields[3]) ?? 0,
                relativeDate: fields[4],
                subject: fields[6],
                refs: refs
            ))
        }
        return entries
    }

    private static func parseDetailedCommitLog(_ data: Data) -> [GitDetailedCommit] {
        guard !data.isEmpty else { return [] }
        var entries: [GitDetailedCommit] = []
        let records = data.split(separator: 0x1e, omittingEmptySubsequences: true)
        for slice in records {
            guard let raw = String(data: Data(slice), encoding: .utf8) else { continue }
            let fields = raw.split(separator: "\u{001F}", omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 6 else { continue }
            let body = fields.count >= 7 ? fields.dropFirst(6).joined(separator: "\u{001F}") : ""
            entries.append(GitDetailedCommit(
                hash: fields[0],
                shortHash: fields[1],
                authorName: fields[2],
                timestamp: Int64(fields[3]) ?? 0,
                relativeDate: fields[4],
                subject: fields[5],
                body: body
            ))
        }
        return entries
    }

    private static func splitNullTerminated(_ data: Data) -> [String] {
        data.split(separator: 0, omittingEmptySubsequences: false)
            .dropLast(data.last == 0 ? 1 : 0)
            .compactMap { String(data: Data($0), encoding: .utf8) }
    }

    // MARK: - Process Runner

    private static func resolveGitExecutableURL() -> URL? {
        let candidates = ["/usr/bin/git", "/opt/homebrew/bin/git", "/usr/local/bin/git"]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    private static func runGit(_ arguments: [String], workingDirectory: URL) -> (exitCode: Int32, stdout: Data, stderr: Data) {
        let process = Process()
        if let gitURL = resolveGitExecutableURL() {
            process.executableURL = gitURL
            process.arguments = ["-c", "core.quotepath=false"] + arguments
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["git", "-c", "core.quotepath=false"] + arguments
        }
        process.currentDirectoryURL = workingDirectory

        var env = ProcessInfo.processInfo.environment
        let extraPath = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        if let currentPath = env["PATH"], !currentPath.isEmpty {
            env["PATH"] = "\(extraPath):\(currentPath)"
        } else {
            env["PATH"] = extraPath
        }
        env["GIT_TERMINAL_PROMPT"] = "0"
        process.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            return (-1, Data(), Data())
        }

        final class DataBox: @unchecked Sendable {
            var data = Data()
        }
        let outBox = DataBox()
        let errBox = DataBox()
        let group = DispatchGroup()

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outBox.data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errBox.data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        group.wait()
        process.waitUntilExit()
        return (process.terminationStatus, outBox.data, errBox.data)
    }
}
