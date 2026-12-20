import Foundation

public enum SQLSchemaSyntax: String, CaseIterable, Codable, Identifiable, Sendable {
    case sql = "sql"
    case dbml = "dbml"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sql: return "SQL DDL"
        case .dbml: return "DBML"
        }
    }

    public var fileExtension: String {
        switch self {
        case .sql: return "sql"
        case .dbml: return "dbml"
        }
    }
}

public enum SQLDialect: String, CaseIterable, Codable, Identifiable, Sendable {
    case postgresql = "postgresql"
    case mysql = "mysql"
    case sqlServer = "sqlserver"
    case oracle = "oracle"
    case sqlite = "sqlite"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .postgresql: return "PostgreSQL"
        case .mysql: return "MySQL"
        case .sqlServer: return "SQL Server"
        case .oracle: return "Oracle"
        case .sqlite: return "SQLite"
        }
    }

    public var shortLabel: String {
        switch self {
        case .postgresql: return "PG"
        case .mysql: return "MySQL"
        case .sqlServer: return "MSSQL"
        case .oracle: return "Oracle"
        case .sqlite: return "SQLite"
        }
    }

    public var commonTypes: [String] {
        switch self {
        case .postgresql:
            return ["uuid", "bigint", "integer", "smallint", "varchar(255)", "text", "numeric(19,4)", "boolean", "timestamptz", "timestamp", "date", "jsonb", "bytea"]
        case .mysql:
            return ["CHAR(36)", "BIGINT", "INT", "SMALLINT", "VARCHAR(255)", "TEXT", "DECIMAL(19,4)", "TINYINT(1)", "DATETIME(6)", "TIMESTAMP", "DATE", "JSON", "BLOB"]
        case .sqlServer:
            return ["UNIQUEIDENTIFIER", "BIGINT", "INT", "SMALLINT", "NVARCHAR(255)", "NVARCHAR(MAX)", "DECIMAL(19,4)", "BIT", "DATETIMEOFFSET", "DATETIME2", "DATE", "VARBINARY(MAX)"]
        case .oracle:
            return ["RAW(16)", "NUMBER(19)", "NUMBER(10)", "VARCHAR2(255)", "CLOB", "NUMBER(19,4)", "NUMBER(1)", "TIMESTAMP WITH TIME ZONE", "DATE", "BLOB"]
        case .sqlite:
            return ["TEXT", "INTEGER", "REAL", "NUMERIC", "BLOB"]
        }
    }
}

/// Format detection, starter templates, and helpers for SQL DDL (`.sql` / `.ddl`) and DBML (`.dbml`) schemas.
public enum SQLDDLSupport {
    public static let extensions: Set<String> = ["sql", "ddl", "dbml"]

    private static let sqlDDLSignatureRegex = try! NSRegularExpression(
        pattern: #"(?im)^\s*(?:create\s+(?:or\s+replace\s+)?(?:unlogged\s+|temp(?:orary)?\s+)?(?:table|type|index|unique\s+index|schema)\b|alter\s+table\b|comment\s+on\s+(?:table|column)\b)"#,
        options: []
    )
    private static let dbmlSignatureRegex = try! NSRegularExpression(
        pattern: #"(?im)^\s*(?:table\s+[A-Za-z0-9_."`\[\]-]+(?:\s+as\s+[A-Za-z0-9_]+)?(?:\s*\[[^\]]*\])?\s*\{|enum\s+[A-Za-z0-9_."`\[\]-]+\s*\{|tablegroup\s+[A-Za-z0-9_."`\[\]-]+(?:\s*\[[^\]]*\])?\s*\{|ref\b[^:\n]*:|project\s+[A-Za-z0-9_."-]+\s*\{)"#,
        options: []
    )
    private static let layoutMetaRegex = try! NSRegularExpression(
        pattern: #"(?:--|//)\s*@topograph-layout\s+(\{.*\})"#,
        options: []
    )

