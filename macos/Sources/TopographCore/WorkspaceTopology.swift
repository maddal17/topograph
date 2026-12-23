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
    case rootSandbox
    case moduleCanonical(module: String)
    case moduleSandbox(module: String)

    public var isSandbox: Bool {
        switch self {
        case .rootSandbox, .moduleSandbox: return true
        default: return false
        }
    }

    public var moduleName: String? {
        switch self {
        case .moduleCanonical(let m), .moduleSandbox(let m): return m
        default: return nil
        }
    }

    public var label: String {
        switch self {
        case .root: return "root"
        case .common: return "common"
        case .rootSandbox: return "sandbox"
        case .moduleCanonical: return "module"
        case .moduleSandbox: return "sandbox"
        }
    }
}

public struct WorkspaceCounterpart: Sendable, Equatable {
    public let url: URL
    public let relativePath: String
    public let exists: Bool
    public let isSandboxToCanonical: Bool

    public init(url: URL, relativePath: String, exists: Bool, isSandboxToCanonical: Bool) {
        self.url = url
        self.relativePath = relativePath
        self.exists = exists
        self.isSandboxToCanonical = isSandboxToCanonical
    }
}

public struct WorkspaceCatalogFile: Sendable, Equatable {
    public let relativePath: String
    public let name: String
    public let kind: String
    public let role: String
    public let counterpartPath: String?
    public let counterpartExists: Bool
    public let latestCommitHash: String?
    public let latestCommitShortHash: String?
    public let latestCommitDate: String?
    public let latestCommitSubject: String?
    public let isPromotedAhead: Bool

