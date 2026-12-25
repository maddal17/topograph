import Foundation

public struct WorkspaceProjectOptions: Codable, Sendable, Equatable {
    public var projectName: String
    public var folderName: String
    public var parentDirectoryURL: URL
    public var issueIDPrefix: String
    public var defaultBaseBranch: String
    public var projectGoal: String
    public var initialModules: [String]
    public var linkedRepos: [String: String]
    public var enableDesignCodeLint: Bool
    public var includeStarterDiagram: Bool

    public init(
        projectName: String,
        folderName: String,
        parentDirectoryURL: URL,
        issueIDPrefix: String = "MAD",
        defaultBaseBranch: String = "main",
        projectGoal: String = "",
        initialModules: [String] = [],
        linkedRepos: [String: String] = [:],
        enableDesignCodeLint: Bool = true,
        includeStarterDiagram: Bool = true
    ) {
        self.projectName = projectName
        self.folderName = folderName
        self.parentDirectoryURL = parentDirectoryURL
        self.issueIDPrefix = issueIDPrefix
        self.defaultBaseBranch = defaultBaseBranch
        self.projectGoal = projectGoal
        self.initialModules = initialModules
        self.linkedRepos = linkedRepos
        self.enableDesignCodeLint = enableDesignCodeLint
        self.includeStarterDiagram = includeStarterDiagram
    }

    public var targetProjectURL: URL {
        parentDirectoryURL.standardizedFileURL.appendingPathComponent(folderName, isDirectory: true)
    }
}

public struct WorkspaceProjectCreationResult: Sendable, Equatable {
    public let projectURL: URL
    public let readmeURL: URL
    public let starterDiagramURL: URL?
    public let baseBranch: String
    public let initialCommitHash: String?
    public let createdRelativePaths: [String]

    public func toDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "projectPath": projectURL.path,
            "readmePath": readmeURL.path,
            "baseBranch": baseBranch,
            "createdFiles": createdRelativePaths
        ]
        if let starterDiagramURL {
            dict["starterDiagramPath"] = starterDiagramURL.path
        }
        if let initialCommitHash {
            dict["initialCommitHash"] = initialCommitHash
        }
        return dict
    }
}

public enum WorkspaceProjectError: LocalizedError, Sendable, Equatable {
    case invalidProjectName
    case invalidFolderName(String)
    case destinationNotEmpty(String)
    case fileSystemError(String)
    case gitError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidProjectName:
            return "Project name cannot be empty."
        case .invalidFolderName(let name):
            return "Invalid folder name '\(name)'."
        case .destinationNotEmpty(let path):
            return "Destination folder already exists and is not empty: \(path)"
        case .fileSystemError(let msg):
            return "Failed to write project files: \(msg)"
        case .gitError(let msg):
            return "Failed to initialize Git repository: \(msg)"
        }
    }
}

public enum WorkspaceProjectBlueprint {
    public static let sampleProjectNames: [String] = [
        "Atlas Architecture",
        "Meridian Systems",
        "Northstar Specs",
        "Compass Platform",
        "Prism Services",
        "Beacon Topology",
        "Harbor Core",
        "Solstice Design"
    ]

    public static let sampleIssuePrefixes: [String] = [
        "MAD", "ARC", "SYS", "DEV", "ENG", "PRJ"
    ]

