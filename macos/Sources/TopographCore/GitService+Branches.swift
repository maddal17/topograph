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
}
