import Foundation

public enum TopographCLI {
    public static let version = "2.0.0"

    private static let handledSubcommands: Set<String> = [
        "render", "validate", "encode", "templates", "extract-ddl", "diff", "promote", "provenance", "impact", "mcp", "help", "--help", "-h", "--version", "-v"
    ]

    public static func shouldHandle(arguments: [String]) -> Bool {
        guard arguments.count >= 2 else { return false }
        return handledSubcommands.contains(arguments[1].lowercased())
    }

    public enum OutputFormat: String, Sendable, Equatable {
        case png
        case jpeg
        case svg

        public var fileExtension: String {
            switch self {
            case .png: return "png"
            case .jpeg: return "jpg"
            case .svg: return "svg"
            }
        }
    }

    public struct RenderCommandOptions: Sendable, Equatable {
        public var inputPath: String?
        public var inlineCode: String?
        public var baseDir: String?
        public var outputPath: String?
        public var format: OutputFormat
        public var scale: Double?
        public var customWidth: Int?
        public var quality: Double
        public var backgroundColorHex: String?
        public var theme: String?
        public var direction: LayoutDirection?
        public var lineType: LineRoutingType?
        public var noShadow: Bool
        public var jsonOutput: Bool

        public init(
            inputPath: String? = nil,
            inlineCode: String? = nil,
            baseDir: String? = nil,
            outputPath: String? = nil,
            format: OutputFormat = .png,
            scale: Double? = nil,
            customWidth: Int? = nil,
            quality: Double = 0.95,
            backgroundColorHex: String? = nil,
            theme: String? = nil,
            direction: LayoutDirection? = nil,
            lineType: LineRoutingType? = nil,
            noShadow: Bool = false,
            jsonOutput: Bool = false
        ) {
            self.inputPath = inputPath
            self.inlineCode = inlineCode
            self.baseDir = baseDir
            self.outputPath = outputPath
            self.format = format
            self.scale = scale
            self.customWidth = customWidth
            self.quality = quality
            self.backgroundColorHex = backgroundColorHex
            self.theme = theme
            self.direction = direction
            self.lineType = lineType
            self.noShadow = noShadow
            self.jsonOutput = jsonOutput
        }
    }

    public struct ValidateCommandOptions: Sendable, Equatable {
        public var inputPath: String?
        public var inlineCode: String?
        public var baseDir: String?
        public var jsonOutput: Bool
        public var runLint: Bool
        public var strictLint: Bool

        public init(
            inputPath: String? = nil,
            inlineCode: String? = nil,
            baseDir: String? = nil,
            jsonOutput: Bool = false,
            runLint: Bool = false,
            strictLint: Bool = false
        ) {
            self.inputPath = inputPath
            self.inlineCode = inlineCode
            self.baseDir = baseDir
            self.jsonOutput = jsonOutput
            self.runLint = runLint
            self.strictLint = strictLint
        }
    }

    public struct EncodeCommandOptions: Sendable, Equatable {
        public var inputPath: String?
        public var inlineCode: String?
        public var jsonOutput: Bool

        public init(inputPath: String? = nil, inlineCode: String? = nil, jsonOutput: Bool = false) {
            self.inputPath = inputPath
            self.inlineCode = inlineCode
            self.jsonOutput = jsonOutput
        }
    }

    public struct TemplatesCommandOptions: Sendable, Equatable {
        public var jsonOutput: Bool

        public init(jsonOutput: Bool = false) {
            self.jsonOutput = jsonOutput
        }
    }

    public struct ExtractDDLCommandOptions: Sendable, Equatable {
        public var inputPath: String
        public var outputPath: String?
        public var idempotent: Bool
        public var jsonOutput: Bool

        public init(inputPath: String, outputPath: String? = nil, idempotent: Bool = true, jsonOutput: Bool = false) {
            self.inputPath = inputPath
            self.outputPath = outputPath
            self.idempotent = idempotent
            self.jsonOutput = jsonOutput
        }
    }

    public struct DiffCommandOptions: Sendable, Equatable {
        public var basePath: String
        public var targetPath: String
        public var outputFormat: String
        public var jsonOutput: Bool
    }

    public struct PromoteCommandOptions: Sendable, Equatable {
        public var paths: [String]
        public var workspacePath: String?
        public var message: String?
        public var createCommit: Bool
        public var jsonOutput: Bool
    }

    public struct ProvenanceCommandOptions: Sendable, Equatable {
        public var path: String
        public var workspacePath: String?
        public var limit: Int
        public var jsonOutput: Bool
    }

    public struct ImpactCommandOptions: Sendable, Equatable {
        public var workspacePath: String
        public var focusFile: String?
        public var jsonOutput: Bool
    }

    public enum CLICommand: Sendable, Equatable {
        case render(RenderCommandOptions)
        case validate(ValidateCommandOptions)
        case encode(EncodeCommandOptions)
        case templates(TemplatesCommandOptions)
        case extractDDL(ExtractDDLCommandOptions)
        case diff(DiffCommandOptions)
        case promote(PromoteCommandOptions)
        case provenance(ProvenanceCommandOptions)
        case impact(ImpactCommandOptions)
        case mcp
        case help
        case version
    }

    public enum CLIParseError: LocalizedError, Sendable, Equatable {
        case invalidArguments(String)

        public var errorDescription: String? {
            switch self {
            case .invalidArguments(let msg):
                return msg
            }
        }
    }

    private enum CLIExecutionError: LocalizedError {
        case ioError(String)

        var errorDescription: String? {
            switch self {
            case .ioError(let msg):
                return msg
            }
        }
    }

    // MARK: - Argument Parsing

    public static func parse(arguments: [String]) throws -> CLICommand {
        guard arguments.count >= 2 else {
            return .help
        }
        let subcommand = arguments[1].lowercased()
        let tail = Array(arguments.dropFirst(2))

        switch subcommand {
        case "help", "--help", "-h":
            return .help
        case "--version", "-v":
            return .version
        case "render":
            return try parseRender(tail)
        case "validate":
            return try parseValidate(tail)
        case "encode":
            return try parseEncode(tail)
        case "templates":
            return try parseTemplates(tail)
        case "extract-ddl":
            return try parseExtractDDL(tail)
        case "diff":
            return try parseDiff(tail)
        case "promote":
            return try parsePromote(tail)
        case "provenance":
            return try parseProvenance(tail)
        case "impact":
            return try parseImpact(tail)
        case "mcp":
            return .mcp
        default:
            throw CLIParseError.invalidArguments("Unknown subcommand '\(arguments[1])'. Run `topograph --help` for usage.")
        }
    }

