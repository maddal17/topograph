import Foundation

public struct EFExtractionResult: Sendable, Equatable {
    public let sql: String
    public let schemas: [String]
    public let tableCount: Int
    public let relationCount: Int
    public let enumCount: Int
    public let snapshotCount: Int
    public let warnings: [String]

    public init(
        sql: String,
        schemas: [String],
        tableCount: Int,
        relationCount: Int,
        enumCount: Int,
        snapshotCount: Int,
        warnings: [String]
    ) {
        self.sql = sql
        self.schemas = schemas
        self.tableCount = tableCount
        self.relationCount = relationCount
        self.enumCount = enumCount
        self.snapshotCount = snapshotCount
        self.warnings = warnings
    }
}

/// Static, zero-dependency extractor converting EF Core `*ModelSnapshot.cs` files or raw `.sql` migration
/// directories into executable PostgreSQL copy-image DDL scripts.
public enum EFMigrationExtractor {
    private static let pgSystemColumns: Set<String> = ["xmin", "xmax", "cmin", "cmax", "ctid", "tableoid"]
    private static let clrValueTypes: Set<String> = [
        "int", "long", "short", "byte", "sbyte", "uint", "ulong", "ushort",
        "bool", "decimal", "double", "float", "Guid", "DateTime",
        "DateTimeOffset", "DateOnly", "TimeOnly", "TimeSpan", "char",
        "System.Guid", "System.DateTime", "System.DateTimeOffset",
        "System.DateOnly", "System.TimeOnly", "System.TimeSpan"
    ]
    private static let pgReservedWords: Set<String> = [
        "all", "analyse", "analyze", "and", "any", "array", "as", "asc", "asymmetric",
        "authorization", "binary", "both", "case", "cast", "check", "collate", "column",
        "constraint", "create", "default", "deferrable", "desc", "distinct", "do", "else",
        "end", "except", "false", "fetch", "for", "foreign", "from", "grant", "group",
        "having", "in", "initially", "intersect", "into", "is", "isnull", "join", "leading",
        "left", "limit", "localtime", "localtimestamp", "not", "notnull", "null", "offset",
        "on", "only", "or", "order", "outer", "over", "primary", "references", "returning",
        "right", "select", "session_user", "similar", "some", "symmetric", "table", "then",
        "to", "trailing", "true", "union", "unique", "user", "using", "variadic", "when", "where", "window"
    ]

    private struct ColumnDef {
        var propertyName: String
        var columnName: String
        var sqlType: String
        var notNull: Bool
        var isIdentity: Bool = false
        var isSerial: Bool = false
        var defaultValueSQL: String?
        var comment: String?
        var isSystem: Bool = false
    }

    private struct IndexDef {
        var properties: [String]
        var name: String?
        var unique: Bool
        var filter: String?
        var descendingFlags: [Bool] = []
    }

    private struct CheckDef {
        var name: String
        var expression: String
    }

    private struct KeyDef {
        var name: String?
        var properties: [String]
    }

    private struct ForeignKeyDef {
        var dependentEntity: String
        var principalEntity: String
        var dependentProperties: [String]
        var principalProperties: [String]?
        var constraintName: String?
        var onDelete: String?
    }

    private struct EnumDef {
        var schema: String
        var name: String
        var values: [String]
    }

    private class EntityDef {
        var fullName: String
        var tableName: String?
        var schemaName: String?
        var comment: String?
        var columns: [String: ColumnDef] = [:]
        var columnOrder: [String] = []
        var primaryKey: KeyDef?
        var alternateKeys: [KeyDef] = []
        var indexes: [IndexDef] = []
        var checks: [CheckDef] = []
        var requiredNavigations: Set<String> = []
        var foreignKeys: [ForeignKeyDef] = []

        init(fullName: String) {
            self.fullName = fullName
        }

        func upsertColumn(_ col: ColumnDef) {
            if col.isSystem { return }
            if columns[col.propertyName] == nil {
                if columns.values.contains(where: { $0.columnName == col.columnName }) {
                    return
                }
                columnOrder.append(col.propertyName)
            }
            columns[col.propertyName] = col
        }
    }

    // MARK: - Public Entry Points

    public static func extract(from url: URL, idempotent: Bool = true) throws -> EFExtractionResult {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else {
            throw NSError(domain: "EFMigrationExtractor", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Path not found: \(url.path)"
            ])
        }

        if !isDir.boolValue {
            let content = try String(contentsOf: url, encoding: .utf8)
            if url.pathExtension.lowercased() == "sql" {
                return EFExtractionResult(
                    sql: "-- Combined SQL Migration: \(url.lastPathComponent)\n\n\(content)\n",
                    schemas: [],
                    tableCount: SQLDDLValidator.quickSummary(content, url: url).tableCount,
                    relationCount: SQLDDLValidator.quickSummary(content, url: url).relationCount,
                    enumCount: 0,
                    snapshotCount: 0,
                    warnings: []
                )
            }
            return extractFromSnapshots([(name: url.lastPathComponent, content: content)], idempotent: idempotent)
        }