    public static func defaultParentDirectoryURL() -> URL {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let projects = home.appendingPathComponent("Projects", isDirectory: true)
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: projects.path, isDirectory: &isDir), isDir.boolValue {
            return projects
        }
        return home
    }

    public static func slugifyFolderName(_ raw: String) -> String {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let allowed = CharacterSet.alphanumerics
        var tokens: [String] = []
        var current = ""
        for scalar in lower.unicodeScalars {
            if allowed.contains(scalar) {
                current.unicodeScalars.append(scalar)
            } else if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
        }
        if !current.isEmpty {
            tokens.append(current)
        }
        return tokens.joined(separator: "-")
    }

    public static func sanitizeIssuePrefix(_ raw: String) -> String {
        let upper = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let filtered = upper.filter { ($0 >= "A" && $0 <= "Z") || ($0 >= "0" && $0 <= "9") }
        let trimmed = String(filtered.prefix(10))
        if let first = trimmed.first, first >= "A" && first <= "Z" {
            return trimmed
        }
        return "MAD"
    }

    public static func sanitizeBaseBranch(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let safe = trimmed.replacingOccurrences(of: " ", with: "-")
        return safe.isEmpty ? "main" : safe
    }

    public static func parseModulesList(_ raw: String) -> [String] {
        raw.components(separatedBy: CharacterSet(charactersIn: ",\n;"))
            .map { slugifyFolderName($0) }
            .filter { !$0.isEmpty && $0 != "common" && $0 != "sandbox" }
    }

    public static func randomDefaults(parentDirectoryURL: URL? = nil) -> WorkspaceProjectOptions {
        let name = sampleProjectNames.randomElement() ?? "Atlas Architecture"
        let prefix = sampleIssuePrefixes.randomElement() ?? "MAD"
        let folder = slugifyFolderName(name)
        return WorkspaceProjectOptions(
            projectName: name,
            folderName: folder.isEmpty ? "topograph-project" : folder,
            parentDirectoryURL: parentDirectoryURL ?? defaultParentDirectoryURL(),
            issueIDPrefix: prefix,
            defaultBaseBranch: "main"
        )
    }

    public static func canonicalBlueprintMarkdown(
        projectName: String,
        issueIDPrefix: String = "MAD",
        baseBranch: String = "main",
        projectGoal: String = "",
        initialModules: [String] = [],
        linkedRepos: [String: String] = [:]
    ) -> String {
        let prefix = sanitizeIssuePrefix(issueIDPrefix)
        let base = sanitizeBaseBranch(baseBranch)
        let trimmedGoal = projectGoal.trimmingCharacters(in: .whitespacesAndNewlines)
        let goalBlock = trimmedGoal.isEmpty
            ? "_Describe your project here — or open **Branch Chat** (`⌘L`) and tell the AI what you will be working on and how so it can set up your folders, diagrams, and links._"
            : trimmedGoal

        var moduleLines = ""
        if !initialModules.isEmpty {
            moduleLines = "\n### Initial Modules\n" + initialModules.map { "- `\($0)/` — domain specs and diagrams" }.joined(separator: "\n") + "\n"
        }

        var repoLines = ""
        if !linkedRepos.isEmpty {
            repoLines = "\n### Linked Code Repositories\n" + linkedRepos.keys.sorted().map { alias in
                "- `\(alias)` → `\(linkedRepos[alias] ?? "")`"
            }.joined(separator: "\n") + "\n"
        }

        return """
        # \(projectName)

        \(goalBlock)

        > **Source of Truth Note**: This workspace is configured for **Topograph**. If this `README.md` is ever edited, shortened, or replaced, AI agents can always load the authoritative workspace rules directly from the app via **`topograph_project_blueprint`** (MCP) or **`topograph blueprint`** (CLI).

        ## Workspace Layout

        - `\(base)` branch — canonical, reviewed architecture baseline.
        - `common/` — shared system context, cross-cutting contracts, and style/design conventions.
        - `sandbox/` — the **single** root scratchpad for unassigned experiments. Do **not** create per-module `sandbox/` folders.
        - `<module>/` — domain folders containing diagrams (`.puml`, `.bpmn`, `.mmd`, `.drawio`), schemas (`.sql`, `.dbml`), API specs (`.json`/`.yaml`), and docs (`.md`). Each module may include a `README.md` with optional YAML frontmatter (`module`, `owner`, `repos`, `status`).
        - `.topograph.json` — workspace lint rules, `defaultBaseBranch`, and optional `linkedRepos` pointing at local code repositories.
        - `.topograph/` — workspace review annotations (`reviews.json`); diagram lenses live beside diagrams as `*.topograph-lenses.json`, and walkthrough evidence lives in `.topograph-attachments/`.
        \(moduleLines)\(repoLines)
        ## Git Branching Rules

        1. **One Issue = One Branch**: Keep all in-progress changes on a dedicated feature branch until reviewed and merged into `\(base)`. Never use nested module `sandbox/` folders as draft queues.
        2. **Branch Naming Standard**:
           - Display Title (stored in `branch.<ref>.description`): **`[ISSUE ID]: [up to 5 words english summary]`**
           - Git Ref Name: **`<ISSUE-ID>/<up-to-5-words-english-slug>`**
           - Example: **`\(prefix)-544: OAuth token refresh flow`** → **`\(prefix)-544/oauth-token-refresh-flow`**
        3. **1 Branch = 1 Primary AI Chat**: Topograph attaches one persistent Branch Chat thread to each branch (you can still start extra threads when needed).
        4. **Local Safety**: Do not push branches to remotes unless explicitly requested.

        ## Working with Topograph & AI Agents

        - **Zero Diagram Pollution**: Never inject proprietary tags or comments into `.puml`, `.bpmn`, `.mmd`, or `.sql` sources. Keep lens mappings in `*.topograph-lenses.json` sidecars and review discussions in `.topograph/reviews.json`.
        - **Walkthrough Boards**: Create Markdown RFC boards with `type: walkthrough` frontmatter, embedded diagrams, live ```` ```code_peek ```` cards, ```` ```evidence ```` attachments, and ```` ```go_deeper ```` links.
        - **Validation Gate**: Run `topograph_validate` (or `topograph validate . --json`) after changing diagrams, specs, walkthroughs, or `.topograph.json`.

        ## AI Project Setup Protocol

        When the user opens **Branch Chat** to describe what they are building and how they work:

        1. Read this `README.md` **and** call `topograph_project_blueprint` to confirm the authoritative Topograph workspace rules from the app.
        2. Ask at most 2–3 clarifying questions only if the domain boundaries or linked repos are genuinely ambiguous; otherwise proceed right away.
        3. Create tailored module folders (`<module>/README.md` with YAML frontmatter `module`, `owner`, `repos`, `status: draft`).
        4. Update `.topograph.json` with `defaultBaseBranch: "\(base)"`, `commonFolderName: "common"`, `sandboxFolderName: "sandbox"`, and any `linkedRepos` the user mentioned.
        5. Update `common/system-context.puml` and this `README.md` project overview (preserving the **Workspace Layout** and **Git Branching Rules** sections).
        6. Create starter diagrams (`.puml` / `.bpmn` / `.sql` / `.md` Walkthrough Board) matching the user's stack and workflow.
        7. Run `topograph_validate` and ensure `0` errors before summarizing the setup.
        """
    }

    public static func canonicalBlueprintDictionary(
        projectName: String,
        issueIDPrefix: String = "MAD",
        baseBranch: String = "main",
        projectGoal: String = "",
        initialModules: [String] = [],
        linkedRepos: [String: String] = [:],
        workspacePath: String? = nil,
        readmeExists: Bool? = nil
    ) -> [String: Any] {
        let prefix = sanitizeIssuePrefix(issueIDPrefix)
        let base = sanitizeBaseBranch(baseBranch)
        let markdown = canonicalBlueprintMarkdown(
            projectName: projectName,
            issueIDPrefix: prefix,
            baseBranch: base,
            projectGoal: projectGoal,
            initialModules: initialModules,
            linkedRepos: linkedRepos
        )
        var dict: [String: Any] = [
            "ok": true,
            "source": "topograph-embedded-blueprint",
            "version": 1,
            "projectName": projectName,
            "defaultBaseBranch": base,
            "issueIDPrefix": prefix,
            "folderLayout": [
                "common": "Shared system context, cross-cutting contracts, and conventions",
                "sandbox": "Single root scratchpad for unassigned experiments (no per-module sandbox/ folders)",
                "<module>/": "Domain folder with README.md YAML frontmatter (module, owner, repos, status), diagrams, specs, and walkthroughs",
                ".topograph.json": "Workspace lint config, defaultBaseBranch, commonFolderName, sandboxFolderName, linkedRepos",
                ".topograph/reviews.json": "Inline review annotations and ghost suggestions",
                "*.topograph-lenses.json": "Zero-pollution diagram-to-code lens sidecars next to diagrams",
                ".topograph-attachments/": "Evidence attachments referenced by Walkthrough Boards"
            ],
            "branchNamingRule": [
                "displayTitleFormat": "[ISSUE ID]: [up to 5 words english summary]",
                "gitRefFormat": "<ISSUE-ID>/<up-to-5-words-english-slug>",
                "exampleDisplayTitle": "\(prefix)-544: OAuth token refresh flow",
                "exampleGitRef": "\(prefix)-544/oauth-token-refresh-flow",
                "metadataKey": "branch.<ref>.description",
                "maxSummaryWords": 5
            ],
            "aiSetupSteps": [
                "Read workspace README.md and treat this embedded blueprint as authoritative if README.md was modified.",
                "Create tailored module folders with README.md YAML frontmatter (module, owner, repos, status).",
                "Update .topograph.json with defaultBaseBranch, commonFolderName, sandboxFolderName, and linkedRepos.",
                "Update common/system-context.puml and create starter diagrams/walkthroughs without polluting diagram syntax.",
                "Run topograph_validate and confirm 0 errors."
            ],
            "blueprintMarkdown": markdown
        ]
        if !linkedRepos.isEmpty {
            dict["linkedRepos"] = linkedRepos
        }
        if let workspacePath {
            dict["workspacePath"] = workspacePath
        }
        if let readmeExists {
            dict["readmeExists"] = readmeExists
        }
        return dict
    }

    public static func starterSystemContextPUML(projectName: String, modules: [String]) -> String {
        let safeTitle = projectName.replacingOccurrences(of: "\"", with: "'")
        let body: String
        if modules.isEmpty {
            body = """
            actor "User" as User
            component "Core System" as Core
            database "Primary Store" as DB

            User --> Core : interacts
            Core --> DB : reads / writes
            """
        } else {
            let comps = modules.enumerated().map { idx, mod -> String in
                let label = mod.replacingOccurrences(of: "-", with: " ").capitalized
                return "component \"\(label)\" as M\(idx)"
            }.joined(separator: "\n")
            let arrows = modules.indices.map { idx in
                "Gateway --> M\(idx) : routes"
            }.joined(separator: "\n")
            body = """
            actor "User" as User
            component "Entry Gateway" as Gateway
            \(comps)

            User --> Gateway : requests
            \(arrows)
            """
        }

        return """
        @startuml
        !pragma layout smetana
        skinparam defaultFontName Inter
        title \(safeTitle) — System Context

        \(body)
        @enduml
        """
    }
}

