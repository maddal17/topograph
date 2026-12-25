import Foundation

public struct MarkdownFrontmatterEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { key }
    public let key: String
    public let displayValue: String
    public let listValues: [String]?

    public init(key: String, displayValue: String, listValues: [String]? = nil) {
        self.key = key
        self.displayValue = displayValue
        self.listValues = listValues
    }
}

public struct ParsedMarkdownFrontmatter: Sendable, Equatable {
    public let hasFrontmatter: Bool
    public let entries: [MarkdownFrontmatterEntry]
    public let rawYAML: String
    public let body: String
    public let bodyStartLine: Int

    public var dictionary: [String: String] {
        var out: [String: String] = [:]
        for entry in entries {
            out[entry.key] = entry.displayValue
        }
        return out
    }

    public init(hasFrontmatter: Bool, entries: [MarkdownFrontmatterEntry], rawYAML: String, body: String, bodyStartLine: Int) {
        self.hasFrontmatter = hasFrontmatter
        self.entries = entries
        self.rawYAML = rawYAML
        self.body = body
        self.bodyStartLine = bodyStartLine
    }
}

/// Parses optional YAML frontmatter (`--- ... ---`) at the top of Markdown files without requiring any keys.
public enum MarkdownFrontmatterParser {
    public static func parse(_ content: String) -> ParsedMarkdownFrontmatter {
        let normalized = content.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        guard let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---" else {
            return ParsedMarkdownFrontmatter(hasFrontmatter: false, entries: [], rawYAML: "", body: normalized, bodyStartLine: 1)
        }

        var closingIndex: Int?
        for idx in 1..<lines.count {
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            if trimmed == "---" || trimmed == "..." {
                closingIndex = idx
                break
            }
        }

        guard let endIdx = closingIndex else {
            return ParsedMarkdownFrontmatter(hasFrontmatter: false, entries: [], rawYAML: "", body: normalized, bodyStartLine: 1)
        }

        let yamlLines = Array(lines[1..<endIdx])
        let rawYAML = yamlLines.joined(separator: "\n")
        let bodyLines = endIdx + 1 < lines.count ? Array(lines[(endIdx + 1)...]) : []
        let body = bodyLines.joined(separator: "\n")

        var entries: [MarkdownFrontmatterEntry] = []
        var idx = 0
        while idx < yamlLines.count {
            let line = yamlLines[idx]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                idx += 1
                continue
            }
            guard !line.hasPrefix(" ") && !line.hasPrefix("\t"),
                  let colonIdx = trimmed.firstIndex(of: ":") else {
                idx += 1
                continue
            }
            let key = String(trimmed[..<colonIdx]).trimmingCharacters(in: .whitespaces)
            let rawVal = String(trimmed[trimmed.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else {
                idx += 1
                continue
            }

            if rawVal.isEmpty {
                // Collect indented list items (`- value`) or nested key/values (`sub: value`)
                var listItems: [String] = []
                var nestedPairs: [String] = []
                var j = idx + 1
                while j < yamlLines.count {
                    let subLine = yamlLines[j]
                    let subTrim = subLine.trimmingCharacters(in: .whitespaces)
                    if subTrim.isEmpty || subTrim.hasPrefix("#") {
                        j += 1
                        continue
                    }
                    if !subLine.hasPrefix(" ") && !subLine.hasPrefix("\t") {
                        break
                    }
                    if subTrim.hasPrefix("- ") {
                        listItems.append(stripQuotes(String(subTrim.dropFirst(2)).trimmingCharacters(in: .whitespaces)))
                    } else if let subColon = subTrim.firstIndex(of: ":") {
                        let sk = String(subTrim[..<subColon]).trimmingCharacters(in: .whitespaces)
                        let sv = stripQuotes(String(subTrim[subTrim.index(after: subColon)...]).trimmingCharacters(in: .whitespaces))
                        nestedPairs.append("\(sk): \(sv)")
                    }
                    j += 1
                }
                if !listItems.isEmpty {
                    entries.append(MarkdownFrontmatterEntry(key: key, displayValue: listItems.joined(separator: ", "), listValues: listItems))
                } else if !nestedPairs.isEmpty {
                    entries.append(MarkdownFrontmatterEntry(key: key, displayValue: nestedPairs.joined(separator: " · ")))
                }
                idx = j
                continue
            } else if rawVal.hasPrefix("[") && rawVal.hasSuffix("]") {
                let inner = String(rawVal.dropFirst().dropLast())
                let items = inner
                    .split(separator: ",")
                    .map { stripQuotes(String($0).trimmingCharacters(in: .whitespaces)) }
                    .filter { !$0.isEmpty }
                entries.append(MarkdownFrontmatterEntry(key: key, displayValue: items.joined(separator: ", "), listValues: items))
            } else {
                entries.append(MarkdownFrontmatterEntry(key: key, displayValue: stripQuotes(rawVal)))
            }
            idx += 1
        }

        return ParsedMarkdownFrontmatter(
            hasFrontmatter: true,
            entries: entries,
            rawYAML: rawYAML,
            body: body,
            bodyStartLine: endIdx + 2
        )
    }