        // Recursive scan for *ModelSnapshot.cs
        var snapshotFiles: [URL] = []
        var sqlFiles: [URL] = []
        if let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let fileURL as URL in enumerator {
                let pathLower = fileURL.path.lowercased()
                if pathLower.contains("/bin/") || pathLower.contains("/obj/") || pathLower.contains("/node_modules/") {
                    continue
                }
                let name = fileURL.lastPathComponent
                if name.hasSuffix("ModelSnapshot.cs") {
                    snapshotFiles.append(fileURL)
                } else if fileURL.pathExtension.lowercased() == "sql" {
                    sqlFiles.append(fileURL)
                }
            }
        }

        snapshotFiles.sort { $0.path < $1.path }
        sqlFiles.sort { $0.path < $1.path }

        if !snapshotFiles.isEmpty {
            let loaded = try snapshotFiles.map { f in
                (name: f.lastPathComponent, content: try String(contentsOf: f, encoding: .utf8))
            }
            return extractFromSnapshots(loaded, idempotent: idempotent)
        }

        if !sqlFiles.isEmpty {
            var chunks: [String] = ["-- Combined raw SQL migrations from \(url.lastPathComponent)"]
            for f in sqlFiles {
                let body = try String(contentsOf: f, encoding: .utf8)
                chunks.append("\n-- ════════════════════════════════════════\n-- File: \(f.lastPathComponent)\n-- ════════════════════════════════════════\n\(body.trimmingCharacters(in: .whitespacesAndNewlines))\n")
            }
            let combined = chunks.joined(separator: "\n")
            let summary = SQLDDLValidator.quickSummary(combined, url: URL(fileURLWithPath: "/combined.sql"))
            return EFExtractionResult(
                sql: combined,
                schemas: [],
                tableCount: summary.tableCount,
                relationCount: summary.relationCount,
                enumCount: 0,
                snapshotCount: 0,
                warnings: []
            )
        }

        throw NSError(domain: "EFMigrationExtractor", code: 404, userInfo: [
            NSLocalizedDescriptionKey: "No EF Core *ModelSnapshot.cs or .sql migration files found in \(url.path)."
        ])
    }

    public static func extractFromSnapshotContent(_ content: String, name: String = "Snapshot", idempotent: Bool = true) -> EFExtractionResult {
        extractFromSnapshots([(name: name, content: content)], idempotent: idempotent)
    }

    private static func extractFromSnapshots(_ snapshots: [(name: String, content: String)], idempotent: Bool) -> EFExtractionResult {
        var allEnums: [EnumDef] = []
        var allEntities: [String: EntityDef] = [:]
        var entityOrder: [String] = []
        var schemasSet = Set<String>()
        var warnings: [String] = []

        for snap in snapshots {
            let text = snap.content
            let defaultSchema = firstCapture(in: text, pattern: #"\.HasDefaultSchema\(\s*"((?:\\.|[^"\\])*)"\s*\)"#)
                .map(unescapeCSharpString) ?? "public"
            schemasSet.insert(defaultSchema)

            // Parse HasPostgresEnum
            let enumRegex = efEnumRegex
            let ns = text as NSString
            for m in enumRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let enumSchema: String
                if m.range(at: 1).location != NSNotFound {
                    enumSchema = unescapeCSharpString(ns.substring(with: m.range(at: 1)))
                } else {
                    enumSchema = defaultSchema
                }
                let enumName = unescapeCSharpString(ns.substring(with: m.range(at: 2)))
                let valuesBody = ns.substring(with: m.range(at: 3))
                let vals = extractQuotedStrings(from: valuesBody)
                schemasSet.insert(enumSchema)
                allEnums.append(EnumDef(schema: enumSchema, name: enumName, values: vals))
            }

            // Parse all top-level modelBuilder.Entity("...", b => { ... });
            let entityBlocks = extractEntityBlocks(from: text)
            var localEntities: [String: EntityDef] = [:]
            var localOrder: [String] = []

            for blk in entityBlocks {
                let fullName = blk.fullName
                let entity: EntityDef
                if let existing = localEntities[fullName] {
                    entity = existing
                } else {
                    entity = EntityDef(fullName: fullName)
                    entity.schemaName = defaultSchema
                    localEntities[fullName] = entity
                    localOrder.append(fullName)
                }

                let body = blk.body
                if isRelationshipBlock(body) {
                    parseRelationshipBlock(body, varName: blk.varName, entity: entity, defaultSchema: defaultSchema)
                } else {
                    parseEntityDefinitionBlock(body, varName: blk.varName, entity: entity, defaultSchema: defaultSchema)
                }
                if let s = entity.schemaName { schemasSet.insert(s) }
            }

            // Merge into global map (namespaced by defaultSchema+fullName in case two snapshots reuse an entity name)
            for fullName in localOrder {
                let ent = localEntities[fullName]!
                guard ent.tableName != nil else {
                    warnings.append("Skipped entity without ToTable in \(snap.name): \(fullName)")
                    continue
                }
                let key = "\(ent.schemaName ?? defaultSchema)::\(fullName)"
                allEntities[key] = ent
                entityOrder.append(key)
            }

            // Resolve foreign key target keys for this snapshot
            for fullName in localOrder {
                let ent = localEntities[fullName]!
                for idx in ent.foreignKeys.indices {
                    let principalFull = ent.foreignKeys[idx].principalEntity
                    if let pEnt = localEntities[principalFull] {
                        ent.foreignKeys[idx].principalEntity = "\(pEnt.schemaName ?? defaultSchema)::\(principalFull)"
                    } else {
                        ent.foreignKeys[idx].principalEntity = "\(defaultSchema)::\(principalFull)"
                    }
                    ent.foreignKeys[idx].dependentEntity = "\(ent.schemaName ?? defaultSchema)::\(fullName)"
                }
            }
        }

        // Apply Navigation IsRequired() hints to owned JSON columns
        for key in entityOrder {
            let ent = allEntities[key]!
            for navName in ent.requiredNavigations {
                if var col = ent.columns["__json_\(navName)"] {
                    col.notNull = true
                    ent.columns["__json_\(navName)"] = col
                }
            }
        }

        // Emit clean PostgreSQL DDL
        var lines: [String] = []
        lines.append("-- Generated by Topograph EF Core Migration Extractor (PostgreSQL)")
        lines.append("-- Snapshots parsed: \(snapshots.map(\.name).joined(separator: ", "))")
        lines.append("")

        let sortedSchemas = schemasSet.sorted()
        for schema in sortedSchemas where schema != "public" {
            lines.append("CREATE SCHEMA IF NOT EXISTS \(quoteIdent(schema));")
        }
        if sortedSchemas.contains(where: { $0 != "public" }) {
            lines.append("")
        }

        // Enums
        for en in allEnums {
            let qEnum = qualifiedIdent(schema: en.schema, name: en.name)
            let vals = en.values.map { "'\(escapeSQL($0))'" }.joined(separator: ", ")
            if idempotent {
                lines.append("DO $$ BEGIN")
                lines.append("  CREATE TYPE \(qEnum) AS ENUM (\(vals));")
                lines.append("EXCEPTION WHEN duplicate_object THEN NULL;")
                lines.append("END $$;")
            } else {
                lines.append("CREATE TYPE \(qEnum) AS ENUM (\(vals));")
            }
        }
        if !allEnums.isEmpty { lines.append("") }

        var tableCount = 0
        var fkStatements: [String] = []
        var indexStatements: [String] = []
        var commentStatements: [String] = []

        for key in entityOrder {
            guard let ent = allEntities[key], let tableName = ent.tableName else { continue }
            let schema = ent.schemaName ?? "public"
            let qTable = qualifiedIdent(schema: schema, name: tableName)
            tableCount += 1

            var bodyLines: [String] = []
            for propKey in ent.columnOrder {
                guard let col = ent.columns[propKey], !col.isSystem else { continue }
                var parts = ["  \(quoteIdent(col.columnName)) \(col.sqlType)"]
                if col.isIdentity {
                    parts.append("GENERATED BY DEFAULT AS IDENTITY")
                }
                if col.notNull {
                    parts.append("NOT NULL")
                }
                if let def = col.defaultValueSQL, !def.isEmpty {
                    parts.append("DEFAULT \(def)")
                }
                bodyLines.append(parts.joined(separator: " "))

                if let cmt = col.comment, !cmt.isEmpty {
                    commentStatements.append("COMMENT ON COLUMN \(qTable).\(quoteIdent(col.columnName)) IS '\(escapeSQL(cmt))';")
                }
            }

            if let pk = ent.primaryKey, !pk.properties.isEmpty {
                let cols = pk.properties.compactMap { resolveColumnName(prop: $0, in: ent) }.map(quoteIdent)
                if !cols.isEmpty {
                    let pkName = pk.name ?? "pk_\(tableName)"
                    bodyLines.append("  CONSTRAINT \(quoteIdent(pkName)) PRIMARY KEY (\(cols.joined(separator: ", ")))")
                }
            }

            for ak in ent.alternateKeys {
                let cols = ak.properties.compactMap { resolveColumnName(prop: $0, in: ent) }.map(quoteIdent)
                if !cols.isEmpty {
                    let uqName = ak.name ?? "uq_\(tableName)_\(cols.joined(separator: "_").replacingOccurrences(of: "\"", with: ""))"
                    bodyLines.append("  CONSTRAINT \(quoteIdent(uqName)) UNIQUE (\(cols.joined(separator: ", ")))")
                }
            }

            for chk in ent.checks {
                bodyLines.append("  CONSTRAINT \(quoteIdent(chk.name)) CHECK (\(chk.expression))")
            }

            let ifNotExists = idempotent ? "IF NOT EXISTS " : ""
            lines.append("CREATE TABLE \(ifNotExists)\(qTable) (")
            lines.append(bodyLines.joined(separator: ",\n"))
            lines.append(");")
            lines.append("")

            if let tComment = ent.comment, !tComment.isEmpty {
                commentStatements.append("COMMENT ON TABLE \(qTable) IS '\(escapeSQL(tComment))';")
            }

            // Indexes
            for idx in ent.indexes {
                let resolvedCols = idx.properties.compactMap { resolveColumnName(prop: $0, in: ent) }
                guard !resolvedCols.isEmpty else { continue }
                let colExprs = resolvedCols.enumerated().map { (pos, cname) -> String in
                    let isDesc = pos < idx.descendingFlags.count ? idx.descendingFlags[pos] : false
                    return isDesc ? "\(quoteIdent(cname)) DESC" : quoteIdent(cname)
                }
                let uniqueKW = idx.unique ? "UNIQUE " : ""
                let idxName = idx.name ?? "\(idx.unique ? "uq" : "ix")_\(tableName)_\(resolvedCols.joined(separator: "_"))"
                let filterClause = idx.filter.flatMap { $0.isEmpty ? nil : " WHERE \($0)" } ?? ""
                indexStatements.append("CREATE \(uniqueKW)INDEX \(ifNotExists)\(quoteIdent(idxName)) ON \(qTable) (\(colExprs.joined(separator: ", ")))\(filterClause);")
            }

            // Foreign Keys (deferred to ALTER TABLE after all tables exist)
            for fk in ent.foreignKeys {
                guard let principalEnt = allEntities[fk.principalEntity],
                      let principalTable = principalEnt.tableName else {
                    continue
                }
                let depCols = fk.dependentProperties.compactMap { resolveColumnName(prop: $0, in: ent) }.map(quoteIdent)
                let principalProps = fk.principalProperties ?? principalEnt.primaryKey?.properties ?? []
                let refCols = principalProps.compactMap { resolveColumnName(prop: $0, in: principalEnt) }.map(quoteIdent)
                guard !depCols.isEmpty, !refCols.isEmpty, depCols.count == refCols.count else { continue }

                let pSchema = principalEnt.schemaName ?? "public"
                let qPrincipal = qualifiedIdent(schema: pSchema, name: principalTable)
                let fkName = fk.constraintName ?? "fk_\(tableName)_\(principalTable)_\(fk.dependentProperties.joined(separator: "_").lowercased())"
                let onDeleteClause = fk.onDelete.map { " ON DELETE \($0)" } ?? ""
                if idempotent {
                    fkStatements.append("""
                    DO $$ BEGIN
                      ALTER TABLE \(qTable) ADD CONSTRAINT \(quoteIdent(fkName)) FOREIGN KEY (\(depCols.joined(separator: ", "))) REFERENCES \(qPrincipal) (\(refCols.joined(separator: ", ")))\(onDeleteClause);
                    EXCEPTION WHEN duplicate_object THEN NULL;
                    END $$;
                    """)
                } else {
                    fkStatements.append("ALTER TABLE \(qTable) ADD CONSTRAINT \(quoteIdent(fkName)) FOREIGN KEY (\(depCols.joined(separator: ", "))) REFERENCES \(qPrincipal) (\(refCols.joined(separator: ", ")))\(onDeleteClause);")
                }
            }
        }

        if !fkStatements.isEmpty {
            lines.append("-- Foreign Keys")
            lines.append(contentsOf: fkStatements)
            lines.append("")
        }
        if !indexStatements.isEmpty {
            lines.append("-- Indexes")
            lines.append(contentsOf: indexStatements)
            lines.append("")
        }
        if !commentStatements.isEmpty {
            lines.append("-- Comments")
            lines.append(contentsOf: commentStatements)
            lines.append("")
        }

        let sql = lines.joined(separator: "\n").replacingOccurrences(of: "\n\n\n+", with: "\n\n", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
        return EFExtractionResult(
            sql: sql,
            schemas: sortedSchemas,
            tableCount: tableCount,
            relationCount: fkStatements.count,
            enumCount: allEnums.count,
            snapshotCount: snapshots.count,
            warnings: warnings
        )
    }

    // MARK: - Block Extraction Helpers

    private struct EntityBlock {
        let fullName: String
        let varName: String
        let body: String
    }

    private static let efEnumRegex = try! NSRegularExpression(
        pattern: #"HasPostgresEnum\(\s*(?:modelBuilder\s*,\s*)?(?:"((?:\\.|[^"\\])*)"\s*,\s*)?"((?:\\.|[^"\\])*)"\s*,\s*new\s*\[\s*\]\s*\{([^}]*)\}\s*\)"#,
        options: []
    )
    private static let efEntityHeaderRegex = try! NSRegularExpression(
        pattern: #"modelBuilder\.Entity\(\s*"((?:\\.|[^"\\])*)"\s*,\s*([A-Za-z_][A-Za-z0-9_]*)\s*=>\s*\{"#,
        options: []
    )
    private static let efCheckConstraintRegex = try! NSRegularExpression(
        pattern: #"\.HasCheckConstraint\(\s*"((?:\\.|[^"\\])*)"\s*,\s*(@?"(?:\\.|""|[^"\\])*")"#,
        options: []
    )
    private static let efQuotedStringRegex = try! NSRegularExpression(pattern: #""((?:\\.|[^"\\])*)""#, options: [])

    private static func extractEntityBlocks(from text: String) -> [EntityBlock] {
        let headerRegex = efEntityHeaderRegex
        let ns = text as NSString
        var blocks: [EntityBlock] = []
        let chars = Array(text.utf16)

        for m in headerRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let fullName = unescapeCSharpString(ns.substring(with: m.range(at: 1)))
            let varName = ns.substring(with: m.range(at: 2))
            let braceOpenIdx = m.range.location + m.range.length - 1
            guard let braceCloseIdx = findMatchingBrace(in: chars, openIndex: braceOpenIdx) else { continue }
            let bodyRange = NSRange(location: braceOpenIdx + 1, length: max(0, braceCloseIdx - braceOpenIdx - 1))
            let body = ns.substring(with: bodyRange)
            blocks.append(EntityBlock(fullName: fullName, varName: varName, body: body))
        }
        return blocks
    }

    private static func isRelationshipBlock(_ body: String) -> Bool {
        if body.contains(".ToTable(") || body.contains(".Property<") || body.contains(".HasKey(") {
            // Check if it's purely navigation/OwnsOne/HasOne block
            if !body.contains(".ToTable(") && !body.contains(".HasKey(") && (body.contains(".HasOne(") || body.contains(".OwnsOne(") || body.contains(".OwnsMany(")) {
                return true
            }
            return false
        }
        return body.contains(".HasOne(") || body.contains(".OwnsOne(") || body.contains(".Navigation(")
    }

    private static func splitStatements(in body: String) -> [String] {
        var stmts: [String] = []
        let chars = Array(body)
        var buf = ""
        var braceDepth = 0
        var parenDepth = 0
        var inString = false
        var isVerbatim = false
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if inString {
                buf.append(ch)
                if isVerbatim {
                    if ch == "\"" {
                        if i + 1 < chars.count && chars[i + 1] == "\"" {
                            buf.append(chars[i + 1])
                            i += 2
                            continue
                        }
                        inString = false
                        isVerbatim = false
                    }
                } else {
                    if ch == "\\" && i + 1 < chars.count {
                        buf.append(chars[i + 1])
                        i += 2
                        continue
                    }
                    if ch == "\"" { inString = false }
                }
                i += 1
                continue
            }

            if ch == "@" && i + 1 < chars.count && chars[i + 1] == "\"" {
                inString = true
                isVerbatim = true
                buf.append(ch); buf.append(chars[i + 1])
                i += 2
                continue
            }
            if ch == "\"" {
                inString = true
                isVerbatim = false
                buf.append(ch)
                i += 1
                continue
            }
            if ch == "{" { braceDepth += 1 }
            else if ch == "}" { braceDepth = max(0, braceDepth - 1) }
            else if ch == "(" { parenDepth += 1 }
            else if ch == ")" { parenDepth = max(0, parenDepth - 1) }

            if ch == ";" && braceDepth == 0 && parenDepth == 0 {
                let trimmed = buf.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { stmts.append(trimmed) }
                buf = ""
            } else {
                buf.append(ch)
            }
            i += 1
        }
        let tail = buf.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { stmts.append(tail) }
        return stmts
    }

    private static func parseEntityDefinitionBlock(_ body: String, varName: String, entity: EntityDef, defaultSchema: String) {
        let stmts = splitStatements(in: body)
        let escVar = NSRegularExpression.escapedPattern(for: varName)
        let propRegex = try! NSRegularExpression(pattern: "^\(escVar)\\.Property<([^>]+)>\\(\\s*\"((?:\\\\.|[^\"\\\\])*)\"\\s*\\)", options: [])

        for stmt in stmts {
            // Identity / Serial annotations
            if stmt.contains("UseIdentityByDefaultColumn(") {
                if let pName = firstCapture(in: stmt, pattern: #"\.Property<[^>]+>\(\s*"((?:\\.|[^"\\])*)"\s*\)"#) {
                    let key = unescapeCSharpString(pName)
                    if var col = entity.columns[key] { col.isIdentity = true; entity.columns[key] = col }
                }
                continue
            }
            if stmt.contains("UseSerialColumn(") {
                if let pName = firstCapture(in: stmt, pattern: #"\.Property<[^>]+>\(\s*"((?:\\.|[^"\\])*)"\s*\)"#) {
                    let key = unescapeCSharpString(pName)
                    if var col = entity.columns[key] { col.isSerial = true; col.sqlType = serialType(for: col.sqlType); entity.columns[key] = col }
                }
                continue
            }

            // Property chain
            let nsStmt = stmt as NSString
            if let m = propRegex.firstMatch(in: stmt, range: NSRange(location: 0, length: nsStmt.length)) {
                let clrType = nsStmt.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                let propName = unescapeCSharpString(nsStmt.substring(with: m.range(at: 2)))
                let colName = firstCapture(in: stmt, pattern: #"\.HasColumnName\(\s*"((?:\\.|[^"\\])*)"\s*\)"#).map(unescapeCSharpString) ?? propName
                let rawType = firstCapture(in: stmt, pattern: #"\.HasColumnType\(\s*"((?:\\.|[^"\\])*)"\s*\)"#).map(unescapeCSharpString)
                let maxLen = firstCapture(in: stmt, pattern: #"\.HasMaxLength\(\s*(\d+)\s*\)"#).flatMap(Int.init)
                let sqlType = rawType ?? inferPGType(fromCLR: clrType, maxLength: maxLen)
                let isRequired = stmt.contains(".IsRequired()")
                let notNull = isRequired || (!clrType.hasSuffix("?") && clrValueTypes.contains(clrType))
                let isSys = pgSystemColumns.contains(colName.lowercased())

                var defaultSQL: String?
                if let dsql = firstCapture(in: stmt, pattern: #"\.HasDefaultValueSql\(\s*(@?"(?:\\.|""|[^"\\])*")\s*\)"#) {
                    defaultSQL = unescapeAnyCSharpString(dsql)
                } else if let dval = firstCapture(in: stmt, pattern: #"\.HasDefaultValue\(\s*([^)]+)\s*\)"#) {
                    defaultSQL = formatEFDefaultLiteral(dval.trimmingCharacters(in: .whitespaces))
                }

                let comment = firstCapture(in: stmt, pattern: #"\.HasComment\(\s*(@?"(?:\\.|""|[^"\\])*")\s*\)"#).map(unescapeAnyCSharpString)
                let col = ColumnDef(
                    propertyName: propName,
                    columnName: colName,
                    sqlType: sqlType,
                    notNull: notNull,
                    defaultValueSQL: defaultSQL,
                    comment: comment,
                    isSystem: isSys
                )
                entity.upsertColumn(col)
                continue
            }

            // HasKey
            if stmt.hasPrefix("\(varName).HasKey(") {
                if let args = firstParenArgs(in: stmt, after: ".HasKey") {
                    let props = extractQuotedStrings(from: args)
                    let name = firstCapture(in: stmt, pattern: #"\.HasName\(\s*"((?:\\.|[^"\\])*)"\s*\)"#).map(unescapeCSharpString)
                    entity.primaryKey = KeyDef(name: name, properties: props)
                }
                continue
            }

            // HasAlternateKey
            if stmt.hasPrefix("\(varName).HasAlternateKey(") {
                if let args = firstParenArgs(in: stmt, after: ".HasAlternateKey") {
                    let props = extractQuotedStrings(from: args)
                    let name = firstCapture(in: stmt, pattern: #"\.HasName\(\s*"((?:\\.|[^"\\])*)"\s*\)"#).map(unescapeCSharpString)
                    entity.alternateKeys.append(KeyDef(name: name, properties: props))
                }
                continue
            }

            // HasIndex
            if stmt.hasPrefix("\(varName).HasIndex(") {
                if let args = firstParenArgs(in: stmt, after: ".HasIndex") {
                    var props: [String] = []
                    if let arr = firstCapture(in: args, pattern: #"new\[\]\s*\{([^}]*)\}"#) {
                        props = extractQuotedStrings(from: arr)
                    } else {
                        props = extractQuotedStrings(from: args)
                    }
                    let dbName = firstCapture(in: stmt, pattern: #"\.HasDatabaseName\(\s*"((?:\\.|[^"\\])*)"\s*\)"#).map(unescapeCSharpString)
                    let isUnique = stmt.contains(".IsUnique()")
                    let filter = firstCapture(in: stmt, pattern: #"\.HasFilter\(\s*(@?"(?:\\.|""|[^"\\])*")\s*\)"#).map(unescapeAnyCSharpString)
                    var descFlags: [Bool] = []
                    if let descArgs = firstParenArgs(in: stmt, after: ".IsDescending") {
                        let trimmed = descArgs.trimmingCharacters(in: .whitespaces)
                        if trimmed.isEmpty {
                            descFlags = Array(repeating: true, count: props.count)
                        } else {
                            descFlags = trimmed.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) == "true" }
                        }
                    }
                    if !props.isEmpty {
                        entity.indexes.append(IndexDef(properties: props, name: dbName, unique: isUnique, filter: filter, descendingFlags: descFlags))
                    }
                }
                continue
            }

            // ToTable
            if stmt.hasPrefix("\(varName).ToTable(") {
                if let args = firstParenArgs(in: stmt, after: ".ToTable") {
                    let topStrings = extractTopLevelStringArgs(from: args)
                    if let tName = topStrings.first {
                        entity.tableName = tName
                    }
                    if topStrings.count >= 2 {
                        entity.schemaName = topStrings[1]
                    } else if entity.schemaName == nil {
                        entity.schemaName = defaultSchema
                    }
                }
                if let cmt = firstCapture(in: stmt, pattern: #"\.HasComment\(\s*(@?"(?:\\.|""|[^"\\])*")\s*\)"#) {
                    entity.comment = unescapeAnyCSharpString(cmt)
                }
                // Check constraints (supports multi-line C# string concatenation)
                let checkRegex = efCheckConstraintRegex
                let ns = stmt as NSString
                for cm in checkRegex.matches(in: stmt, range: NSRange(location: 0, length: ns.length)) {
                    let cName = unescapeCSharpString(ns.substring(with: cm.range(at: 1)))
                    let cExpr = unescapeAnyCSharpString(ns.substring(with: cm.range(at: 2)))
                    entity.checks.append(CheckDef(name: cName, expression: cExpr))
                }
                continue
            }

            // Handle OwnsOne / Navigation / HasOne when emitted in the same Entity block
            if stmt.hasPrefix("\(varName).OwnsOne(") || stmt.hasPrefix("\(varName).Navigation(") || stmt.hasPrefix("\(varName).HasOne(") {
                parseRelationshipBlock(stmt + ";", varName: varName, entity: entity, defaultSchema: defaultSchema)
                continue
            }
        }
    }

    private static func parseRelationshipBlock(_ body: String, varName: String, entity: EntityDef, defaultSchema: String) {
        let stmts = splitStatements(in: body)
        for stmt in stmts {
            // OwnsOne(..., "NavName", b1 => { ... })
            if stmt.hasPrefix("\(varName).OwnsOne(") {
                if let navName = extractSecondQuotedString(in: stmt, after: ".OwnsOne") {
                    if let jsonCol = firstCapture(in: stmt, pattern: #"\.ToJson\(\s*"((?:\\.|[^"\\])*)"\s*\)"#).map(unescapeCSharpString) {
                        let jsonType = firstCapture(in: stmt, pattern: #"\.ToJson\([^)]*\)\s*\.HasColumnType\(\s*"((?:\\.|[^"\\])*)"\s*\)"#).map(unescapeCSharpString) ?? "jsonb"
                        entity.upsertColumn(ColumnDef(
                            propertyName: "__json_\(navName)",
                            columnName: jsonCol,
                            sqlType: jsonType,
                            notNull: false
                        ))
                    } else if let braceOpen = stmt.firstIndex(of: "{") {
                        let utf16Open = stmt.distance(from: stmt.startIndex, to: braceOpen)
                        let subChars = Array(stmt.utf16)
                        if let closeIdx = findMatchingBrace(in: subChars, openIndex: utf16Open) {
                            let innerNS = stmt as NSString
                            let innerBody = innerNS.substring(with: NSRange(location: utf16Open + 1, length: max(0, closeIdx - utf16Open - 1)))
                            let innerVar = firstCapture(in: stmt, pattern: #",\s*([A-Za-z_][A-Za-z0-9_]*)\s*=>\s*\{"#) ?? "b1"
                            let innerTemp = EntityDef(fullName: "\(entity.fullName).\(navName)")
                            parseEntityDefinitionBlock(innerBody, varName: innerVar, entity: innerTemp, defaultSchema: defaultSchema)
                            var ownerFKProps = Set<String>()
                            if innerBody.contains(".WithOwner("),
                               let fkArgs = firstParenArgs(in: innerBody, after: ".HasForeignKey") {
                                for prop in extractQuotedStrings(from: fkArgs) {
                                    ownerFKProps.insert(prop)
                                }
                            }
                            let existingColumnNames = Set(entity.columns.values.map(\.columnName))
                            for pKey in innerTemp.columnOrder {
                                guard var col = innerTemp.columns[pKey], !col.isSystem else { continue }
                                if ownerFKProps.contains(col.propertyName) { continue }
                                if entity.primaryKey?.properties.contains(col.propertyName) == true { continue }
                                if col.columnName == col.propertyName {
                                    col.columnName = "\(navName)_\(col.propertyName)"
                                }
                                if existingColumnNames.contains(col.columnName) { continue }
                                col.propertyName = "\(navName).\(col.propertyName)"
                                entity.upsertColumn(col)
                            }
                        }
                    }
                }
                continue
            }

            // Navigation("NavName").IsRequired()
            if stmt.hasPrefix("\(varName).Navigation("), stmt.contains(".IsRequired()") {
                if let nav = firstCapture(in: stmt, pattern: #"\.Navigation\(\s*"((?:\\.|[^"\\])*)"\s*\)"#) {
                    entity.requiredNavigations.insert(unescapeCSharpString(nav))
                }
                continue
            }

            // HasOne("Principal", ...)...HasForeignKey(...)
            if stmt.hasPrefix("\(varName).HasOne("), let fkArgs = firstParenArgs(in: stmt, after: ".HasForeignKey") {
                guard let principal = firstCapture(in: stmt, pattern: #"\.HasOne\(\s*"((?:\\.|[^"\\])*)"\s*"#).map(unescapeCSharpString) else {
                    continue
                }
                var depProps = extractQuotedStrings(from: fkArgs)
                // Handle 1:1 overload: HasForeignKey("DependentFullName", "Prop1", ...)
                if depProps.count >= 2 && depProps[0].contains(".") {
                    depProps.removeFirst()
                }
                var principalProps: [String]?
                if let pkArgs = firstParenArgs(in: stmt, after: ".HasPrincipalKey") {
                    var pp = extractQuotedStrings(from: pkArgs)
                    if pp.count >= 2 && pp[0].contains(".") { pp.removeFirst() }
                    if !pp.isEmpty { principalProps = pp }
                }
                let cname = firstCapture(in: stmt, pattern: #"\.HasConstraintName\(\s*"((?:\\.|[^"\\])*)"\s*\)"#).map(unescapeCSharpString)
                let onDelete = firstCapture(in: stmt, pattern: #"\.OnDelete\(\s*DeleteBehavior\.([A-Za-z]+)\s*\)"#).flatMap(mapDeleteBehavior)

                if !depProps.isEmpty {
                    entity.foreignKeys.append(ForeignKeyDef(
                        dependentEntity: entity.fullName,
                        principalEntity: principal,
                        dependentProperties: depProps,
                        principalProperties: principalProps,
                        constraintName: cname,
                        onDelete: onDelete
                    ))
                }
            }
        }
    }

    // MARK: - String & Type Utilities

    private static func resolveColumnName(prop: String, in entity: EntityDef) -> String? {
        if let col = entity.columns[prop] {
            return col.columnName
        }
        return prop
    }

    private static func mapDeleteBehavior(_ behavior: String) -> String? {
        switch behavior {
        case "Cascade", "ClientCascade": return "CASCADE"
        case "Restrict": return "RESTRICT"
        case "SetNull", "ClientSetNull": return "SET NULL"
        case "NoAction": return "NO ACTION"
        default: return nil
        }
    }

    private static func serialType(for type: String) -> String {
        switch type.lowercased() {
        case "bigint", "int8": return "bigserial"
        case "smallint", "int2": return "smallserial"
        default: return "serial"
        }
    }

    private static func inferPGType(fromCLR clr: String, maxLength: Int?) -> String {
        let base = clr.hasSuffix("?") ? String(clr.dropLast()) : clr
        switch base {
        case "int", "System.Int32": return "integer"
        case "long", "System.Int64": return "bigint"
        case "short", "System.Int16": return "smallint"
        case "bool", "System.Boolean": return "boolean"
        case "decimal", "System.Decimal": return "numeric"
        case "double", "System.Double": return "double precision"
        case "float", "System.Single": return "real"
        case "Guid", "System.Guid": return "uuid"
        case "DateTime", "DateTimeOffset", "System.DateTime", "System.DateTimeOffset": return "timestamp with time zone"
        case "DateOnly", "System.DateOnly": return "date"
        case "TimeOnly", "System.TimeOnly": return "time"
        case "byte[]": return "bytea"
        case "string", "System.String":
            if let len = maxLength { return "character varying(\(len))" }
            return "text"
        default:
            return "text"
        }
    }

    private static func formatEFDefaultLiteral(_ raw: String) -> String? {
        if raw == "true" || raw == "false" { return raw }
        if raw.hasPrefix("\"") && raw.hasSuffix("\"") {
            return "'\(escapeSQL(unescapeCSharpString(String(raw.dropFirst().dropLast()))))'"
        }
        // Cast like (short)2 or (byte)0
        let stripped = raw.replacingOccurrences(of: #"^\([A-Za-z]+\)\s*"#, with: "", options: .regularExpression)
        if Double(stripped) != nil { return stripped }
        return nil
    }

    private static func quoteIdent(_ name: String) -> String {
        let simple = name.range(of: #"^[a-z_][a-z0-9_]*$"#, options: .regularExpression) != nil
        if simple && !pgReservedWords.contains(name) {
            return name
        }
        return "\"\(name.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    private static func qualifiedIdent(schema: String, name: String) -> String {
        if schema.isEmpty { return quoteIdent(name) }
        return "\(quoteIdent(schema)).\(quoteIdent(name))"
    }

    private static func escapeSQL(_ str: String) -> String {
        str.replacingOccurrences(of: "'", with: "''")
    }

    private static func unescapeCSharpString(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\\\"", with: "\"")
            .replacingOccurrences(of: "\\\\", with: "\\")
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\r", with: "")
            .replacingOccurrences(of: "\\t", with: "\t")
    }

    private static func unescapeAnyCSharpString(_ token: String) -> String {
        let t = token.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("@\"") && t.hasSuffix("\"") {
            let inner = String(t.dropFirst(2).dropLast())
            return inner.replacingOccurrences(of: "\"\"", with: "\"")
        }
        if t.hasPrefix("\"") && t.hasSuffix("\"") {
            return unescapeCSharpString(String(t.dropFirst().dropLast()))
        }
        return t
    }

    private static func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 2,
              m.range(at: 1).location != NSNotFound else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    private static func extractQuotedStrings(from text: String) -> [String] {
        let regex = efQuotedStringRegex
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            unescapeCSharpString(ns.substring(with: $0.range(at: 1)))
        }
    }

    private static func extractTopLevelStringArgs(from args: String) -> [String] {
        var result: [String] = []
        let chars = Array(args)
        var i = 0
        var depth = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "(" || ch == "{" { depth += 1; i += 1; continue }
            if ch == ")" || ch == "}" { depth = max(0, depth - 1); i += 1; continue }
            if ch == "\"" && depth == 0 {
                i += 1
                var s = ""
                while i < chars.count {
                    if chars[i] == "\\" && i + 1 < chars.count {
                        s.append(chars[i]); s.append(chars[i + 1]); i += 2; continue
                    }
                    if chars[i] == "\"" { i += 1; break }
                    s.append(chars[i]); i += 1
                }
                result.append(unescapeCSharpString(s))
                continue
            }
            if ch == "," && depth == 0 {
                i += 1
                continue
            }
            i += 1
        }
        return result
    }

    private static func extractSecondQuotedString(in text: String, after marker: String) -> String? {
        guard let args = firstParenArgs(in: text, after: marker) else { return nil }
        let items = extractTopLevelStringArgs(from: args)
        return items.count >= 2 ? items[1] : nil
    }

    private static func firstParenArgs(in text: String, after marker: String) -> String? {
        guard let range = text.range(of: marker) else { return nil }
        guard let openIdx = text[range.upperBound...].firstIndex(of: "(") else { return nil }
        let utf16Open = text.distance(from: text.startIndex, to: openIdx)
        let chars = Array(text.utf16)
        var depth = 0
        var inStr = false
        var i = utf16Open
        while i < chars.count {
            let c = chars[i]
            if inStr {
                if c == 92 && i + 1 < chars.count { i += 2; continue } // backslash
                if c == 34 { inStr = false } // "
                i += 1
                continue
            }
            if c == 34 { inStr = true }
            else if c == 40 { depth += 1 } // (
            else if c == 41 { // )
                depth -= 1
                if depth == 0 {
                    let ns = text as NSString
                    return ns.substring(with: NSRange(location: utf16Open + 1, length: max(0, i - utf16Open - 1)))
                }
            }
            i += 1
        }
        return nil
    }

    private static func findMatchingBrace(in utf16: [UInt16], openIndex: Int) -> Int? {
        var depth = 0
        var inStr = false
        var isVerbatim = false
        var i = openIndex
        while i < utf16.count {
            let c = utf16[i]
            if inStr {
                if isVerbatim {
                    if c == 34 {
                        if i + 1 < utf16.count && utf16[i + 1] == 34 { i += 2; continue }
                        inStr = false; isVerbatim = false
                    }
                } else {
                    if c == 92 && i + 1 < utf16.count { i += 2; continue }
                    if c == 34 { inStr = false }
                }
                i += 1
                continue
            }
            if c == 64 && i + 1 < utf16.count && utf16[i + 1] == 34 { // @"
                inStr = true; isVerbatim = true; i += 2; continue
            }
            if c == 34 { inStr = true; isVerbatim = false }
            else if c == 123 { depth += 1 } // {
            else if c == 125 { // }
                depth -= 1
                if depth == 0 { return i }
            }
            i += 1
        }
        return nil
    }
}
