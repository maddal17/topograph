import Foundation

public struct LinkedRepoInfo: Codable, Sendable, Equatable, Identifiable {
    public var id: String { alias }
    public let alias: String
    public let configuredPath: String
    public let resolvedPath: String
    public let exists: Bool
    public let isGitRepo: Bool
    public let gitBranch: String?
    public let headSHA: String?

    public init(
        alias: String,
        configuredPath: String,
        resolvedPath: String,
        exists: Bool,
        isGitRepo: Bool,
        gitBranch: String? = nil,
        headSHA: String? = nil
    ) {
        self.alias = alias
        self.configuredPath = configuredPath
        self.resolvedPath = resolvedPath
        self.exists = exists
        self.isGitRepo = isGitRepo
        self.gitBranch = gitBranch
        self.headSHA = headSHA
    }

    public func toDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "alias": alias,
            "configuredPath": configuredPath,
            "resolvedPath": resolvedPath,
            "exists": exists,
            "isGitRepo": isGitRepo
        ]
        if let gitBranch { dict["gitBranch"] = gitBranch }
        if let headSHA { dict["headSHA"] = headSHA }
        return dict
    }
}

public struct ResolvedLinkedFile: Sendable, Equatable {
    public let repoAlias: String?
    public let repoRootURL: URL
    public let relativePath: String
    public let fileURL: URL
    public let exists: Bool

    public init(
        repoAlias: String?,
        repoRootURL: URL,
        relativePath: String,
        fileURL: URL,
        exists: Bool
    ) {
        self.repoAlias = repoAlias
        self.repoRootURL = repoRootURL
        self.relativePath = relativePath
        self.fileURL = fileURL
        self.exists = exists
    }
}

public enum LinkedRepoResolver {
    public static func expandPath(_ rawPath: String, relativeTo workspaceURL: URL) -> URL {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("~") {
            let expanded = (trimmed as NSString).expandingTildeInPath
            return URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL
        }
        if trimmed.hasPrefix("/") {
            return URL(fileURLWithPath: trimmed, isDirectory: true).standardizedFileURL
        }
        return workspaceURL.appendingPathComponent(trimmed, isDirectory: true).standardizedFileURL
    }

    public static func resolveRepos(
        workspaceURL: URL,
        config: TopographLintConfig? = nil,
        inspectGit: Bool = true
    ) -> [LinkedRepoInfo] {
        let cfg = config ?? TopographLintConfig.load(workspaceURL: workspaceURL).config
        let fm = FileManager.default
        return cfg.linkedRepos.keys.sorted().map { alias in
            let raw = cfg.linkedRepos[alias] ?? ""
            let url = expandPath(raw, relativeTo: workspaceURL)
            let canonical = url.resolvingSymlinksInPath().standardizedFileURL
            var isDir: ObjCBool = false
            let exists = fm.fileExists(atPath: canonical.path, isDirectory: &isDir) && isDir.boolValue
            var isGit = false
            var branch: String?
            var headSHA: String?
            if exists && inspectGit {
                let res = GitService.runGit(arguments: ["rev-parse", "--abbrev-ref", "HEAD"], in: canonical)
                if res.succeeded {
                    isGit = true
                    let b = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !b.isEmpty && b != "HEAD" {
                        branch = b
                    }
                    let shaRes = GitService.runGit(arguments: ["rev-parse", "HEAD"], in: canonical)
                    if shaRes.succeeded {
                        let sha = shaRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !sha.isEmpty { headSHA = sha }
                    }
                }
            }
            return LinkedRepoInfo(
                alias: alias,
                configuredPath: raw,
                resolvedPath: canonical.path,
                exists: exists,
                isGitRepo: isGit,
                gitBranch: branch,
                headSHA: headSHA
            )
        }
    }