    private static func stripQuotes(_ raw: String) -> String {
        if raw.count >= 2 && ((raw.hasPrefix("\"") && raw.hasSuffix("\"")) || (raw.hasPrefix("'") && raw.hasSuffix("'"))) {
            return String(raw.dropFirst().dropLast())
        }
        return raw
    }
}

public enum WorkspaceRole: Sendable, Equatable {
    case root
    case common
    case commonSandbox
    case module(name: String)

    public var isCommonSandbox: Bool {
        if case .commonSandbox = self { return true }
        return false
    }

    public var moduleName: String? {
        if case .module(let m) = self { return m }
        return nil
    }

    public var label: String {
        switch self {
        case .root: return "root"
        case .common: return "common"
        case .commonSandbox: return "sandbox"
        case .module: return "module"
        }
    }
}

public struct WorkspaceCatalogFile: Sendable, Equatable {
    public let relativePath: String
    public let name: String
    public let kind: String
    public let role: String
    public let latestCommitHash: String?
    public let latestCommitShortHash: String?
    public let latestCommitDate: String?
    public let latestCommitSubject: String?

    public func toDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "path": relativePath,
            "name": name,
            "kind": kind,
            "role": role
        ]
        if let latestCommitHash { dict["latestCommitHash"] = latestCommitHash }
        if let latestCommitShortHash { dict["latestCommitShortHash"] = latestCommitShortHash }
        if let latestCommitDate { dict["latestCommitDate"] = latestCommitDate }
        if let latestCommitSubject { dict["latestCommitSubject"] = latestCommitSubject }
        return dict
    }
}

public struct WorkspaceCatalogModule: Sendable, Equatable {
    public let name: String
    public let readmePath: String?
    public let frontmatter: [String: String]
    public let files: [WorkspaceCatalogFile]

    public func toDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "name": name,
            "fileCount": files.count,
            "files": files.map { $0.toDictionary() }
        ]
        if let readmePath { dict["readmePath"] = readmePath }
        if !frontmatter.isEmpty { dict["frontmatter"] = frontmatter }
        return dict
    }
}

public struct WorkspaceCatalog: Sendable, Equatable {
    public let workspacePath: String
    public let configPath: String?
    public let sandboxFolderName: String
    public let commonFolderName: String
    public let designCodePath: String?
    public let defaultBaseBranch: String
    public let isGitRepo: Bool
    public let gitBranch: String?
    public let gitBranchDescription: String?
    public let commonFiles: [WorkspaceCatalogFile]
    public let commonSandboxFiles: [WorkspaceCatalogFile]
    public let rootFiles: [WorkspaceCatalogFile]
    public let modules: [WorkspaceCatalogModule]
    public let linkedRepos: [LinkedRepoInfo]

    public func toDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "workspacePath": workspacePath,
            "sandboxFolderName": sandboxFolderName,
            "commonFolderName": commonFolderName,
            "defaultBaseBranch": defaultBaseBranch,
            "isGitRepo": isGitRepo,
            "commonFiles": commonFiles.map { $0.toDictionary() },
            "commonSandboxFiles": commonSandboxFiles.map { $0.toDictionary() },
            "rootFiles": rootFiles.map { $0.toDictionary() },
            "modules": modules.map { $0.toDictionary() },
            "linkedRepos": linkedRepos.map { $0.toDictionary() }
        ]
        if let configPath { dict["configPath"] = configPath }
        if let designCodePath { dict["designCodePath"] = designCodePath }
        if let gitBranch { dict["gitBranch"] = gitBranch }
        if let gitBranchDescription { dict["gitBranchDescription"] = gitBranchDescription }
        return dict
    }
}

public enum WorkspaceTopology {
    public static func role(
        for url: URL,
        workspaceURL: URL,
        config: TopographLintConfig
    ) -> WorkspaceRole {
        let wsCanon = WorkspaceScanner.canonicalPath(for: workspaceURL)
        let fileCanon = WorkspaceScanner.canonicalPath(for: url)
        let prefix = wsCanon.hasSuffix("/") ? wsCanon : wsCanon + "/"
        guard fileCanon.hasPrefix(prefix) else { return .root }
        let rel = String(fileCanon.dropFirst(prefix.count))
        return role(forRelativePath: rel, config: config)
    }

