import Foundation

public struct WorkspaceSearchOptions: Sendable, Equatable {
    public var query: String
    public var isCaseSensitive: Bool
    public var isWholeWord: Bool
    public var isRegex: Bool
    public var fileTypeFilter: WorkspaceFileTypeFilter
    public var maxMatchesPerFile: Int
    public var maxTotalMatches: Int
    public var maxFileSizeBytes: Int

    public init(
        query: String,
        isCaseSensitive: Bool = false,
        isWholeWord: Bool = false,
        isRegex: Bool = false,
        fileTypeFilter: WorkspaceFileTypeFilter = .all,
        maxMatchesPerFile: Int = 100,
        maxTotalMatches: Int = 1000,
        maxFileSizeBytes: Int = 2_000_000
    ) {
        self.query = query
        self.isCaseSensitive = isCaseSensitive
        self.isWholeWord = isWholeWord
        self.isRegex = isRegex
        self.fileTypeFilter = fileTypeFilter
        self.maxMatchesPerFile = maxMatchesPerFile
        self.maxTotalMatches = maxTotalMatches
        self.maxFileSizeBytes = maxFileSizeBytes
    }
}

public struct WorkspaceSearchMatch: Identifiable, Sendable, Equatable {
    public let id: String
    public let lineNumber: Int
    public let column: Int
    public let lineText: String
    public let matchStartUTF16: Int
    public let matchLengthUTF16: Int

    public init(
        id: String,
        lineNumber: Int,
        column: Int,
        lineText: String,
        matchStartUTF16: Int,
        matchLengthUTF16: Int
    ) {
        self.id = id
        self.lineNumber = lineNumber
        self.column = column
        self.lineText = lineText
        self.matchStartUTF16 = matchStartUTF16
        self.matchLengthUTF16 = matchLengthUTF16
    }
}

public struct WorkspaceSearchFileResult: Identifiable, Sendable, Equatable {
    public let id: String
    public let node: FileTreeNode
    public let relativePath: String
    public let matches: [WorkspaceSearchMatch]
    public let isTruncated: Bool

    public init(
        id: String,
        node: FileTreeNode,
        relativePath: String,
        matches: [WorkspaceSearchMatch],
        isTruncated: Bool
    ) {
        self.id = id
        self.node = node
        self.relativePath = relativePath
        self.matches = matches
        self.isTruncated = isTruncated
    }
}

public struct WorkspaceSearchResult: Sendable, Equatable {
    public let files: [WorkspaceSearchFileResult]
    public let totalMatchCount: Int
    public let searchedFileCount: Int
    public let isTruncated: Bool
    public let regexError: String?
    public let durationMs: Int

    public init(
        files: [WorkspaceSearchFileResult],
        totalMatchCount: Int,
        searchedFileCount: Int,
        isTruncated: Bool,
        regexError: String? = nil,
        durationMs: Int = 0
    ) {
        self.files = files
        self.totalMatchCount = totalMatchCount
        self.searchedFileCount = searchedFileCount
        self.isTruncated = isTruncated
        self.regexError = regexError
        self.durationMs = durationMs
    }

    public static let empty = WorkspaceSearchResult(
        files: [],
        totalMatchCount: 0,
        searchedFileCount: 0,
        isTruncated: false,
        regexError: nil,
        durationMs: 0
    )
}

public enum WorkspaceSearchEngine {
    public static func search(
        root: FileTreeNode,
        options: WorkspaceSearchOptions,
        unsavedContentsByCanonicalPath: [String: String] = [:]
    ) -> WorkspaceSearchResult {
        let start = DispatchTime.now()
        let rawQuery = options.query
        if rawQuery.isEmpty {
            return .empty
        }

        let patternBase = options.isRegex
            ? rawQuery
            : NSRegularExpression.escapedPattern(for: rawQuery)
        let pattern = options.isWholeWord ? "\\b(?:\(patternBase))\\b" : patternBase
        let regexOptions: NSRegularExpression.Options = options.isCaseSensitive ? [] : [.caseInsensitive]

        let regex: NSRegularExpression
        do {
            regex = try NSRegularExpression(pattern: pattern, options: regexOptions)
        } catch {
            let elapsed = Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
            return WorkspaceSearchResult(
                files: [],
                totalMatchCount: 0,
                searchedFileCount: 0,
                isTruncated: false,
                regexError: error.localizedDescription,
                durationMs: elapsed
            )
        }

        var fileResults: [WorkspaceSearchFileResult] = []
        var totalMatches = 0
        var searchedFiles = 0
        var globalTruncated = false

        var candidates: [(node: FileTreeNode, relativePath: String)] = []
        collectCandidates(
            children: root.children,
            prefix: "",
            filter: options.fileTypeFilter,
            into: &candidates
        )

        for candidate in candidates {
            if totalMatches >= options.maxTotalMatches {
                globalTruncated = true
                break
            }

            let content: String
            if let unsaved = unsavedContentsByCanonicalPath[candidate.node.id] {
                content = unsaved
            } else {
                guard let loaded = readUTF8Text(at: candidate.node.url, maxBytes: options.maxFileSizeBytes) else {
                    continue
                }
                content = loaded
            }

            searchedFiles += 1
            let remainingBudget = options.maxTotalMatches - totalMatches
            let fileBudget = min(options.maxMatchesPerFile, remainingBudget)
            let (matches, fileTruncated) = findMatches(
                in: content,
                fileID: candidate.node.id,
                regex: regex,
                maxMatches: fileBudget
            )

            if !matches.isEmpty {
                fileResults.append(
                    WorkspaceSearchFileResult(
                        id: candidate.node.id,
                        node: candidate.node,
                        relativePath: candidate.relativePath,
                        matches: matches,
                        isTruncated: fileTruncated
                    )
                )
                totalMatches += matches.count
                if fileTruncated && totalMatches >= options.maxTotalMatches {
                    globalTruncated = true
                }
            }
        }

        let elapsed = Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
        return WorkspaceSearchResult(
            files: fileResults,
            totalMatchCount: totalMatches,
            searchedFileCount: searchedFiles,
            isTruncated: globalTruncated,
            regexError: nil,
            durationMs: elapsed
        )
    }