    /// Quickly inspects content prefix to decide whether an untitled or generic buffer contains SQL DDL or DBML.
    public static func isSQLDDLContent(_ content: String) -> Bool {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let sample = String(trimmed.prefix(8192))
        let range = NSRange(location: 0, length: (sample as NSString).length)
        return sqlDDLSignatureRegex.firstMatch(in: sample, range: range) != nil
            || dbmlSignatureRegex.firstMatch(in: sample, range: range) != nil
    }

    public static func detectSyntax(for url: URL?, content: String) -> SQLSchemaSyntax {
        let ext = url?.pathExtension.lowercased() ?? ""
        if ext == "dbml" {
            return .dbml
        }
        if ext == "sql" || ext == "ddl" {
            let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                let sample = String(trimmed.prefix(4096))
                let range = NSRange(location: 0, length: (sample as NSString).length)
                if dbmlSignatureRegex.firstMatch(in: sample, range: range) != nil &&
                   sqlDDLSignatureRegex.firstMatch(in: sample, range: range) == nil {
                    return .dbml
                }
            }
            return .sql
        }
        let sample = String(content.prefix(8192))
        let range = NSRange(location: 0, length: (sample as NSString).length)
        if dbmlSignatureRegex.firstMatch(in: sample, range: range) != nil &&
           sqlDDLSignatureRegex.firstMatch(in: sample, range: range) == nil {
            return .dbml
        }
        return .sql
    }

    public static func detectDialect(from content: String) -> SQLDialect {
        let ns = content as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        if let m = layoutMetaRegex.firstMatch(in: content, range: fullRange), m.numberOfRanges >= 2 {
            let jsonStr = ns.substring(with: m.range(at: 1))
            if let data = jsonStr.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let rawDialect = obj["dialect"] as? String,
               let parsed = SQLDialect(rawValue: rawDialect.lowercased()) {
                return parsed
            }
        }
        let lower = content.prefix(12_000).lowercased()
        if lower.contains("nvarchar") || lower.contains("uniqueidentifier") || lower.contains("[dbo]") || lower.contains("identity(") {
            return .sqlServer
        }
        if lower.contains("varchar2") || lower.contains("number(") || lower.contains("clob") {
            return .oracle
        }
        if lower.contains("auto_increment") || lower.contains("engine=") || lower.contains("tinyint(1)") || lower.contains("`") {
            return .mysql
        }
        if lower.contains("autoincrement") {
            return .sqlite
        }
        return .postgresql
    }

    public static let blankSQLDDL = """
    -- Topograph SQL DDL Schema (PostgreSQL)
    CREATE TABLE entities (
      id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      name varchar(120) NOT NULL,
      created_at timestamptz NOT NULL DEFAULT now()
    );
    """

    public static let blankDBML = """
    // Topograph DBML Schema
    Table entities {
      id uuid [pk, default: `gen_random_uuid()`]
      name varchar(120) [not null]
      created_at timestamptz [not null, default: `now()`]
    }
    """

    public static let starterEcommerceSQLDDL = """
    -- E-Commerce Relational Schema (PostgreSQL)
    CREATE TYPE order_status AS ENUM ('DRAFT', 'CONFIRMED', 'PAID', 'SHIPPED', 'CANCELLED');

    CREATE TABLE users (
      id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      email varchar(255) NOT NULL UNIQUE,
      full_name varchar(120),
      created_at timestamptz NOT NULL DEFAULT now()
    );

    CREATE TABLE accounts (
      id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      user_id uuid NOT NULL,
      currency char(3) NOT NULL DEFAULT 'USD',
      balance_minor bigint NOT NULL DEFAULT 0,
      created_at timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT fk_accounts_users FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE
    );

    CREATE TABLE orders (
      id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      account_id uuid NOT NULL,
      status order_status NOT NULL DEFAULT 'DRAFT',
      total_minor bigint NOT NULL DEFAULT 0,
      created_at timestamptz NOT NULL DEFAULT now(),
      CONSTRAINT fk_orders_accounts FOREIGN KEY (account_id) REFERENCES accounts (id) ON DELETE RESTRICT
    );

    CREATE TABLE order_items (
      id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
      order_id uuid NOT NULL,
      sku varchar(64) NOT NULL,
      quantity integer NOT NULL DEFAULT 1,
      unit_price_minor bigint NOT NULL,
      CONSTRAINT fk_order_items_orders FOREIGN KEY (order_id) REFERENCES orders (id) ON DELETE CASCADE
    );

    CREATE INDEX idx_accounts_user_id ON accounts (user_id);
    CREATE INDEX idx_orders_account_status ON orders (account_id, status);
    CREATE INDEX idx_order_items_order_id ON order_items (order_id);

    COMMENT ON TABLE orders IS 'Customer checkout orders settled against an account';
    COMMENT ON COLUMN accounts.balance_minor IS 'Available balance stored in minor currency units (cents)';
    """

    public static let starterEcommerceDBML = """
    // E-Commerce Relational Schema (DBML)
    Enum order_status {
      DRAFT
      CONFIRMED
      PAID
      SHIPPED
      CANCELLED
    }

    Table users [headercolor: #2563EB] {
      id uuid [pk, default: `gen_random_uuid()`]
      email varchar(255) [not null, unique]
      full_name varchar(120)
      created_at timestamptz [not null, default: `now()`]
    }

    Table accounts [headercolor: #0891B2] {
      id uuid [pk, default: `gen_random_uuid()`]
      user_id uuid [not null, ref: > users.id]
      currency char(3) [not null, default: 'USD']
      balance_minor bigint [not null, default: 0, note: 'Available balance in minor currency units']
      created_at timestamptz [not null, default: `now()`]

      indexes {
        user_id [name: 'idx_accounts_user_id']
      }
    }

    Table orders [headercolor: #059669] {
      id uuid [pk, default: `gen_random_uuid()`]
      account_id uuid [not null]
      status order_status [not null, default: 'DRAFT']
      total_minor bigint [not null, default: 0]
      created_at timestamptz [not null, default: `now()`]

      indexes {
        (account_id, status) [name: 'idx_orders_account_status']
      }
      Note: 'Customer checkout orders settled against an account'
    }

    Table order_items [headercolor: #7C3AED] {
      id uuid [pk, default: `gen_random_uuid()`]
      order_id uuid [not null]
      sku varchar(64) [not null]
      quantity integer [not null, default: 1]
      unit_price_minor bigint [not null]

      indexes {
        order_id [name: 'idx_order_items_order_id']
      }
    }

    Ref fk_orders_accounts: orders.account_id > accounts.id [delete: restrict]
    Ref fk_order_items_orders: order_items.order_id > orders.id [delete: cascade]

    TableGroup Core_Commerce {
      orders
      order_items
    }
    """
}

