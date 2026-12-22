import Foundation

public struct PGDockerConfig: Codable, Equatable, Sendable {
    public var containerName: String
    public var port: Int
    public var user: String
    public var password: String
    public var database: String
    public var sandboxDirectory: String

    public init(
        containerName: String = "pg-sandbox-db",
        port: Int = 5439,
        user: String = "postgres",
        password: String = "postgres",
        database: String = "sandbox",
        sandboxDirectory: String = "\(NSHomeDirectory())/iyb_projects/pg-sandbox"
    ) {
        self.containerName = containerName
        self.port = port
        self.user = user
        self.password = password
        self.database = database
        self.sandboxDirectory = sandboxDirectory
    }

    public var expandedSandboxURL: URL {
        let path = (sandboxDirectory as NSString).expandingTildeInPath
        return URL(fileURLWithPath: path, isDirectory: true)
    }
}

public struct PGLocalMigrationProfile: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var sourcePath: String
    public var database: String
    public var kind: String // "ef-snapshot" | "sql-dir"

    public init(id: String, name: String, sourcePath: String, database: String, kind: String = "ef-snapshot") {
        self.id = id
        self.name = name
        self.sourcePath = sourcePath
        self.database = database
        self.kind = kind
    }

    public var expandedSourceURL: URL {
        URL(fileURLWithPath: (sourcePath as NSString).expandingTildeInPath)
    }
}

public struct PGDockerStatus: Sendable, Equatable {
    public let dockerInstalled: Bool
    public let daemonRunning: Bool
    public let containerRunning: Bool
    public let databases: [String]
    public let message: String

    public init(
        dockerInstalled: Bool,
        daemonRunning: Bool,
        containerRunning: Bool,
        databases: [String] = [],
        message: String
    ) {
        self.dockerInstalled = dockerInstalled
        self.daemonRunning = daemonRunning
        self.containerRunning = containerRunning
        self.databases = databases
        self.message = message
    }
}

public struct PGQueryResult: Sendable, Equatable {
    public let succeeded: Bool
    public let columns: [String]
    public let rows: [[String]]
    public let notices: [String]
    public let errorMessage: String?
    public let errorLine: Int?
    public let durationMs: Int
    public let rowCount: Int
    public let database: String

    public init(
        succeeded: Bool,
        columns: [String] = [],
        rows: [[String]] = [],
        notices: [String] = [],
        errorMessage: String? = nil,
        errorLine: Int? = nil,
        durationMs: Int = 0,
        rowCount: Int = 0,
        database: String = ""
    ) {
        self.succeeded = succeeded
        self.columns = columns
        self.rows = rows
        self.notices = notices
        self.errorMessage = errorMessage
        self.errorLine = errorLine
        self.durationMs = durationMs
        self.rowCount = rowCount
        self.database = database
    }
}

public struct PGColumnNode: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let dataType: String
    public let isNullable: Bool
    public let isPrimaryKey: Bool
    public let foreignKeyTarget: String?

    public init(
        id: String,
        name: String,
        dataType: String,
        isNullable: Bool,
        isPrimaryKey: Bool,
        foreignKeyTarget: String? = nil
    ) {
        self.id = id
        self.name = name
        self.dataType = dataType
        self.isNullable = isNullable
        self.isPrimaryKey = isPrimaryKey
        self.foreignKeyTarget = foreignKeyTarget
    }
}

public struct PGTableNode: Identifiable, Equatable, Sendable {
    public let id: String
    public let schema: String
    public let name: String
    public let tableType: String
    public let columns: [PGColumnNode]

    public init(
        id: String,
        schema: String,
        name: String,
        tableType: String,
        columns: [PGColumnNode]
    ) {
        self.id = id
        self.schema = schema
        self.name = name
        self.tableType = tableType
        self.columns = columns
    }

    public var qualifiedName: String {
        "\(PGSQLStatementHelper.quoteIdent(schema)).\(PGSQLStatementHelper.quoteIdent(name))"
    }

    public var displayQualifiedName: String {
        "\(schema).\(name)"
    }
}

public struct PGSchemaNode: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let tables: [PGTableNode]

    public init(id: String, name: String, tables: [PGTableNode]) {
        self.id = id
        self.name = name
        self.tables = tables
    }
}

public struct PGDatabaseCatalog: Equatable, Sendable {
    public let database: String
    public let schemas: [PGSchemaNode]
    public let loadedAt: Date