    private static func collectCandidates(
        children: [FileTreeNode],
        prefix: String,
        filter: WorkspaceFileTypeFilter,
        into out: inout [(node: FileTreeNode, relativePath: String)]
    ) {
        for child in children {
            let rel = prefix.isEmpty ? child.name : "\(prefix)/\(child.name)"
            if child.isDirectory {
                collectCandidates(children: child.children, prefix: rel, filter: filter, into: &out)
            } else if child.isEditableText && filter.matches(child) {
                out.append((child, rel))
            }
        }
    }

    private static func readUTF8Text(at url: URL, maxBytes: Int) -> String? {
        if let vals = try? url.resourceValues(forKeys: [.fileSizeKey]),
           let size = vals.fileSize,
           size > maxBytes {
            return nil
        }
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              data.count <= maxBytes else {
            return nil
        }
        // Skip binary files containing NUL byte in prefix
        let probeCount = min(data.count, 1024)
        if probeCount > 0 && data.prefix(probeCount).contains(0) {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private static func findMatches(
        in content: String,
        fileID: String,
        regex: NSRegularExpression,
        maxMatches: Int
    ) -> (matches: [WorkspaceSearchMatch], isTruncated: Bool) {
        guard maxMatches > 0 else { return ([], true) }
        let normalized = content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var results: [WorkspaceSearchMatch] = []
        var truncated = false

        for (zeroBasedLine, rawLine) in lines.enumerated() {
            let nsLine = rawLine as NSString
            let fullLen = nsLine.length
            guard fullLen > 0 else { continue }

            let hits = regex.matches(in: rawLine, options: [], range: NSRange(location: 0, length: fullLen))
            guard !hits.isEmpty else { continue }

            for hit in hits {
                if results.count >= maxMatches {
                    truncated = true
                    return (results, truncated)
                }
                let r = hit.range
                guard r.location != NSNotFound, r.length > 0 else { continue }

                let lineNumber = zeroBasedLine + 1
                let column = r.location + 1
                let snippet = buildSnippet(nsLine: nsLine, matchRange: r, maxLength: 240)
                let matchID = "\(fileID):\(lineNumber):\(column):\(results.count)"
                results.append(
                    WorkspaceSearchMatch(
                        id: matchID,
                        lineNumber: lineNumber,
                        column: column,
                        lineText: snippet.text,
                        matchStartUTF16: snippet.matchStart,
                        matchLengthUTF16: snippet.matchLength
                    )
                )
            }
        }

        return (results, truncated)
    }

    private static func buildSnippet(
        nsLine: NSString,
        matchRange: NSRange,
        maxLength: Int
    ) -> (text: String, matchStart: Int, matchLength: Int) {
        let totalLen = nsLine.length
        // Trim leading whitespace while keeping UTF-16 offset accurate
        var lead = 0
        while lead < totalLen && lead < matchRange.location {
            let ch = nsLine.character(at: lead)
            if ch == 32 || ch == 9 {
                lead += 1
            } else {
                break
            }
        }
        var tail = totalLen
        let matchEnd = NSMaxRange(matchRange)
        while tail > matchEnd {
            let ch = nsLine.character(at: tail - 1)
            if ch == 32 || ch == 9 {
                tail -= 1
            } else {
                break
            }
        }

        let trimmedLen = max(0, tail - lead)
        let relStart = max(0, matchRange.location - lead)
        let relLength = min(matchRange.length, max(0, trimmedLen - relStart))

        if trimmedLen <= maxLength {
            let text = nsLine.substring(with: NSRange(location: lead, length: trimmedLen))
            return (text, relStart, relLength)
        }

        // Window around the match when line is very long
        let prefixKeep = min(48, relStart)
        let windowStartInTrimmed = max(0, relStart - prefixKeep)
        let hasLeadingEllipsis = windowStartInTrimmed > 0
        let budget = max(16, maxLength - (hasLeadingEllipsis ? 1 : 0))
        let rawWindowEnd = min(trimmedLen, windowStartInTrimmed + budget)
        let hasTrailingEllipsis = rawWindowEnd < trimmedLen
        let actualEnd = hasTrailingEllipsis ? max(windowStartInTrimmed + 1, rawWindowEnd - 1) : rawWindowEnd

        let absStart = lead + windowStartInTrimmed
        let absLength = max(0, min(totalLen - absStart, actualEnd - windowStartInTrimmed))
        let body = nsLine.substring(with: NSRange(location: absStart, length: absLength))

        let outText = (hasLeadingEllipsis ? "…" : "") + body + (hasTrailingEllipsis ? "…" : "")
        let outLen = (outText as NSString).length
        let outMatchStart = min(
            max(0, (matchRange.location - absStart) + (hasLeadingEllipsis ? 1 : 0)),
            outLen
        )
        let outMatchLen = min(matchRange.length, max(0, outLen - outMatchStart))
        return (outText, outMatchStart, outMatchLen)
    }
}
