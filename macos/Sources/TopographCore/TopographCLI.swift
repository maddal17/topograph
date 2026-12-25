import Foundation

public enum TopographCLI {
    public static let version = "2.0.0"

    private static let handledSubcommands: Set<String> = [
        "render", "validate", "encode", "templates", "extract-ddl", "diff", "branch", "init", "blueprint", "provenance", "impact", "mcp",
        "setup", "doctor", "status", "uninstall-agent", "hook", "open", "traces", "attach",
        "help", "--help", "-h", "--version", "-v"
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
        public var viewId: String?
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
            viewId: String? = nil,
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
            self.viewId = viewId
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

    public struct BranchCommandOptions: Sendable, Equatable {
        public var action: String
        public var workspacePath: String?
        public var issueID: String?
        public var summary: String?
        public var branchName: String?
        public var baseBranch: String?
        public var targetBranch: String?
        public var squash: Bool
        public var deleteSource: Bool
        public var force: Bool
        public var jsonOutput: Bool
    }

    public struct InitCommandOptions: Sendable, Equatable {
        public var targetDirectory: String
        public var projectName: String?
        public var issuePrefix: String?
        public var baseBranch: String?
        public var goal: String?
        public var modules: [String]
        public var includeStarterDiagram: Bool
        public var jsonOutput: Bool
    }

    public struct BlueprintCommandOptions: Sendable, Equatable {
        public var workspacePath: String?
        public var projectName: String?
        public var issuePrefix: String?
        public var baseBranch: String?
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
        case branch(BranchCommandOptions)
        case initProject(InitCommandOptions)
        case blueprint(BlueprintCommandOptions)
        case provenance(ProvenanceCommandOptions)
        case impact(ImpactCommandOptions)
        case mcp
        case agentCommand(AgentCLICommand)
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
        case "branch":
            return try parseBranch(tail)
        case "init":
            return try parseInit(tail)
        case "blueprint":
            return try parseBlueprint(tail)
        case "provenance":
            return try parseProvenance(tail)
        case "impact":
            return try parseImpact(tail)
        case "mcp":
            return .mcp
        case "setup", "doctor", "status", "uninstall-agent", "hook", "open", "traces", "attach":
            return try parseAgentSubcommand(subcommand, args: tail)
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
        var viewId: String?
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
            case "--view":
                viewId = try requireValue(for: arg, args: args, idx: &idx)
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
            viewId: viewId,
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

    private static func parseBranch(_ args: [String]) throws -> CLICommand {
        guard let first = args.first else {
            throw CLIParseError.invalidArguments("Usage: topograph branch list|create|switch|merge|delete [options]")
        }
        let action = first.lowercased()
        if action == "-h" || action == "--help" { return .help }
        var opts = BranchCommandOptions(
            action: action,
            workspacePath: nil,
            issueID: nil,
            summary: nil,
            branchName: nil,
            baseBranch: nil,
            targetBranch: nil,
            squash: false,
            deleteSource: false,
            force: false,
            jsonOutput: false
        )
        var idx = 1
        while idx < args.count {
            let arg = args[idx]
            switch arg {
            case "-h", "--help": return .help
            case "--workspace", "-w": opts.workspacePath = try requireValue(for: arg, args: args, idx: &idx)
            case "--issue", "--epic": opts.issueID = try requireValue(for: arg, args: args, idx: &idx)
            case "--summary", "-s": opts.summary = try requireValue(for: arg, args: args, idx: &idx)
            case "--base": opts.baseBranch = try requireValue(for: arg, args: args, idx: &idx)
            case "--target", "--into": opts.targetBranch = try requireValue(for: arg, args: args, idx: &idx)
            case "--squash": opts.squash = true
            case "--delete-source": opts.deleteSource = true
            case "--force": opts.force = true
            case "--json": opts.jsonOutput = true
            default:
                if arg.hasPrefix("-") { throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `branch`.") }
                opts.branchName = arg
            }
            idx += 1
        }
        return .branch(opts)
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
            case .branch(let opts):
                return executeBranch(opts)
            case .initProject(let opts):
                return executeInit(opts)
            case .blueprint(let opts):
                return executeBlueprint(opts)
            case .provenance(let opts):
                return executeProvenance(opts)
            case .impact(let opts):
                return executeImpact(opts)
            case .mcp:
                let server = TopographMCPServer()
                return await server.runStdio()
            case .agentCommand(let cmd):
                return executeAgentCommand(cmd, stdinData: stdinData)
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
            case .likeC4:
                await service.shutdown()
                if let err = LikeC4Validator.validate(loaded.source) {
                    throw PlantUMLServiceError.syntaxError(err)
                }
                return finishWithOptionalLint(
                    basePayload: [
                        "ok": true,
                        "valid": true,
                        "mode": "likec4",
                        "diagramWidth": 0,
                        "diagramHeight": 0,
                        "renderDurationMs": 0
                    ],
                    humanMessage: "Valid LikeC4 architecture file"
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

    private static func executeBranch(_ opts: BranchCommandOptions) -> Int32 {
        do {
            let cwdURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true).standardizedFileURL
            let wsURL = opts.workspacePath.map {
                URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
            } ?? cwdURL

            switch opts.action {
            case "list":
                let list = GitService.listBranches(repoRootURL: wsURL, baseBranch: opts.baseBranch)
                if opts.jsonOutput {
                    printJSON(["ok": true, "count": list.count, "branches": list.map { $0.toDictionary() }])
                } else {
                    for b in list {
                        let mark = b.isCurrent ? "* " : "  "
                        print("\(mark)\(b.displayTitle)  [\(b.name)]  (+\(b.aheadOfBase)/-\(b.behindBase))")
                    }
                }
                return 0
            case "create":
                guard let issueID = opts.issueID, let summary = opts.summary else {
                    throw CLIParseError.invalidArguments("Usage: topograph branch create --issue MAD-544 --summary \"Short English summary\" [--base main] [--workspace <dir>] [--json]")
                }
                let created = try GitService.createFeatureBranch(issueID: issueID, summary: summary, baseBranch: opts.baseBranch, checkout: true, repoRootURL: wsURL)
                if opts.jsonOutput {
                    printJSON(["ok": true, "branch": created.toDictionary()])
                } else {
                    print("Created & checked out \(created.displayTitle) [\(created.name)]")
                }
                return 0
            case "switch", "checkout":
                guard let name = opts.branchName else {
                    throw CLIParseError.invalidArguments("Usage: topograph branch switch <branch-name> [--workspace <dir>]")
                }
                let res = GitService.checkoutBranch(name, createNew: false, repoRootURL: wsURL)
                if !res.succeeded { throw CLIExecutionError.ioError(res.displayMessage) }
                if opts.jsonOutput { printJSON(["ok": true, "branch": name]) } else { print("Switched to \(name)") }
                return 0
            case "merge":
                guard let name = opts.branchName else {
                    throw CLIParseError.invalidArguments("Usage: topograph branch merge <source-branch> [--into main] [--squash] [--delete-source] [--workspace <dir>]")
                }
                let res = GitService.mergeBranch(sourceBranch: name, into: opts.targetBranch, squash: opts.squash, deleteSource: opts.deleteSource, repoRootURL: wsURL)
                if !res.succeeded { throw CLIExecutionError.ioError(res.displayMessage) }
                if opts.jsonOutput { printJSON(["ok": true, "merged": name]) } else { print("Merged \(name)") }
                return 0
            case "delete":
                guard let name = opts.branchName else {
                    throw CLIParseError.invalidArguments("Usage: topograph branch delete <branch-name> [--force] [--workspace <dir>]")
                }
                let res = GitService.deleteBranch(name, force: opts.force, repoRootURL: wsURL)
                if !res.succeeded { throw CLIExecutionError.ioError(res.displayMessage) }
                if opts.jsonOutput { printJSON(["ok": true, "deleted": name]) } else { print("Deleted \(name)") }
                return 0
            default:
                throw CLIParseError.invalidArguments("Unknown branch action '\(opts.action)'. Expected list|create|switch|merge|delete.")
            }
        } catch {
            return handleError(error, jsonOutput: opts.jsonOutput)
        }
    }

    private static func parseInit(_ args: [String]) throws -> CLICommand {
        var targetDir: String?
        var projectName: String?
        var issuePrefix: String?
        var baseBranch: String?
        var goal: String?
        var modules: [String] = []
        var includeStarter = true
        var jsonOutput = false
        var idx = 0
        while idx < args.count {
            let arg = args[idx]
            switch arg {
            case "-h", "--help": return .help
            case "--name": projectName = try requireValue(for: arg, args: args, idx: &idx)
            case "--prefix": issuePrefix = try requireValue(for: arg, args: args, idx: &idx)
            case "--base": baseBranch = try requireValue(for: arg, args: args, idx: &idx)
            case "--goal": goal = try requireValue(for: arg, args: args, idx: &idx)
            case "--modules":
                let raw = try requireValue(for: arg, args: args, idx: &idx)
                modules.append(contentsOf: WorkspaceProjectBlueprint.parseModulesList(raw))
            case "--no-starter": includeStarter = false
            case "--json": jsonOutput = true
            default:
                if arg.hasPrefix("-") { throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `init`.") }
                targetDir = arg
            }
            idx += 1
        }
        guard let targetDir, !targetDir.isEmpty else {
            throw CLIParseError.invalidArguments("Usage: topograph init <target-dir> [--name <name>] [--prefix <MAD>] [--base <main>] [--modules <a,b>] [--goal <text>] [--no-starter] [--json]")
        }
        return .initProject(InitCommandOptions(
            targetDirectory: targetDir,
            projectName: projectName,
            issuePrefix: issuePrefix,
            baseBranch: baseBranch,
            goal: goal,
            modules: modules,
            includeStarterDiagram: includeStarter,
            jsonOutput: jsonOutput
        ))
    }

    private static func parseBlueprint(_ args: [String]) throws -> CLICommand {
        var workspacePath: String?
        var projectName: String?
        var issuePrefix: String?
        var baseBranch: String?
        var jsonOutput = false
        var idx = 0
        while idx < args.count {
            let arg = args[idx]
            switch arg {
            case "-h", "--help": return .help
            case "--workspace", "-w": workspacePath = try requireValue(for: arg, args: args, idx: &idx)
            case "--name": projectName = try requireValue(for: arg, args: args, idx: &idx)
            case "--prefix": issuePrefix = try requireValue(for: arg, args: args, idx: &idx)
            case "--base": baseBranch = try requireValue(for: arg, args: args, idx: &idx)
            case "--json": jsonOutput = true
            default:
                if arg.hasPrefix("-") { throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `blueprint`.") }
                workspacePath = arg
            }
            idx += 1
        }
        return .blueprint(BlueprintCommandOptions(
            workspacePath: workspacePath,
            projectName: projectName,
            issuePrefix: issuePrefix,
            baseBranch: baseBranch,
            jsonOutput: jsonOutput
        ))
    }

    private static func executeInit(_ opts: InitCommandOptions) -> Int32 {
        do {
            let targetURL = URL(fileURLWithPath: (opts.targetDirectory as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
            let parentURL = targetURL.deletingLastPathComponent()
            let folderName = targetURL.lastPathComponent
            let name = (opts.projectName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? opts.projectName!
                : folderName.replacingOccurrences(of: "-", with: " ").capitalized
            let projectOpts = WorkspaceProjectOptions(
                projectName: name,
                folderName: folderName,
                parentDirectoryURL: parentURL,
                issueIDPrefix: opts.issuePrefix ?? "MAD",
                defaultBaseBranch: opts.baseBranch ?? "main",
                projectGoal: opts.goal ?? "",
                initialModules: opts.modules,
                includeStarterDiagram: opts.includeStarterDiagram
            )
            let result = try WorkspaceProjectScaffolder.createProject(projectOpts)
            if opts.jsonOutput {
                var payload = result.toDictionary()
                payload["ok"] = true
                printJSON(payload)
            } else {
                print("Initialized Topograph Git project at \(result.projectURL.path) (base: \(result.baseBranch))")
                for file in result.createdRelativePaths {
                    print("  + \(file)")
                }
            }
            return 0
        } catch {
            return handleError(error, jsonOutput: opts.jsonOutput)
        }
    }

    private static func executeBlueprint(_ opts: BlueprintCommandOptions) -> Int32 {
        let wsURL = opts.workspacePath.map {
            URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
        }
        let cfg = wsURL.map { TopographLintConfig.load(workspaceURL: $0).config }
        let projectName = opts.projectName ?? wsURL?.lastPathComponent ?? "Topograph Workspace"
        let prefix = opts.issuePrefix ?? "MAD"
        let base = opts.baseBranch ?? cfg?.defaultBaseBranch ?? "main"
        let readmeExists = wsURL.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("README.md").path) }
        if opts.jsonOutput {
            var payload = WorkspaceProjectBlueprint.canonicalBlueprintDictionary(
                projectName: projectName,
                issueIDPrefix: prefix,
                baseBranch: base,
                linkedRepos: cfg?.linkedRepos ?? [:],
                workspacePath: wsURL?.path,
                readmeExists: readmeExists
            )
            if let wsURL {
                payload["readmePath"] = wsURL.appendingPathComponent("README.md").path
            }
            printJSON(payload)
        } else {
            print(WorkspaceProjectBlueprint.canonicalBlueprintMarkdown(
                projectName: projectName,
                issueIDPrefix: prefix,
                baseBranch: base,
                linkedRepos: cfg?.linkedRepos ?? [:]
            ))
        }
        return 0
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
                ["hash": c.hash, "shortHash": c.shortHash, "authorName": c.authorName, "isoDate": c.isoDate, "relativeDate": c.relativeDate, "subject": c.subject, "body": c.body]
            }
            var payload: [String: Any] = [
                "ok": true,
                "relativePath": prov.relativePath,
                "recentCommits": prov.recentCommits.map(mapC)
            ]
            if let l = prov.latestCommit { payload["latestCommit"] = mapC(l) }
            printJSON(payload)
        } else {
            print("File: \(prov.relativePath)")
            if let l = prov.latestCommit {
                print("Latest: \(l.shortHash) (\(l.isoDate)) — \(l.subject)")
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

            let detectedMode = BPMNSupport.detectMode(for: loaded.documentURL, content: loaded.source)
            if detectedMode == .likeC4 {
                await service.shutdown()
                return try executeRenderLikeC4(loaded: loaded, opts: opts)
            }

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

    private static func executeRenderLikeC4(loaded: (source: String, documentURL: URL?), opts: RenderCommandOptions) throws -> Int32 {
        guard opts.format == .svg else {
            throw CLIParseError.invalidArguments("LikeC4 CLI rendering currently outputs SVG (`-f svg` or `-o <file>.svg`). Use Topograph GUI export for PNG/JPEG.")
        }
        guard let scriptURL = LikeC4Support.locateCLIRenderScript() else {
            throw PlantUMLServiceError.exportFailed("Bundled LikeC4 CLI renderer (likec4-cli-render.mjs) not found.")
        }
        var args = ["node", scriptURL.path]
        if let docURL = loaded.documentURL {
            args.append(contentsOf: ["--input", docURL.path])
        } else {
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("topograph-likec4-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }
            let tmpFile = tmpDir.appendingPathComponent("architecture.c4")
            try loaded.source.write(to: tmpFile, atomically: true, encoding: .utf8)
            args.append(contentsOf: ["--dir", tmpDir.path])
            return try runLikeC4Node(scriptURL: scriptURL, args: args, opts: opts)
        }
        return try runLikeC4Node(scriptURL: scriptURL, args: args, opts: opts)
    }

    private static func runLikeC4Node(scriptURL: URL, args: [String], opts: RenderCommandOptions) throws -> Int32 {
        var fullArgs = args
        if let viewId = opts.viewId, !viewId.isEmpty {
            fullArgs.append(contentsOf: ["--view", viewId])
        }
        if let theme = opts.theme, theme.lowercased() == "dark" {
            fullArgs.append(contentsOf: ["--theme", "dark"])
        }
        if let outPath = opts.outputPath, outPath != "-" {
            fullArgs.append(contentsOf: ["--output", outPath])
        }
        if opts.jsonOutput {
            fullArgs.append("--json")
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        proc.arguments = fullArgs
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = errPipe
        try proc.run()
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        if !outData.isEmpty { FileHandle.standardOutput.write(outData) }
        if !errData.isEmpty { FileHandle.standardError.write(errData) }
        return proc.terminationStatus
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
      topograph init <target-dir> [--name <name>] [--prefix <MAD>] [--base <main>] [--modules <a,b>] [--goal <text>] [--no-starter] [--json]
      topograph blueprint [--workspace <dir>] [--prefix <MAD>] [--base <main>] [--json]
      topograph branch list|create|switch|merge|delete [--workspace <dir>] [--issue <ID>] [--summary <text>] [--base <branch>] [--squash] [--delete-source] [--json]
      topograph provenance <file-or-dir> [--workspace <dir>] [--limit N] [--json]
      topograph impact <workspace-dir> [--file <rel-path>] [--json]
      topograph mcp
      topograph setup [--agent all|antigravity|claude] [--no-mcp] [--no-hooks] [--no-skills] [--dry-run] [--force] [--json]
      topograph doctor [--json]     (alias: status)
      topograph uninstall-agent [--agent all|antigravity|claude] [--dry-run] [--json]
      topograph hook --agent antigravity|claude
      topograph open <file-or-dir> [--workspace <dir>] [--line N] [--mode board|diff] [--lens <id>]
      topograph traces [--workspace <dir>] [--agent antigravity|claude] [--commit <sha>] [--scan] [--export <session-id>] [--limit N] [--json]
      topograph attach <file> --board <board.md> [--label <title>] [--note <caption|text>] [--kind screenshot|log|http] [--json]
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
          --theme <name>       Override PlantUML !theme (or light|dark for LikeC4)
          --view <id>          Select LikeC4 view id to render (default: index or first view)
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
