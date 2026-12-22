import Foundation

public struct SQLSchemaColumn: Sendable, Equatable {
    public var name: String
    public var dataType: String
    public var isNullable: Bool
    public var isPrimaryKey: Bool
    public var isUnique: Bool
    public var defaultValue: String?
    public var line: Int

    public init(
        name: String,
        dataType: String,
        isNullable: Bool = true,
        isPrimaryKey: Bool = false,
        isUnique: Bool = false,
        defaultValue: String? = nil,
        line: Int = 1
    ) {
        self.name = name
        self.dataType = dataType
        self.isNullable = isNullable
        self.isPrimaryKey = isPrimaryKey
        self.isUnique = isUnique
        self.defaultValue = defaultValue
        self.line = line
    }
}

public struct SQLSchemaForeignKey: Sendable, Equatable {
    public var name: String?
    public var sourceColumn: String
    public var targetTable: String
    public var targetColumn: String
    public var line: Int

    public init(
        name: String? = nil,
        sourceColumn: String,
        targetTable: String,
        targetColumn: String,
        line: Int = 1
    ) {
        self.name = name
        self.sourceColumn = sourceColumn
        self.targetTable = targetTable
        self.targetColumn = targetColumn
        self.line = line
    }
}

public struct SQLSchemaIndex: Sendable, Equatable {
    public var name: String
    public var columns: [String]
    public var isUnique: Bool
    public var line: Int

    public init(name: String, columns: [String], isUnique: Bool = false, line: Int = 1) {
        self.name = name
        self.columns = columns
        self.isUnique = isUnique
        self.line = line
    }
}

public struct SQLSchemaTable: Sendable, Equatable {
    public var name: String
    public var schema: String?
    public var columns: [SQLSchemaColumn]
    public var foreignKeys: [SQLSchemaForeignKey]
    public var indexes: [SQLSchemaIndex]
    public var line: Int

    public var canonicalName: String {
        if let schema, !schema.isEmpty {
            return "\(schema).\(name)".lowercased()
        }
        return name.lowercased()
    }

    public var displayName: String {
        if let schema, !schema.isEmpty {
            return "\(schema).\(name)"
        }
        return name
    }

    public init(
        name: String,
        schema: String? = nil,
        columns: [SQLSchemaColumn] = [],
        foreignKeys: [SQLSchemaForeignKey] = [],
        indexes: [SQLSchemaIndex] = [],
        line: Int = 1
    ) {
        self.name = name
        self.schema = schema
        self.columns = columns
        self.foreignKeys = foreignKeys
        self.indexes = indexes
        self.line = line
    }
}

public struct SQLSchemaModel: Sendable, Equatable {
    public var tables: [SQLSchemaTable]

    public init(tables: [SQLSchemaTable] = []) {
        self.tables = tables
    }
}

public struct SQLSchemaDiffResult: Sendable, Equatable {
    public let report: DiagramDiffReport
    public let migrationSQL: String

    public init(report: DiagramDiffReport, migrationSQL: String) {
        self.report = report
        self.migrationSQL = migrationSQL
    }
}

public enum SQLSchemaParser {
    private static let sqlCreateTableRegex = try! NSRegularExpression(
        pattern: #"(?im)\bcreate\s+(?:or\s+replace\s+)?(?:unlogged\s+|temp(?:orary)?\s+)?table\s+(?:if\s+not\s+exists\s+)?([A-Za-z0-9_."`\[\]-]+)\s*\("#,
        options: []
    )
    private static let sqlCreateIndexRegex = try! NSRegularExpression(
        pattern: #"(?im)\bcreate\s+(unique\s+)?index\s+(?:concurrently\s+)?(?:if\s+not\s+exists\s+)?([A-Za-z0-9_."`\[\]]+)\s+on\s+(?:only\s+)?([A-Za-z0-9_."`\[\]]+)\s*(?:using\s+\w+\s*)?\(([^)]+)\)"#,
        options: []
    )
    private static let sqlAlterFKRegex = try! NSRegularExpression(
        pattern: #"(?im)\balter\s+table\s+(?:if\s+exists\s+)?(?:only\s+)?([A-Za-z0-9_."`\[\]]+)\s+add\s+(?:constraint\s+([A-Za-z0-9_."`\[\]]+)\s+)?foreign\s+key\s*\(([^)]+)\)\s*references\s+([A-Za-z0-9_."`\[\]]+)\s*\(([^)]+)\)"#,
        options: []
    )
    private static let dbmlTableRegex = try! NSRegularExpression(
        pattern: #"(?im)^\s*table\s+([A-Za-z0-9_."`\[\]-]+)(?:\s+as\s+[A-Za-z0-9_]+)?(?:\s*\[[^\]]*\])?\s*\{"#,
        options: []
    )
    private static let dbmlStandaloneRefRegex = try! NSRegularExpression(
        pattern: #"(?im)^\s*ref(?:\s+([A-Za-z0-9_."`\[\]-]+))?\s*:\s*([A-Za-z0-9_."`\[\]-]+)\.([A-Za-z0-9_."`\[\]-]+)\s*([<>-]+)\s*([A-Za-z0-9_."`\[\]-]+)\.([A-Za-z0-9_."`\[\]-]+)"#,
        options: []
    )
    private static let sqlFKClauseRegex = try! NSRegularExpression(
        pattern: #"(?i)(?:constraint\s+([A-Za-z0-9_."`\[\]]+)\s+)?foreign\s+key\s*\(([^)]+)\)\s*references\s+([A-Za-z0-9_."`\[\]]+)\s*\(([^)]+)\)"#
    )
    private static let sqlPKClauseRegex = try! NSRegularExpression(
        pattern: #"(?i)(?:constraint\s+[A-Za-z0-9_."`\[\]]+\s+)?primary\s+key\s*\(([^)]+)\)"#
    )
    private static let sqlInlineRefRegex = try! NSRegularExpression(
        pattern: #"(?i)\breferences\s+([A-Za-z0-9_."`\[\]]+)\s*\(([^)]+)\)"#
    )
    private static let sqlDefaultRegex = try! NSRegularExpression(
        pattern: #"(?i)\bdefault\s+('(?:''|[^'])*'|[^\s,]+)"#
    )
    private static let sqlColTokenRegex = try! NSRegularExpression(
        pattern: #"^("[^"]+"|`[^`]+`|\[[^\]]+\]|[A-Za-z_][A-Za-z0-9_$]*)\s+([\s\S]+)$"#
    )
    private static let sqlColStopRegex = try! NSRegularExpression(
        pattern: #"(?i)\s+(?:not\s+null|null|primary\s+key|unique|default|references|check|constraint|generated|collate)\b"#
    )
    private static let dbmlInlineRefRegex = try! NSRegularExpression(
        pattern: #"(?i)ref\s*:\s*[<>-]+\s*([A-Za-z0-9_."`\[\]-]+)\.([A-Za-z0-9_."`\[\]-]+)"#
    )
    private static let dbmlDefaultRegex = try! NSRegularExpression(
        pattern: #"(?i)default\s*:\s*(`[^`]*`|'[^']*'|[^,\]]+)"#
    )