/// Validates SQL DDL and DBML structural balance (strings, comments, parentheses, braces) with exact 1-based lines.
public enum SQLDDLValidator {
    private static let sqlTableRegex = try! NSRegularExpression(
        pattern: #"(?im)\bcreate\s+(?:or\s+replace\s+)?(?:unlogged\s+|temp(?:orary)?\s+)?table\s+(?:if\s+not\s+exists\s+)?([A-Za-z0-9_."`\[\]-]+)"#,
        options: []
    )
    private static let sqlRefRegex = try! NSRegularExpression(
        pattern: #"(?im)\breferences\s+([A-Za-z0-9_."`\[\]-]+)"#,
        options: []
    )
    private static let dbmlTableRegex = try! NSRegularExpression(
        pattern: #"(?im)^\s*table\s+([A-Za-z0-9_."`\[\]-]+)"#,
        options: []
    )
    private static let dbmlRefRegex = try! NSRegularExpression(
        pattern: #"(?im)(?:^\s*ref\b[^:\n]*:|\bref\s*:)"#,
        options: []
    )

    public static func validate(_ source: String) -> DiagramSyntaxError? {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return DiagramSyntaxError(line: 1, message: "SQL / DBML schema document is empty.")
        }

        let chars = Array(source)
        let count = chars.count
        var i = 0
        var line = 1
        var stack: [(char: Character, line: Int)] = []