    public init(database: String, schemas: [PGSchemaNode], loadedAt: Date = Date()) {
        self.database = database
        self.schemas = schemas
        self.loadedAt = loadedAt
    }

    public var tableCount: Int {
        schemas.reduce(0) { $0 + $1.tables.count }
    }

    public var allTables: [PGTableNode] {
        schemas.flatMap(\.tables)
    }
}

public struct PGQueryHistoryItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let database: String
    public let sql: String
    public let succeeded: Bool
    public let durationMs: Int
    public let rowCount: Int
    public let errorMessage: String?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        database: String,
        sql: String,
        succeeded: Bool,
        durationMs: Int,
        rowCount: Int,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.database = database
        self.sql = sql
        self.succeeded = succeeded
        self.durationMs = durationMs
        self.rowCount = rowCount
        self.errorMessage = errorMessage
    }
}

public enum PGSQLStatementHelper {
    public struct ExtractedStatement: Equatable, Sendable {
        public let sql: String
        public let startLine: Int

        public init(sql: String, startLine: Int) {
            self.sql = sql
            self.startLine = startLine
        }
    }

    private static let pgReserved: Set<String> = [
        "all", "analyse", "analyze", "and", "any", "array", "as", "asc", "authorization",
        "binary", "both", "case", "cast", "check", "collate", "column", "constraint", "create",
        "default", "deferrable", "desc", "distinct", "do", "else", "end", "except", "false",
        "fetch", "for", "foreign", "from", "grant", "group", "having", "in", "initially",
        "intersect", "into", "is", "join", "leading", "left", "limit", "natural", "not", "null",
        "offset", "on", "only", "or", "order", "outer", "over", "primary", "references",
        "returning", "right", "select", "session_user", "similar", "some", "table", "then",
        "to", "trailing", "true", "union", "unique", "user", "using", "when", "where", "window"
    ]