    public func toDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "path": relativePath,
            "name": name,
            "kind": kind,
            "role": role,
            "isPromotedAhead": isPromotedAhead
        ]
        if let counterpartPath {
            dict["counterpartPath"] = counterpartPath
            dict["counterpartExists"] = counterpartExists
        }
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
    public let canonicalFiles: [WorkspaceCatalogFile]
    public let sandboxFiles: [WorkspaceCatalogFile]

    public func toDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "name": name,
            "canonicalCount": canonicalFiles.count,
            "sandboxCount": sandboxFiles.count,
            "canonicalFiles": canonicalFiles.map { $0.toDictionary() },
            "sandboxFiles": sandboxFiles.map { $0.toDictionary() }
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
    public let isGitRepo: Bool
    public let gitBranch: String?
    public let commonFiles: [WorkspaceCatalogFile]
    public let rootSandboxFiles: [WorkspaceCatalogFile]
    public let rootFiles: [WorkspaceCatalogFile]
    public let modules: [WorkspaceCatalogModule]

    public func toDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "workspacePath": workspacePath,
            "sandboxFolderName": sandboxFolderName,
            "commonFolderName": commonFolderName,
            "isGitRepo": isGitRepo,
            "commonFiles": commonFiles.map { $0.toDictionary() },
            "rootSandboxFiles": rootSandboxFiles.map { $0.toDictionary() },
            "rootFiles": rootFiles.map { $0.toDictionary() },
            "modules": modules.map { $0.toDictionary() }
        ]
        if let configPath { dict["configPath"] = configPath }
        if let designCodePath { dict["designCodePath"] = designCodePath }
        if let gitBranch { dict["gitBranch"] = gitBranch }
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
        guard parts.count >= 2 else {
            if let first = parts.first {
                if first == config.commonFolderName { return .common }
                if first == config.sandboxFolderName { return .rootSandbox }
            }
            return .root
        }
        let top = parts[0]
        if top == config.commonFolderName {
            return .common
        }
        if top == config.sandboxFolderName {
            return .rootSandbox
        }
        if parts.count >= 2 && parts[1] == config.sandboxFolderName {
            return .moduleSandbox(module: top)
        }
        return .moduleCanonical(module: top)
    }

    /// Maps `<module>/<sandbox>/<rel>` ↔ `<module>/<rel>` so sandbox drafts pair automatically with their baseline.
    public static func counterpartURL(
        for url: URL,
        workspaceURL: URL,
        config: TopographLintConfig
    ) -> WorkspaceCounterpart? {
        let wsRoot = workspaceURL.standardizedFileURL
        let wsCanon = WorkspaceScanner.canonicalPath(for: wsRoot)
        let fileCanon = WorkspaceScanner.canonicalPath(for: url)
        let prefix = wsCanon.hasSuffix("/") ? wsCanon : wsCanon + "/"
        guard fileCanon.hasPrefix(prefix) else { return nil }
        let rel = String(fileCanon.dropFirst(prefix.count))
        let parts = rel.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return nil }

        let top = parts[0]
        if top == config.commonFolderName || top == config.sandboxFolderName {
            return nil
        }

        let fm = FileManager.default
        if parts.count >= 3 && parts[1] == config.sandboxFolderName {
            let targetRel = ([top] + Array(parts.dropFirst(2))).joined(separator: "/")
            let targetURL = wsRoot.appendingPathComponent(targetRel).standardizedFileURL
            return WorkspaceCounterpart(
                url: targetURL,
                relativePath: targetRel,
                exists: fm.fileExists(atPath: targetURL.path),
                isSandboxToCanonical: true
            )
        } else {
            let targetRel = ([top, config.sandboxFolderName] + Array(parts.dropFirst(1))).joined(separator: "/")
            let targetURL = wsRoot.appendingPathComponent(targetRel).standardizedFileURL
            return WorkspaceCounterpart(
                url: targetURL,
                relativePath: targetRel,
                exists: fm.fileExists(atPath: targetURL.path),
                isSandboxToCanonical: false
            )
        }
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
        var rootSandboxFiles: [WorkspaceCatalogFile] = []
        var rootFiles: [WorkspaceCatalogFile] = []
        var moduleCanonicalMap: [String: [WorkspaceCatalogFile]] = [:]
        var moduleSandboxMap: [String: [WorkspaceCatalogFile]] = [:]
        var moduleReadmeMap: [String: (path: String, frontmatter: [String: String])] = [:]
        var knownModules = Set<String>()

        // Capture empty module directories too (e.g. credits/, payment-orders/)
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

            let counterpart = counterpartURL(for: fileURL, workspaceURL: wsRoot, config: config)
            let lastCommit = gitSnapshot.fileLastCommitByCanonicalPath[canon]
            let kind = BPMNSupport.detectMode(for: fileURL, content: "").rawValue

            let item = WorkspaceCatalogFile(
                relativePath: rel,
                name: fileURL.lastPathComponent,
                kind: kind,
                role: role.label,
                counterpartPath: counterpart?.exists == true || role.isSandbox ? counterpart?.relativePath : nil,
                counterpartExists: counterpart?.exists ?? false,
                latestCommitHash: lastCommit?.hash,
                latestCommitShortHash: lastCommit?.shortHash,
                latestCommitDate: lastCommit?.isoDate,
                latestCommitSubject: lastCommit?.subject,
                isPromotedAhead: lastCommit?.isPromoteCommit ?? false
            )

            switch role {
            case .common:
                commonFiles.append(item)
            case .rootSandbox:
                rootSandboxFiles.append(item)
            case .root:
                rootFiles.append(item)
            case .moduleCanonical(let mod):
                knownModules.insert(mod)
                moduleCanonicalMap[mod, default: []].append(item)
                if parts.count == 2 && fileURL.lastPathComponent.lowercased() == "readme.md" {
                    if let content = try? String(contentsOf: fileURL, encoding: .utf8) {
                        let parsed = MarkdownFrontmatterParser.parse(content)
                        moduleReadmeMap[mod] = (rel, parsed.dictionary)
                    }
                }
            case .moduleSandbox(let mod):
                knownModules.insert(mod)
                moduleSandboxMap[mod, default: []].append(item)
            }
        }

        let modules = knownModules.sorted().map { mod in
            let readmeInfo = moduleReadmeMap[mod]
            return WorkspaceCatalogModule(
                name: mod,
                readmePath: readmeInfo?.path,
                frontmatter: readmeInfo?.frontmatter ?? [:],
                canonicalFiles: (moduleCanonicalMap[mod] ?? []).sorted { $0.relativePath < $1.relativePath },
                sandboxFiles: (moduleSandboxMap[mod] ?? []).sorted { $0.relativePath < $1.relativePath }
            )
        }

        return WorkspaceCatalog(
            workspacePath: wsRoot.path,
            configPath: loaded.configFileURL?.path,
            sandboxFolderName: config.sandboxFolderName,
            commonFolderName: config.commonFolderName,
            designCodePath: config.designCodePath,
            isGitRepo: gitSnapshot.isGitRepo,
            gitBranch: gitSnapshot.isGitRepo ? gitSnapshot.branchName : nil,
            commonFiles: commonFiles.sorted { $0.relativePath < $1.relativePath },
            rootSandboxFiles: rootSandboxFiles.sorted { $0.relativePath < $1.relativePath },
            rootFiles: rootFiles.sorted { $0.relativePath < $1.relativePath },
            modules: modules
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

/// Persists pinned/starred workspace file paths per workspace folder.
public enum PinnedFilesStore {
    public static let defaultsKey = "Topograph.pinnedFilesByWorkspace"

    public static func loadPinnedPaths(for workspaceURL: URL, userDefaults: UserDefaults = .standard) -> [String] {
        let wsKey = WorkspaceScanner.canonicalPath(for: workspaceURL)
        guard let map = userDefaults.dictionary(forKey: defaultsKey) as? [String: [String]],
              let list = map[wsKey] else {
            return []
        }
        return list.filter { FileManager.default.fileExists(atPath: $0) }
    }

    public static func savePinnedPaths(_ paths: [String], for workspaceURL: URL, userDefaults: UserDefaults = .standard) {
        let wsKey = WorkspaceScanner.canonicalPath(for: workspaceURL)
        var map = (userDefaults.dictionary(forKey: defaultsKey) as? [String: [String]]) ?? [:]
        map[wsKey] = paths
        userDefaults.set(map, forKey: defaultsKey)
    }

    @discardableResult
    public static func togglePin(canonicalPath: String, for workspaceURL: URL, userDefaults: UserDefaults = .standard) -> [String] {
        var list = loadPinnedPaths(for: workspaceURL, userDefaults: userDefaults)
        if let idx = list.firstIndex(of: canonicalPath) {
            list.remove(at: idx)
        } else {
            list.insert(canonicalPath, at: 0)
        }
        savePinnedPaths(list, for: workspaceURL, userDefaults: userDefaults)
        return list
    }
}