        while i < count {
            let ch = chars[i]
            let next: Character? = (i + 1 < count) ? chars[i + 1] : nil

            if ch == "\n" {
                line += 1
                i += 1
                continue
            }

            // Line comments: -- or //
            if (ch == "-" && next == "-") || (ch == "/" && next == "/") {
                i += 2
                while i < count && chars[i] != "\n" {
                    i += 1
                }
                continue
            }

            // Block comments: /* ... */
            if ch == "/" && next == "*" {
                let startLine = line
                i += 2
                var closed = false
                while i < count {
                    if chars[i] == "\n" { line += 1 }
                    if chars[i] == "*" && i + 1 < count && chars[i + 1] == "/" {
                        i += 2
                        closed = true
                        break
                    }
                    i += 1
                }
                if !closed {
                    return DiagramSyntaxError(line: startLine, message: "Unclosed block comment /* ... */.")
                }
                continue
            }

            // Triple-quoted DBML strings: ''' ... '''
            if ch == "'" && i + 2 < count && chars[i + 1] == "'" && chars[i + 2] == "'" {
                let startLine = line
                i += 3
                var closed = false
                while i + 2 < count {
                    if chars[i] == "\n" { line += 1 }
                    if chars[i] == "'" && chars[i + 1] == "'" && chars[i + 2] == "'" {
                        i += 3
                        closed = true
                        break
                    }
                    i += 1
                }
                if !closed {
                    return DiagramSyntaxError(line: startLine, message: "Unclosed multi-line string literal '''.")
                }
                continue
            }

            // Single-quoted string literal
            if ch == "'" {
                let startLine = line
                i += 1
                var closed = false
                while i < count {
                    if chars[i] == "\n" { line += 1 }
                    if chars[i] == "\\" && i + 1 < count {
                        i += 2
                        continue
                    }
                    if chars[i] == "'" {
                        if i + 1 < count && chars[i + 1] == "'" {
                            i += 2
                            continue
                        }
                        i += 1
                        closed = true
                        break
                    }
                    i += 1
                }
                if !closed {
                    return DiagramSyntaxError(line: startLine, message: "Unclosed single-quoted string literal.")
                }
                continue
            }

            // Double-quoted identifier
            if ch == "\"" {
                let startLine = line
                i += 1
                var closed = false
                while i < count {
                    if chars[i] == "\n" {
                        return DiagramSyntaxError(line: startLine, message: "Unclosed double-quoted identifier.")
                    }
                    if chars[i] == "\"" {
                        if i + 1 < count && chars[i + 1] == "\"" {
                            i += 2
                            continue
                        }
                        i += 1
                        closed = true
                        break
                    }
                    i += 1
                }
                if !closed {
                    return DiagramSyntaxError(line: startLine, message: "Unclosed double-quoted identifier.")
                }
                continue
            }

            // Backtick-quoted identifier or DBML expression
            if ch == "`" {
                let startLine = line
                i += 1
                var closed = false
                while i < count {
                    if chars[i] == "\n" { line += 1 }
                    if chars[i] == "`" {
                        i += 1
                        closed = true
                        break
                    }
                    i += 1
                }
                if !closed {
                    return DiagramSyntaxError(line: startLine, message: "Unclosed backtick expression.")
                }
                continue
            }

            // Brackets / Parens / Braces
            if ch == "(" || ch == "{" || ch == "[" {
                stack.append((ch, line))
            } else if ch == ")" || ch == "}" || ch == "]" {
                let expected: Character = (ch == ")") ? "(" : (ch == "}" ? "{" : "[")
                guard let top = stack.popLast() else {
                    return DiagramSyntaxError(line: line, message: "Unexpected closing '\(ch)' without matching '\(expected)'.")
                }
                if top.char != expected {
                    return DiagramSyntaxError(line: line, message: "Mismatched '\(ch)' (expected closing for '\(top.char)' opened at line \(top.line)).")
                }
            }

            i += 1
        }

        if let unclosed = stack.last {
            return DiagramSyntaxError(line: unclosed.line, message: "Unclosed '\(unclosed.char)' opened at line \(unclosed.line).")
        }

