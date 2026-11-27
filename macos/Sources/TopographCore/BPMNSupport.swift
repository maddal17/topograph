import Foundation

/// Format detection and extension catalog for BPMN 2.0 XML documents.
public enum BPMNSupport {
    public static let bpmnExtensions: Set<String> = ["bpmn", "bpmn2"]

    /// Detects whether a document should open in PlantUML or BPMN 2.0 mode.
    public static func detectMode(for url: URL?, content: String) -> DiagramDocumentMode {
        if let ext = url?.pathExtension.lowercased(), !ext.isEmpty {
            if bpmnExtensions.contains(ext) {
                return .bpmn
            }
            if WorkspaceScanner.plantUMLExtensions.contains(ext) {
                return .plantUML
            }
        }

        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .plantUML }

        let sample = String(trimmed.prefix(2048)).lowercased()
        if sample.contains("http://www.omg.org/spec/bpmn/20100524/model")
            || sample.contains("<bpmn:definitions")
            || sample.contains("<bpmn2:definitions")
            || (sample.contains("<definitions") && sample.contains("bpmndi")) {
            return .bpmn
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