    private static func parseRender(_ args: [String]) throws -> CLICommand {
        var inputPath: String?
        var inlineCode: String?
        var baseDir: String?
        var outputPath: String?
        var explicitFormat: OutputFormat?
        var scale: Double?
        var customWidth: Int?
        var quality: Double = 0.95
        var backgroundColorHex: String?
        var theme: String?
        var direction: LayoutDirection?
        var lineType: LineRoutingType?
        var noShadow = false
        var jsonOutput = false

        var idx = 0
        while idx < args.count {
            let arg = args[idx]
            switch arg {
            case "-h", "--help":
                return .help
            case "-i", "--input":
                let val = try requireValue(for: arg, args: args, idx: &idx)
                try assignInputPath(val, inputPath: &inputPath, inlineCode: &inlineCode)
            case "--code":
                let val = try requireValue(for: arg, args: args, idx: &idx)
                try assignInlineCode(val, inputPath: &inputPath, inlineCode: &inlineCode)
            case "--base-dir":
                baseDir = try requireValue(for: arg, args: args, idx: &idx)
            case "-o", "--output":
                outputPath = try requireValue(for: arg, args: args, idx: &idx)
            case "-f", "--format":
                let val = try requireValue(for: arg, args: args, idx: &idx).lowercased()
                switch val {
                case "png": explicitFormat = .png
                case "jpg", "jpeg": explicitFormat = .jpeg
                case "svg": explicitFormat = .svg
                default:
                    throw CLIParseError.invalidArguments("Unsupported format '\(val)'. Expected png, jpeg, or svg.")
                }
            case "--scale":
                let val = try requireValue(for: arg, args: args, idx: &idx)
                guard let parsed = Double(val), parsed >= 1.0 && parsed <= 8.0 else {
                    throw CLIParseError.invalidArguments("Invalid --scale '\(val)'. Expected a number between 1.0 and 8.0.")
                }
                scale = parsed
            case "--width":
                let val = try requireValue(for: arg, args: args, idx: &idx)
                guard let parsed = Int(val), parsed >= 200 && parsed <= 10000 else {
                    throw CLIParseError.invalidArguments("Invalid --width '\(val)'. Expected an integer between 200 and 10000.")
                }
                customWidth = parsed
            case "--quality":
                let val = try requireValue(for: arg, args: args, idx: &idx)
                guard let parsed = Double(val), parsed >= 0.5 && parsed <= 1.0 else {
                    throw CLIParseError.invalidArguments("Invalid --quality '\(val)'. Expected a number between 0.5 and 1.0.")
                }
                quality = parsed
            case "--background":
                let val = try requireValue(for: arg, args: args, idx: &idx)
                guard let normalized = DiagramParamsSyncEngine.normalizeHex(val) else {
                    throw CLIParseError.invalidArguments("Invalid --background '\(val)'. Expected a 3- or 6-digit hex color (e.g. #FFFFFF).")
                }
                backgroundColorHex = normalized
            case "--theme":
                theme = try requireValue(for: arg, args: args, idx: &idx)
            case "--direction":
                let val = try requireValue(for: arg, args: args, idx: &idx).lowercased()
                switch val {
                case "tb", "top-to-bottom", "top_to_bottom": direction = .topToBottom
                case "lr", "left-to-right", "left_to_right": direction = .leftToRight
                default:
                    throw CLIParseError.invalidArguments("Invalid --direction '\(val)'. Expected 'tb' or 'lr'.")
                }
            case "--linetype":
                let val = try requireValue(for: arg, args: args, idx: &idx).lowercased()
                switch val {
                case "curved": lineType = .curvedDefault
                case "ortho", "orthogonal": lineType = .orthogonal
                case "polyline": lineType = .polyline
                default:
                    throw CLIParseError.invalidArguments("Invalid --linetype '\(val)'. Expected curved, ortho, or polyline.")
                }
            case "--no-shadow":
                noShadow = true
            case "--json":
                jsonOutput = true
            default:
                if arg.hasPrefix("-") && arg != "-" {
                    throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `render`.")
                }
                try assignInputPath(arg, inputPath: &inputPath, inlineCode: &inlineCode)
            }
            idx += 1
        }

        if inputPath == nil && inlineCode == nil {
            throw CLIParseError.invalidArguments("Missing input for `render`. Provide `<file.puml>`, `-i <path>`, `-i -`, or `--code \"...\"`.")
        }

        if scale != nil && customWidth != nil {
            throw CLIParseError.invalidArguments("Flags --scale and --width are mutually exclusive.")
        }

        let resolvedFormat: OutputFormat
        if let explicitFormat {
            resolvedFormat = explicitFormat
        } else if let outputPath, outputPath != "-" {
            switch URL(fileURLWithPath: outputPath).pathExtension.lowercased() {
            case "jpg", "jpeg": resolvedFormat = .jpeg
            case "svg": resolvedFormat = .svg
            default: resolvedFormat = .png
            }
        } else {
            resolvedFormat = .png
        }

        if outputPath == "-" && jsonOutput {
            throw CLIParseError.invalidArguments("Cannot combine `-o -` (binary stdout) with `--json`.")
        }

        let resolvedOutputPath: String
        if let outputPath {
            resolvedOutputPath = outputPath
        } else if let inputPath, inputPath != "-" {
            let inputURL = URL(fileURLWithPath: inputPath)
            let dir = inputURL.deletingLastPathComponent()
            let stem = inputURL.deletingPathExtension().lastPathComponent
            resolvedOutputPath = dir.appendingPathComponent("\(stem).\(resolvedFormat.fileExtension)").path
        } else {
            throw CLIParseError.invalidArguments("When reading from stdin or `--code`, `-o/--output <path>` (or `-o -`) is required.")
        }

        return .render(RenderCommandOptions(
            inputPath: inputPath,
            inlineCode: inlineCode,
            baseDir: baseDir,
            outputPath: resolvedOutputPath,
            format: resolvedFormat,
            scale: scale,
            customWidth: customWidth,
            quality: quality,
            backgroundColorHex: backgroundColorHex,
            theme: theme,
            direction: direction,
            lineType: lineType,
            noShadow: noShadow,
            jsonOutput: jsonOutput
        ))
    }

