import Foundation

/// Categorizes files and directories inside an opened PlantUML Studio workspace folder.
public enum WorkspaceFileKind: String, Sendable, Equatable {
    case directory
    case plantUML
    case textDocument
    case other
}

/// Immutable tree node representing a file or directory within an opened workspace folder.
public struct FileTreeNode: Identifiable, Sendable, Equatable {
    public let id: String
    public let url: URL
    public let name: String
    public let kind: WorkspaceFileKind
    public let children: [FileTreeNode]
    public let plantUMLDescendantCount: Int

    public init(
        id: String,
        url: URL,
        name: String,
        kind: WorkspaceFileKind,
        children: [FileTreeNode] = [],
        plantUMLDescendantCount: Int = 0
    ) {
        self.id = id
        self.url = url
        self.name = name
        self.kind = kind
        self.children = children
        self.plantUMLDescendantCount = plantUMLDescendantCount
    }

    public var isDirectory: Bool { kind == .directory }
    public var isPlantUMLFile: Bool { kind == .plantUML }
    public var isEditableText: Bool { kind == .plantUML || kind == .textDocument }
}

/// Aggregated result of scanning a workspace root folder.
public struct WorkspaceScanResult: Sendable, Equatable {
    public let rootNode: FileTreeNode
    public let totalFiles: Int
    public let plantUMLFiles: Int
    public let isTruncated: Bool

    public init(rootNode: FileTreeNode, totalFiles: Int, plantUMLFiles: Int, isTruncated: Bool) {
        self.rootNode = rootNode
        self.totalFiles = totalFiles
        self.plantUMLFiles = plantUMLFiles
        self.isTruncated = isTruncated
    }
}

/// Flattened, display-ready row entry produced from a `FileTreeNode` hierarchy.
public struct FlatTreeEntry: Identifiable, Sendable, Equatable {
    public let id: String
    public let node: FileTreeNode
    public let depth: Int
    public let isExpanded: Bool

    public init(node: FileTreeNode, depth: Int, isExpanded: Bool) {
        self.id = node.id
        self.node = node
        self.depth = depth
        self.isExpanded = isExpanded
    }
}

/// In-memory buffer tracking unsaved edits and disk baseline for an opened workspace file.
public struct UnsavedFileBuffer: Sendable, Equatable {
    public let canonicalPath: String
    public let url: URL
    public var content: String
    public var savedBaseline: String?

    public init(canonicalPath: String, url: URL, content: String, savedBaseline: String?) {
        self.canonicalPath = canonicalPath
        self.url = url
        self.content = content
        self.savedBaseline = savedBaseline
    }
}

/// Bounded recursive directory scanner and virtual tree flattener for workspace navigation.
public enum WorkspaceScanner {
    public static let plantUMLExtensions: Set<String> = ["puml", "plantuml", "iuml", "wsd", "pu"]
    public static let textDocumentExtensions: Set<String> = ["md", "markdown", "txt", "adoc", "rst", "json", "yaml", "yml", "xml", "csv"]
    private static let ignoredDirectories: Set<String> = [
        ".git", ".svn", ".hg", ".build", ".swiftpm",
        "node_modules", "deriveddata", "pods", "carthage",
        "build", "target", "venv", ".venv", "__pycache__"
    ]