    public static func parse(_ source: String) -> SQLSchemaModel {
        let syntax = SQLDDLSupport.detectSyntax(for: nil, content: source)
        if syntax == .dbml {
            return parseDBML(source)
        }
        return parseSQL(source)
    }

    private static func cleanIdent(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "[", with: "")
            .replacingOccurrences(of: "]", with: "")
    }

    private static func splitTableName(_ raw: String) -> (schema: String?, name: String) {
        let cleaned = cleanIdent(raw)
        let parts = cleaned.split(separator: ".", maxSplits: 1).map(String.init)
        if parts.count == 2 {
            return (parts[0], parts[1])
        }
        return (nil, cleaned)
    }

    private static func lineNumber(atUTF16Offset offset: Int, in ns: NSString) -> Int {
        let limit = min(max(0, offset), ns.length)
        var line = 1
        var i = 0
        while i < limit {
            if ns.character(at: i) == 10 { line += 1 }
            i += 1
        }
        return line
    }

    private static func findMatchingDelimiter(in text: String, openIndex: Int, openChar: Character, closeChar: Character) -> Int? {
        let ns = text as NSString
        var depth = 0
        var i = openIndex
        var inSingle = false
        var inDouble = false
        var inLineComment = false
        var inBlockComment = false
        while i < ns.length {
            let u = ns.character(at: i)
            let next: unichar = i + 1 < ns.length ? ns.character(at: i + 1) : 0
            if inLineComment {
                if u == 10 { inLineComment = false }
                i += 1; continue
            }
            if inBlockComment {
                if u == 42 && next == 47 { inBlockComment = false; i += 2; continue }
                i += 1; continue
            }
            if inSingle {
                if u == 39 {
                    if next == 39 { i += 2; continue }
                    inSingle = false
                }
                i += 1; continue
            }
            if inDouble {
                if u == 34 { inDouble = false }
                i += 1; continue
            }
            if (u == 45 && next == 45) || (u == 47 && next == 47) {
                inLineComment = true; i += 2; continue
            }
            if u == 47 && next == 42 {
                inBlockComment = true; i += 2; continue
            }
            if u == 39 { inSingle = true; i += 1; continue }
            if u == 34 { inDouble = true; i += 1; continue }
            if let scalar = UnicodeScalar(u) {
                let ch = Character(scalar)
                if ch == openChar { depth += 1 }
                else if ch == closeChar {
                    depth -= 1
                    if depth == 0 { return i }
                }
            }
            i += 1
        }
        return nil
    }

    private static func splitTopLevelCommas(_ body: String) -> [(text: String, offset: Int)] {
        let ns = body as NSString
        var parts: [(String, Int)] = []
        var segStart = 0
        var depth = 0
        var inSingle = false
        var inDouble = false
        var inLineComment = false
        var inBlockComment = false
        var i = 0
        while i < ns.length {
            let u = ns.character(at: i)
            let next: unichar = i + 1 < ns.length ? ns.character(at: i + 1) : 0
            if inLineComment {
                if u == 10 { inLineComment = false }
                i += 1; continue
            }
            if inBlockComment {
                if u == 42 && next == 47 { inBlockComment = false; i += 2; continue }
                i += 1; continue
            }
            if inSingle {
                if u == 39 {
                    if next == 39 { i += 2; continue }
                    inSingle = false
                }
                i += 1; continue
            }
            if inDouble {
                if u == 34 { inDouble = false }
                i += 1; continue
            }
            if u == 45 && next == 45 { inLineComment = true; i += 2; continue }
            if u == 47 && next == 42 { inBlockComment = true; i += 2; continue }
            if u == 39 { inSingle = true; i += 1; continue }
            if u == 34 { inDouble = true; i += 1; continue }
            if u == 40 { depth += 1 }
            else if u == 41 { depth = max(0, depth - 1) }
            else if u == 44 && depth == 0 {
                parts.append((ns.substring(with: NSRange(location: segStart, length: i - segStart)), segStart))
                segStart = i + 1
            }
            i += 1
        }
        if segStart < ns.length {
            parts.append((ns.substring(with: NSRange(location: segStart, length: ns.length - segStart)), segStart))
        }
        return parts
    }

    private static func stripLeadingComments(_ raw: String) -> String {
        var text = raw
        while true {
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.hasPrefix("--") || text.hasPrefix("//") {
                if let nl = text.firstIndex(of: "\n") {
                    text = String(text[text.index(after: nl)...])
                } else {
                    return ""
                }
            } else if text.hasPrefix("/*") {
                if let end = text.range(of: "*/") {
                    text = String(text[end.upperBound...])
                } else {
                    return ""
                }
            } else {
                break
            }
        }
        return text
    }

    private static func parseSQL(_ source: String) -> SQLSchemaModel {
        let ns = source as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        var tables: [SQLSchemaTable] = []
        var tableIndexByKey: [String: Int] = [:]

        let tableMatches = sqlCreateTableRegex.matches(in: source, range: fullRange)
        for m in tableMatches {
            guard m.numberOfRanges >= 2 else { continue }
            let rawName = ns.substring(with: m.range(at: 1))
            let (schema, tName) = splitTableName(rawName)
            let tableLine = lineNumber(atUTF16Offset: m.range.location, in: ns)
            let openParenIdx = NSMaxRange(m.range) - 1
            guard let closeParenIdx = findMatchingDelimiter(in: source, openIndex: openParenIdx, openChar: "(", closeChar: ")") else {
                continue
            }
            let bodyStart = openParenIdx + 1
            let bodyLen = max(0, closeParenIdx - bodyStart)
            let body = ns.substring(with: NSRange(location: bodyStart, length: bodyLen))

            var cols: [SQLSchemaColumn] = []
            var fks: [SQLSchemaForeignKey] = []
            var pkCols = Set<String>()

            let fkClauseRegex = sqlFKClauseRegex
            let pkClauseRegex = sqlPKClauseRegex
            let inlineRefRegex = sqlInlineRefRegex
            let defaultRegex = sqlDefaultRegex

            for part in splitTopLevelCommas(body) {
                let cleaned = stripLeadingComments(part.text)
                guard !cleaned.isEmpty else { continue }
                let partLine = lineNumber(atUTF16Offset: bodyStart + part.offset, in: ns)
                let lower = cleaned.lowercased()
                let cns = cleaned as NSString
                let crange = NSRange(location: 0, length: cns.length)

                if lower.hasPrefix("primary key") || (lower.hasPrefix("constraint ") && lower.contains("primary key")) {
                    if let pm = pkClauseRegex.firstMatch(in: cleaned, range: crange), pm.numberOfRanges >= 2 {
                        let list = cns.substring(with: pm.range(at: 1))
                        for item in list.split(separator: ",") {
                            pkCols.insert(cleanIdent(String(item)).lowercased())
                        }
                    }
                    continue
                }
                if lower.hasPrefix("foreign key") || (lower.hasPrefix("constraint ") && lower.contains("foreign key")) {
                    if let fm = fkClauseRegex.firstMatch(in: cleaned, range: crange), fm.numberOfRanges >= 5 {
                        let fkName = fm.range(at: 1).location != NSNotFound ? cleanIdent(cns.substring(with: fm.range(at: 1))) : nil
                        let srcCol = cleanIdent(cns.substring(with: fm.range(at: 2)).split(separator: ",").first.map(String.init) ?? "")
                        let tgtTable = cleanIdent(cns.substring(with: fm.range(at: 3)))
                        let tgtCol = cleanIdent(cns.substring(with: fm.range(at: 4)).split(separator: ",").first.map(String.init) ?? "")
                        if !srcCol.isEmpty && !tgtTable.isEmpty {
                            fks.append(SQLSchemaForeignKey(name: fkName, sourceColumn: srcCol, targetTable: tgtTable, targetColumn: tgtCol, line: partLine))
                        }
                    }
                    continue
                }
                if lower.hasPrefix("unique") || lower.hasPrefix("check") || (lower.hasPrefix("constraint ") && (lower.contains("unique") || lower.contains("check"))) {
                    continue
                }

                // Regular column definition: <name> <type...> [constraints]
                let tokenRegex = sqlColTokenRegex
                guard let tm = tokenRegex.firstMatch(in: cleaned, range: crange), tm.numberOfRanges >= 3 else {
                    continue
                }
                let colName = cleanIdent(cns.substring(with: tm.range(at: 1)))
                let rest = cns.substring(with: tm.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
                let restLower = rest.lowercased()

                // Type ends before first SQL constraint keyword
                let stopRegex = sqlColStopRegex
                let restNS = rest as NSString
                let dataType: String
                if let sm = stopRegex.firstMatch(in: rest, range: NSRange(location: 0, length: restNS.length)) {
                    dataType = restNS.substring(to: sm.range.location).trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    dataType = rest
                }

                let isPK = restLower.contains("primary key")
                let isNotNull = restLower.contains("not null") || isPK
                let isUnique = restLower.contains("unique")
                var defaultVal: String?
                if let dm = defaultRegex.firstMatch(in: rest, range: NSRange(location: 0, length: restNS.length)), dm.numberOfRanges >= 2 {
                    defaultVal = restNS.substring(with: dm.range(at: 1))
                }
                if let rm = inlineRefRegex.firstMatch(in: rest, range: NSRange(location: 0, length: restNS.length)), rm.numberOfRanges >= 3 {
                    let tgtTable = cleanIdent(restNS.substring(with: rm.range(at: 1)))
                    let tgtCol = cleanIdent(restNS.substring(with: rm.range(at: 2)))
                    fks.append(SQLSchemaForeignKey(name: nil, sourceColumn: colName, targetTable: tgtTable, targetColumn: tgtCol, line: partLine))
                }

                cols.append(SQLSchemaColumn(
                    name: colName,
                    dataType: normalizeType(dataType),
                    isNullable: !isNotNull,
                    isPrimaryKey: isPK,
                    isUnique: isUnique,
                    defaultValue: defaultVal,
                    line: partLine
                ))
            }

            if !pkCols.isEmpty {
                for i in cols.indices {
                    if pkCols.contains(cols[i].name.lowercased()) {
                        cols[i].isPrimaryKey = true
                        cols[i].isNullable = false
                    }
                }
            }

            let table = SQLSchemaTable(name: tName, schema: schema, columns: cols, foreignKeys: fks, indexes: [], line: tableLine)
            tableIndexByKey[table.canonicalName] = tables.count
            tableIndexByKey[table.name.lowercased()] = tables.count
            tables.append(table)
        }

        // CREATE [UNIQUE] INDEX
        for m in sqlCreateIndexRegex.matches(in: source, range: fullRange) where m.numberOfRanges >= 5 {
            let isUnique = m.range(at: 1).location != NSNotFound
            let idxName = cleanIdent(ns.substring(with: m.range(at: 2)))
            let rawTable = cleanIdent(ns.substring(with: m.range(at: 3))).lowercased()
            let colsRaw = ns.substring(with: m.range(at: 4))
            let cols = colsRaw.split(separator: ",").map {
                let first = String($0).trimmingCharacters(in: .whitespaces).split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
                return cleanIdent(first)
            }.filter { !$0.isEmpty }
            let idxLine = lineNumber(atUTF16Offset: m.range.location, in: ns)
            let (_, shortName) = splitTableName(rawTable)
            if let ti = tableIndexByKey[rawTable] ?? tableIndexByKey[shortName.lowercased()] {
                tables[ti].indexes.append(SQLSchemaIndex(name: idxName, columns: cols, isUnique: isUnique, line: idxLine))
            }
        }

        // ALTER TABLE ... ADD CONSTRAINT ... FOREIGN KEY
        for m in sqlAlterFKRegex.matches(in: source, range: fullRange) where m.numberOfRanges >= 6 {
            let rawTable = cleanIdent(ns.substring(with: m.range(at: 1))).lowercased()
            let fkName = m.range(at: 2).location != NSNotFound ? cleanIdent(ns.substring(with: m.range(at: 2))) : nil
            let srcCol = cleanIdent(ns.substring(with: m.range(at: 3)).split(separator: ",").first.map(String.init) ?? "")
            let tgtTable = cleanIdent(ns.substring(with: m.range(at: 4)))
            let tgtCol = cleanIdent(ns.substring(with: m.range(at: 5)).split(separator: ",").first.map(String.init) ?? "")
            let fkLine = lineNumber(atUTF16Offset: m.range.location, in: ns)
            let (_, shortName) = splitTableName(rawTable)
            if let ti = tableIndexByKey[rawTable] ?? tableIndexByKey[shortName.lowercased()] {
                tables[ti].foreignKeys.append(SQLSchemaForeignKey(name: fkName, sourceColumn: srcCol, targetTable: tgtTable, targetColumn: tgtCol, line: fkLine))
            }
        }

        return SQLSchemaModel(tables: tables)
    }

    private static func parseDBML(_ source: String) -> SQLSchemaModel {
        let ns = source as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        var tables: [SQLSchemaTable] = []
        var tableIndexByKey: [String: Int] = [:]

        for m in dbmlTableRegex.matches(in: source, range: fullRange) where m.numberOfRanges >= 2 {
            let rawName = ns.substring(with: m.range(at: 1))
            let (schema, tName) = splitTableName(rawName)
            let tableLine = lineNumber(atUTF16Offset: m.range.location, in: ns)
            let openBraceIdx = NSMaxRange(m.range) - 1
            guard let closeBraceIdx = findMatchingDelimiter(in: source, openIndex: openBraceIdx, openChar: "{", closeChar: "}") else {
                continue
            }
            let bodyStart = openBraceIdx + 1
            let body = ns.substring(with: NSRange(location: bodyStart, length: max(0, closeBraceIdx - bodyStart)))
            let bodyLines = body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")

            var cols: [SQLSchemaColumn] = []
            var fks: [SQLSchemaForeignKey] = []
            var idxs: [SQLSchemaIndex] = []
            var inIndexes = false

            let inlineRefRegex = dbmlInlineRefRegex
            let defaultRegex = dbmlDefaultRegex

            for (offsetLine, rawLine) in bodyLines.enumerated() {
                let lineNum = tableLine + offsetLine
                let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty || trimmed.hasPrefix("//") || trimmed.hasPrefix("Note:") || trimmed.hasPrefix("note:") {
                    continue
                }
                if trimmed.lowercased().hasPrefix("indexes") && trimmed.contains("{") {
                    inIndexes = true
                    continue
                }
                if inIndexes {
                    if trimmed == "}" {
                        inIndexes = false
                        continue
                    }
                    let colsPart = trimmed.components(separatedBy: "[").first?.trimmingCharacters(in: .whitespaces) ?? ""
                    let cleanCols = colsPart.replacingOccurrences(of: "(", with: "").replacingOccurrences(of: ")", with: "")
                        .split(separator: ",").map { cleanIdent(String($0)) }.filter { !$0.isEmpty }
                    let isUnique = trimmed.lowercased().contains("unique")
                    var idxName = "idx_\(tName)_\(cleanCols.joined(separator: "_"))"
                    if let nameRange = trimmed.range(of: #"name\s*:\s*['"]([^'"]+)['"]"#, options: .regularExpression) {
                        let snippet = String(trimmed[nameRange])
                        if let q1 = snippet.firstIndex(where: { $0 == "'" || $0 == "\"" }),
                           let q2 = snippet.lastIndex(where: { $0 == "'" || $0 == "\"" }),
                           q1 < q2 {
                            idxName = String(snippet[snippet.index(after: q1)..<q2])
                        }
                    }
                    if !cleanCols.isEmpty {
                        idxs.append(SQLSchemaIndex(name: idxName, columns: cleanCols, isUnique: isUnique, line: lineNum))
                    }
                    continue
                }

                // Parse column: name type [settings]
                let bracketParts = trimmed.components(separatedBy: "[")
                let head = bracketParts[0].trimmingCharacters(in: .whitespaces)
                let headTokens = head.split(maxSplits: 1, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
                guard headTokens.count >= 2 else { continue }
                let colName = cleanIdent(String(headTokens[0]))
                let dataType = normalizeType(String(headTokens[1]))
                let settings = bracketParts.count > 1 ? bracketParts[1...].joined(separator: "[") : ""
                let settingsLower = settings.lowercased()

                let isPK = settingsLower.contains("pk") || settingsLower.contains("primary key")
                let isNotNull = settingsLower.contains("not null") || isPK
                let isUnique = settingsLower.contains("unique")

                var defaultVal: String?
                let sns = settings as NSString
                if let dm = defaultRegex.firstMatch(in: settings, range: NSRange(location: 0, length: sns.length)), dm.numberOfRanges >= 2 {
                    defaultVal = sns.substring(with: dm.range(at: 1)).trimmingCharacters(in: .whitespaces)
                }
                if let rm = inlineRefRegex.firstMatch(in: settings, range: NSRange(location: 0, length: sns.length)), rm.numberOfRanges >= 3 {
                    let tgtTable = cleanIdent(sns.substring(with: rm.range(at: 1)))
                    let tgtCol = cleanIdent(sns.substring(with: rm.range(at: 2)))
                    fks.append(SQLSchemaForeignKey(name: nil, sourceColumn: colName, targetTable: tgtTable, targetColumn: tgtCol, line: lineNum))
                }

                cols.append(SQLSchemaColumn(
                    name: colName,
                    dataType: dataType,
                    isNullable: !isNotNull,
                    isPrimaryKey: isPK,
                    isUnique: isUnique,
                    defaultValue: defaultVal,
                    line: lineNum
                ))
            }

            let table = SQLSchemaTable(name: tName, schema: schema, columns: cols, foreignKeys: fks, indexes: idxs, line: tableLine)
            tableIndexByKey[table.canonicalName] = tables.count
            tableIndexByKey[table.name.lowercased()] = tables.count
            tables.append(table)
        }

        // Standalone Ref lines
        for m in dbmlStandaloneRefRegex.matches(in: source, range: fullRange) where m.numberOfRanges >= 7 {
            let fkName = m.range(at: 1).location != NSNotFound ? cleanIdent(ns.substring(with: m.range(at: 1))) : nil
            let srcTable = cleanIdent(ns.substring(with: m.range(at: 2))).lowercased()
            let srcCol = cleanIdent(ns.substring(with: m.range(at: 3)))
            let tgtTable = cleanIdent(ns.substring(with: m.range(at: 5)))
            let tgtCol = cleanIdent(ns.substring(with: m.range(at: 6)))
            let lineNum = lineNumber(atUTF16Offset: m.range.location, in: ns)
            let (_, shortSrc) = splitTableName(srcTable)
            if let ti = tableIndexByKey[srcTable] ?? tableIndexByKey[shortSrc.lowercased()] {
                tables[ti].foreignKeys.append(SQLSchemaForeignKey(name: fkName, sourceColumn: srcCol, targetTable: tgtTable, targetColumn: tgtCol, line: lineNum))
            }
        }

        return SQLSchemaModel(tables: tables)
    }

    private static func normalizeType(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .lowercased()
    }
}

public enum SQLSchemaDiffEngine {
    public static func generateDDL(from catalog: PGDatabaseCatalog, schemaFilter: String? = nil) -> String {
        let schemas = catalog.schemas.filter { schema in
            guard let filter = schemaFilter, !filter.isEmpty else { return true }
            return schema.name.caseInsensitiveCompare(filter) == .orderedSame
        }

        var lines: [String] = []
        let scopeDesc = schemaFilter.map { "schema '\($0)'" } ?? "\(schemas.count) schema(s)"
        lines.append("-- Reverse-engineered from local PostgreSQL database '\(catalog.database)' (\(scopeDesc))")
        lines.append("")

        var fkStatements: [String] = []

        for schema in schemas {
            if schema.name != "public" {
                lines.append("CREATE SCHEMA IF NOT EXISTS \(PGSQLStatementHelper.quoteIdent(schema.name));")
                lines.append("")
            }
            for table in schema.tables {
                let qualTable = table.schema == "public"
                    ? PGSQLStatementHelper.quoteIdent(table.name)
                    : "\(PGSQLStatementHelper.quoteIdent(table.schema)).\(PGSQLStatementHelper.quoteIdent(table.name))"
                lines.append("CREATE TABLE \(qualTable) (")

                var colLines: [String] = []
                let pkCols = table.columns.filter(\.isPrimaryKey).map { PGSQLStatementHelper.quoteIdent($0.name) }

                for col in table.columns {
                    var parts: [String] = ["  \(PGSQLStatementHelper.quoteIdent(col.name)) \(col.dataType)"]
                    if !col.isNullable { parts.append("NOT NULL") }
                    if pkCols.count == 1 && col.isPrimaryKey { parts.append("PRIMARY KEY") }
                    colLines.append(parts.joined(separator: " "))

                    if let fk = col.foreignKeyTarget,
                       let openParen = fk.firstIndex(of: "("),
                       let closeParen = fk.firstIndex(of: ")") {
                        let refTable = String(fk[..<openParen]).trimmingCharacters(in: .whitespaces)
                        let refCol = String(fk[fk.index(after: openParen)..<closeParen]).trimmingCharacters(in: .whitespaces)
                        let fkName = "fk_\(table.name)_\(col.name)"
                        fkStatements.append(
                            "ALTER TABLE \(qualTable) ADD CONSTRAINT \(PGSQLStatementHelper.quoteIdent(fkName)) FOREIGN KEY (\(PGSQLStatementHelper.quoteIdent(col.name))) REFERENCES \(refTable) (\(PGSQLStatementHelper.quoteIdent(refCol)));"
                        )
                    }
                }

                if pkCols.count > 1 {
                    colLines.append("  PRIMARY KEY (\(pkCols.joined(separator: ", ")))")
                }

                lines.append(colLines.joined(separator: ",\n"))
                lines.append(");")
                lines.append("")
            }
        }

        if !fkStatements.isEmpty {
            lines.append("-- Foreign Keys")
            lines.append(contentsOf: fkStatements)
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }

    public static func diff(baseSource: String, targetSource: String) -> SQLSchemaDiffResult {
        let baseModel = SQLSchemaParser.parse(baseSource)
        let targetModel = SQLSchemaParser.parse(targetSource)

        let baseByKey = Dictionary(baseModel.tables.map { ($0.canonicalName, $0) }, uniquingKeysWith: { first, _ in first })
        let targetByKey = Dictionary(targetModel.tables.map { ($0.canonicalName, $0) }, uniquingKeysWith: { first, _ in first })
        let allKeys = Set(baseByKey.keys).union(targetByKey.keys).sorted()

        var items: [DiagramDiffItem] = []
        var migration: [String] = [
            "-- Generated by Topograph SQL Schema Diff",
            "-- Review statements marked DESTRUCTIVE before running against production.",
            ""
        ]

        var added = 0
        var removed = 0
        var modified = 0
        var unchanged = 0

        for key in allKeys {
            let bTable = baseByKey[key]
            let tTable = targetByKey[key]

            if let tTable, bTable == nil {
                added += 1
                items.append(DiagramDiffItem(
                    id: "table:add:\(key)",
                    kind: .added,
                    elementType: "Table",
                    label: tTable.displayName,
                    summary: "\(tTable.columns.count) column(s)",
                    targetLine: tTable.line
                ))
                migration.append(renderCreateTableSQL(tTable))
                for idx in tTable.indexes {
                    let uniq = idx.isUnique ? "UNIQUE " : ""
                    migration.append("CREATE \(uniq)INDEX IF NOT EXISTS \(PGSQLStatementHelper.quoteIdent(idx.name)) ON \(tTable.displayName) (\(idx.columns.map(PGSQLStatementHelper.quoteIdent).joined(separator: ", ")));")
                }
                if !tTable.indexes.isEmpty {
                    migration.append("")
                }
                continue
            }

            if let bTable, tTable == nil {
                removed += 1
                items.append(DiagramDiffItem(
                    id: "table:rm:\(key)",
                    kind: .removed,
                    elementType: "Table",
                    label: bTable.displayName,
                    summary: "Table dropped (\(bTable.columns.count) cols)",
                    baseLine: bTable.line
                ))
                migration.append("-- REVIEW (destructive):")
                migration.append("DROP TABLE IF EXISTS \(bTable.displayName);")
                migration.append("")
                continue
            }

            guard let b = bTable, let t = tTable else { continue }
            var tableHadChanges = false

            // Compare columns
            let bCols = Dictionary(b.columns.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { f, _ in f })
            let tCols = Dictionary(t.columns.map { ($0.name.lowercased(), $0) }, uniquingKeysWith: { f, _ in f })
            for cKey in Set(bCols.keys).union(tCols.keys).sorted() {
                if let tc = tCols[cKey], bCols[cKey] == nil {
                    tableHadChanges = true
                    added += 1
                    items.append(DiagramDiffItem(
                        id: "col:add:\(key).\(cKey)",
                        kind: .added,
                        elementType: "Column",
                        label: "\(t.displayName).\(tc.name)",
                        summary: "\(tc.dataType)\(tc.isNullable ? "" : " NOT NULL")",
                        targetLine: tc.line
                    ))
                    var stmt = "ALTER TABLE \(t.displayName) ADD COLUMN \(PGSQLStatementHelper.quoteIdent(tc.name)) \(tc.dataType)"
                    if let def = tc.defaultValue { stmt += " DEFAULT \(def)" }
                    if !tc.isNullable { stmt += " NOT NULL" }
                    migration.append(stmt + ";")
                } else if let bc = bCols[cKey], tCols[cKey] == nil {
                    tableHadChanges = true
                    removed += 1
                    items.append(DiagramDiffItem(
                        id: "col:rm:\(key).\(cKey)",
                        kind: .removed,
                        elementType: "Column",
                        label: "\(b.displayName).\(bc.name)",
                        summary: "Column dropped (\(bc.dataType))",
                        baseLine: bc.line
                    ))
                    migration.append("-- REVIEW (destructive):")
                    migration.append("ALTER TABLE \(t.displayName) DROP COLUMN IF EXISTS \(PGSQLStatementHelper.quoteIdent(bc.name));")
                } else if let bc = bCols[cKey], let tc = tCols[cKey] {
                    var propDiffs: [DiagramPropertyDiff] = []
                    if bc.dataType != tc.dataType {
                        propDiffs.append(DiagramPropertyDiff(field: "type", beforeValue: bc.dataType, afterValue: tc.dataType))
                        migration.append("ALTER TABLE \(t.displayName) ALTER COLUMN \(PGSQLStatementHelper.quoteIdent(tc.name)) TYPE \(tc.dataType);")
                    }
                    if bc.isNullable != tc.isNullable {
                        propDiffs.append(DiagramPropertyDiff(
                            field: "nullable",
                            beforeValue: bc.isNullable ? "NULL" : "NOT NULL",
                            afterValue: tc.isNullable ? "NULL" : "NOT NULL"
                        ))
                        migration.append("ALTER TABLE \(t.displayName) ALTER COLUMN \(PGSQLStatementHelper.quoteIdent(tc.name)) \(tc.isNullable ? "DROP NOT NULL" : "SET NOT NULL");")
                    }
                    if bc.isPrimaryKey != tc.isPrimaryKey {
                        propDiffs.append(DiagramPropertyDiff(
                            field: "primaryKey",
                            beforeValue: bc.isPrimaryKey ? "PK" : "—",
                            afterValue: tc.isPrimaryKey ? "PK" : "—"
                        ))
                    }
                    if bc.defaultValue != tc.defaultValue {
                        propDiffs.append(DiagramPropertyDiff(
                            field: "default",
                            beforeValue: bc.defaultValue ?? "none",
                            afterValue: tc.defaultValue ?? "none"
                        ))
                        if let def = tc.defaultValue {
                            migration.append("ALTER TABLE \(t.displayName) ALTER COLUMN \(PGSQLStatementHelper.quoteIdent(tc.name)) SET DEFAULT \(def);")
                        } else {
                            migration.append("ALTER TABLE \(t.displayName) ALTER COLUMN \(PGSQLStatementHelper.quoteIdent(tc.name)) DROP DEFAULT;")
                        }
                    }
                    if !propDiffs.isEmpty {
                        tableHadChanges = true
                        modified += 1
                        items.append(DiagramDiffItem(
                            id: "col:mod:\(key).\(cKey)",
                            kind: .modified,
                            elementType: "Column",
                            label: "\(t.displayName).\(tc.name)",
                            summary: propDiffs.map(\.field).joined(separator: ", ") + " changed",
                            propertyDiffs: propDiffs,
                            baseLine: bc.line,
                            targetLine: tc.line
                        ))
                    } else {
                        unchanged += 1
                    }
                }
            }

            // Compare Foreign Keys
            func fkKey(_ fk: SQLSchemaForeignKey) -> String {
                "\(fk.sourceColumn.lowercased())->\(fk.targetTable.lowercased()).\(fk.targetColumn.lowercased())"
            }
            let bFKs = Dictionary(b.foreignKeys.map { (fkKey($0), $0) }, uniquingKeysWith: { f, _ in f })
            let tFKs = Dictionary(t.foreignKeys.map { (fkKey($0), $0) }, uniquingKeysWith: { f, _ in f })
            for fkID in Set(bFKs.keys).union(tFKs.keys).sorted() {
                if let tfk = tFKs[fkID], bFKs[fkID] == nil {
                    tableHadChanges = true
                    added += 1
                    let cName = tfk.name ?? "fk_\(t.name)_\(tfk.sourceColumn)"
                    items.append(DiagramDiffItem(
                        id: "fk:add:\(key).\(fkID)",
                        kind: .added,
                        elementType: "Foreign Key",
                        label: "\(t.displayName).\(tfk.sourceColumn) → \(tfk.targetTable).\(tfk.targetColumn)",
                        summary: cName,
                        targetLine: tfk.line
                    ))
                    migration.append("ALTER TABLE \(t.displayName) ADD CONSTRAINT \(PGSQLStatementHelper.quoteIdent(cName)) FOREIGN KEY (\(PGSQLStatementHelper.quoteIdent(tfk.sourceColumn))) REFERENCES \(tfk.targetTable) (\(PGSQLStatementHelper.quoteIdent(tfk.targetColumn)));")
                } else if let bfk = bFKs[fkID], tFKs[fkID] == nil {
                    tableHadChanges = true
                    removed += 1
                    let cName = bfk.name ?? "fk_\(b.name)_\(bfk.sourceColumn)"
                    items.append(DiagramDiffItem(
                        id: "fk:rm:\(key).\(fkID)",
                        kind: .removed,
                        elementType: "Foreign Key",
                        label: "\(b.displayName).\(bfk.sourceColumn) → \(bfk.targetTable).\(bfk.targetColumn)",
                        summary: "Constraint removed",
                        baseLine: bfk.line
                    ))
                    migration.append("-- REVIEW (destructive):")
                    migration.append("ALTER TABLE \(t.displayName) DROP CONSTRAINT IF EXISTS \(PGSQLStatementHelper.quoteIdent(cName));")
                }
            }

            // Compare Indexes
            func idxKey(_ idx: SQLSchemaIndex) -> String {
                "\(idx.isUnique ? "u" : "n"):\(idx.columns.map { $0.lowercased() }.joined(separator: ","))"
            }
            let bIdxs = Dictionary(b.indexes.map { (idxKey($0), $0) }, uniquingKeysWith: { f, _ in f })
            let tIdxs = Dictionary(t.indexes.map { (idxKey($0), $0) }, uniquingKeysWith: { f, _ in f })
            for ik in Set(bIdxs.keys).union(tIdxs.keys).sorted() {
                if let ti = tIdxs[ik], bIdxs[ik] == nil {
                    tableHadChanges = true
                    added += 1
                    items.append(DiagramDiffItem(
                        id: "idx:add:\(key).\(ik)",
                        kind: .added,
                        elementType: ti.isUnique ? "Unique Index" : "Index",
                        label: "\(t.displayName) (\(ti.columns.joined(separator: ", ")))",
                        summary: ti.name,
                        targetLine: ti.line
                    ))
                    let uniq = ti.isUnique ? "UNIQUE " : ""
                    migration.append("CREATE \(uniq)INDEX IF NOT EXISTS \(PGSQLStatementHelper.quoteIdent(ti.name)) ON \(t.displayName) (\(ti.columns.map(PGSQLStatementHelper.quoteIdent).joined(separator: ", ")));")
                } else if let bi = bIdxs[ik], tIdxs[ik] == nil {
                    tableHadChanges = true
                    removed += 1
                    items.append(DiagramDiffItem(
                        id: "idx:rm:\(key).\(ik)",
                        kind: .removed,
                        elementType: bi.isUnique ? "Unique Index" : "Index",
                        label: "\(b.displayName) (\(bi.columns.joined(separator: ", ")))",
                        summary: "Index dropped",
                        baseLine: bi.line
                    ))
                    migration.append("DROP INDEX IF EXISTS \(PGSQLStatementHelper.quoteIdent(bi.name));")
                }
            }

            if !tableHadChanges {
                unchanged += 1
            }
        }

        if added + removed + modified == 0 {
            migration.append("-- Schemas are identical; no migration statements required.")
        }

        let report = DiagramDiffReport(
            format: .sqlDDL,
            strategy: .sqlSchemaDiff,
            counts: DiagramDiffCounts(added: added, removed: removed, modified: modified, moved: 0, unchanged: unchanged),
            items: items,
            warnings: []
        )
        return SQLSchemaDiffResult(report: report, migrationSQL: migration.joined(separator: "\n") + "\n")
    }

    private static func renderCreateTableSQL(_ table: SQLSchemaTable) -> String {
        var out: [String] = ["CREATE TABLE \(table.displayName) ("]
        var lines: [String] = []
        let pkCols = table.columns.filter(\.isPrimaryKey).map { PGSQLStatementHelper.quoteIdent($0.name) }
        for col in table.columns {
            var parts = ["  \(PGSQLStatementHelper.quoteIdent(col.name)) \(col.dataType)"]
            if !col.isNullable { parts.append("NOT NULL") }
            if let def = col.defaultValue { parts.append("DEFAULT \(def)") }
            if pkCols.count == 1 && col.isPrimaryKey { parts.append("PRIMARY KEY") }
            lines.append(parts.joined(separator: " "))
        }
        if pkCols.count > 1 {
            lines.append("  PRIMARY KEY (\(pkCols.joined(separator: ", ")))")
        }
        for fk in table.foreignKeys {
            let cname = fk.name ?? "fk_\(table.name)_\(fk.sourceColumn)"
            lines.append("  CONSTRAINT \(PGSQLStatementHelper.quoteIdent(cname)) FOREIGN KEY (\(PGSQLStatementHelper.quoteIdent(fk.sourceColumn))) REFERENCES \(fk.targetTable) (\(PGSQLStatementHelper.quoteIdent(fk.targetColumn)))")
        }
        out.append(lines.joined(separator: ",\n"))
        out.append(");")
        out.append("")
        return out.joined(separator: "\n")
    }
}