    public static func role(
        forRelativePath relPath: String,
        config: TopographLintConfig
    ) -> WorkspaceRole {
        let parts = relPath.split(separator: "/").map(String.init)
        guard let top = parts.first else { return .root }
        if top == config.commonFolderName {
            return .common
        }
        if top == config.sandboxFolderName {
            return .commonSandbox
        }
        if parts.count >= 2 {
            return .module(name: top)
        }
        return .root
    }

    public static func catalog(
        workspaceURL: URL,
        config overrideConfig: TopographLintConfig? = nil,
        moduleFilter: String? = nil,
        includeGit: Bool = true
    ) -> WorkspaceCatalog {
        let wsRoot = workspaceURL.standardizedFileURL
        let loaded = TopographLintConfig.load(workspaceURL: wsRoot)
        let config = overrideConfig ?? loaded.config
        let scan = WorkspaceScanner.scan(rootURL: wsRoot)
        let files = WorkspaceLintEngine.collectFiles(from: scan.rootNode, ignoredPaths: config.ignoredPaths)
        let ignoredSet = Set(config.ignoredPaths)

        let gitSnapshot = includeGit ? GitService.inspectRepository(workspaceURL: wsRoot, maxCommits: 20) : .notAGitRepo
        let wsCanon = WorkspaceScanner.canonicalPath(for: wsRoot)
        let wsPrefix = wsCanon.hasSuffix("/") ? wsCanon : wsCanon + "/"

        var commonFiles: [WorkspaceCatalogFile] = []
        var commonSandboxFiles: [WorkspaceCatalogFile] = []
        var rootFiles: [WorkspaceCatalogFile] = []
        var moduleFilesMap: [String: [WorkspaceCatalogFile]] = [:]
        var moduleReadmeMap: [String: (path: String, frontmatter: [String: String])] = [:]
        var knownModules = Set<String>()

        for child in scan.rootNode.children where child.isDirectory {
            let name = child.name
            if ignoredSet.contains(name) || name == config.commonFolderName || name == config.sandboxFolderName || name.hasPrefix(".") {
                continue
            }
            if let moduleFilter, !moduleFilter.isEmpty, name != moduleFilter { continue }
            knownModules.insert(name)
        }

        for fileURL in files {
            let canon = WorkspaceScanner.canonicalPath(for: fileURL)
            guard canon.hasPrefix(wsPrefix) else { continue }
            let rel = String(canon.dropFirst(wsPrefix.count))
            let parts = rel.split(separator: "/").map(String.init)
            if parts.contains(where: { ignoredSet.contains($0) }) { continue }
            if config.ignoredPaths.contains(where: { pattern in
                let norm = pattern.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                return norm.contains("/") && (rel == norm || rel.hasPrefix(norm + "/"))
            }) { continue }

            let role = role(forRelativePath: rel, config: config)
            if let moduleFilter, !moduleFilter.isEmpty {
                if role.moduleName != moduleFilter { continue }
            }

            let lastCommit = gitSnapshot.fileLastCommitByCanonicalPath[canon]
            let kind = BPMNSupport.detectMode(for: fileURL, content: "").rawValue

            let item = WorkspaceCatalogFile(
                relativePath: rel,
                name: fileURL.lastPathComponent,
                kind: kind,
                role: role.label,
                latestCommitHash: lastCommit?.hash,
                latestCommitShortHash: lastCommit?.shortHash,
                latestCommitDate: lastCommit?.isoDate,
                latestCommitSubject: lastCommit?.subject
            )

            switch role {
            case .common:
                commonFiles.append(item)
            case .commonSandbox:
                commonSandboxFiles.append(item)
            case .root:
                rootFiles.append(item)
            case .module(let mod):
                knownModules.insert(mod)
                moduleFilesMap[mod, default: []].append(item)
                if parts.count == 2 && fileURL.lastPathComponent.lowercased() == "readme.md" {
                    if let content = try? String(contentsOf: fileURL, encoding: .utf8) {
                        let parsed = MarkdownFrontmatterParser.parse(content)
                        moduleReadmeMap[mod] = (rel, parsed.dictionary)
                    }
                }
            }
        }

        let modules = knownModules.sorted().map { mod in
            let readmeInfo = moduleReadmeMap[mod]
            return WorkspaceCatalogModule(
                name: mod,
                readmePath: readmeInfo?.path,
                frontmatter: readmeInfo?.frontmatter ?? [:],
                files: (moduleFilesMap[mod] ?? []).sorted { $0.relativePath < $1.relativePath }
            )
        }

        let linkedRepos = LinkedRepoResolver.resolveRepos(workspaceURL: wsRoot, config: config, inspectGit: includeGit)
        let branchDesc = gitSnapshot.isGitRepo ? gitSnapshot.currentBranchDescription : nil

        return WorkspaceCatalog(
            workspacePath: wsRoot.path,
            configPath: loaded.configFileURL?.path,
            sandboxFolderName: config.sandboxFolderName,
            commonFolderName: config.commonFolderName,
            designCodePath: config.designCodePath,
            defaultBaseBranch: config.defaultBaseBranch,
            isGitRepo: gitSnapshot.isGitRepo,
            gitBranch: gitSnapshot.isGitRepo ? gitSnapshot.branchName : nil,
            gitBranchDescription: branchDesc,
            commonFiles: commonFiles.sorted { $0.relativePath < $1.relativePath },
            commonSandboxFiles: commonSandboxFiles.sorted { $0.relativePath < $1.relativePath },
            rootFiles: rootFiles.sorted { $0.relativePath < $1.relativePath },
            modules: modules,
            linkedRepos: linkedRepos
        )
    }