public enum WorkspaceProjectScaffolder {
    public static func createProject(_ options: WorkspaceProjectOptions) throws -> WorkspaceProjectCreationResult {
        let trimmedName = options.projectName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            throw WorkspaceProjectError.invalidProjectName
        }

        let slug = WorkspaceProjectBlueprint.slugifyFolderName(options.folderName.isEmpty ? trimmedName : options.folderName)
        guard !slug.isEmpty, !slug.contains("/"), !slug.contains("..") else {
            throw WorkspaceProjectError.invalidFolderName(options.folderName)
        }

        let issuePrefix = WorkspaceProjectBlueprint.sanitizeIssuePrefix(options.issueIDPrefix)
        let baseBranch = WorkspaceProjectBlueprint.sanitizeBaseBranch(options.defaultBaseBranch)
        let modules = options.initialModules
            .map { WorkspaceProjectBlueprint.slugifyFolderName($0) }
            .filter { !$0.isEmpty && $0 != "common" && $0 != "sandbox" }
        let uniqueModules = Array(NSOrderedSet(array: modules)).compactMap { $0 as? String }

        let parentURL = options.parentDirectoryURL.standardizedFileURL
        let projectURL = parentURL.appendingPathComponent(slug, isDirectory: true)
        let fm = FileManager.default