    private static let lowerIdentRegex = try! NSRegularExpression(pattern: #"^[a-z_][a-z0-9_]*$"#)

    public static func quoteIdent(_ name: String) -> String {
        let ns = name as NSString
        let matches = lowerIdentRegex.firstMatch(in: name, range: NSRange(location: 0, length: ns.length)) != nil
        if matches && !pgReserved.contains(name) {
            return name
        }
        return "\"\(name.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    public static func lineNumber(atUTF16Offset offset: Int, in source: String) -> Int {
        let ns = source as NSString
        let clamped = min(max(0, offset), ns.length)
        var line = 1
        var i = 0
        while i < clamped {
            if ns.character(at: i) == 10 { line += 1 }
            i += 1
        }
        return line
    }

    public static func extractStatement(in source: String, selectedRange: NSRange) -> ExtractedStatement {
        let ns = source as NSString
        let totalLen = ns.length
        if totalLen == 0 {
            return ExtractedStatement(sql: "", startLine: 1)
        }

        if selectedRange.length > 0 {
            let loc = min(max(0, selectedRange.location), totalLen)
            let len = min(max(0, selectedRange.length), max(0, totalLen - loc))
            let sub = ns.substring(with: NSRange(location: loc, length: len))
            let trimmed = sub.trimmingCharacters(in: .whitespacesAndNewlines)
            return ExtractedStatement(sql: trimmed, startLine: lineNumber(atUTF16Offset: loc, in: source))
        }

        let caret = min(max(0, selectedRange.location), totalLen)
        let statements = splitStatements(in: source)
        guard !statements.isEmpty else {
            return ExtractedStatement(sql: "", startLine: 1)
        }

        if let hit = statements.first(where: { caret >= $0.startUTF16 && caret <= $0.endUTF16 }) {
            return ExtractedStatement(sql: hit.sql, startLine: hit.startLine)
        }
        if let prev = statements.last(where: { $0.endUTF16 < caret }) {
            return ExtractedStatement(sql: prev.sql, startLine: prev.startLine)
        }
        let first = statements[0]
        return ExtractedStatement(sql: first.sql, startLine: first.startLine)
    }

    private struct StatementSpan {
        let startUTF16: Int
        let endUTF16: Int
        let sql: String
        let startLine: Int
    }

    private static func splitStatements(in source: String) -> [StatementSpan] {
        let units = Array(source.utf16)
        let n = units.count
        var spans: [StatementSpan] = []

        var segStart = 0
        var i = 0
        var inSingle = false
        var inDouble = false
        var inLineComment = false
        var inBlockComment = false
        var dollarTag: [UInt16]?

        func flush(end: Int) {
            guard end > segStart else {
                segStart = end
                return
            }
            let slice = String(utf16CodeUnits: Array(units[segStart..<end]), count: end - segStart)
            let trimmed = slice.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                var leadOffset = segStart
                while leadOffset < end {
                    let u = units[leadOffset]
                    if u == 32 || u == 9 || u == 10 || u == 13 {
                        leadOffset += 1
                    } else {
                        break
                    }
                }
                let startLine = lineNumber(atUTF16Offset: leadOffset, in: source)
                spans.append(StatementSpan(
                    startUTF16: segStart,
                    endUTF16: end,
                    sql: trimmed,
                    startLine: startLine
                ))
            }
            segStart = end
        }

        func matchDollarTag(at idx: Int) -> [UInt16]? {
            guard idx < n && units[idx] == 36 else { return nil }
            var j = idx + 1
            if j < n && units[j] == 36 {
                return [36, 36]
            }
            guard j < n else { return nil }
            let first = units[j]
            let isStart = (first >= 65 && first <= 90) || (first >= 97 && first <= 122) || first == 95
            guard isStart else { return nil }
            j += 1
            while j < n {
                let u = units[j]
                if u == 36 {
                    return Array(units[idx...j])
                }
                let isPart = (u >= 65 && u <= 90) || (u >= 97 && u <= 122) || (u >= 48 && u <= 57) || u == 95
                if !isPart { return nil }
                j += 1
            }
            return nil
        }

        while i < n {
            let u = units[i]
            let next: UInt16 = (i + 1 < n) ? units[i + 1] : 0

            if inLineComment {
                if u == 10 { inLineComment = false }
                i += 1
                continue
            }
            if inBlockComment {
                if u == 42 && next == 47 {
                    inBlockComment = false
                    i += 2
                    continue
                }
                i += 1
                continue
            }
            if let tag = dollarTag {
                if u == 36 && i + tag.count <= n && Array(units[i..<(i + tag.count)]) == tag {
                    dollarTag = nil
                    i += tag.count
                    continue
                }
                i += 1
                continue
            }
            if inSingle {
                if u == 39 {
                    if next == 39 { i += 2; continue }
                    inSingle = false
                }
                i += 1
                continue
            }
            if inDouble {
                if u == 34 {
                    if next == 34 { i += 2; continue }
                    inDouble = false
                }
                i += 1
                continue
            }

            if u == 45 && next == 45 {
                inLineComment = true
                i += 2
                continue
            }
            if u == 47 && next == 42 {
                inBlockComment = true
                i += 2
                continue
            }
            if u == 39 { inSingle = true; i += 1; continue }
            if u == 34 { inDouble = true; i += 1; continue }
            if u == 36, let tag = matchDollarTag(at: i) {
                dollarTag = tag
                i += tag.count
                continue
            }
            if u == 59 {
                flush(end: i + 1)
                i += 1
                continue
            }
            i += 1
        }
        flush(end: n)
        return spans
    }
}

/// Manages local PostgreSQL Docker sandbox containers and executes SQL scripts / queries cleanly.
public enum PGDockerRunner {
    public static let nullSentinel = "__TG_NULL__"
    private static let errorLineRegex = try! NSRegularExpression(pattern: #"LINE\s+(\d+):"#, options: [])

    public static var localProfilesStorageURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("Topograph", isDirectory: true)
            .appendingPathComponent("pg-profiles.json", isDirectory: false)
    }

    public static func loadLocalProfiles() -> [PGLocalMigrationProfile] {
        guard let data = try? Data(contentsOf: localProfilesStorageURL),
              let profiles = try? JSONDecoder().decode([PGLocalMigrationProfile].self, from: data) else {
            return []
        }
        return profiles
    }

    public static func saveLocalProfiles(_ profiles: [PGLocalMigrationProfile]) {
        let url = localProfilesStorageURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(profiles) {
            try? data.write(to: url, options: .atomic)
        }
    }