    /// Returns the canonical standardized path for consistent node identity comparisons.
    public static func canonicalPath(for url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// Classifies a filesystem URL into a workspace file kind.
    public static func classifyFile(url: URL, isDirectory: Bool) -> WorkspaceFileKind {
        if isDirectory {
            return .directory
        }
        let ext = url.pathExtension.lowercased()
        if plantUMLExtensions.contains(ext) {
            return .plantUML
        }
        if textDocumentExtensions.contains(ext) {
            return .textDocument
        }
        return .other
    }

    /// Scans `rootURL` recursively with symlink, depth, and entry-count bounds.
    public static func scan(rootURL: URL, maxDepth: Int = 10, maxEntries: Int = 6000) -> WorkspaceScanResult {
        let standardizedRoot = rootURL.standardizedFileURL
        var state = ScanState(maxEntries: maxEntries)
        let rootBuild = scanDirectory(url: standardizedRoot, depth: 0, maxDepth: maxDepth, state: &state)
        return WorkspaceScanResult(
            rootNode: rootBuild.node,
            totalFiles: state.totalFiles,
            plantUMLFiles: rootBuild.node.plantUMLDescendantCount,
            isTruncated: state.isTruncated
        )
    }

    /// Produces a flat list of visible rows applying PlantUML-only filtering, search matching, and expansion state.
    public static func flattenVisible(
        root: FileTreeNode,
        expandedPaths: Set<String>,
        searchQuery: String,
        plantUMLOnly: Bool
    ) -> [FlatTreeEntry] {
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        var entries: [FlatTreeEntry] = []

        if trimmedQuery.isEmpty {
            appendVisible(
                children: root.children,
                depth: 0,
                expandedPaths: expandedPaths,
                plantUMLOnly: plantUMLOnly,
                into: &entries
            )
        } else {
            appendFiltered(
                children: root.children,
                depth: 0,
                query: trimmedQuery,
                plantUMLOnly: plantUMLOnly,
                into: &entries
            )
        }
        return entries
    }

    /// Returns the first PlantUML diagram file found via depth-first traversal, if any.
    public static func firstPlantUMLFile(in node: FileTreeNode) -> FileTreeNode? {
        if node.isPlantUMLFile {
            return node
        }
        for child in node.children {
            if let match = firstPlantUMLFile(in: child) {
                return match
            }
        }
        return nil
    }

    /// Returns true if any descendant file in `node` matches a canonical path in `dirtyPaths`.
    public static func containsDescendant(in node: FileTreeNode, matchingCanonicalPaths dirtyPaths: Set<String>) -> Bool {
        guard !dirtyPaths.isEmpty else { return false }
        if !node.isDirectory {
            return dirtyPaths.contains(node.id)
        }
        for child in node.children {
            if containsDescendant(in: child, matchingCanonicalPaths: dirtyPaths) {
                return true
            }
        }
        return false
    }

    // MARK: - Private Scanning & Flattening Helpers

    private struct ScanState {
        let maxEntries: Int
        var visitedEntries: Int = 0
        var totalFiles: Int = 0
        var isTruncated: Bool = false
    }

    private struct DirectoryBuild {
        let node: FileTreeNode
    }

    private static func scanDirectory(
        url: URL,
        depth: Int,
        maxDepth: Int,
        state: inout ScanState
    ) -> DirectoryBuild {
        let canonical = canonicalPath(for: url)
        let name = url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent

        guard depth < maxDepth else {
            state.isTruncated = true
            return DirectoryBuild(node: FileTreeNode(id: canonical, url: url, name: name, kind: .directory))
        }

        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isHiddenKey]
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        )) ?? []

        var builtChildren: [FileTreeNode] = []
        var pumlCount = 0

        for childURL in contents {
            if state.visitedEntries >= state.maxEntries {
                state.isTruncated = true
                break
            }

            let childName = childURL.lastPathComponent
            if childName.hasPrefix(".") {
                continue
            }

            let values = try? childURL.resourceValues(forKeys: Set(keys))
            if values?.isHidden == true {
                continue
            }

            let isDirectory = values?.isDirectory ?? false
            let isSymlink = values?.isSymbolicLink ?? false

            if isDirectory && ignoredDirectories.contains(childName.lowercased()) {
                continue
            }

            // Skip symlinked directories to avoid directory cycles.
            if isDirectory && isSymlink {
                continue
            }

            state.visitedEntries += 1

            if isDirectory {
                let sub = scanDirectory(url: childURL, depth: depth + 1, maxDepth: maxDepth, state: &state)
                builtChildren.append(sub.node)
                pumlCount += sub.node.plantUMLDescendantCount
            } else {
                state.totalFiles += 1
                let kind = classifyFile(url: childURL, isDirectory: false)
                let leafCount = (kind == .plantUML) ? 1 : 0
                pumlCount += leafCount
                let node = FileTreeNode(
                    id: canonicalPath(for: childURL),
                    url: childURL.standardizedFileURL,
                    name: childName,
                    kind: kind,
                    children: [],
                    plantUMLDescendantCount: leafCount
                )
                builtChildren.append(node)
            }
        }

        builtChildren.sort { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory && !rhs.isDirectory
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }

        let dirNode = FileTreeNode(
            id: canonical,
            url: url,
            name: name,
            kind: .directory,
            children: builtChildren,
            plantUMLDescendantCount: pumlCount
        )
        return DirectoryBuild(node: dirNode)
    }

    private static func appendVisible(
        children: [FileTreeNode],
        depth: Int,
        expandedPaths: Set<String>,
        plantUMLOnly: Bool,
        into entries: inout [FlatTreeEntry]
    ) {
        for child in children {
            if plantUMLOnly {
                if child.isDirectory && child.plantUMLDescendantCount == 0 {
                    continue
                }
                if !child.isDirectory && !child.isPlantUMLFile {
                    continue
                }
            }

            let isExpanded = child.isDirectory && expandedPaths.contains(child.id)
            entries.append(FlatTreeEntry(node: child, depth: depth, isExpanded: isExpanded))

            if isExpanded {
                appendVisible(
                    children: child.children,
                    depth: depth + 1,
                    expandedPaths: expandedPaths,
                    plantUMLOnly: plantUMLOnly,
                    into: &entries
                )
            }
        }
    }

    @discardableResult
    private static func appendFiltered(
        children: [FileTreeNode],
        depth: Int,
        query: String,
        plantUMLOnly: Bool,
        into entries: inout [FlatTreeEntry]
    ) -> Bool {
        var anyAdded = false
        for child in children {
            if child.isDirectory {
                if plantUMLOnly && child.plantUMLDescendantCount == 0 {
                    continue
                }
                var nested: [FlatTreeEntry] = []
                let childMatched = appendFiltered(
                    children: child.children,
                    depth: depth + 1,
                    query: query,
                    plantUMLOnly: plantUMLOnly,
                    into: &nested
                )
                let dirNameMatched = child.name.localizedCaseInsensitiveContains(query)

                if dirNameMatched || childMatched {
                    // Auto-expand directories containing search hits so nested matches remain reachable.
                    entries.append(FlatTreeEntry(node: child, depth: depth, isExpanded: !nested.isEmpty))
                    if !nested.isEmpty {
                        entries.append(contentsOf: nested)
                    } else if dirNameMatched {
                        // Show direct matching-allowed children when only the directory name matched.
                        appendVisible(
                            children: child.children,
                            depth: depth + 1,
                            expandedPaths: [],
                            plantUMLOnly: plantUMLOnly,
                            into: &entries
                        )
                    }
                    anyAdded = true
                }
            } else {
                if plantUMLOnly && !child.isPlantUMLFile {
                    continue
                }
                if child.name.localizedCaseInsensitiveContains(query) {
                    entries.append(FlatTreeEntry(node: child, depth: depth, isExpanded: false))
                    anyAdded = true
                }
            }
        }
        return anyAdded
    }
}