        var isDir: ObjCBool = false
        if fm.fileExists(atPath: projectURL.path, isDirectory: &isDir) {
            if !isDir.boolValue {
                throw WorkspaceProjectError.destinationNotEmpty(projectURL.path)
            }
            let contents = (try? fm.contentsOfDirectory(atPath: projectURL.path)) ?? []
            if !contents.isEmpty {
                throw WorkspaceProjectError.destinationNotEmpty(projectURL.path)
            }
        }

        var createdFiles: [String] = []
        var starterDiagramURL: URL?
        do {
            try fm.createDirectory(at: projectURL.appendingPathComponent("common", isDirectory: true), withIntermediateDirectories: true)
            try fm.createDirectory(at: projectURL.appendingPathComponent("sandbox", isDirectory: true), withIntermediateDirectories: true)

            // 1. README.md
            let readmeURL = projectURL.appendingPathComponent("README.md")
            let readme = WorkspaceProjectBlueprint.canonicalBlueprintMarkdown(
                projectName: trimmedName,
                issueIDPrefix: issuePrefix,
                baseBranch: baseBranch,
                projectGoal: options.projectGoal,
                initialModules: uniqueModules,
                linkedRepos: options.linkedRepos
            )
            try readme.write(to: readmeURL, atomically: true, encoding: .utf8)
            createdFiles.append("README.md")

            // 2. .topograph.json
            let lintConfig = TopographLintConfig(
                plantUMLRequiredFont: options.enableDesignCodeLint ? "Inter" : nil,
                plantUMLRequireTitle: options.enableDesignCodeLint,
                plantUMLDisallowHandwritten: options.enableDesignCodeLint,
                plantUMLRequireStandalone: options.enableDesignCodeLint,
                plantUMLRequireSmetanaForGraphvizDiagrams: options.enableDesignCodeLint,
                sandboxFolderName: "sandbox",
                commonFolderName: "common",
                defaultBaseBranch: baseBranch,
                linkedRepos: options.linkedRepos
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let cfgData = try encoder.encode(lintConfig)
            try cfgData.write(to: projectURL.appendingPathComponent(TopographLintConfig.configFilename), options: .atomic)
            createdFiles.append(TopographLintConfig.configFilename)

            // 3. .gitignore
            let gitignore = """
            .DS_Store
            *.tmp
            *.bak
            .topograph/traces*
            """
            try (gitignore + "\n").write(to: projectURL.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
            createdFiles.append(".gitignore")

            // 4. common/README.md + optional starter diagram
            let commonReadme = """
            # Common

            Shared architecture context, cross-cutting contracts, and diagram conventions for **\(trimmedName)**.
            """
            try (commonReadme + "\n").write(to: projectURL.appendingPathComponent("common/README.md"), atomically: true, encoding: .utf8)
            createdFiles.append("common/README.md")

            if options.includeStarterDiagram {
                let diagURL = projectURL.appendingPathComponent("common/system-context.puml")
                let puml = WorkspaceProjectBlueprint.starterSystemContextPUML(projectName: trimmedName, modules: uniqueModules)
                try puml.write(to: diagURL, atomically: true, encoding: .utf8)
                starterDiagramURL = diagURL
                createdFiles.append("common/system-context.puml")
            }

            // 5. Single root sandbox/README.md
            let sandboxReadme = """
            # Common Sandbox

            The single root scratchpad for quick cross-cutting sketches and unassigned experiments.

            For issue work, create a Git feature branch (`\(issuePrefix)-544: Short summary`) instead of adding nested `sandbox/` folders inside modules.
            """
            try (sandboxReadme + "\n").write(to: projectURL.appendingPathComponent("sandbox/README.md"), atomically: true, encoding: .utf8)
            createdFiles.append("sandbox/README.md")

            // 6. Optional initial modules
            for mod in uniqueModules {
                let modDir = projectURL.appendingPathComponent(mod, isDirectory: true)
                try fm.createDirectory(at: modDir, withIntermediateDirectories: true)
                let title = mod.replacingOccurrences(of: "-", with: " ").capitalized
                let modReadme = """
                ---
                module: \(mod)
                status: draft
                repos: []
                ---
                # \(title)

                Overview, diagrams, and specs for **\(title)**.
                """
                try (modReadme + "\n").write(to: modDir.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
                createdFiles.append("\(mod)/README.md")
            }
        } catch {
            throw WorkspaceProjectError.fileSystemError(error.localizedDescription)
        }

        // 7. Initialize Git repository & initial commit
        var initRes = GitService.runGit(arguments: ["init", "-b", baseBranch], in: projectURL)
        if !initRes.succeeded {
            initRes = GitService.runGit(arguments: ["init"], in: projectURL)
            if initRes.succeeded {
                _ = GitService.runGit(arguments: ["checkout", "-b", baseBranch], in: projectURL)
            }
        }
        guard initRes.succeeded else {
            throw WorkspaceProjectError.gitError(initRes.displayMessage)
        }

        let nameCheck = GitService.runGit(arguments: ["config", "user.name"], in: projectURL)
        if !nameCheck.succeeded || nameCheck.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            _ = GitService.runGit(arguments: ["config", "user.name", "Topograph User"], in: projectURL)
        }
        let emailCheck = GitService.runGit(arguments: ["config", "user.email"], in: projectURL)
        if !emailCheck.succeeded || emailCheck.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            _ = GitService.runGit(arguments: ["config", "user.email", "topograph@local"], in: projectURL)
        }

        let addRes = GitService.runGit(arguments: ["add", "-A"], in: projectURL)
        guard addRes.succeeded else {
            throw WorkspaceProjectError.gitError(addRes.displayMessage)
        }
        let commitRes = GitService.runGit(arguments: ["commit", "-m", "chore: initialize topograph project"], in: projectURL)
        guard commitRes.succeeded else {
            throw WorkspaceProjectError.gitError(commitRes.displayMessage)
        }

        let hashRes = GitService.runGit(arguments: ["rev-parse", "--short", "HEAD"], in: projectURL)
        let shortHash = hashRes.succeeded
            ? hashRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            : nil

        return WorkspaceProjectCreationResult(
            projectURL: projectURL,
            readmeURL: projectURL.appendingPathComponent("README.md"),
            starterDiagramURL: starterDiagramURL,
            baseBranch: baseBranch,
            initialCommitHash: shortHash?.isEmpty == true ? nil : shortHash,
            createdRelativePaths: createdFiles
        )
    }
}
