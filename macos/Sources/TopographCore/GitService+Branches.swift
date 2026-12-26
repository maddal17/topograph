import Foundation

public enum BranchNamingError: LocalizedError, Sendable, Equatable {
    case emptyIssueID
    case invalidIssueID(String)
    case emptySummary
    case summaryTooLong(wordCount: Int)

    public var errorDescription: String? {
        switch self {
        case .emptyIssueID:
            return "Issue ID is required (e.g. MAD-544)."
        case .invalidIssueID(let key):
            return "Invalid Issue ID '\(key)'. Expected format like MAD-544."
        case .emptySummary:
            return "Enter a short English summary (1 to 5 words)."
        case .summaryTooLong(let count):
            return "Summary has \(count) words; maximum allowed is 5 words."
        }
    }
}

public struct FormattedBranchName: Sendable, Equatable {
    public let issueID: String
    public let words: [String]
    public let refName: String
    public let displayTitle: String
}

/// Enforces the workbench branch naming standard:
/// - Display Title: `[ISSUE ID]: [up to 5 words english summary]`
/// - Git Ref Name:  `<ISSUE-ID>/<up-to-5-words-english-slug>`
public enum BranchNamingHelper {
    private static let issueIDRegex = try! NSRegularExpression(pattern: #"^[A-Z][A-Z0-9]*-\d+$"#)
    private static let wordRegex = try! NSRegularExpression(pattern: #"[A-Za-z0-9]+"#)

    public static func validateAndFormat(
        issueID rawIssueID: String,
        summary rawSummary: String
    ) -> Result<FormattedBranchName, BranchNamingError> {
        let issueID = rawIssueID.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !issueID.isEmpty else { return .failure(.emptyIssueID) }
        let idRange = NSRange(location: 0, length: (issueID as NSString).length)
        guard issueIDRegex.firstMatch(in: issueID, range: idRange) != nil else {
            return .failure(.invalidIssueID(issueID))
        }

        let summaryTrimmed = rawSummary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !summaryTrimmed.isEmpty else { return .failure(.emptySummary) }

        let ns = summaryTrimmed as NSString
        let matches = wordRegex.matches(in: summaryTrimmed, range: NSRange(location: 0, length: ns.length))
        let words = matches.map { ns.substring(with: $0.range) }.filter { !$0.isEmpty }

        guard !words.isEmpty else { return .failure(.emptySummary) }
        guard words.count <= 5 else { return .failure(.summaryTooLong(wordCount: words.count)) }

        let displaySummary: String
        if let first = words.first {
            let head = first.prefix(1).uppercased() + first.dropFirst()
            displaySummary = ([head] + words.dropFirst()).joined(separator: " ")
        } else {
            displaySummary = words.joined(separator: " ")
        }

        let displayTitle = "\(issueID): \(displaySummary)"
        let slug = words.map { $0.lowercased() }.joined(separator: "-")
        let refName = "\(issueID)/\(slug)"

        return .success(FormattedBranchName(
            issueID: issueID,
            words: words,
            refName: refName,
            displayTitle: displayTitle
        ))
    }

    public static func displayTitle(forBranchName refName: String, description: String?) -> String {
        if let desc = description?.trimmingCharacters(in: .whitespacesAndNewlines), !desc.isEmpty {
            return desc
        }
        // Fallback: parse `<ISSUE-ID>/<slug-words>` into `<ISSUE-ID>: <Title>`
        let parts = refName.split(separator: "/", maxSplits: 1).map(String.init)
        if parts.count == 2 {
            let issueID = parts[0].uppercased()
            let words = parts[1].split(separator: "-").map(String.init)
            if !words.isEmpty {
                let first = words[0].prefix(1).uppercased() + words[0].dropFirst()
                let title = ([first] + words.dropFirst()).joined(separator: " ")
                return "\(issueID): \(title)"
            }
        }
        return refName
    }

    public static func extractIssueID(fromBranchName refName: String, displayTitle: String) -> String? {
        if let colon = displayTitle.firstIndex(of: ":") {
            let candidate = String(displayTitle[..<colon]).trimmingCharacters(in: .whitespaces).uppercased()
            let range = NSRange(location: 0, length: (candidate as NSString).length)
            if issueIDRegex.firstMatch(in: candidate, range: range) != nil {
                return candidate
            }
        }
        if let slash = refName.firstIndex(of: "/") {
            let candidate = String(refName[..<slash]).trimmingCharacters(in: .whitespaces).uppercased()
            let range = NSRange(location: 0, length: (candidate as NSString).length)
            if issueIDRegex.firstMatch(in: candidate, range: range) != nil {
                return candidate
            }
        }
        return nil
    }

    public static func wordCount(_ summary: String) -> Int {
        let ns = summary as NSString
        return wordRegex.numberOfMatches(in: summary, range: NSRange(location: 0, length: ns.length))
    }
}

public struct GitBranchInfo: Codable, Sendable, Equatable, Identifiable {
    public var id: String { name }
    public let name: String
    public let displayTitle: String
    public let issueID: String?
    public let isCurrent: Bool
    public let isBaseBranch: Bool
    public let aheadOfBase: Int
    public let behindBase: Int
    public let lastCommitShortHash: String
    public let lastCommitSubject: String
    public let lastCommitRelativeDate: String

    public init(
        name: String,
        displayTitle: String,
        issueID: String? = nil,
        isCurrent: Bool,
        isBaseBranch: Bool,
        aheadOfBase: Int = 0,
        behindBase: Int = 0,
        lastCommitShortHash: String = "",
        lastCommitSubject: String = "",
        lastCommitRelativeDate: String = ""
    ) {
        self.name = name
        self.displayTitle = displayTitle
        self.issueID = issueID
        self.isCurrent = isCurrent
        self.isBaseBranch = isBaseBranch
        self.aheadOfBase = aheadOfBase
        self.behindBase = behindBase
        self.lastCommitShortHash = lastCommitShortHash
        self.lastCommitSubject = lastCommitSubject
        self.lastCommitRelativeDate = lastCommitRelativeDate
    }

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = [
            "name": name,
            "displayTitle": displayTitle,
            "isCurrent": isCurrent,
            "isBaseBranch": isBaseBranch,
            "aheadOfBase": aheadOfBase,
            "behindBase": behindBase,
            "lastCommitShortHash": lastCommitShortHash,
            "lastCommitSubject": lastCommitSubject,
            "lastCommitRelativeDate": lastCommitRelativeDate
        ]
        if let issueID { d["issueID"] = issueID }
        return d
    }
}

extension GitService {
    public static func detectBaseBranch(repoRootURL: URL, preferred: String? = nil) -> String {
        let localRes = runGit(arguments: ["for-each-ref", "--format=%(refname:short)", "refs/heads"], in: repoRootURL)
        let locals = Set(localRes.stdout.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
        if let pref = preferred?.trimmingCharacters(in: .whitespacesAndNewlines), !pref.isEmpty, locals.contains(pref) {
            return pref
        }
        if locals.contains("main") { return "main" }
        if locals.contains("master") { return "master" }
        if let cur = LinkedRepoResolver.currentBranch(for: repoRootURL) { return cur }
        return preferred ?? "main"
    }

    public static func allBranchDescriptions(repoRootURL: URL) -> [String: String] {
        let res = runGit(arguments: ["config", "--get-regexp", "-z", #"^branch\..*\.description$"#], in: repoRootURL)
        guard res.succeeded, !res.stdout.isEmpty else { return [:] }
        var map: [String: String] = [:]
        for record in res.stdout.split(separator: "\0", omittingEmptySubsequences: true) {
            guard let nl = record.firstIndex(of: "\n") else { continue }
            let key = String(record[..<nl])
            let value = String(record[record.index(after: nl)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty,
                  key.hasPrefix("branch."),
                  key.hasSuffix(".description") else { continue }
            let start = key.index(key.startIndex, offsetBy: "branch.".count)
            let end = key.index(key.endIndex, offsetBy: -".description".count)
            guard start < end else { continue }
            map[String(key[start..<end])] = value
        }
        return map
    }

    public static func branchDescription(for branch: String, repoRootURL: URL) -> String? {
        let res = runGit(arguments: ["config", "--get", "branch.\(branch).description"], in: repoRootURL)
        guard res.succeeded else { return nil }
        let desc = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return desc.isEmpty ? nil : desc
    }

    @discardableResult
    public static func setBranchDescription(_ description: String, for branch: String, repoRootURL: URL) -> GitCommandResult {
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        return runGit(arguments: ["config", "branch.\(branch).description", trimmed], in: repoRootURL)
    }

    public static func listBranches(
        repoRootURL: URL,
        baseBranch: String? = nil,
        currentBranch: String? = nil,
        preloadedDescriptions: [String: String]? = nil
    ) -> [GitBranchInfo] {
        let curBranch = currentBranch ?? LinkedRepoResolver.currentBranch(for: repoRootURL) ?? ""
        let resolvedBase = detectBaseBranch(repoRootURL: repoRootURL, preferred: baseBranch)

        // Single-pass Git 2.41+ ahead-behind query (0 per-branch subprocesses!).
        let fastFormat = "%(refname:short)%1f%(objectname:short)%1f%(committerdate:relative)%1f%(subject)%1f%(ahead-behind:\(resolvedBase))"
        let fastRes = runGit(arguments: ["for-each-ref", "--format=\(fastFormat)", "refs/heads"], in: repoRootURL)
        let useFastPath = fastRes.succeeded && !fastRes.stdout.isEmpty
        let res = useFastPath
            ? fastRes
            : runGit(arguments: ["for-each-ref", "--format=%(refname:short)%1f%(objectname:short)%1f%(committerdate:relative)%1f%(subject)", "refs/heads"], in: repoRootURL)
        guard res.succeeded else { return [] }

        struct RawBranch {
            let name: String
            let shortHash: String
            let relDate: String
            let subject: String
            let ahead: Int?
            let behind: Int?
        }
        var rawBranches: [RawBranch] = []
        var names = Set<String>()
        for line in res.stdout.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let fields = trimmed.components(separatedBy: "\u{1f}")
            let name = fields.count > 0 ? fields[0] : ""
            guard !name.isEmpty else { continue }
            let shortHash = fields.count > 1 ? fields[1] : ""
            let relDate = fields.count > 2 ? fields[2] : ""
            let subject = fields.count > 3 ? fields[3] : ""
            var parsedAhead: Int? = nil
            var parsedBehind: Int? = nil
            if useFastPath && fields.count > 4 {
                let abParts = fields[4].split(whereSeparator: \.isWhitespace)
                if abParts.count >= 2 {
                    parsedAhead = Int(abParts[0])
                    parsedBehind = Int(abParts[1])
                }
            }
            rawBranches.append(RawBranch(
                name: name,
                shortHash: shortHash,
                relDate: relDate,
                subject: subject,
                ahead: parsedAhead,
                behind: parsedBehind
            ))
            names.insert(name)
        }

        let effectiveBase: String
        if names.contains(resolvedBase) {
            effectiveBase = resolvedBase
        } else if names.contains("main") {
            effectiveBase = "main"
        } else if names.contains("master") {
            effectiveBase = "master"
        } else if !curBranch.isEmpty {
            effectiveBase = curBranch
        } else {
            effectiveBase = resolvedBase
        }

        let descriptions = preloadedDescriptions ?? allBranchDescriptions(repoRootURL: repoRootURL)
        var list: [GitBranchInfo] = []
        list.reserveCapacity(rawBranches.count)

        for raw in rawBranches {
            let isBase = (raw.name == effectiveBase)
            var ahead = 0
            var behind = 0
            if !isBase {
                if let a = raw.ahead, let b = raw.behind, effectiveBase == resolvedBase {
                    ahead = a
                    behind = b
                } else {
                    let abRes = runGit(arguments: ["rev-list", "--left-right", "--count", "\(effectiveBase)...\(raw.name)"], in: repoRootURL)
                    if abRes.succeeded {
                        let parts = abRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: \.isWhitespace)
                        if parts.count >= 2 {
                            behind = Int(parts[0]) ?? 0
                            ahead = Int(parts[1]) ?? 0
                        }
                    }
                }
            }

            let desc = descriptions[raw.name]
            let display = BranchNamingHelper.displayTitle(forBranchName: raw.name, description: desc)
            let issueID = isBase ? nil : BranchNamingHelper.extractIssueID(fromBranchName: raw.name, displayTitle: display)

            list.append(GitBranchInfo(
                name: raw.name,
                displayTitle: display,
                issueID: issueID,
                isCurrent: raw.name == curBranch,
                isBaseBranch: isBase,
                aheadOfBase: ahead,
                behindBase: behind,
                lastCommitShortHash: raw.shortHash,
                lastCommitSubject: raw.subject,
                lastCommitRelativeDate: raw.relDate
            ))
        }

        return list.sorted { lhs, rhs in
            if lhs.isBaseBranch != rhs.isBaseBranch { return lhs.isBaseBranch }
            if lhs.isCurrent != rhs.isCurrent { return lhs.isCurrent }
            return lhs.displayTitle.localizedStandardCompare(rhs.displayTitle) == .orderedAscending
        }
    }

    public static func createFeatureBranch(
        issueID: String,
        summary: String,
        baseBranch: String? = nil,
        checkout: Bool = true,
        repoRootURL: URL
    ) throws -> GitBranchInfo {
        let formatted: FormattedBranchName
        switch BranchNamingHelper.validateAndFormat(issueID: issueID, summary: summary) {
        case .success(let f):
            formatted = f
        case .failure(let err):
            throw err
        }

        let resolvedBase = detectBaseBranch(repoRootURL: repoRootURL, preferred: baseBranch)
        let args = checkout
            ? ["checkout", "-b", formatted.refName, resolvedBase]
            : ["branch", formatted.refName, resolvedBase]
        let res = runGit(arguments: args, in: repoRootURL)
        guard res.succeeded else {
            throw NSError(domain: "TopographGitBranch", code: Int(res.exitCode), userInfo: [
                NSLocalizedDescriptionKey: res.displayMessage
            ])
        }

        setBranchDescription(formatted.displayTitle, for: formatted.refName, repoRootURL: repoRootURL)

        let branches = listBranches(repoRootURL: repoRootURL, baseBranch: resolvedBase)
        if let created = branches.first(where: { $0.name == formatted.refName }) {
            return created
        }
        return GitBranchInfo(
            name: formatted.refName,
            displayTitle: formatted.displayTitle,
            issueID: formatted.issueID,
            isCurrent: checkout,
            isBaseBranch: false
        )
    }

    public static func mergeBranch(
        sourceBranch: String,
        into targetBranch: String? = nil,
        squash: Bool = false,
        deleteSource: Bool = false,
        commitMessage: String? = nil,
        repoRootURL: URL
    ) -> GitCommandResult {
        let target = detectBaseBranch(repoRootURL: repoRootURL, preferred: targetBranch)
        guard sourceBranch != target else {
            return GitCommandResult(succeeded: false, exitCode: 1, stdout: "", stderr: "Cannot merge branch '\(sourceBranch)' into itself.")
        }

        let srcTitle = BranchNamingHelper.displayTitle(
            forBranchName: sourceBranch,
            description: branchDescription(for: sourceBranch, repoRootURL: repoRootURL)
        )

        let checkoutRes = runGit(arguments: ["checkout", target], in: repoRootURL)
        guard checkoutRes.succeeded else { return checkoutRes }

        let mergeMsg = (commitMessage?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? commitMessage!.trimmingCharacters(in: .whitespacesAndNewlines)
            : "merge(\(sourceBranch)): \(srcTitle)"

        let mergeRes: GitCommandResult
        if squash {
            let sq = runGit(arguments: ["merge", "--squash", sourceBranch], in: repoRootURL)
            guard sq.succeeded else { return sq }
            mergeRes = runGit(arguments: ["commit", "-m", mergeMsg], in: repoRootURL)
        } else {
            mergeRes = runGit(arguments: ["merge", "--no-ff", sourceBranch, "-m", mergeMsg], in: repoRootURL)
        }
        guard mergeRes.succeeded else { return mergeRes }

        if deleteSource {
            _ = runGit(arguments: ["branch", squash ? "-D" : "-d", sourceBranch], in: repoRootURL)
        }
        return mergeRes
    }

    public static func deleteBranch(
        _ branchName: String,
        force: Bool = false,
        repoRootURL: URL
    ) -> GitCommandResult {
        let trimmed = branchName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "main" || trimmed == "master" {
            return GitCommandResult(succeeded: false, exitCode: 1, stdout: "", stderr: "Refusing to delete base branch '\(trimmed)'.")
        }
        if let cur = LinkedRepoResolver.currentBranch(for: repoRootURL), cur == trimmed {
            return GitCommandResult(succeeded: false, exitCode: 1, stdout: "", stderr: "Cannot delete the currently checked-out branch '\(trimmed)'. Switch to another branch first.")
        }
        return runGit(arguments: ["branch", force ? "-D" : "-d", trimmed], in: repoRootURL)
    }

    public static func changedFilesAgainstBase(baseBranch: String, repoRootURL: URL) -> [GitCommitFileChange] {
        var seen = Set<String>()
        var results: [GitCommitFileChange] = []

        let diffRes = runGit(arguments: ["diff", "--name-status", "\(baseBranch)...HEAD"], in: repoRootURL)
        if diffRes.succeeded {
            for line in diffRes.stdout.components(separatedBy: .newlines) {
                let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty else { continue }
                let cols = t.split(separator: "\t").map(String.init)
                guard cols.count >= 2 else { continue }
                let code = cols[0].first ?? "M"
                let rel = cols.last ?? cols[1]
                guard seen.insert(rel).inserted else { continue }
                let status: GitChangeStatus = code == "A" ? .added : (code == "D" ? .deleted : (code == "R" ? .renamed : .modified))
                let ext = ((rel as NSString).pathExtension).lowercased()
                results.append(GitCommitFileChange(
                    status: status,
                    relativePath: rel,
                    originalRelativePath: cols.count >= 3 ? cols[1] : nil,
                    fullURL: repoRootURL.appendingPathComponent(rel),
                    isPlantUMLFile: WorkspaceScanner.plantUMLExtensions.contains(ext),
                    isBPMNFile: WorkspaceScanner.bpmnExtensions.contains(ext)
                ))
            }
        }

        // Also include uncommitted working tree changes
        let statusRes = runGit(arguments: ["status", "--porcelain=v1", "-z"], in: repoRootURL)
        if statusRes.succeeded, let data = statusRes.stdout.data(using: .utf8) {
            let entries = data.split(separator: 0).compactMap { String(data: $0, encoding: .utf8) }
            for e in entries where e.count >= 4 {
                let rel = String(e.dropFirst(3))
                guard !rel.isEmpty, seen.insert(rel).inserted else { continue }
                let ext = ((rel as NSString).pathExtension).lowercased()
                results.append(GitCommitFileChange(
                    status: .modified,
                    relativePath: rel,
                    fullURL: repoRootURL.appendingPathComponent(rel),
                    isPlantUMLFile: WorkspaceScanner.plantUMLExtensions.contains(ext),
                    isBPMNFile: WorkspaceScanner.bpmnExtensions.contains(ext)
                ))
            }
        }
        return results
    }

    // MARK: - File Restore to Base Branch / HEAD

    public static func fileExists(atRef ref: String, relativePath: String, repoRootURL: URL) -> Bool {
        let normalized = relativePath.replacingOccurrences(of: "\\", with: "/")
        let res = runGit(arguments: ["cat-file", "-e", "\(ref):\(normalized)"], in: repoRootURL)
        return res.succeeded
    }

    public static func listFiles(atBranch branch: String, repoRootURL: URL) -> [String] {
        let trimmed = branch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let res = runGit(arguments: ["ls-tree", "-r", "--name-only", trimmed], in: repoRootURL)
        guard res.succeeded else { return [] }
        return res.stdout
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .sorted()
    }

    public static func restoreFileToBranch(
        relativePath: String,
        baseBranch: String,
        repoRootURL: URL
    ) -> GitCommandResult {
        let normalized = relativePath.replacingOccurrences(of: "\\", with: "/")
        let targetURL = repoRootURL.appendingPathComponent(normalized).standardizedFileURL
        let rootCanon = WorkspaceScanner.canonicalPath(for: repoRootURL)
        let targetCanon = WorkspaceScanner.canonicalPath(for: targetURL)
        let rootPrefix = rootCanon.hasSuffix("/") ? rootCanon : rootCanon + "/"
        guard targetCanon.hasPrefix(rootPrefix) else {
            return GitCommandResult(succeeded: false, exitCode: 1, stdout: "", stderr: "Refused to modify file outside repository root.")
        }

        if fileExists(atRef: baseBranch, relativePath: normalized, repoRootURL: repoRootURL) {
            return runGit(arguments: ["checkout", baseBranch, "--", normalized], in: repoRootURL)
        } else {
            _ = runGit(arguments: ["rm", "-f", "--ignore-unmatch", "--", normalized], in: repoRootURL)
            if FileManager.default.fileExists(atPath: targetURL.path) {
                do {
                    try FileManager.default.removeItem(at: targetURL)
                } catch {
                    return GitCommandResult(succeeded: false, exitCode: 1, stdout: "", stderr: error.localizedDescription)
                }
            }
            return GitCommandResult(succeeded: true, exitCode: 0, stdout: "Removed \(normalized) (not present on \(baseBranch))", stderr: "")
        }
    }

    public static func restoreFileToHead(
        relativePath: String,
        repoRootURL: URL
    ) -> GitCommandResult {
        let normalized = relativePath.replacingOccurrences(of: "\\", with: "/")
        let targetURL = repoRootURL.appendingPathComponent(normalized).standardizedFileURL
        let rootCanon = WorkspaceScanner.canonicalPath(for: repoRootURL)
        let targetCanon = WorkspaceScanner.canonicalPath(for: targetURL)
        let rootPrefix = rootCanon.hasSuffix("/") ? rootCanon : rootCanon + "/"
        guard targetCanon.hasPrefix(rootPrefix) else {
            return GitCommandResult(succeeded: false, exitCode: 1, stdout: "", stderr: "Refused to modify file outside repository root.")
        }

        if fileExists(atRef: "HEAD", relativePath: normalized, repoRootURL: repoRootURL) {
            return runGit(arguments: ["checkout", "HEAD", "--", normalized], in: repoRootURL)
        } else {
            do {
                if FileManager.default.fileExists(atPath: targetURL.path) {
                    try FileManager.default.removeItem(at: targetURL)
                }
                return GitCommandResult(succeeded: true, exitCode: 0, stdout: "Removed untracked file \(normalized)", stderr: "")
            } catch {
                return GitCommandResult(succeeded: false, exitCode: 1, stdout: "", stderr: error.localizedDescription)
            }
        }
    }

    // MARK: - Interactive Rebase Wizard

    public static func isRebaseInProgress(repoRootURL: URL) -> Bool {
        for name in ["rebase-merge", "rebase-apply"] {
            let res = runGit(arguments: ["rev-parse", "--git-path", name], in: repoRootURL)
            guard res.succeeded else { continue }
            let raw = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { continue }
            let pathURL = raw.hasPrefix("/")
                ? URL(fileURLWithPath: raw)
                : repoRootURL.appendingPathComponent(raw)
            if FileManager.default.fileExists(atPath: pathURL.path) {
                return true
            }
        }
        return false
    }

    public static func conflictedFiles(repoRootURL: URL) -> [String] {
        let res = runGit(arguments: ["diff", "--name-only", "--diff-filter=U"], in: repoRootURL)
        guard res.succeeded else { return [] }
        return res.stdout
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    public static func rebasePreflight(
        baseBranch: String,
        repoRootURL: URL
    ) -> GitRebasePreflightInfo {
        let curBranch = LinkedRepoResolver.currentBranch(for: repoRootURL) ?? ""
        let resolvedBase = detectBaseBranch(repoRootURL: repoRootURL, preferred: baseBranch)
        let inProgress = isRebaseInProgress(repoRootURL: repoRootURL)
        let conflicts = inProgress ? conflictedFiles(repoRootURL: repoRootURL) : []

        var ahead = 0
        var behind = 0
        let abRes = runGit(arguments: ["rev-list", "--left-right", "--count", "\(resolvedBase)...HEAD"], in: repoRootURL)
        if abRes.succeeded {
            let parts = abRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: \.isWhitespace)
            if parts.count >= 2 {
                behind = Int(parts[0]) ?? 0
                ahead = Int(parts[1]) ?? 0
            }
        }

        let statusRes = runGit(arguments: ["status", "--porcelain=v1", "-z"], in: repoRootURL)
        var uncommittedCount = 0
        if statusRes.succeeded, let data = statusRes.stdout.data(using: .utf8) {
            uncommittedCount = data.split(separator: 0).count
        }

        var branchFiles: [String] = []
        let bDiff = runGit(arguments: ["diff", "--name-only", "\(resolvedBase)...HEAD"], in: repoRootURL)
        if bDiff.succeeded {
            branchFiles = bDiff.stdout
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }

        var baseFiles = Set<String>()
        let mDiff = runGit(arguments: ["diff", "--name-only", "HEAD...\(resolvedBase)"], in: repoRootURL)
        if mDiff.succeeded {
            for line in mDiff.stdout.components(separatedBy: .newlines) {
                let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { baseFiles.insert(t) }
            }
        }

        let overlap = Set(branchFiles).intersection(baseFiles)
        return GitRebasePreflightInfo(
            branchName: curBranch,
            baseBranch: resolvedBase,
            aheadCount: ahead,
            behindCount: behind,
            uncommittedCount: uncommittedCount,
            branchChangedFiles: branchFiles,
            baseChangedFiles: Array(baseFiles).sorted(),
            overlappingFiles: overlap,
            isRebaseInProgress: inProgress,
            conflictedFiles: conflicts
        )
    }

    public static func startRebaseOnBase(
        baseBranch: String,
        dropBranchFiles: [String] = [],
        autoStash: Bool = false,
        repoRootURL: URL
    ) -> GitRebaseStepResult {
        let resolvedBase = detectBaseBranch(repoRootURL: repoRootURL, preferred: baseBranch)
        var didStash = false
        if autoStash {
            let statusRes = runGit(arguments: ["status", "--porcelain=v1"], in: repoRootURL)
            if !statusRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let stashRes = runGit(arguments: ["stash", "push", "--include-untracked", "-m", "topograph-rebase-autostash"], in: repoRootURL)
                if !stashRes.succeeded {
                    return GitRebaseStepResult(
                        status: .failed,
                        conflictedFiles: [],
                        didStash: false,
                        message: stashRes.displayMessage
                    )
                }
                didStash = true
            }
        }

        let rebaseRes = runGit(
            arguments: ["rebase", resolvedBase],
            in: repoRootURL,
            extraEnv: ["GIT_EDITOR": "true", "GIT_SEQUENCE_EDITOR": "true"]
        )
        return finishOrAdvanceRebase(
            lastResult: rebaseRes,
            baseBranch: resolvedBase,
            dropBranchFiles: dropBranchFiles,
            didStash: didStash,
            repoRootURL: repoRootURL
        )
    }

    /// Resolves a conflicted file during `git rebase <base>`.
    /// NOTE: During `git rebase`, `HEAD` is `<base>` (`--ours` = Base / `main`)
    /// and the replayed commit is the feature branch (`--theirs` = Keep Branch).
    public static func resolveRebaseConflict(
        relativePath: String,
        choice: GitConflictResolutionChoice,
        repoRootURL: URL
    ) -> GitCommandResult {
        let normalized = relativePath.replacingOccurrences(of: "\\", with: "/")
        switch choice {
        case .markResolved:
            let targetURL = repoRootURL.appendingPathComponent(normalized)
            if FileManager.default.fileExists(atPath: targetURL.path) {
                return runGit(arguments: ["add", "--", normalized], in: repoRootURL)
            } else {
                return runGit(arguments: ["rm", "-f", "--ignore-unmatch", "--", normalized], in: repoRootURL)
            }
        case .useBase:
            if fileExists(atRef: "HEAD", relativePath: normalized, repoRootURL: repoRootURL) {
                let co = runGit(arguments: ["checkout", "--ours", "--", normalized], in: repoRootURL)
                guard co.succeeded else { return co }
                return runGit(arguments: ["add", "--", normalized], in: repoRootURL)
            } else {
                return runGit(arguments: ["rm", "-f", "--ignore-unmatch", "--", normalized], in: repoRootURL)
            }
        case .keepBranch:
            if fileExists(atRef: "REBASE_HEAD", relativePath: normalized, repoRootURL: repoRootURL) {
                let co = runGit(arguments: ["checkout", "--theirs", "--", normalized], in: repoRootURL)
                guard co.succeeded else { return co }
                return runGit(arguments: ["add", "--", normalized], in: repoRootURL)
            } else {
                return runGit(arguments: ["rm", "-f", "--ignore-unmatch", "--", normalized], in: repoRootURL)
            }
        }
    }

    public static func continueRebase(
        baseBranch: String = "main",
        dropBranchFiles: [String] = [],
        popStashIfNeeded: Bool = false,
        repoRootURL: URL
    ) -> GitRebaseStepResult {
        let resolvedBase = detectBaseBranch(repoRootURL: repoRootURL, preferred: baseBranch)
        let res = runGit(
            arguments: ["rebase", "--continue"],
            in: repoRootURL,
            extraEnv: ["GIT_EDITOR": "true", "GIT_SEQUENCE_EDITOR": "true"]
        )
        return finishOrAdvanceRebase(
            lastResult: res,
            baseBranch: resolvedBase,
            dropBranchFiles: dropBranchFiles,
            didStash: popStashIfNeeded,
            repoRootURL: repoRootURL
        )
    }

    public static func skipRebaseCommit(
        baseBranch: String = "main",
        dropBranchFiles: [String] = [],
        popStashIfNeeded: Bool = false,
        repoRootURL: URL
    ) -> GitRebaseStepResult {
        let resolvedBase = detectBaseBranch(repoRootURL: repoRootURL, preferred: baseBranch)
        let res = runGit(
            arguments: ["rebase", "--skip"],
            in: repoRootURL,
            extraEnv: ["GIT_EDITOR": "true", "GIT_SEQUENCE_EDITOR": "true"]
        )
        return finishOrAdvanceRebase(
            lastResult: res,
            baseBranch: resolvedBase,
            dropBranchFiles: dropBranchFiles,
            didStash: popStashIfNeeded,
            repoRootURL: repoRootURL
        )
    }

    public static func abortRebase(
        popStashIfNeeded: Bool = false,
        repoRootURL: URL
    ) -> GitCommandResult {
        let res = runGit(arguments: ["rebase", "--abort"], in: repoRootURL)
        if popStashIfNeeded && res.succeeded {
            _ = runGit(arguments: ["stash", "pop"], in: repoRootURL)
        }
        return res
    }

    private static func finishOrAdvanceRebase(
        lastResult: GitCommandResult,
        baseBranch: String,
        dropBranchFiles: [String],
        didStash: Bool,
        repoRootURL: URL
    ) -> GitRebaseStepResult {
        let dropSet = Set(dropBranchFiles.map { $0.replacingOccurrences(of: "\\", with: "/") })
        var currentRes = lastResult
        var iterations = 0

        while isRebaseInProgress(repoRootURL: repoRootURL) && iterations < 25 {
            iterations += 1
            let conflicts = conflictedFiles(repoRootURL: repoRootURL)
            if conflicts.isEmpty {
                return GitRebaseStepResult(
                    status: .failed,
                    conflictedFiles: [],
                    didStash: didStash,
                    message: currentRes.displayMessage.isEmpty ? "Rebase paused without conflicted files." : currentRes.displayMessage
                )
            }
            let autoDropTargets = conflicts.filter { dropSet.contains($0) }
            if autoDropTargets.isEmpty {
                return GitRebaseStepResult(
                    status: .conflicts,
                    conflictedFiles: conflicts,
                    didStash: didStash,
                    message: "Resolve \(conflicts.count) conflict\(conflicts.count == 1 ? "" : "s") to continue rebasing."
                )
            }
            for rel in autoDropTargets {
                _ = resolveRebaseConflict(relativePath: rel, choice: .useBase, repoRootURL: repoRootURL)
            }
            let remaining = conflictedFiles(repoRootURL: repoRootURL)
            if !remaining.isEmpty {
                return GitRebaseStepResult(
                    status: .conflicts,
                    conflictedFiles: remaining,
                    didStash: didStash,
                    message: "Auto-dropped \(autoDropTargets.count) file(s); \(remaining.count) conflict\(remaining.count == 1 ? "" : "s") remain."
                )
            }
            currentRes = runGit(
                arguments: ["rebase", "--continue"],
                in: repoRootURL,
                extraEnv: ["GIT_EDITOR": "true", "GIT_SEQUENCE_EDITOR": "true"]
            )
        }

        if isRebaseInProgress(repoRootURL: repoRootURL) {
            return GitRebaseStepResult(
                status: .conflicts,
                conflictedFiles: conflictedFiles(repoRootURL: repoRootURL),
                didStash: didStash,
                message: "Rebase still in progress."
            )
        }

        if !currentRes.succeeded {
            if didStash {
                _ = runGit(arguments: ["stash", "pop"], in: repoRootURL)
            }
            return GitRebaseStepResult(
                status: .failed,
                conflictedFiles: [],
                didStash: false,
                message: currentRes.displayMessage
            )
        }

        // Apply any remaining requested drops so the branch matches base on those files.
        var droppedAfter = 0
        for rel in dropSet.sorted() {
            let diffCheck = runGit(arguments: ["diff", "--quiet", baseBranch, "--", rel], in: repoRootURL)
            let baseExists = fileExists(atRef: baseBranch, relativePath: rel, repoRootURL: repoRootURL)
            let headExists = fileExists(atRef: "HEAD", relativePath: rel, repoRootURL: repoRootURL)
            if diffCheck.exitCode != 0 || baseExists != headExists {
                let restoreRes = restoreFileToBranch(relativePath: rel, baseBranch: baseBranch, repoRootURL: repoRootURL)
                if restoreRes.succeeded {
                    if baseExists {
                        _ = runGit(arguments: ["add", "--", rel], in: repoRootURL)
                    }
                    droppedAfter += 1
                }
            }
        }
        if droppedAfter > 0 {
            _ = runGit(arguments: ["commit", "-m", "chore: drop selected branch changes after rebase"], in: repoRootURL)
        }

        var message = droppedAfter > 0
            ? "Rebased onto \(baseBranch) and dropped \(droppedAfter) file(s)."
            : "Rebased cleanly onto \(baseBranch)."
        if didStash {
            let pop = runGit(arguments: ["stash", "pop"], in: repoRootURL)
            if !pop.succeeded {
                message += " (Auto-stash had conflicts; check git stash list.)"
            }
        }
        return GitRebaseStepResult(
            status: .completed,
            conflictedFiles: [],
            didStash: false,
            message: message
        )
    }

    // MARK: - Temporary Isolated Worktrees (Safe Cross-Branch AI Edits)

    public static func isWorkingTreeDirty(repoRootURL: URL) -> Bool {
        let res = runGit(arguments: ["status", "--porcelain"], in: repoRootURL)
        return res.succeeded && !res.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public static func createTemporaryWorktree(branch: String, repoRootURL: URL) -> Result<TemporaryWorktreeHandle, Error> {
        let cleanBranch = branch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanBranch.isEmpty else {
            return .failure(NSError(domain: "TopographWorktree", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Target branch name cannot be empty."
            ]))
        }
        let currentRes = runGit(arguments: ["rev-parse", "--abbrev-ref", "HEAD"], in: repoRootURL)
        if currentRes.succeeded && currentRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == cleanBranch {
            return .failure(NSError(domain: "TopographWorktree", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Branch '\(cleanBranch)' is already checked out in the main working tree. Edit it directly without a temporary worktree."
            ]))
        }

        let repoSlug = repoRootURL.lastPathComponent
            .replacingOccurrences(of: "[^A-Za-z0-9._-]+", with: "-", options: .regularExpression)
        let branchSlug = cleanBranch
            .replacingOccurrences(of: "[^A-Za-z0-9._-]+", with: "-", options: .regularExpression)
        let shortID = String(UUID().uuidString.prefix(8)).lowercased()
        let baseDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/Topograph/worktrees", isDirectory: true)
            .appendingPathComponent(repoSlug, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        } catch {
            return .failure(error)
        }
        let worktreeURL = baseDir.appendingPathComponent("\(branchSlug)-\(shortID)", isDirectory: true)
        let addRes = runGit(arguments: ["worktree", "add", worktreeURL.path, cleanBranch], in: repoRootURL)
        guard addRes.succeeded else {
            return .failure(NSError(domain: "TopographWorktree", code: Int(addRes.exitCode), userInfo: [
                NSLocalizedDescriptionKey: "Failed to create temporary worktree for '\(cleanBranch)': \(addRes.displayMessage)"
            ]))
        }
        return .success(TemporaryWorktreeHandle(path: worktreeURL.path, branchName: cleanBranch))
    }

    public static func removeTemporaryWorktree(_ handle: TemporaryWorktreeHandle, repoRootURL: URL) {
        _ = runGit(arguments: ["worktree", "remove", "--force", handle.path], in: repoRootURL)
        _ = runGit(arguments: ["worktree", "prune"], in: repoRootURL)
        let fm = FileManager.default
        if fm.fileExists(atPath: handle.path) {
            try? fm.removeItem(atPath: handle.path)
        }
    }
}

public struct TemporaryWorktreeHandle: Sendable, Equatable {
    public let path: String
    public let branchName: String

    public init(path: String, branchName: String) {
        self.path = path
        self.branchName = branchName
    }
}

public enum GitConflictResolutionChoice: String, Sendable, Equatable {
    case keepBranch
    case useBase
    case markResolved
}

public enum GitRebaseStepStatus: String, Sendable, Equatable {
    case completed
    case conflicts
    case failed
}

public struct GitRebaseStepResult: Sendable, Equatable {
    public let status: GitRebaseStepStatus
    public let conflictedFiles: [String]
    public let didStash: Bool
    public let message: String

    public init(status: GitRebaseStepStatus, conflictedFiles: [String], didStash: Bool, message: String) {
        self.status = status
        self.conflictedFiles = conflictedFiles
        self.didStash = didStash
        self.message = message
    }
}

public struct GitRebasePreflightInfo: Sendable, Equatable {
    public let branchName: String
    public let baseBranch: String
    public let aheadCount: Int
    public let behindCount: Int
    public let uncommittedCount: Int
    public let branchChangedFiles: [String]
    public let baseChangedFiles: [String]
    public let overlappingFiles: Set<String>
    public let isRebaseInProgress: Bool
    public let conflictedFiles: [String]

    public init(
        branchName: String,
        baseBranch: String,
        aheadCount: Int,
        behindCount: Int,
        uncommittedCount: Int,
        branchChangedFiles: [String],
        baseChangedFiles: [String],
        overlappingFiles: Set<String>,
        isRebaseInProgress: Bool,
        conflictedFiles: [String]
    ) {
        self.branchName = branchName
        self.baseBranch = baseBranch
        self.aheadCount = aheadCount
        self.behindCount = behindCount
        self.uncommittedCount = uncommittedCount
        self.branchChangedFiles = branchChangedFiles
        self.baseChangedFiles = baseChangedFiles
        self.overlappingFiles = overlappingFiles
        self.isRebaseInProgress = isRebaseInProgress
        self.conflictedFiles = conflictedFiles
    }
}