    private static func parseValidate(_ args: [String]) throws -> CLICommand {
        var inputPath: String?
        var inlineCode: String?
        var baseDir: String?
        var jsonOutput = false
        var runLint = false
        var strictLint = false

        var idx = 0
        while idx < args.count {
            let arg = args[idx]
            switch arg {
            case "-h", "--help":
                return .help
            case "-i", "--input":
                let val = try requireValue(for: arg, args: args, idx: &idx)
                try assignInputPath(val, inputPath: &inputPath, inlineCode: &inlineCode)
            case "--code":
                let val = try requireValue(for: arg, args: args, idx: &idx)
                try assignInlineCode(val, inputPath: &inputPath, inlineCode: &inlineCode)
            case "--base-dir":
                baseDir = try requireValue(for: arg, args: args, idx: &idx)
            case "--json":
                jsonOutput = true
            case "--lint":
                runLint = true
            case "--strict":
                strictLint = true
                runLint = true
            default:
                if arg.hasPrefix("-") && arg != "-" {
                    throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `validate`.")
                }
                try assignInputPath(arg, inputPath: &inputPath, inlineCode: &inlineCode)
            }
            idx += 1
        }

        if inputPath == nil && inlineCode == nil {
            throw CLIParseError.invalidArguments("Missing input for `validate`. Provide `<file-or-dir>`, `-i <path>`, `-i -`, or `--code \"...\"`.")
        }

        return .validate(ValidateCommandOptions(
            inputPath: inputPath,
            inlineCode: inlineCode,
            baseDir: baseDir,
            jsonOutput: jsonOutput,
            runLint: runLint,
            strictLint: strictLint
        ))
    }

    private static func parseEncode(_ args: [String]) throws -> CLICommand {
        var inputPath: String?
        var inlineCode: String?
        var jsonOutput = false

        var idx = 0
        while idx < args.count {
            let arg = args[idx]
            switch arg {
            case "-h", "--help":
                return .help
            case "-i", "--input":
                let val = try requireValue(for: arg, args: args, idx: &idx)
                try assignInputPath(val, inputPath: &inputPath, inlineCode: &inlineCode)
            case "--code":
                let val = try requireValue(for: arg, args: args, idx: &idx)
                try assignInlineCode(val, inputPath: &inputPath, inlineCode: &inlineCode)
            case "--json":
                jsonOutput = true
            default:
                if arg.hasPrefix("-") && arg != "-" {
                    throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `encode`.")
                }
                try assignInputPath(arg, inputPath: &inputPath, inlineCode: &inlineCode)
            }
            idx += 1
        }

        if inputPath == nil && inlineCode == nil {
            throw CLIParseError.invalidArguments("Missing input for `encode`. Provide `<file.puml>`, `-i <path>`, `-i -`, or `--code \"...\"`.")
        }

        return .encode(EncodeCommandOptions(
            inputPath: inputPath,
            inlineCode: inlineCode,
            jsonOutput: jsonOutput
        ))
    }

    private static func parseTemplates(_ args: [String]) throws -> CLICommand {
        var jsonOutput = false
        for arg in args {
            switch arg {
            case "-h", "--help":
                return .help
            case "--json":
                jsonOutput = true
            default:
                throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `templates`.")
            }
        }
        return .templates(TemplatesCommandOptions(jsonOutput: jsonOutput))
    }

    private static func parseExtractDDL(_ args: [String]) throws -> CLICommand {
        var inputPath: String?
        var outputPath: String?
        var idempotent = true
        var jsonOutput = false
        var idx = 0
        while idx < args.count {
            let arg = args[idx]
            switch arg {
            case "-h", "--help":
                return .help
            case "-o", "--output":
                outputPath = try requireValue(for: arg, args: args, idx: &idx)
            case "--idempotent":
                idempotent = true
            case "--no-idempotent":
                idempotent = false
            case "--json":
                jsonOutput = true
            default:
                if arg.hasPrefix("-") {
                    throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `extract-ddl`.")
                }
                if inputPath != nil {
                    throw CLIParseError.invalidArguments("Only one input path may be specified for `extract-ddl`.")
                }
                inputPath = arg
            }
            idx += 1
        }
        guard let inputPath else {
            throw CLIParseError.invalidArguments("Missing input path for `extract-ddl`. Provide a `*ModelSnapshot.cs` file or migrations directory.")
        }
        return .extractDDL(ExtractDDLCommandOptions(inputPath: inputPath, outputPath: outputPath, idempotent: idempotent, jsonOutput: jsonOutput))
    }

