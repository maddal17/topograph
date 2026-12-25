import Foundation

/// Format detection and extension catalog for BPMN 2.0 XML documents.
public enum BPMNSupport {
    public static let bpmnExtensions: Set<String> = ["bpmn", "bpmn2"]

    /// Detects whether a document should open in PlantUML, BPMN 2.0, Whiteboard, SQL DDL/DBML, Markdown, or Swagger/OpenAPI mode.
    public static func detectMode(for url: URL?, content: String) -> DiagramDocumentMode {
        let ext = url?.pathExtension.lowercased() ?? ""
        if !ext.isEmpty {
            if bpmnExtensions.contains(ext) {
                return .bpmn
            }
            if MermaidSupport.extensions.contains(ext) {
                return .mermaid
            }
            if LikeC4Support.extensions.contains(ext) {
                return .likeC4
            }
            if WhiteboardSupport.extensions.contains(ext) {
                return .whiteboard
            }
            if SQLDDLSupport.extensions.contains(ext) {
                return .sqlDDL
            }
            if WorkspaceScanner.plantUMLExtensions.contains(ext) {
                return .plantUML
            }
            if WorkspaceScanner.markdownExtensions.contains(ext) {
                return .markdown
            }
            if let url, WorkspaceScanner.isSwaggerFilename(url) {
                return .swagger
            }
            if (ext == "json" || ext == "yaml" || ext == "yml") && SwaggerValidator.isSwaggerContent(content) {
                return .swagger
            }
            if JSONDataSupport.allExtensions.contains(ext) {
                return .jsonData
            }
            if ext == "log" && JSONDataSupport.isJSONLineLogContent(content) {
                return .jsonData
            }
        }

        if let name = url?.lastPathComponent.lowercased() {
            if name == ".eslintrc" || name == ".babelrc" || name == ".prettierrc" || name == ".env" || name.hasPrefix(".env.") {
                return .jsonData
            }
        }

        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .plantUML }

        if WhiteboardSupport.isWhiteboardContent(content) {
            return .whiteboard
        }

        if url == nil && SwaggerValidator.isSwaggerContent(content) {
            return .swagger
        }

        let sample = String(trimmed.prefix(2048)).lowercased()
        if sample.contains("http://www.omg.org/spec/bpmn/20100524/model")
            || sample.contains("<bpmn:definitions")
            || sample.contains("<bpmn2:definitions")
            || (sample.contains("<definitions") && sample.contains("bpmndi")) {
            return .bpmn
        }

        if SQLDDLSupport.isSQLDDLContent(content) {
            return .sqlDDL
        }

        if url == nil && MermaidSupport.isMermaidContent(content) {
            return .mermaid
        }

        if url == nil && LikeC4Support.isLikeC4Content(content) {
            return .likeC4
        }

        if url == nil && JSONDataSupport.isJSONOrAdjacentContent(content) {
            return .jsonData
        }

        return .plantUML
    }
}

/// Validates BPMN 2.0 XML well-formedness and root `<definitions>` structure with line numbers.
public enum BPMNXMLValidator {
    private final class Delegate: NSObject, XMLParserDelegate {
        var rootElementName: String?
        var rootLineNumber: Int = 1
        var parseError: Error?
        var parseErrorLine: Int = 1

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            if rootElementName == nil {
                rootElementName = qName ?? elementName
                rootLineNumber = max(1, parser.lineNumber)
            }
        }

        func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
            if self.parseError == nil {
                self.parseError = parseError
                self.parseErrorLine = max(1, parser.lineNumber)
            }
        }
    }

    public static func validate(_ xml: String) -> DiagramSyntaxError? {
        let trimmed = xml.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return DiagramSyntaxError(line: 1, message: "BPMN XML document is empty.")
        }
        guard let data = xml.data(using: .utf8) else {
            return DiagramSyntaxError(line: 1, message: "Document is not valid UTF-8 XML.")
        }

        let parser = XMLParser(data: data)
        let delegate = Delegate()
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false

        if !parser.parse() {
            let line = max(1, delegate.parseErrorLine)
            let rawMsg = delegate.parseError?.localizedDescription ?? "Malformed XML document."
            let cleaned = rawMsg
                .replacingOccurrences(of: "The operation couldn’t be completed. ", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return DiagramSyntaxError(line: line, message: cleaned.isEmpty ? "Malformed XML document." : cleaned)
        }

        guard let rootName = delegate.rootElementName else {
            return DiagramSyntaxError(line: 1, message: "No root XML element found.")
        }

        let localName: String
        if let colon = rootName.lastIndex(of: ":") {
            localName = String(rootName[rootName.index(after: colon)...])
        } else {
            localName = rootName
        }

        if localName.lowercased() != "definitions" {
            return DiagramSyntaxError(
                line: delegate.rootLineNumber,
                message: "Root element must be BPMN <definitions> (found <\(rootName)>)."
            )
        }

        return nil
    }
}