    /// Resolves a matching design-code template file from the configured `designCodePath`.
    public static func resolveDesignCodeTemplate(
        forPlantUMLSource source: String,
        workspaceURL: URL?,
        config: TopographLintConfig
    ) -> URL? {
        guard let ws = workspaceURL, let relDir = config.designCodePath, !relDir.isEmpty else {
            return nil
        }
        let dirURL = ws.appendingPathComponent(relDir, isDirectory: true).standardizedFileURL
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: dirURL.path, isDirectory: &isDir), isDir.boolValue else {
            return nil
        }

        let lower = source.lowercased()
        let candidates: [String]
        if lower.contains("entity ") || lower.contains("||--") || lower.contains("}|--") {
            candidates = ["er-diagram.puml", "er.puml", "database.puml"]
        } else if lower.contains("state ") {
            candidates = ["state.puml", "sequence.puml"]
        } else if lower.contains("component ") || lower.contains("container(") || lower.contains("system(") {
            candidates = ["component.puml", "c4.puml", "er-diagram.puml"]
        } else if lower.contains("class ") {
            candidates = ["class.puml", "er-diagram.puml"]
        } else {
            candidates = ["sequence.puml", "activity.puml"]
        }

        for name in candidates {
            let candidate = dirURL.appendingPathComponent(name)
            if fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }
}

/// Persists pinned/starred workspace file and folder paths per workspace folder and Git branch.
public enum PinnedFilesStore {
    public static let defaultsKey = "Topograph.pinnedFilesByWorkspace"

    private static func storageKey(for workspaceURL: URL, branchName: String?) -> String {
        let wsKey = WorkspaceScanner.canonicalPath(for: workspaceURL)
        let trimmed = branchName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? wsKey : "\(wsKey)::\(trimmed)"
    }

    public static func loadPinnedPaths(
        for workspaceURL: URL,
        branchName: String? = nil,
        userDefaults: UserDefaults = .standard
    ) -> [String] {
        let key = storageKey(for: workspaceURL, branchName: branchName)
        guard let map = userDefaults.dictionary(forKey: defaultsKey) as? [String: [String]],
              let list = map[key] else {
            return []
        }
        return list.filter { FileManager.default.fileExists(atPath: $0) }
    }

    public static func savePinnedPaths(
        _ paths: [String],
        for workspaceURL: URL,
        branchName: String? = nil,
        userDefaults: UserDefaults = .standard
    ) {
        let key = storageKey(for: workspaceURL, branchName: branchName)
        var map = (userDefaults.dictionary(forKey: defaultsKey) as? [String: [String]]) ?? [:]
        map[key] = paths
        userDefaults.set(map, forKey: defaultsKey)
    }

    @discardableResult
    public static func togglePin(
        canonicalPath: String,
        for workspaceURL: URL,
        branchName: String? = nil,
        userDefaults: UserDefaults = .standard
    ) -> [String] {
        var list = loadPinnedPaths(for: workspaceURL, branchName: branchName, userDefaults: userDefaults)
        if let idx = list.firstIndex(of: canonicalPath) {
            list.remove(at: idx)
        } else {
            list.insert(canonicalPath, at: 0)
        }
        savePinnedPaths(list, for: workspaceURL, branchName: branchName, userDefaults: userDefaults)
        return list
    }
}