        return nil
    }

    public static func quickSummary(_ source: String, url: URL? = nil) -> (syntax: SQLSchemaSyntax, tableCount: Int, relationCount: Int) {
        let syntax = SQLDDLSupport.detectSyntax(for: url, content: source)
        let fullRange = NSRange(location: 0, length: (source as NSString).length)
        if syntax == .dbml {
            let tables = dbmlTableRegex.numberOfMatches(in: source, range: fullRange)
            let refs = dbmlRefRegex.numberOfMatches(in: source, range: fullRange)
            return (.dbml, tables, refs)
        } else {
            let tables = sqlTableRegex.numberOfMatches(in: source, range: fullRange)
            let refs = sqlRefRegex.numberOfMatches(in: source, range: fullRange)
            return (.sql, tables, refs)
        }
    }
}

/// Regex-based syntax highlighter for SQL DDL & DBML reusing Topograph's `HighlightToken` / `PlantUMLTokenKind`.
public enum SQLDDLSyntaxHighlighter {
    private static let layoutPragmaRegex = try! NSRegularExpression(pattern: #"(?:--|//)\s*@topograph-layout\b.*$"#, options: [.anchorsMatchLines])
    private static let blockCommentRegex = try! NSRegularExpression(pattern: #"/\*[\s\S]*?\*/"#, options: [])
    private static let lineCommentRegex = try! NSRegularExpression(pattern: #"(?:--|//).*$"#, options: [.anchorsMatchLines])
    private static let tripleStringRegex = try! NSRegularExpression(pattern: #"'''[\s\S]*?'''"#, options: [])
    private static let singleStringRegex = try! NSRegularExpression(pattern: #"'(?:''|\\.|[^'\\\n])*'"#, options: [])
    private static let backtickExprRegex = try! NSRegularExpression(pattern: #"`[^`\n]*`"#, options: [])
    private static let hexColorRegex = try! NSRegularExpression(pattern: #"#[0-9A-Fa-f]{6}\b|#[0-9A-Fa-f]{3}\b"#, options: [])
    private static let directiveRegex = try! NSRegularExpression(
        pattern: #"\b(?:CREATE|ALTER|DROP|TABLE|VIEW|INDEX|TYPE|SCHEMA|ENUM|CONSTRAINT|PRIMARY|FOREIGN|REFERENCES|UNIQUE|COMMENT|Table|Enum|Ref|TableGroup|Project|Indexes|Note)\b"#,
        options: [.caseInsensitive]
    )
    private static let keywordRegex = try! NSRegularExpression(
        pattern: #"\b(?:ADD|COLUMN|KEY|NOT|NULL|DEFAULT|CHECK|ON|DELETE|UPDATE|CASCADE|SET|RESTRICT|NO|ACTION|IF|EXISTS|AS|IS|USING|WHERE|GENERATED|ALWAYS|BY|IDENTITY|AUTO_INCREMENT|AUTOINCREMENT|UNSIGNED|IN|AND|OR|WITH|TIME|ZONE|headercolor|pk|increment|not null|note|ref|name|type|delete|update)\b"#,
        options: [.caseInsensitive]
    )
    private static let typeRegex = try! NSRegularExpression(
        pattern: #"\b(?:uuid|bigint|bigserial|serial|smallserial|integer|int|int2|int4|int8|smallint|tinyint|mediumint|varchar|varchar2|nvarchar|nvarchar2|char|nchar|character\s+varying|text|clob|nclob|numeric|decimal|number|money|float|double|real|boolean|bool|bit|date|time|timestamp|timestamptz|datetime|datetime2|datetimeoffset|json|jsonb|bytea|blob|raw|varbinary|uniqueidentifier|inet|cidr|macaddr|xml)\b"#,
        options: [.caseInsensitive]
    )
    private static let dbmlOpRegex = try! NSRegularExpression(pattern: #"(?:<>|->|<->|(?<=\s)[<>-](?=\s))"#, options: [])
    private static let numberRegex = try! NSRegularExpression(pattern: #"\b\d+(?:\.\d+)?\b"#, options: [])

    public static func tokenize(_ text: String) -> [HighlightToken] {
        let nsText = text as NSString
        let fullLength = nsText.length
        guard fullLength > 0 else { return [] }

        let fullRange = NSRange(location: 0, length: fullLength)
        var occupied = IndexSet()
        var tokens: [HighlightToken] = []

        func claim(_ regex: NSRegularExpression, kind: PlantUMLTokenKind) {
            for m in regex.matches(in: text, range: fullRange) {
                let r = m.range
                guard r.location != NSNotFound, r.length > 0 else { continue }
                let set = IndexSet(integersIn: r.location..<(r.location + r.length))
                if !occupied.intersection(set).isEmpty { continue }
                occupied.formUnion(set)
                tokens.append(HighlightToken(range: r, kind: kind))
            }
        }

        claim(layoutPragmaRegex, kind: .preprocessor)
        claim(blockCommentRegex, kind: .comment)
        claim(lineCommentRegex, kind: .comment)
        claim(tripleStringRegex, kind: .string)
        claim(singleStringRegex, kind: .string)
        claim(backtickExprRegex, kind: .skinparam)
        claim(hexColorRegex, kind: .colorHex)
        claim(directiveRegex, kind: .directive)
        claim(typeRegex, kind: .typeKeyword)
        claim(keywordRegex, kind: .keyword)
        claim(dbmlOpRegex, kind: .arrow)
        claim(numberRegex, kind: .colorHex)

        return tokens
    }
}

/// Context-aware autocomplete engine for SQL DDL & DBML code editing.
public enum SQLDDLAutocompleteEngine {
    private static let tableExtractRegex = try! NSRegularExpression(
        pattern: #"(?im)(?:create\s+(?:or\s+replace\s+)?(?:unlogged\s+|temp(?:orary)?\s+)?table\s+(?:if\s+not\s+exists\s+)?|^\s*table\s+)([A-Za-z0-9_."`\[\]-]+)"#,
        options: []
    )
    private static let enumExtractRegex = try! NSRegularExpression(
        pattern: #"(?im)(?:create\s+type\s+|^\s*enum\s+)([A-Za-z0-9_."`\[\]-]+)"#,
        options: []
    )

    private static let sqlTypes: [(String, String)] = [
        ("uuid", "128-bit UUID identifier"),
        ("bigint", "64-bit signed integer"),
        ("integer", "32-bit signed integer"),
        ("smallint", "16-bit signed integer"),
        ("varchar(255)", "Variable-length string"),
        ("varchar(64)", "Short variable-length string"),
        ("char(3)", "Fixed-length code (e.g. ISO currency)"),
        ("text", "Unlimited text column"),
        ("numeric(19,4)", "Exact decimal for financial values"),
        ("boolean", "True / false flag"),
        ("timestamptz", "Timestamp with time zone (PostgreSQL)"),
        ("timestamp", "Timestamp without time zone"),
        ("date", "Calendar date"),
        ("jsonb", "Binary JSON document (PostgreSQL)"),
        ("json", "JSON document"),
        ("bytea", "Binary byte array"),
        ("nvarchar(255)", "Unicode string (SQL Server)"),
        ("uniqueidentifier", "UUID identifier (SQL Server)"),
        ("varchar2(255)", "Variable string (Oracle)"),
        ("number(19,4)", "Decimal number (Oracle)")
    ]

    private static let sqlClauses: [(String, String)] = [
        ("PRIMARY KEY", "Column or table primary key"),
        ("NOT NULL", "Disallow NULL values"),
        ("UNIQUE", "Enforce unique values"),
        ("DEFAULT now()", "Default current timestamp"),
        ("DEFAULT gen_random_uuid()", "Default random UUID (PostgreSQL)"),
        ("DEFAULT 0", "Default numeric zero"),
        ("DEFAULT false", "Default boolean false"),
        ("REFERENCES ", "Foreign key target table(column)"),
        ("ON DELETE CASCADE", "Delete child rows when parent is deleted"),
        ("ON DELETE RESTRICT", "Block parent deletion while children exist"),
        ("ON DELETE SET NULL", "Nullify FK when parent is deleted"),
        ("ON UPDATE CASCADE", "Propagate parent key updates"),
        ("CONSTRAINT fk_", "Named foreign key constraint"),
        ("CHECK ()", "Row check constraint"),
        ("GENERATED BY DEFAULT AS IDENTITY", "Auto-incrementing SQL identity column")
    ]

    private static let sqlSnippets: [(String, String, String)] = [
        ("CREATE TABLE", "CREATE TABLE new_table (\n  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),\n  name varchar(120) NOT NULL,\n  created_at timestamptz NOT NULL DEFAULT now()\n);", "Table with UUID PK & created_at"),
        ("ALTER TABLE ADD FK", "ALTER TABLE child_table\n  ADD CONSTRAINT fk_child_parent FOREIGN KEY (parent_id) REFERENCES parent_table (id) ON DELETE CASCADE;", "Named Foreign Key constraint"),
        ("CREATE INDEX", "CREATE INDEX idx_table_col ON table_name (column_name);", "B-tree index"),
        ("CREATE UNIQUE INDEX", "CREATE UNIQUE INDEX uq_table_col ON table_name (column_name);", "Unique index"),
        ("CREATE TYPE ENUM", "CREATE TYPE status_enum AS ENUM ('DRAFT', 'ACTIVE', 'ARCHIVED');", "PostgreSQL Enum type"),
        ("COMMENT ON COLUMN", "COMMENT ON COLUMN table_name.column_name IS 'Description';", "Column documentation comment")
    ]

    private static let dbmlSnippets: [(String, String, String)] = [
        ("Table", "Table new_table {\n  id uuid [pk, default: `gen_random_uuid()`]\n  name varchar(120) [not null]\n  created_at timestamptz [not null, default: `now()`]\n}", "DBML Table block"),
        ("Ref", "Ref fk_child_parent: child.parent_id > parent.id [delete: cascade]", "DBML Foreign Key relationship"),
        ("Enum", "Enum status_enum {\n  DRAFT\n  ACTIVE\n  ARCHIVED\n}", "DBML Enum block"),
        ("TableGroup", "TableGroup Domain_Group {\n  table_a\n  table_b\n}", "DBML visual table group"),
        ("indexes", "indexes {\n  (col_a, col_b) [name: 'idx_name']\n}", "DBML table indexes block")
    ]

    public static func complete(
        in text: String,
        cursorUTF16Offset: Int,
        forceTrigger: Bool
    ) -> (replacementRange: NSRange, items: [CompletionItem]) {
        let nsText = text as NSString
        let clampedOffset = min(max(0, cursorUTF16Offset), nsText.length)
        let lineRange = nsText.lineRange(for: NSRange(location: clampedOffset, length: 0))
        let prefixLen = max(0, clampedOffset - lineRange.location)
        let lineUpToCursor = nsText.substring(with: NSRange(location: lineRange.location, length: prefixLen))

        let tokenRange = trailingTokenRange(in: lineUpToCursor, lineStartOffset: lineRange.location)
        let prefix = nsText.substring(with: tokenRange)
        let trimmedBefore = lineUpToCursor.trimmingCharacters(in: .whitespaces).lowercased()

        let isDBML = SQLDDLSupport.detectSyntax(for: nil, content: text) == .dbml
        let declaredTables = extractDeclaredNames(regex: tableExtractRegex, from: text)
        let declaredEnums = extractDeclaredNames(regex: enumExtractRegex, from: text)

        // 1. After REFERENCES or DBML ref: > / < / -
        if trimmedBefore.contains("references ") || trimmedBefore.contains("ref:") || trimmedBefore.hasPrefix("ref ") {
            var refItems: [CompletionItem] = []
            for tbl in declaredTables {
                if isDBML {
                    refItems.append(CompletionItem(label: "\(tbl).id", insertText: "\(tbl).id", category: .symbol, detail: "Reference \(tbl) primary key"))
                } else {
                    refItems.append(CompletionItem(label: "\(tbl) (id)", insertText: "\(tbl) (id)", category: .symbol, detail: "Reference \(tbl) primary key"))
                }
            }
            let ranked = filterAndRank(refItems, prefix: prefix)
            if !ranked.isEmpty {
                return (tokenRange, ranked)
            }
        }

        if !forceTrigger && prefix.count < 2 {
            return (NSRange(location: clampedOffset, length: 0), [])
        }

        var pool: [CompletionItem] = []

        for tbl in declaredTables where tbl.lowercased() != prefix.lowercased() {
            pool.append(CompletionItem(label: tbl, insertText: tbl, category: .symbol, detail: "Declared table"))
        }
        for en in declaredEnums where en.lowercased() != prefix.lowercased() {
            pool.append(CompletionItem(label: en, insertText: en, category: .symbol, detail: "Declared enum type"))
        }
        for (ty, detail) in sqlTypes {
            pool.append(CompletionItem(label: ty, insertText: ty, category: .keyword, detail: detail))
        }
        if isDBML {
            for (label, insertText, detail) in dbmlSnippets {
                pool.append(CompletionItem(label: label, insertText: insertText, category: .snippet, detail: detail))
            }
            for (kw, detail) in [
                ("pk", "Primary key"),
                ("not null", "Disallow NULL"),
                ("unique", "Unique constraint"),
                ("increment", "Auto increment"),
                ("default: ", "Default value"),
                ("note: ''", "Column note"),
                ("ref: > ", "Inline foreign key reference")
            ] {
                pool.append(CompletionItem(label: kw, insertText: kw, category: .directive, detail: detail))
            }
        } else {
            for (clause, detail) in sqlClauses {
                pool.append(CompletionItem(label: clause, insertText: clause, category: .directive, detail: detail))
            }
            for (label, insertText, detail) in sqlSnippets {
                pool.append(CompletionItem(label: label, insertText: insertText, category: .snippet, detail: detail))
            }
        }

        let ranked = filterAndRank(pool, prefix: prefix)
        return (tokenRange, Array(ranked.prefix(20)))
    }

    private static func extractDeclaredNames(regex: NSRegularExpression, from text: String) -> [String] {
        let fullRange = NSRange(location: 0, length: (text as NSString).length)
        var seen = Set<String>()
        var result: [String] = []
        for match in regex.matches(in: text, range: fullRange) {
            guard match.numberOfRanges >= 2 else { continue }
            let r = match.range(at: 1)
            if r.location != NSNotFound, let swiftRange = Range(r, in: text) {
                let raw = String(text[swiftRange])
                    .replacingOccurrences(of: "\"", with: "")
                    .replacingOccurrences(of: "`", with: "")
                    .replacingOccurrences(of: "[", with: "")
                    .replacingOccurrences(of: "]", with: "")
                if !raw.isEmpty && seen.insert(raw.lowercased()).inserted {
                    result.append(raw)
                }
            }
        }
        return result
    }

    private static func trailingTokenRange(in lineUpToCursor: String, lineStartOffset: Int) -> NSRange {
        let nsLine = lineUpToCursor as NSString
        let len = nsLine.length
        var start = len
        while start > 0 {
            let ch = nsLine.character(at: start - 1)
            guard let scalar = UnicodeScalar(ch) else { break }
            let isTokenChar = CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "."
            if !isTokenChar { break }
            start -= 1
        }
        return NSRange(location: lineStartOffset + start, length: len - start)
    }

    private static func filterAndRank(_ items: [CompletionItem], prefix: String) -> [CompletionItem] {
        let cleanPrefix = prefix.trimmingCharacters(in: .whitespaces).lowercased()
        if cleanPrefix.isEmpty { return items }
        let prefixMatches = items.filter { $0.label.lowercased().hasPrefix(cleanPrefix) }
        let substringMatches = items.filter {
            !$0.label.lowercased().hasPrefix(cleanPrefix) && $0.label.lowercased().contains(cleanPrefix)
        }
        return prefixMatches + substringMatches
    }
}