    private static func parseDiff(_ args: [String]) throws -> CLICommand {
        var positionals: [String] = []
        var format = "markdown"
        var jsonOutput = false
        var idx = 0
        while idx < args.count {
            let arg = args[idx]
            switch arg {
            case "-h", "--help": return .help
            case "--format", "-f":
                format = try requireValue(for: arg, args: args, idx: &idx).lowercased()
            case "--json":
                jsonOutput = true
                format = "json"
            default:
                if arg.hasPrefix("-") { throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `diff`.") }
                positionals.append(arg)
            }
            idx += 1
        }
        guard positionals.count == 2 else {
            throw CLIParseError.invalidArguments("Usage: topograph diff <base> <target> [--format json|markdown] [--json]")
        }
        return .diff(DiffCommandOptions(basePath: positionals[0], targetPath: positionals[1], outputFormat: format, jsonOutput: jsonOutput))
    }

    private static func parsePromote(_ args: [String]) throws -> CLICommand {
        var paths: [String] = []
        var workspacePath: String?
        var message: String?
        var createCommit = true
        var jsonOutput = false
        var idx = 0
        while idx < args.count {
            let arg = args[idx]
            switch arg {
            case "-h", "--help": return .help
            case "--workspace", "-w":
                workspacePath = try requireValue(for: arg, args: args, idx: &idx)
            case "--message", "-m":
                message = try requireValue(for: arg, args: args, idx: &idx)
            case "--no-commit":
                createCommit = false
            case "--json":
                jsonOutput = true
            default:
                if arg.hasPrefix("-") { throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `promote`.") }
                paths.append(arg)
            }
            idx += 1
        }
        guard !paths.isEmpty else {
            throw CLIParseError.invalidArguments("Usage: topograph promote <sandbox-file-or-dir>... [--workspace <dir>] [--message <msg>] [--no-commit] [--json]")
        }
        return .promote(PromoteCommandOptions(paths: paths, workspacePath: workspacePath, message: message, createCommit: createCommit, jsonOutput: jsonOutput))
    }

    private static func parseProvenance(_ args: [String]) throws -> CLICommand {
        var path: String?
        var workspacePath: String?
        var limit = 15
        var jsonOutput = false
        var idx = 0
        while idx < args.count {
            let arg = args[idx]
            switch arg {
            case "-h", "--help": return .help
            case "--workspace", "-w":
                workspacePath = try requireValue(for: arg, args: args, idx: &idx)
            case "--limit", "-n":
                let val = try requireValue(for: arg, args: args, idx: &idx)
                limit = max(1, Int(val) ?? 15)
            case "--json":
                jsonOutput = true
            default:
                if arg.hasPrefix("-") { throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `provenance`.") }
                path = arg
            }
            idx += 1
        }
        guard let path else {
            throw CLIParseError.invalidArguments("Usage: topograph provenance <file-or-dir> [--workspace <dir>] [--limit N] [--json]")
        }
        return .provenance(ProvenanceCommandOptions(path: path, workspacePath: workspacePath, limit: limit, jsonOutput: jsonOutput))
    }

    private static func parseImpact(_ args: [String]) throws -> CLICommand {
        var workspacePath: String?
        var focusFile: String?
        var jsonOutput = false
        var idx = 0
        while idx < args.count {
            let arg = args[idx]
            switch arg {
            case "-h", "--help": return .help
            case "--file", "-f":
                focusFile = try requireValue(for: arg, args: args, idx: &idx)
            case "--json":
                jsonOutput = true
            default:
                if arg.hasPrefix("-") { throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `impact`.") }
                workspacePath = arg
            }
            idx += 1
        }
        guard let workspacePath else {
            throw CLIParseError.invalidArguments("Usage: topograph impact <workspace-dir> [--file <rel-path>] [--json]")
        }
        return .impact(ImpactCommandOptions(workspacePath: workspacePath, focusFile: focusFile, jsonOutput: jsonOutput))
    }

    private static func requireValue(for flag: String, args: [String], idx: inout Int) throws -> String {
        let nextIdx = idx + 1
        guard nextIdx < args.count else {
            throw CLIParseError.invalidArguments("Flag '\(flag)' requires a value.")
        }
        idx = nextIdx
        return args[nextIdx]
    }

    private static func assignInputPath(_ path: String, inputPath: inout String?, inlineCode: inout String?) throws {
        if inlineCode != nil {
            throw CLIParseError.invalidArguments("Input file (`\(path)`) and `--code` are mutually exclusive.")
        }
        if inputPath != nil {
            throw CLIParseError.invalidArguments("Only one input source may be specified.")
        }
        inputPath = path
    }

    private static func assignInlineCode(_ code: String, inputPath: inout String?, inlineCode: inout String?) throws {
        if inputPath != nil {
            throw CLIParseError.invalidArguments("`--code` and file/stdin input are mutually exclusive.")
        }
        if inlineCode != nil {
            throw CLIParseError.invalidArguments("`--code` may only be specified once.")
        }
        inlineCode = code
    }

    // MARK: - Execution

    public static func run(arguments: [String], stdinData: Data? = nil) async -> Int32 {
        let wantsJSON = arguments.contains("--json")
        do {
            let command = try parse(arguments: arguments)
            switch command {
            case .help:
                print(helpText)
                return 0
            case .version:
                print("topograph \(version)")
                return 0
            case .templates(let opts):
                let store = TemplateStore()
                let list = store.loadTemplates()
                if opts.jsonOutput {
                    let payload: [[String: Any]] = list.map { tpl in
                        [
                            "id": tpl.id,
                            "name": tpl.name,
                            "kind": tpl.kind.rawValue,
                            "isBuiltIn": tpl.isBuiltIn
                        ]
                    }
                    printJSON(["ok": true, "count": list.count, "templates": payload])
                } else {
                    for tpl in list {
                        let origin = tpl.isBuiltIn ? "built-in" : "custom"
                        print("\(tpl.id)\t\(tpl.kind.rawValue)\t\(origin)\t\(tpl.name)")
                    }
                }
                return 0
            case .encode(let opts):
                let loaded = try loadSource(
                    inputPath: opts.inputPath,
                    inlineCode: opts.inlineCode,
                    baseDir: nil,
                    stdinData: stdinData
                )
                let encoded = PlantUMLTranscoder.prepareAndEncode(loaded.source)
                if opts.jsonOutput {
                    printJSON([
                        "ok": true,
                        "encoded": encoded.encoded,
                        "leadingTrimmedLines": encoded.leadingTrimmedLines
                    ])
                } else {
                    print(encoded.encoded)
                }
                return 0
            case .validate(let opts):
                return await executeValidate(opts, stdinData: stdinData)
            case .render(let opts):
                return await executeRender(opts, stdinData: stdinData)
            case .extractDDL(let opts):
                return executeExtractDDL(opts)
            case .diff(let opts):
                return executeDiff(opts)
            case .promote(let opts):
                return executePromote(opts)
            case .provenance(let opts):
                return executeProvenance(opts)
            case .impact(let opts):
                return executeImpact(opts)
            case .mcp:
                let server = TopographMCPServer()
                return await server.runStdio()
            }
        } catch {
            return handleError(error, jsonOutput: wantsJSON)
        }
    }

    private static func executeValidate(_ opts: ValidateCommandOptions, stdinData: Data?) async -> Int32 {
        // Directory mode: run workspace design-code lint across all supported files
        if let inputPath = opts.inputPath, inputPath != "-" {
            let dirURL = URL(fileURLWithPath: (inputPath as NSString).expandingTildeInPath).standardizedFileURL
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: dirURL.path, isDirectory: &isDir), isDir.boolValue {
                let scan = WorkspaceScanner.scan(rootURL: dirURL)
                let (cfg, _) = TopographLintConfig.load(workspaceURL: dirURL)
                let files = WorkspaceLintEngine.collectFiles(from: scan.rootNode, ignoredPaths: cfg.ignoredPaths)
                let report = WorkspaceLintEngine.lintWorkspace(rootURL: dirURL, files: files, config: cfg)
                let failed = report.errorCount > 0 || (opts.strictLint && report.warningCount > 0)
                if opts.jsonOutput {
                    let issuePayloads: [[String: Any]] = report.issues.map { issue in
                        var d: [String: Any] = [
                            "ruleID": issue.ruleID,
                            "severity": issue.severity.rawValue,
                            "file": issue.relativePath,
                            "line": issue.line,
                            "message": issue.message
                        ]
                        if let suggestion = issue.suggestion {
                            d["suggestion"] = suggestion
                        }
                        return d
                    }
                    printJSON([
                        "ok": !failed,
                        "mode": "workspace-lint",
                        "workspacePath": report.workspacePath,
                        "scannedFiles": report.scannedFileCount,
                        "errorCount": report.errorCount,
                        "warningCount": report.warningCount,
                        "infoCount": report.infoCount,
                        "durationMs": report.durationMs,
                        "issues": issuePayloads
                    ])
                } else {
                    for issue in report.issues {
                        print("[\(issue.severity.rawValue.uppercased())] \(issue.relativePath):\(issue.line) [\(issue.ruleID)] \(issue.message)")
                    }
                    print("Scanned \(report.scannedFileCount) file(s): \(report.errorCount) error(s), \(report.warningCount) warning(s), \(report.infoCount) info (\(report.durationMs) ms)")
                }
                return failed ? 2 : 0
            }
        }

        let service = PlantUMLRenderService()
        do {
            let loaded = try loadSource(
                inputPath: opts.inputPath,
                inlineCode: opts.inlineCode,
                baseDir: opts.baseDir,
                stdinData: stdinData
            )

            func finishWithOptionalLint(basePayload: [String: Any], humanMessage: String) -> Int32 {
                guard opts.runLint, let docURL = loaded.documentURL else {
                    if opts.jsonOutput {
                        printJSON(basePayload)
                    } else {
                        print(humanMessage)
                    }
                    return 0
                }
                let rootDir = opts.baseDir.map { URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL } ?? docURL.deletingLastPathComponent()
                let (cfg, _) = TopographLintConfig.load(workspaceURL: rootDir)
                let lintIssues = WorkspaceLintEngine.lintFile(url: docURL, content: loaded.source, workspaceRoot: rootDir, config: cfg)
                let errCount = lintIssues.filter { $0.severity == .error }.count
                let warnCount = lintIssues.filter { $0.severity == .warning }.count
                let failed = errCount > 0 || (opts.strictLint && warnCount > 0)
                if opts.jsonOutput {
                    var payload = basePayload
                    payload["ok"] = !failed
                    payload["lintErrorCount"] = errCount
                    payload["lintWarningCount"] = warnCount
                    payload["lintIssues"] = lintIssues.map { issue -> [String: Any] in
                        var d: [String: Any] = [
                            "ruleID": issue.ruleID,
                            "severity": issue.severity.rawValue,
                            "line": issue.line,
                            "message": issue.message
                        ]
                        if let suggestion = issue.suggestion {
                            d["suggestion"] = suggestion
                        }
                        return d
                    }
                    printJSON(payload)
                } else {
                    print(humanMessage)
                    for issue in lintIssues {
                        print("[\(issue.severity.rawValue.uppercased())] \(issue.relativePath):\(issue.line) [\(issue.ruleID)] \(issue.message)")
                    }
                }
                return failed ? 2 : 0
            }

            let mode = BPMNSupport.detectMode(for: loaded.documentURL, content: loaded.source)
            switch mode {
            case .bpmn:
                await service.shutdown()
                if let err = BPMNXMLValidator.validate(loaded.source) {
                    throw PlantUMLServiceError.syntaxError(err)
                }
                return finishWithOptionalLint(
                    basePayload: [
                        "ok": true,
                        "valid": true,
                        "mode": "bpmn",
                        "diagramWidth": 0,
                        "diagramHeight": 0,
                        "renderDurationMs": 0
                    ],
                    humanMessage: "Valid BPMN 2.0 XML document"
                )
            case .mermaid:
                await service.shutdown()
                if let err = MermaidValidator.validate(loaded.source) {
                    throw PlantUMLServiceError.syntaxError(err)
                }
                let diagType = MermaidSupport.detectDiagramType(loaded.source) ?? "mermaid"
                return finishWithOptionalLint(
                    basePayload: [
                        "ok": true,
                        "valid": true,
                        "mode": "mermaid",
                        "diagramType": diagType,
                        "diagramWidth": 0,
                        "diagramHeight": 0,
                        "renderDurationMs": 0
                    ],
                    humanMessage: "Valid Mermaid diagram (\(diagType))"
                )
            case .whiteboard:
                await service.shutdown()
                if let err = WhiteboardXMLValidator.validate(loaded.source) {
                    throw PlantUMLServiceError.syntaxError(err)
                }
                return finishWithOptionalLint(
                    basePayload: [
                        "ok": true,
                        "valid": true,
                        "mode": "whiteboard",
                        "diagramWidth": 0,
                        "diagramHeight": 0,
                        "renderDurationMs": 0
                    ],
                    humanMessage: "Valid Whiteboard mxGraph XML document"
                )
            case .sqlDDL:
                await service.shutdown()
                if let err = SQLDDLValidator.validate(loaded.source) {
                    throw PlantUMLServiceError.syntaxError(err)
                }
                let summary = SQLDDLValidator.quickSummary(loaded.source, url: loaded.documentURL)
                return finishWithOptionalLint(
                    basePayload: [
                        "ok": true,
                        "valid": true,
                        "mode": "sqlddl",
                        "syntax": summary.syntax.rawValue,
                        "tableCount": summary.tableCount,
                        "relationCount": summary.relationCount,
                        "diagramWidth": 0,
                        "diagramHeight": 0,
                        "renderDurationMs": 0
                    ],
                    humanMessage: "Valid \(summary.syntax.displayName) schema (\(summary.tableCount) tables, \(summary.relationCount) relations)"
                )
            case .swagger:
                await service.shutdown()
                if let err = SwaggerValidator.validate(loaded.source) {
                    throw PlantUMLServiceError.syntaxError(err)
                }
                return finishWithOptionalLint(
                    basePayload: [
                        "ok": true,
                        "valid": true,
                        "mode": "swagger",
                        "diagramWidth": 0,
                        "diagramHeight": 0,
                        "renderDurationMs": 0
                    ],
                    humanMessage: "Valid Swagger / OpenAPI specification"
                )
            case .markdown:
                await service.shutdown()
                return finishWithOptionalLint(
                    basePayload: [
                        "ok": true,
                        "valid": true,
                        "mode": "markdown",
                        "diagramWidth": 0,
                        "diagramHeight": 0,
                        "renderDurationMs": 0
                    ],
                    humanMessage: "Valid Markdown document"
                )
            case .jsonData:
                await service.shutdown()
                let flavor = JSONDataSupport.detectFlavor(for: loaded.documentURL, content: loaded.source)
                if let err = JSONDataValidator.validate(loaded.source, url: loaded.documentURL, flavor: flavor) {
                    throw PlantUMLServiceError.syntaxError(err)
                }
                return finishWithOptionalLint(
                    basePayload: [
                        "ok": true,
                        "valid": true,
                        "mode": "json",
                        "flavor": flavor.rawValue,
                        "diagramWidth": 0,
                        "diagramHeight": 0,
                        "renderDurationMs": 0
                    ],
                    humanMessage: "Valid \(flavor.displayName) document"
                )
            case .plantUML:
                break
            }

            let result = try await service.renderSVG(source: loaded.source, documentURL: loaded.documentURL)
            await service.shutdown()

            if let err = result.syntaxError {
                throw PlantUMLServiceError.syntaxError(err)
            }

            return finishWithOptionalLint(
                basePayload: [
                    "ok": true,
                    "valid": true,
                    "mode": "plantuml",
                    "diagramWidth": result.diagramWidth,
                    "diagramHeight": result.diagramHeight,
                    "renderDurationMs": result.renderDurationMs
                ],
                humanMessage: "Valid diagram (\(result.diagramWidth)x\(result.diagramHeight), \(result.renderDurationMs) ms)"
            )
        } catch {
            await service.shutdown()
            return handleError(error, jsonOutput: opts.jsonOutput)
        }
    }

    private static func executeExtractDDL(_ opts: ExtractDDLCommandOptions) -> Int32 {
        do {
            let inputURL = URL(fileURLWithPath: (opts.inputPath as NSString).expandingTildeInPath).standardizedFileURL
            let result = try EFMigrationExtractor.extract(from: inputURL, idempotent: opts.idempotent)
            if let outputPath = opts.outputPath {
                let outURL = URL(fileURLWithPath: (outputPath as NSString).expandingTildeInPath).standardizedFileURL
                try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try result.sql.write(to: outURL, atomically: true, encoding: .utf8)
                if opts.jsonOutput {
                    printJSON([
                        "ok": true,
                        "outputPath": outURL.path,
                        "schemas": result.schemas,
                        "tableCount": result.tableCount,
                        "relationCount": result.relationCount,
                        "enumCount": result.enumCount,
                        "snapshotCount": result.snapshotCount,
                        "warningCount": result.warnings.count
                    ])
                } else {
                    print("Extracted PostgreSQL DDL to \(outURL.path) (\(result.tableCount) tables, \(result.relationCount) FKs, \(result.enumCount) enums, \(result.snapshotCount) snapshots)")
                }
            } else if opts.jsonOutput {
                printJSON([
                    "ok": true,
                    "schemas": result.schemas,
                    "tableCount": result.tableCount,
                    "relationCount": result.relationCount,
                    "enumCount": result.enumCount,
                    "snapshotCount": result.snapshotCount,
                    "warningCount": result.warnings.count,
                    "sql": result.sql
                ])
            } else {
                print(result.sql, terminator: "")
            }
            return 0
        } catch {
            return handleError(error, jsonOutput: opts.jsonOutput)
        }
    }

    private static func executeDiff(_ opts: DiffCommandOptions) -> Int32 {
        do {
            let baseURL = URL(fileURLWithPath: (opts.basePath as NSString).expandingTildeInPath).standardizedFileURL
            let targetURL = URL(fileURLWithPath: (opts.targetPath as NSString).expandingTildeInPath).standardizedFileURL
            let res = try TopographDiffRunner.diffFiles(baseURL: baseURL, targetURL: targetURL)
            if opts.jsonOutput || opts.outputFormat == "json" {
                var payload = res.toDictionary()
                payload["ok"] = true
                printJSON(payload)
            } else {
                print(res.toMarkdown(), terminator: "")
            }
            return 0
        } catch {
            return handleError(error, jsonOutput: opts.jsonOutput)
        }
    }

    private static func executePromote(_ opts: PromoteCommandOptions) -> Int32 {
        do {
            let cwdURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true).standardizedFileURL
            let wsURL = opts.workspacePath.map {
                URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
            } ?? cwdURL
            let (cfg, _) = TopographLintConfig.load(workspaceURL: wsURL)
            let urls = opts.paths.map { raw -> URL in
                let exp = (raw as NSString).expandingTildeInPath
                return exp.hasPrefix("/") ? URL(fileURLWithPath: exp).standardizedFileURL : wsURL.appendingPathComponent(exp).standardizedFileURL
            }
            let result = try GitService.promoteSandboxFiles(
                sandboxFileURLs: urls,
                workspaceRoot: wsURL,
                sandboxFolderName: cfg.sandboxFolderName,
                summary: opts.message,
                createCommit: opts.createCommit
            )
            if opts.jsonOutput {
                var payload: [String: Any] = [
                    "ok": true,
                    "promotedCount": result.promotedFiles.count,
                    "promotedFiles": result.promotedFiles.map { ["from": $0.sourceRelativePath, "to": $0.destinationRelativePath, "module": $0.moduleName, "replacedExistingBaseline": $0.replacedExistingBaseline] },
                    "warnings": result.warnings
                ]
                if let h = result.commitHash { payload["commitHash"] = h }
                if let sh = result.commitShortHash { payload["commitShortHash"] = sh }
                if let s = result.commitSubject { payload["commitSubject"] = s }
                printJSON(payload)
            } else {
                for p in result.promotedFiles {
                    print("Promoted \(p.sourceRelativePath) → \(p.destinationRelativePath)")
                }
                if let sh = result.commitShortHash, let s = result.commitSubject {
                    print("Committed \(sh): \(s)")
                }
            }
            return 0
        } catch {
            return handleError(error, jsonOutput: opts.jsonOutput)
        }
    }

    private static func executeProvenance(_ opts: ProvenanceCommandOptions) -> Int32 {
        let targetURL = URL(fileURLWithPath: (opts.path as NSString).expandingTildeInPath).standardizedFileURL
        let wsURL = opts.workspacePath.map {
            URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
        } ?? targetURL.deletingLastPathComponent()
        let snap = GitService.inspectRepository(workspaceURL: wsURL, maxCommits: 5)
        guard snap.isGitRepo, let repoRoot = snap.repoRootURL else {
            return handleError(CLIExecutionError.ioError("Not inside a Git repository: \(wsURL.path)"), jsonOutput: opts.jsonOutput)
        }
        guard let prov = GitService.fileProvenance(fileURL: targetURL, repoRootURL: repoRoot, maxCommits: opts.limit) else {
            return handleError(CLIExecutionError.ioError("Could not resolve Git provenance for \(targetURL.path)"), jsonOutput: opts.jsonOutput)
        }
        if opts.jsonOutput {
            let mapC: (GitDetailedCommit) -> [String: Any] = { c in
                ["hash": c.hash, "shortHash": c.shortHash, "authorName": c.authorName, "isoDate": c.isoDate, "relativeDate": c.relativeDate, "subject": c.subject, "body": c.body, "isPromoteCommit": c.isPromoteCommit]
            }
            var payload: [String: Any] = [
                "ok": true,
                "relativePath": prov.relativePath,
                "isPromotedAhead": prov.isPromotedAhead,
                "recentCommits": prov.recentCommits.map(mapC)
            ]
            if let l = prov.latestCommit { payload["latestCommit"] = mapC(l) }
            if let p = prov.latestPromoteCommit { payload["latestPromoteCommit"] = mapC(p) }
            printJSON(payload)
        } else {
            print("File: \(prov.relativePath)\(prov.isPromotedAhead ? " [PROMOTED AHEAD]" : "")")
            if let l = prov.latestCommit {
                print("Latest: \(l.shortHash) (\(l.isoDate)) — \(l.subject)")
            }
            if let p = prov.latestPromoteCommit {
                print("Last Promote: \(p.shortHash) (\(p.isoDate)) — \(p.subject)")
            }
        }
        return 0
    }

    private static func executeImpact(_ opts: ImpactCommandOptions) -> Int32 {
        let wsURL = URL(fileURLWithPath: (opts.workspacePath as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
        let graph = WorkspaceImpactEngine.buildGraph(workspaceURL: wsURL)
        let activeGraph = opts.focusFile.map { graph.neighborhood(around: $0, maxHops: 2) } ?? graph
        if opts.jsonOutput {
            var payload = activeGraph.toDictionary()
            payload["ok"] = true
            printJSON(payload)
        } else {
            print("Impact Graph: \(activeGraph.nodes.count) file(s), \(activeGraph.edges.count) link(s)\(activeGraph.truncated ? " (truncated)" : "")")
            for edge in activeGraph.edges {
                print("  \(edge.from) --[\(edge.kind.rawValue)]--> \(edge.to)")
            }
        }
        return 0
    }

    private static func executeRender(_ opts: RenderCommandOptions, stdinData: Data?) async -> Int32 {
        let service = PlantUMLRenderService()
        do {
            let start = DispatchTime.now()
            let loaded = try loadSource(
                inputPath: opts.inputPath,
                inlineCode: opts.inlineCode,
                baseDir: opts.baseDir,
                stdinData: stdinData
            )

            let finalSource = applyStyleOverrides(to: loaded.source, opts: opts)
            let outputData: Data
            var pixelWidth = 0
            var pixelHeight = 0
            var effectiveDPI: Int?

            switch opts.format {
            case .svg:
                let svgRes = try await service.renderSVG(source: finalSource, documentURL: loaded.documentURL)
                if let err = svgRes.syntaxError {
                    throw PlantUMLServiceError.syntaxError(err)
                }
                outputData = svgRes.svgData
                pixelWidth = svgRes.diagramWidth
                pixelHeight = svgRes.diagramHeight
            case .png:
                let sizingMode: JPEGSizingMode
                if let w = opts.customWidth {
                    sizingMode = .customPixelWidth(w)
                } else {
                    sizingMode = .scaleMultiplier(opts.scale ?? 2.0)
                }
                let pngRes = try await service.exportHighResPNG(
                    source: finalSource,
                    baseWidth: 0,
                    sizingMode: sizingMode,
                    documentURL: loaded.documentURL
                )
                outputData = pngRes.pngData
                pixelWidth = pngRes.pixelWidth
                pixelHeight = pngRes.pixelHeight
                effectiveDPI = pngRes.effectiveDPI
            case .jpeg:
                let sizingMode: JPEGSizingMode
                if let w = opts.customWidth {
                    sizingMode = .customPixelWidth(w)
                } else {
                    sizingMode = .scaleMultiplier(opts.scale ?? 3.0)
                }
                let bgHex = opts.backgroundColorHex
                    ?? DiagramParamsSyncEngine.parse(from: finalSource).canvasBackgroundColor
                    ?? "#FFFFFF"
                let jpegOpts = JPEGExportOptions(
                    sizingMode: sizingMode,
                    quality: opts.quality,
                    backgroundColorHex: bgHex
                )
                let jpegRes = try await service.exportHighResJPEG(
                    source: finalSource,
                    baseWidth: 0,
                    options: jpegOpts,
                    documentURL: loaded.documentURL
                )
                outputData = jpegRes.jpegData
                pixelWidth = jpegRes.pixelWidth
                pixelHeight = jpegRes.pixelHeight
                effectiveDPI = jpegRes.effectiveDPI
            }

            await service.shutdown()

            guard let outputPath = opts.outputPath else {
                throw CLIParseError.invalidArguments("Missing output path.")
            }

            if outputPath == "-" {
                FileHandle.standardOutput.write(outputData)
                return 0
            }

            let outURL = URL(fileURLWithPath: outputPath).standardizedFileURL
            let parentDir = outURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
            try outputData.write(to: outURL, options: .atomic)

            let elapsedMs = Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)

            if opts.jsonOutput {
                var payload: [String: Any] = [
                    "ok": true,
                    "format": opts.format.rawValue,
                    "outputPath": outURL.path,
                    "pixelWidth": pixelWidth,
                    "pixelHeight": pixelHeight,
                    "bytes": outputData.count,
                    "renderDurationMs": elapsedMs
                ]
                if let effectiveDPI {
                    payload["effectiveDPI"] = effectiveDPI
                }
                printJSON(payload)
            } else {
                let dpiSuffix = effectiveDPI.map { " @ \($0) DPI" } ?? ""
                print("Rendered \(opts.format.rawValue.uppercased()) to \(outURL.path) (\(pixelWidth)x\(pixelHeight) px\(dpiSuffix), \(outputData.count) bytes, \(elapsedMs) ms)")
            }
            return 0
        } catch {
            await service.shutdown()
            return handleError(error, jsonOutput: opts.jsonOutput)
        }
    }

    // MARK: - Helpers

    private static func loadSource(
        inputPath: String?,
        inlineCode: String?,
        baseDir: String?,
        stdinData: Data?
    ) throws -> (source: String, documentURL: URL?) {
        let baseDocURL = baseDir.map {
            URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL.appendingPathComponent("diagram.puml")
        }

        if let inlineCode {
            return (inlineCode, baseDocURL)
        }

        guard let inputPath else {
            throw CLIParseError.invalidArguments("No input specified.")
        }

        if inputPath == "-" {
            let data = stdinData ?? FileHandle.standardInput.readDataToEndOfFile()
            guard let text = String(data: data, encoding: .utf8) else {
                throw CLIExecutionError.ioError("Standard input is not valid UTF-8 text.")
            }
            return (text, baseDocURL)
        }

        let fileURL = URL(fileURLWithPath: inputPath).standardizedFileURL
        do {
            let content = try String(contentsOf: fileURL, encoding: .utf8)
            return (content, baseDocURL ?? fileURL)
        } catch {
            throw CLIExecutionError.ioError("Failed to read '\(fileURL.path)': \(error.localizedDescription)")
        }
    }

    private static func applyStyleOverrides(to source: String, opts: RenderCommandOptions) -> String {
        guard opts.theme != nil || opts.direction != nil || opts.lineType != nil || opts.noShadow else {
            return source
        }
        var params = DiagramParamsSyncEngine.parse(from: source)
        if let theme = opts.theme {
            params.theme = theme
        }
        if let direction = opts.direction {
            params.direction = direction
        }
        if let lineType = opts.lineType {
            params.lineType = lineType
        }
        if opts.noShadow {
            params.shadowing = false
        }
        return DiagramParamsSyncEngine.apply(params, to: source)
    }

    private static func handleError(_ error: Error, jsonOutput: Bool) -> Int32 {
        if let serviceErr = error as? PlantUMLServiceError, case .syntaxError(let syn) = serviceErr {
            if jsonOutput {
                printJSON([
                    "ok": false,
                    "errorType": "syntax_error",
                    "line": syn.line,
                    "message": syn.message,
                    "exitCode": 2
                ])
            } else {
                writeStderr("Syntax error at line \(syn.line): \(syn.message)\n")
            }
            return 2
        }

        let errorType = (error is CLIParseError) ? "invalid_arguments" : "runtime_error"
        let msg = error.localizedDescription
        if jsonOutput {
            printJSON([
                "ok": false,
                "errorType": errorType,
                "message": msg,
                "exitCode": 1
            ])
        } else {
            writeStderr("Error: \(msg)\n")
        }
        return 1
    }

    private static func printJSON(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return
        }
        print(str)
    }

    private static func writeStderr(_ text: String) {
        if let data = text.data(using: .utf8) {
            FileHandle.standardError.write(data)
        }
    }

    public static let helpText = """
    topograph \(version) — Headless Systems & Process Drafting CLI

    USAGE:
      topograph render [<file.puml> | -i <path|-> | --code <text>] [options]
      topograph validate [<file-or-dir> | -i <path|-> | --code <text>] [--base-dir <dir>] [--lint] [--strict] [--json]
      topograph extract-ddl <snapshot-or-dir> [-o <out.sql>] [--idempotent|--no-idempotent] [--json]
      topograph diff <base> <target> [--format json|markdown] [--json]
      topograph promote <sandbox-file-or-dir>... [--workspace <dir>] [--message <msg>] [--no-commit] [--json]
      topograph provenance <file-or-dir> [--workspace <dir>] [--limit N] [--json]
      topograph impact <workspace-dir> [--file <rel-path>] [--json]
      topograph mcp
      topograph encode [<file.puml> | -i <path|-> | --code <text>] [--json]
      topograph templates [--json]
      topograph --version | --help

    VALIDATE / LINT OPTIONS:
          --lint               Run workspace/design-code lint rules on a single file (automatic for directories)
          --strict             Treat lint warnings as failures (exit code 2)
          --json               Emit structured JSON result on stdout

    RENDER OPTIONS:
      -i, --input <path|->     Input .puml file path, or `-` to read from stdin
          --code <text>        Inline PlantUML source string
          --base-dir <dir>     Base directory for resolving local !include directives
      -o, --output <path|->    Output file path, or `-` to write raw bytes to stdout
                               (defaults to <input-dir>/<stem>.<ext> for file inputs)
      -f, --format <fmt>       Output format: png | jpeg | svg (inferred from -o if omitted)
          --scale <float>      Scale multiplier 1.0–8.0 (default: 2.0 PNG, 3.0 JPEG)
          --width <int>        Custom target pixel width 200–10000 (mutually exclusive with --scale)
          --quality <float>    JPEG compression quality 0.5–1.0 (default: 0.95)
          --background <hex>   JPEG opaque background fill hex color (default: diagram bg or #FFFFFF)
          --theme <name>       Override PlantUML !theme
          --direction <dir>    Override layout direction: tb | lr
          --linetype <type>    Override arrow routing: curved | ortho | polyline
          --no-shadow          Disable diagram shadows
          --json               Emit structured JSON result on stdout

    EXIT CODES:
      0   Success
      1   CLI usage, I/O, or runtime error
      2   Syntax error or workspace lint failure
    """
}