    public static func findDockerBinary() -> String? {
        let candidates = [
            "/usr/local/bin/docker",
            "/opt/homebrew/bin/docker",
            "/Applications/Docker.app/Contents/Resources/bin/docker",
            "\(NSHomeDirectory())/.docker/bin/docker",
            "/usr/bin/docker"
        ]
        for candidate in candidates {
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    private static func runProcess(
        executable: String,
        arguments: [String],
        cwd: URL? = nil,
        stdinData: Data? = nil,
        envOverrides: [String: String] = [:]
    ) -> (exitCode: Int32, stdout: String, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        if let cwd { proc.currentDirectoryURL = cwd }
        var env = ProcessInfo.processInfo.environment
        let extraPaths = [
            "/usr/local/bin",
            "/opt/homebrew/bin",
            "/Applications/Docker.app/Contents/Resources/bin",
            "\(NSHomeDirectory())/.docker/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin"
        ]
        let currentParts = (env["PATH"] ?? "").split(separator: ":").map(String.init)
        var merged: [String] = []
        for p in extraPaths + currentParts where !p.isEmpty && !merged.contains(p) {
            merged.append(p)
        }
        env["PATH"] = merged.joined(separator: ":")
        for (k, v) in envOverrides { env[k] = v }
        proc.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        var inPipe: Pipe?
        if stdinData != nil {
            let p = Pipe()
            proc.standardInput = p
            inPipe = p
        }

        do {
            try proc.run()
        } catch {
            return (-1, "", error.localizedDescription)
        }

        let group = DispatchGroup()
        let queue = DispatchQueue.global(qos: .userInitiated)
        final class DataBox: @unchecked Sendable {
            var data = Data()
        }
        let outBox = DataBox()
        let errBox = DataBox()

        group.enter()
        queue.async {
            outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        group.enter()
        queue.async {
            errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        if let data = stdinData, let p = inPipe {
            group.enter()
            queue.async {
                p.fileHandleForWriting.write(data)
                try? p.fileHandleForWriting.close()
                group.leave()
            }
        }

        group.wait()
        proc.waitUntilExit()

        return (
            proc.terminationStatus,
            String(data: outBox.data, encoding: .utf8) ?? "",
            String(data: errBox.data, encoding: .utf8) ?? ""
        )
    }

    public static func checkStatus(config: PGDockerConfig) async -> PGDockerStatus {
        await Task.detached(priority: .userInitiated) {
            guard let docker = findDockerBinary() else {
                return PGDockerStatus(
                    dockerInstalled: false,
                    daemonRunning: false,
                    containerRunning: false,
                    message: "Docker CLI not found in /usr/local/bin or /opt/homebrew/bin."
                )
            }

            let info = runProcess(executable: docker, arguments: ["info", "--format", "{{.ServerVersion}}"])
            guard info.exitCode == 0 else {
                return PGDockerStatus(
                    dockerInstalled: true,
                    daemonRunning: false,
                    containerRunning: false,
                    message: "Docker daemon is not running. Start Docker Desktop to test SQL locally."
                )
            }

            let inspect = runProcess(
                executable: docker,
                arguments: ["inspect", "-f", "{{.State.Running}}", config.containerName]
            )
            let isRunning = inspect.exitCode == 0 && inspect.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "true"
            guard isRunning else {
                return PGDockerStatus(
                    dockerInstalled: true,
                    daemonRunning: true,
                    containerRunning: false,
                    message: "Container '\(config.containerName)' is stopped."
                )
            }

            let dbList = runProcess(
                executable: docker,
                arguments: [
                    "exec", "-e", "PGPASSWORD=\(config.password)", config.containerName,
                    "psql", "-U", config.user, "-d", "postgres", "-Atc",
                    "SELECT datname FROM pg_database WHERE datistemplate = false ORDER BY datname;"
                ]
            )
            let dbs = dbList.exitCode == 0
                ? dbList.stdout.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                : []
            return PGDockerStatus(
                dockerInstalled: true,
                daemonRunning: true,
                containerRunning: true,
                databases: dbs,
                message: "PostgreSQL ready on localhost:\(config.port) (\(dbs.count) DBs)"
            )
        }.value
    }

    public static func startContainer(config: PGDockerConfig) async -> (ok: Bool, message: String) {
        await Task.detached(priority: .userInitiated) {
            guard let docker = findDockerBinary() else {
                return (false, "Docker CLI not found.")
            }

            let info = runProcess(executable: docker, arguments: ["info", "--format", "{{.ServerVersion}}"])
            guard info.exitCode == 0 else {
                return (false, "Docker daemon is not running. Open Docker Desktop first, then click Start PG.")
            }

            let composeURL = config.expandedSandboxURL.appendingPathComponent("docker-compose.yml")
            let res: (exitCode: Int32, stdout: String, stderr: String)
            if FileManager.default.fileExists(atPath: composeURL.path) {
                res = runProcess(
                    executable: docker,
                    arguments: ["compose", "up", "-d"],
                    cwd: config.expandedSandboxURL,
                    envOverrides: ["PG_SANDBOX_PORT": "\(config.port)"]
                )
            } else {
                let exists = runProcess(executable: docker, arguments: ["inspect", config.containerName])
                if exists.exitCode == 0 {
                    res = runProcess(executable: docker, arguments: ["start", config.containerName])
                } else {
                    res = runProcess(executable: docker, arguments: [
                        "run", "-d",
                        "--name", config.containerName,
                        "-e", "POSTGRES_USER=\(config.user)",
                        "-e", "POSTGRES_PASSWORD=\(config.password)",
                        "-e", "POSTGRES_DB=\(config.database)",
                        "-p", "\(config.port):5432",
                        "postgres:16-alpine"
                    ])
                }
            }

            guard res.exitCode == 0 else {
                return (false, res.stderr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Failed to start PostgreSQL container." : res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
            }

            // Wait for pg_isready up to 20s
            for _ in 0..<40 {
                let ready = runProcess(executable: docker, arguments: [
                    "exec", config.containerName, "pg_isready", "-U", config.user
                ])
                if ready.exitCode == 0 {
                    return (true, "PostgreSQL container '\(config.containerName)' is ready on localhost:\(config.port).")
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            return (false, "Container started but PostgreSQL did not become ready within 20 seconds.")
        }.value
    }

    public static func stopContainer(config: PGDockerConfig) async -> (ok: Bool, message: String) {
        await Task.detached(priority: .userInitiated) {
            guard let docker = findDockerBinary() else {
                return (false, "Docker CLI not found.")
            }
            let res = runProcess(executable: docker, arguments: ["stop", config.containerName])
            if res.exitCode == 0 {
                return (true, "Stopped container '\(config.containerName)'.")
            }
            let msg = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return (false, msg.isEmpty ? "Failed to stop container '\(config.containerName)'." : msg)
        }.value
    }

    public static func introspectDatabase(_ database: String, config: PGDockerConfig) async -> Result<PGDatabaseCatalog, Error> {
        await Task.detached(priority: .userInitiated) {
            guard let docker = findDockerBinary() else {
                return .failure(NSError(domain: "PGDockerRunner", code: 1, userInfo: [NSLocalizedDescriptionKey: "Docker CLI not found."]))
            }
            let catalogSQL = """
            WITH pk_cols AS (
                SELECT c.conrelid, unnest(c.conkey) AS attnum
                FROM pg_constraint c
                WHERE c.contype = 'p'
            ),
            fk_cols AS (
                SELECT DISTINCT ON (c.conrelid, c.conkey[1])
                    c.conrelid,
                    c.conkey[1] AS attnum,
                    rn.nspname || '.' || rc.relname || '(' || ra.attname || ')' AS fk_target
                FROM pg_constraint c
                JOIN pg_class rc ON rc.oid = c.confrelid
                JOIN pg_namespace rn ON rn.oid = rc.relnamespace
                JOIN pg_attribute ra ON ra.attrelid = c.confrelid AND ra.attnum = c.confkey[1]
                WHERE c.contype = 'f'
                ORDER BY c.conrelid, c.conkey[1], c.conname
            )
            SELECT
                n.nspname,
                cls.relname,
                CASE cls.relkind
                    WHEN 'v' THEN 'VIEW'
                    WHEN 'm' THEN 'MAT VIEW'
                    ELSE 'TABLE'
                END AS table_type,
                a.attname,
                format_type(a.atttypid, a.atttypmod) AS data_type,
                CASE WHEN a.attnotnull THEN 'NO' ELSE 'YES' END AS is_nullable,
                CASE WHEN pk.attnum IS NOT NULL THEN 't' ELSE 'f' END AS is_pk,
                COALESCE(fk.fk_target, '') AS fk_target
            FROM pg_class cls
            JOIN pg_namespace n ON n.oid = cls.relnamespace
            JOIN pg_attribute a ON a.attrelid = cls.oid AND a.attnum > 0 AND NOT a.attisdropped
            LEFT JOIN pk_cols pk ON pk.conrelid = cls.oid AND pk.attnum = a.attnum
            LEFT JOIN fk_cols fk ON fk.conrelid = cls.oid AND fk.attnum = a.attnum
            WHERE cls.relkind IN ('r', 'p', 'v', 'm')
              AND n.nspname NOT IN ('pg_catalog', 'information_schema')
              AND n.nspname NOT LIKE 'pg_toast%'
              AND n.nspname NOT LIKE 'pg_temp%'
            ORDER BY n.nspname, cls.relname, a.attnum;
            """
            let res = runProcess(
                executable: docker,
                arguments: [
                    "exec", "-e", "PGPASSWORD=\(config.password)", config.containerName,
                    "psql", "-U", config.user, "-d", database,
                    "-At", "-F", "\t", "-c", catalogSQL
                ]
            )
            guard res.exitCode == 0 else {
                let msg = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                return .failure(NSError(domain: "PGDockerRunner", code: Int(res.exitCode), userInfo: [
                    NSLocalizedDescriptionKey: msg.isEmpty ? "Schema introspection failed." : msg
                ]))
            }

            var schemaOrder: [String] = []
            var schemaTablesOrder: [String: [String]] = [:]
            var tableMeta: [String: (schema: String, name: String, tableType: String)] = [:]
            var tableColumns: [String: [PGColumnNode]] = [:]

            for line in res.stdout.components(separatedBy: .newlines) {
                if line.isEmpty { continue }
                let cols = line.components(separatedBy: "\t")
                guard cols.count >= 8 else { continue }
                let schema = cols[0]
                let table = cols[1]
                let tableType = cols[2]
                let colName = cols[3]
                let dataType = cols[4]
                let isNullable = cols[5] == "YES"
                let isPK = cols[6] == "t"
                let fkTarget = cols[7].isEmpty ? nil : cols[7]

                let tKey = "\(schema).\(table)"
                if schemaTablesOrder[schema] == nil {
                    schemaOrder.append(schema)
                    schemaTablesOrder[schema] = []
                }
                if tableMeta[tKey] == nil {
                    schemaTablesOrder[schema]?.append(tKey)
                    tableMeta[tKey] = (schema, table, tableType)
                    tableColumns[tKey] = []
                }
                tableColumns[tKey]?.append(PGColumnNode(
                    id: "\(database).\(schema).\(table).\(colName)",
                    name: colName,
                    dataType: dataType,
                    isNullable: isNullable,
                    isPrimaryKey: isPK,
                    foreignKeyTarget: fkTarget
                ))
            }

            let schemas: [PGSchemaNode] = schemaOrder.map { sName in
                let tables = (schemaTablesOrder[sName] ?? []).compactMap { tKey -> PGTableNode? in
                    guard let meta = tableMeta[tKey] else { return nil }
                    return PGTableNode(
                        id: "\(database).\(meta.schema).\(meta.name)",
                        schema: meta.schema,
                        name: meta.name,
                        tableType: meta.tableType,
                        columns: tableColumns[tKey] ?? []
                    )
                }
                return PGSchemaNode(id: "\(database).\(sName)", name: sName, tables: tables)
            }
            return .success(PGDatabaseCatalog(database: database, schemas: schemas, loadedAt: Date()))
        }.value
    }

    public static func ensureDatabase(name: String, config: PGDockerConfig, fresh: Bool) async -> (ok: Bool, message: String) {
        let safeDB = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\"", with: "")
        guard !safeDB.isEmpty else {
            return (false, "Database name cannot be empty.")
        }
        return await Task.detached(priority: .userInitiated) {
            guard let docker = findDockerBinary() else {
                return (false, "Docker CLI not found.")
            }
            if fresh {
                let drop = runProcess(executable: docker, arguments: [
                    "exec", "-e", "PGPASSWORD=\(config.password)", config.containerName,
                    "psql", "-U", config.user, "-d", "postgres", "-v", "ON_ERROR_STOP=1", "-c",
                    "DROP DATABASE IF EXISTS \"\(safeDB)\" WITH (FORCE);"
                ])
                if drop.exitCode != 0 {
                    return (false, drop.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }
            let exists = runProcess(executable: docker, arguments: [
                "exec", "-e", "PGPASSWORD=\(config.password)", config.containerName,
                "psql", "-U", config.user, "-d", "postgres", "-Atc",
                "SELECT 1 FROM pg_database WHERE datname = '\(safeDB.replacingOccurrences(of: "'", with: "''"))';"
            ])
            if exists.stdout.trimmingCharacters(in: .whitespacesAndNewlines) != "1" {
                let create = runProcess(executable: docker, arguments: [
                    "exec", "-e", "PGPASSWORD=\(config.password)", config.containerName,
                    "psql", "-U", config.user, "-d", "postgres", "-v", "ON_ERROR_STOP=1", "-c",
                    "CREATE DATABASE \"\(safeDB)\";"
                ])
                if create.exitCode != 0 {
                    return (false, create.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            }
            return (true, "Database '\(safeDB)' ready.")
        }.value
    }

    public static func executeSQL(_ sql: String, database: String?, config: PGDockerConfig) async -> PGQueryResult {
        let targetDB = (database?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? config.database
        return await Task.detached(priority: .userInitiated) {
            let start = DispatchTime.now()
            guard let docker = findDockerBinary() else {
                return PGQueryResult(succeeded: false, errorMessage: "Docker CLI not found.", database: targetDB)
            }
            guard let inputData = sql.data(using: .utf8) else {
                return PGQueryResult(succeeded: false, errorMessage: "SQL is not valid UTF-8.", database: targetDB)
            }

            let res = runProcess(
                executable: docker,
                arguments: [
                    "exec", "-i", "-e", "PGPASSWORD=\(config.password)", config.containerName,
                    "psql", "-U", config.user, "-d", targetDB,
                    "-v", "ON_ERROR_STOP=1", "--pset=pager=off", "--csv", "-P", "null=\(nullSentinel)"
                ],
                stdinData: inputData
            )
            let elapsedMs = Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)

            let stderrLines = res.stderr
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }

            if res.exitCode != 0 {
                let errText = stderrLines.isEmpty ? res.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : stderrLines.joined(separator: "\n")
                var errLine: Int?
                let nsErr = errText as NSString
                if let m = errorLineRegex.firstMatch(in: errText, range: NSRange(location: 0, length: nsErr.length)) {
                    errLine = Int(nsErr.substring(with: m.range(at: 1)))
                }
                return PGQueryResult(
                    succeeded: false,
                    notices: stderrLines.filter { $0.hasPrefix("NOTICE:") },
                    errorMessage: errText.isEmpty ? "psql exited with code \(res.exitCode)" : errText,
                    errorLine: errLine,
                    durationMs: elapsedMs,
                    rowCount: 0,
                    database: targetDB
                )
            }

            // Parse CSV output if SELECT returned rows; separate command status lines (CREATE TABLE, INSERT, etc.)
            let parsed = parseCSVOutput(res.stdout)
            return PGQueryResult(
                succeeded: true,
                columns: parsed.columns,
                rows: parsed.rows,
                notices: parsed.tags + stderrLines,
                durationMs: elapsedMs,
                rowCount: parsed.rows.count,
                database: targetDB
            )
        }.value
    }

    private static let psqlTagRegex = try! NSRegularExpression(
        pattern: #"^(?:CREATE|ALTER|DROP|INSERT|UPDATE|DELETE|TRUNCATE|COMMENT|DO|SET|BEGIN|COMMIT|ROLLBACK|GRANT|REVOKE|ANALYZE|VACUUM)\b"#,
        options: []
    )

    public static func parseCSVOutput(_ stdout: String) -> (columns: [String], rows: [[String]], tags: [String]) {
        let normalized = stdout.replacingOccurrences(of: "\r\n", with: "\n")
        var dataLines: [String] = []
        var tags: [String] = []
        for line in normalized.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            let ns = trimmed as NSString
            if psqlTagRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) != nil && !trimmed.contains(",") {
                tags.append(trimmed)
            } else {
                dataLines.append(line)
            }
        }
        guard !dataLines.isEmpty else {
            return ([], [], tags)
        }
        let table = parseCSV(dataLines.joined(separator: "\n"))
        guard let header = table.first else {
            return ([], [], tags)
        }
        return (header, Array(table.dropFirst()), tags)
    }

    private static func parseCSV(_ input: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let chars = Array(input)
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 2
                        continue
                    }
                    inQuotes = false
                } else {
                    field.append(ch)
                }
            } else {
                if ch == "\"" {
                    inQuotes = true
                } else if ch == "," {
                    row.append(field)
                    field = ""
                } else if ch == "\n" {
                    row.append(field)
                    rows.append(row)
                    row = []
                    field = ""
                } else {
                    field.append(ch)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }
}