    /// Returns all canonical repo paths (workspace itself + existing linked repos) for trace matching.
    public static func allCanonicalRepoPaths(
        workspaceURL: URL,
        config: TopographLintConfig? = nil
    ) -> [String] {
        var paths: [String] = [WorkspaceScanner.canonicalPath(for: workspaceURL)]
        let linked = resolveRepos(workspaceURL: workspaceURL, config: config, inspectGit: false)
        for repo in linked where repo.exists {
            let canon = WorkspaceScanner.canonicalPath(for: URL(fileURLWithPath: repo.resolvedPath, isDirectory: true))
            if !paths.contains(canon) {
                paths.append(canon)
            }
        }
        return paths
    }

    /// Resolves a repo root URL by optional alias. nil or "workspace" maps to workspaceURL.
    public static func resolveRepoRoot(
        alias: String?,
        workspaceURL: URL,
        config: TopographLintConfig? = nil
    ) -> URL? {
        let trimmed = alias?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty || trimmed == "workspace" || trimmed == "self" {
            return workspaceURL.resolvingSymlinksInPath().standardizedFileURL
        }
        let cfg = config ?? TopographLintConfig.load(workspaceURL: workspaceURL).config
        guard let configured = cfg.linkedRepos[trimmed] else {
            return nil
        }
        return expandPath(configured, relativeTo: workspaceURL).resolvingSymlinksInPath().standardizedFileURL
    }

    /// Parses `"<alias>:<relPath>"` or `"<relPath>"` and enforces strict path-traversal containment.
    public static func resolveFile(
        spec: String,
        explicitRepoAlias: String? = nil,
        workspaceURL: URL,
        config: TopographLintConfig? = nil
    ) -> ResolvedLinkedFile? {
        let cfg = config ?? TopographLintConfig.load(workspaceURL: workspaceURL).config
        let trimmed = spec.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var alias = explicitRepoAlias?.trimmingCharacters(in: .whitespacesAndNewlines)
        if alias?.isEmpty == true { alias = nil }
        var relPath = trimmed

        if alias == nil, let colonIdx = trimmed.firstIndex(of: ":") {
            let candidateAlias = String(trimmed[..<colonIdx]).trimmingCharacters(in: .whitespaces)
            let remainder = String(trimmed[trimmed.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)
            if !candidateAlias.isEmpty && !candidateAlias.contains("/") && cfg.linkedRepos[candidateAlias] != nil {
                alias = candidateAlias
                relPath = remainder
            } else if candidateAlias == "workspace" {
                alias = nil
                relPath = remainder
            }
        }

        while relPath.hasPrefix("./") {
            relPath = String(relPath.dropFirst(2))
        }
        while relPath.hasPrefix("/") {
            relPath.removeFirst()
        }
        guard !relPath.isEmpty else { return nil }

        guard let repoRoot = resolveRepoRoot(alias: alias, workspaceURL: workspaceURL, config: cfg) else {
            return nil
        }

        let candidateURL = repoRoot.appendingPathComponent(relPath, isDirectory: false)
            .resolvingSymlinksInPath()
            .standardizedFileURL

        let rootPrefix = repoRoot.path.hasSuffix("/") ? repoRoot.path : repoRoot.path + "/"
        guard candidateURL.path == repoRoot.path || candidateURL.path.hasPrefix(rootPrefix) else {
            // Path traversal rejected
            return nil
        }

        let normalizedRel = String(candidateURL.path.dropFirst(rootPrefix.count))
        let exists = FileManager.default.fileExists(atPath: candidateURL.path)
        return ResolvedLinkedFile(
            repoAlias: alias,
            repoRootURL: repoRoot,
            relativePath: normalizedRel,
            fileURL: candidateURL,
            exists: exists
        )
    }

    public static func headSHA(for repoURL: URL) -> String? {
        let res = GitService.runGit(arguments: ["rev-parse", "HEAD"], in: repoURL)
        guard res.succeeded else { return nil }
        let sha = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return sha.isEmpty ? nil : sha
    }

    public static func currentBranch(for repoURL: URL) -> String? {
        let res = GitService.runGit(arguments: ["rev-parse", "--abbrev-ref", "HEAD"], in: repoURL)
        guard res.succeeded else { return nil }
        let branch = res.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return (branch.isEmpty || branch == "HEAD") ? nil : branch
    }
}