/// Regex-based XML syntax tokenizer reusing `HighlightToken` and `PlantUMLTokenKind`.
public enum XMLSyntaxHighlighter {
    private static let commentRegex = try! NSRegularExpression(pattern: #"<!--[\s\S]*?-->"#, options: [])
    private static let cdataRegex = try! NSRegularExpression(pattern: #"<!\[CDATA\[[\s\S]*?\]\]>"#, options: [])
    private static let processingInstructionRegex = try! NSRegularExpression(pattern: #"<\?[\s\S]*?\?>"#, options: [])
    private static let doubleQuotedStringRegex = try! NSRegularExpression(pattern: #""[^"\n]*""#, options: [])
    private static let singleQuotedStringRegex = try! NSRegularExpression(pattern: #"'[^'\n]*'"#, options: [])
    private static let tagNameRegex = try! NSRegularExpression(pattern: #"</?[A-Za-z_][A-Za-z0-9_.:-]*|/?>"#, options: [])
    private static let attrNameRegex = try! NSRegularExpression(pattern: #"\b[A-Za-z_][A-Za-z0-9_.:-]*(?=\s*=)"#, options: [])
    private static let entityRegex = try! NSRegularExpression(pattern: #"&(?:#\d+|#x[0-9A-Fa-f]+|[A-Za-z][A-Za-z0-9]+);"#, options: [])

    public static func tokenize(_ text: String) -> [HighlightToken] {
        let nsText = text as NSString
        let fullLength = nsText.length
        guard fullLength > 0 else { return [] }

        let fullRange = NSRange(location: 0, length: fullLength)
        var occupied = IndexSet()
        var tokens: [HighlightToken] = []

        func claimMatches(_ regex: NSRegularExpression, kind: PlantUMLTokenKind) {
            let matches = regex.matches(in: text, range: fullRange)
            for m in matches {
                let r = m.range
                guard r.location != NSNotFound, r.length > 0 else { continue }
                let rangeSet = IndexSet(integersIn: r.location..<(r.location + r.length))
                if !occupied.intersection(rangeSet).isEmpty {
                    continue
                }
                occupied.formUnion(rangeSet)
                tokens.append(HighlightToken(range: r, kind: kind))
            }
        }

        claimMatches(commentRegex, kind: .comment)
        claimMatches(cdataRegex, kind: .colorHex)
        claimMatches(processingInstructionRegex, kind: .preprocessor)
        claimMatches(doubleQuotedStringRegex, kind: .string)
        claimMatches(singleQuotedStringRegex, kind: .string)
        claimMatches(tagNameRegex, kind: .directive)
        claimMatches(attrNameRegex, kind: .keyword)
        claimMatches(entityRegex, kind: .typeKeyword)

        return tokens
    }
}

/// Resolves a BPMN element ID clicked on the visual canvas to its 1-based XML source line.
public enum BPMNSourceNavigator {
    public static func resolveLine(elementID: String, in xml: String) -> Int? {
        let trimmed = elementID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let doubleQuoted = "id=\"\(trimmed)\""
        let singleQuoted = "id='\(trimmed)'"
        let lines = xml
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var fallbackLine: Int?
        for (idx, line) in lines.enumerated() {
            if line.contains(doubleQuoted) || line.contains(singleQuoted) {
                let oneBased = idx + 1
                if !line.contains("bpmndi:") && !line.contains("bpmnElement=") {
                    return oneBased
                }
                if fallbackLine == nil {
                    fallbackLine = oneBased
                }
            }
        }
        return fallbackLine
    }
}

/// Process definition extracted from a BPMN 2.0 XML file.
public struct BPMNProcessDefinition: Sendable, Equatable {
    public let id: String
    public let name: String?

    public init(id: String, name: String? = nil) {
        self.id = id
        self.name = name
    }
}

/// Workspace index record mapping a `<bpmn:process id="...">` to its owning file.
public struct BPMNProcessIndexEntry: Sendable, Equatable {
    public let processID: String
    public let processName: String?
    public let fileURL: URL
    public let canonicalPath: String

    public init(processID: String, processName: String?, fileURL: URL, canonicalPath: String) {
        self.processID = processID
        self.processName = processName
        self.fileURL = fileURL
        self.canonicalPath = canonicalPath
    }
}

/// Indexes `<bpmn:process id="...">` declarations across BPMN 2.0 XML documents for `<callActivity>` drill-down.
public enum BPMNProcessIndexer {
    private static let commentRegex = try! NSRegularExpression(pattern: #"<!--[\s\S]*?-->"#, options: [])
    private static let processTagRegex = try! NSRegularExpression(
        pattern: #"<(?:[A-Za-z_][A-Za-z0-9_.-]*:)?process\b([^>]*)/?>"#,
        options: []
    )
    private static let attrRegex = try! NSRegularExpression(
        pattern: #"\b([A-Za-z_][A-Za-z0-9_.:-]*)\s*=\s*(?:"([^"]*)"|'([^']*)')"#,
        options: []
    )

    public static func extractProcesses(from xml: String) -> [BPMNProcessDefinition] {
        guard !xml.isEmpty else { return [] }
        let fullRange = NSRange(location: 0, length: (xml as NSString).length)
        let stripped = commentRegex.stringByReplacingMatches(in: xml, options: [], range: fullRange, withTemplate: "")
        let strippedNS = stripped as NSString
        let strippedRange = NSRange(location: 0, length: strippedNS.length)

        var seen = Set<String>()
        var results: [BPMNProcessDefinition] = []

        for match in processTagRegex.matches(in: stripped, range: strippedRange) {
            guard match.numberOfRanges >= 2 else { continue }
            let attrsRange = match.range(at: 1)
            guard attrsRange.location != NSNotFound else { continue }
            let attrsStr = strippedNS.substring(with: attrsRange)
            let attrsNS = attrsStr as NSString
            let attrsScanRange = NSRange(location: 0, length: attrsNS.length)

            var processID: String?
            var processName: String?

            for attrMatch in attrRegex.matches(in: attrsStr, range: attrsScanRange) {
                guard attrMatch.numberOfRanges >= 4 else { continue }
                let key = attrsNS.substring(with: attrMatch.range(at: 1))
                let valRange = attrMatch.range(at: 2).location != NSNotFound ? attrMatch.range(at: 2) : attrMatch.range(at: 3)
                guard valRange.location != NSNotFound else { continue }
                let rawVal = attrsNS.substring(with: valRange)
                let decoded = decodeEntities(rawVal).trimmingCharacters(in: .whitespacesAndNewlines)

                if key == "id", !decoded.isEmpty {
                    processID = decoded
                } else if key == "name", !decoded.isEmpty {
                    processName = decoded
                }
            }

            if let id = processID, seen.insert(id).inserted {
                results.append(BPMNProcessDefinition(id: id, name: processName))
            }
        }

        return results
    }

    public static func indexDirectory(at directoryURL: URL) -> [String: [BPMNProcessIndexEntry]] {
        let fm = FileManager.default
        let contents = (try? fm.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        var index: [String: [BPMNProcessIndexEntry]] = [:]
        for fileURL in contents {
            let ext = fileURL.pathExtension.lowercased()
            guard BPMNSupport.bpmnExtensions.contains(ext) else { continue }
            let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            if values?.isDirectory == true { continue }
            if let size = values?.fileSize, size > 2_000_000 { continue }
            guard let xml = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }

            let standardized = fileURL.standardizedFileURL
            let canonical = WorkspaceScanner.canonicalPath(for: standardized)
            for def in extractProcesses(from: xml) {
                index[def.id, default: []].append(
                    BPMNProcessIndexEntry(
                        processID: def.id,
                        processName: def.name,
                        fileURL: standardized,
                        canonicalPath: canonical
                    )
                )
            }
        }
        return index.mapValues { bucket in
            bucket.sorted { $0.canonicalPath < $1.canonicalPath }
        }
    }

    public static func resolve(
        processID: String,
        in index: [String: [BPMNProcessIndexEntry]],
        preferredDirectory: URL? = nil
    ) -> BPMNProcessIndexEntry? {
        let trimmed = processID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let candidates = index[trimmed], !candidates.isEmpty else {
            return nil
        }
        if candidates.count == 1 {
            return candidates[0]
        }
        if let preferredDirectory {
            let preferredDirCanonical = WorkspaceScanner.canonicalPath(for: preferredDirectory)
            if let local = candidates.first(where: {
                WorkspaceScanner.canonicalPath(for: $0.fileURL.deletingLastPathComponent()) == preferredDirCanonical
            }) {
                return local
            }
        }
        return candidates.sorted { $0.canonicalPath < $1.canonicalPath }.first
    }

    private static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#10;", with: "\n")
            .replacingOccurrences(of: "&#xA;", with: "\n")
    }
}
