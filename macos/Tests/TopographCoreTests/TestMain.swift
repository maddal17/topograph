import CoreGraphics
import Darwin
import Foundation
import ImageIO
import TopographCore

enum TestFailure: Error, CustomStringConvertible {
    case assertion(String)
    var description: String {
        switch self {
        case .assertion(let msg): return msg
        }
    }
}

func assertTrue(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw TestFailure.assertion(message)
    }
}

func assertEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String) throws {
    if actual != expected {
        throw TestFailure.assertion("\(message) — expected \(expected), got \(actual)")
    }
}

@main
struct TestRunner {
    static func main() async {
        do {
            try testTranscoder()
            try testTemplateStore()
            try testBidirectionalParamsSync()
            try testSyntaxHighlighter()
            try testAutocompleteEngine()
            try testWorkspaceScanner()
            try testDiagramSourceNavigator()
            try testBPMNSupport()
            try await testLiveRenderAndJPEGExport()
            try testCLIArgumentParsing()
            try await testHeadlessCLIRenderAndValidate()
            try testBPMNDiffEngine()
            try await testPlantUMLDiffEngine()
            try testGitService()
            try testMarkdownAndSwaggerSupport()
            try testFileTypeFiltersWhiteboardAndFileCommits()
            try await testSQLDDLAndDBMLSupport()
            try await testJSONDataAndAdjacentFormats()
            try await testEFMigrationExtractorAndPGDocker()
            try testWorkspaceSearchEngine()
            try testMarkdownPlantUMLSupport()
            try await testPlantUMLSyncShutdown()
            try testManualCatalogBundle()
            try testSQLSchemaDiffAndReverseEngineering()
            try testOpenAPIAndStructuredDataDiff()
            try testMarkdownFormatter()
            try await testWorkspaceLintEngineAndCLI()
            try testIteration1EdgeCases()
            try testEditorUtilitiesAndMarkdownOutline()
            try await testPhase1TopologyProvenanceAndMCP()
            try testPhase2DesignCodeAndPinnedFiles()
            try testPhase3MermaidSupport()
            try testLikeC4Support()
            try testPhase4BridgesAndImpactMap()
            try await testPhase1AgentSetupDoctorHooksAndDeepLinks()
            try testPhase2RedactorTranscriptParserAndTraceStore()
            try testPhase3WalkthroughBoardsEvidenceAndReviews()
            try await testPhase4CodeDiffLensesStepExtractorAndNewMCPTools()
            print("ALL TESTS PASSED")
            exit(0)
        } catch {
            fputs("TEST FAILURE: \(error)\n", stderr)
            exit(1)
        }
    }

    static func testTranscoder() throws {
        print("Running testTranscoder...")
        let ascii = "@startuml\nAlice -> Bob : Hello\n@enduml"
        let res1 = PlantUMLTranscoder.prepareAndEncode(ascii)
        try assertTrue(!res1.encoded.isEmpty, "Encoded ASCII payload must not be empty")
        try assertEqual(res1.leadingTrimmedLines, 0, "No leading lines should be trimmed")

        let unicode = """
        ' Leading comment 1
        
        @startuml
        Alice -> Bob : Привет 🚀 #F8FAFC
        @enduml
        """
        let res2 = PlantUMLTranscoder.prepareAndEncode(unicode)
        try assertEqual(res2.leadingTrimmedLines, 2, "Should track 2 leading comment/blank lines")
        try assertTrue(res2.normalizedSource.hasPrefix("@startuml"), "Normalized source should start with @startuml")
        try assertTrue(!res2.encoded.contains("+") && !res2.encoded.contains("/"), "Must use PlantUML 64-char alphabet")
        print("  PASS testTranscoder")
    }

    static func testTemplateStore() throws {
        print("Running testTemplateStore...")
        let builtIns = TemplateStore.factoryBuiltIns
        try assertTrue(builtIns.contains(where: { $0.id == "er" && $0.name == "ER Diagram" }), "Factory templates must include ER Diagram")
        let mdTpl = builtIns.first(where: { $0.id == "markdown-doc" })
        try assertTrue(mdTpl != nil, "Factory templates must include markdown-doc")
        if let mdTpl {
            try assertEqual(mdTpl.kind, .markdown, "Markdown built-in must use markdown kind")
            try assertEqual(mdTpl.kind.fileExtension, "md", "Markdown template must save as .md")
            try assertEqual(mdTpl.kind.documentMode, .markdown, "Markdown template must open in markdown mode")
        }
        try assertTrue(!TemplateStore.blankMarkdownTemplateCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Blank Markdown starter must not be empty")
        for tpl in builtIns {
            try assertTrue(!tpl.name.contains("—"), "Built-in template name should be concise diagram type only, got: \(tpl.name)")
            try assertTrue(!tpl.code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "Built-in template \(tpl.name) must include sample code")
        }

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlantUMLTemplateStoreTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let jsonURL = dir.appendingPathComponent("templates.json")

        let store = TemplateStore(storageURL: jsonURL)
        let custom = store.createCustomTemplate(
            name: "Microservice Saga",
            kind: .sequence,
            code: "@startuml\nSaga -> Billing : reserve()\n@enduml"
        )
        try assertTrue(!custom.isBuiltIn, "Created custom template must not be marked built-in")

        if var erTpl = store.loadTemplates().first(where: { $0.id == "er" }) {
            erTpl.code += "\n' Custom ER footer\n"
            store.saveTemplate(erTpl)
        }

        // Reload with a fresh TemplateStore instance pointing to same JSON file
        let reloadedStore = TemplateStore(storageURL: jsonURL)
        let reloadedList = reloadedStore.loadTemplates()
        try assertTrue(reloadedStore.isBuiltInCustomized(id: "er"), "Edited ER built-in should report customized")
        try assertTrue(reloadedList.contains(where: { $0.id == custom.id && $0.name == "Microservice Saga" }), "Custom template must persist across store reload")
        let editedER = reloadedList.first(where: { $0.id == "er" })!
        try assertTrue(editedER.code.contains("Custom ER footer"), "Edited built-in code must persist")

        let restoredER = reloadedStore.resetBuiltInTemplate(id: "er")
        try assertEqual(restoredER?.name, "ER Diagram", "Reset built-in should restore default name")
        try assertTrue(!reloadedStore.isBuiltInCustomized(id: "er"), "Reset built-in must clear customized state")

        reloadedStore.deleteCustomTemplate(id: custom.id)
        try assertTrue(!reloadedStore.loadTemplates().contains(where: { $0.id == custom.id }), "Deleted custom template should be removed")
        print("  PASS testTemplateStore")
    }

    static func testBidirectionalParamsSync() throws {
        print("Running testBidirectionalParamsSync...")
        var params = DiagramParameters()
        params.targetWidth = 1200
        params.direction = .leftToRight
        params.lineType = .orthogonal
        params.nodeSpacing = 45
        params.rankSpacing = 60
        params.padding = 10
        params.theme = "cerulean"
        params.shadowing = false
        params.monochrome = false
        params.handwritten = true
        params.canvasBackgroundColor = "#F8FAFC"
        params.elementBackgroundColor = "#EFF6FF"
        params.elementBorderColor = "#2563EB"
        params.elementBorderThickness = 2.0
        params.roundCorner = 12
        params.fontName = "Helvetica Neue"
        params.fontSize = 14
        params.fontColor = "#0F172A"
        params.arrowColor = "#1D4ED8"
        params.arrowThickness = 1.5
        params.autonumber = true
        params.hideFootbox = true
        params.sequenceMessageAlign = .center
        params.responseMessageBelowArrow = true
        params.lifelineStrategy = .nosolid
        params.boxPadding = 12
        params.participantPadding = 24
        params.hideCircle = true
        params.hideEmptyMembers = true
        params.classAttributeIconSize = 0
        params.packageStyle = .folder
        params.componentStyle = .uml2
        params.actorStyle = .awesome
        params.hideEmptyDescription = true
        params.conditionStyle = .insideDiamond
        params.wrapWidth = 250
        params.mindmapNodePadding = 12
        params.mindmapNodeMargin = 10

        let baseCode = """
        @startuml
        ' User diagram comment
        participant "API Gateway" as GW
        participant "Auth Service" as Auth
        GW -> Auth : Authenticate
        @enduml
        """

        let applied = DiagramParamsSyncEngine.apply(params, to: baseCode)
        try assertTrue(applied.contains(DiagramParamsSyncEngine.startMarker), "Managed start marker missing")
        try assertTrue(applied.contains("scale 1200 width"), "Width directive missing")
        try assertTrue(applied.contains("left to right direction"), "Direction directive missing")
        try assertTrue(applied.contains("!theme cerulean"), "Theme directive missing")
        try assertTrue(applied.contains("!option handwritten true"), "handwritten !option directive missing")
        try assertTrue(!applied.lowercased().contains("skinparam handwritten"), "Deprecated skinparam handwritten must not be emitted")
        try assertTrue(applied.contains("participant {"), "Style participant block missing")
        try assertTrue(!applied.lowercased().contains("participantpadding"), "Ignored skinparam ParticipantPadding must not be emitted")
        try assertTrue(applied.contains("autonumber"), "autonumber directive missing")
        try assertTrue(applied.contains("hide circle"), "hide circle directive missing")
        try assertTrue(applied.contains("skinparam packageStyle folder"), "packageStyle skinparam missing")
        try assertTrue(applied.contains("GW -> Auth : Authenticate"), "Diagram content must remain intact")

        let reparsed = DiagramParamsSyncEngine.parse(from: applied)
        try assertEqual(reparsed, params, "Reparsed parameters must match applied parameters exactly")

        // Legacy skinparam migration -> modern !option / <style>
        let legacyParamsCode = """
        @startuml
        skinparam ParticipantPadding 20
        skinparam handwritten true
        Alice -> Bob : Hi
        @enduml
        """
        let legacyParsed = DiagramParamsSyncEngine.parse(from: legacyParamsCode)
        try assertEqual(legacyParsed.participantPadding, 20, "Legacy skinparam ParticipantPadding should still parse")
        try assertEqual(legacyParsed.handwritten, true, "Legacy skinparam handwritten should still parse")
        let migratedLegacy = DiagramParamsSyncEngine.apply(legacyParsed, to: legacyParamsCode)
        try assertTrue(migratedLegacy.contains("participant {"), "Migrated code must use <style> participant")
        try assertTrue(migratedLegacy.contains("!option handwritten true"), "Migrated code must use !option handwritten")
        try assertTrue(!migratedLegacy.lowercased().contains("skinparam participantpadding"), "Migrated code must strip skinparam ParticipantPadding")
        try assertTrue(!migratedLegacy.lowercased().contains("skinparam handwritten"), "Migrated code must strip skinparam handwritten")

        // WBS diagram node padding/margin must emit wbsDiagram { node { ... } }
        let wbsBase = "@startwbs\n* Root\n** Child\n@endwbs\n"
        var wbsParams = DiagramParameters()
        wbsParams.mindmapNodePadding = 14
        wbsParams.mindmapNodeMargin = 10
        let appliedWbs = DiagramParamsSyncEngine.apply(wbsParams, to: wbsBase)
        try assertTrue(appliedWbs.contains("wbsDiagram {"), "WBS diagram must emit wbsDiagram style block")
        try assertTrue(!appliedWbs.contains("mindmapDiagram {"), "WBS diagram must not emit mindmapDiagram style block")
        let reparsedWbs = DiagramParamsSyncEngine.parse(from: appliedWbs)
        try assertEqual(reparsedWbs.mindmapNodePadding, 14, "WBS node padding must round-trip")
        try assertEqual(reparsedWbs.mindmapNodeMargin, 10, "WBS node margin must round-trip")

        // ER Diagram built-in standalone parsing + unsetting
        let erCode = TemplateStore.factoryBuiltIns.first(where: { $0.id == "er" })!.code
        var erParsed = DiagramParamsSyncEngine.parse(from: erCode)
        try assertTrue(erParsed.hideCircle, "ER Diagram template should parse hideCircle == true")
        try assertEqual(erParsed.lineType, .orthogonal, "ER Diagram template should parse lineType == .orthogonal")
        erParsed.hideCircle = false
        let erUpdated = DiagramParamsSyncEngine.apply(erParsed, to: erCode)
        try assertTrue(!erUpdated.lowercased().contains("hide circle"), "Disabling hideCircle must strip standalone hide circle")

        // Parsing external standalone directives
        let externalPUML = """
        @startuml
        scale 900 width
        left to right direction
        !theme blueprint
        skinparam backgroundColor #F8FAFC
        skinparam linetype ortho
        A -> B : Ping
        @enduml
        """
        let parsedExt = DiagramParamsSyncEngine.parse(from: externalPUML)
        try assertEqual(parsedExt.targetWidth, 900, "Standalone scale width should parse")
        try assertEqual(parsedExt.direction, .leftToRight, "Standalone direction should parse")
        try assertEqual(parsedExt.theme, "blueprint", "Standalone theme should parse")
        try assertEqual(parsedExt.canvasBackgroundColor, "#F8FAFC", "Standalone backgroundColor should parse")
        try assertEqual(parsedExt.lineType, .orthogonal, "Standalone linetype should parse")

        // Resetting parameters must remove managed block while preserving 100% of user lines
        let resetCode = DiagramParamsSyncEngine.apply(DiagramParameters(), to: applied)
        try assertTrue(!resetCode.contains(DiagramParamsSyncEngine.startMarker), "Managed block should be removed on reset")
        try assertTrue(resetCode.contains("' User diagram comment"), "User comment must be preserved on reset")
        try assertTrue(resetCode.contains("GW -> Auth : Authenticate"), "User arrows must be preserved on reset")
        print("  PASS testBidirectionalParamsSync")
    }

    static func testSyntaxHighlighter() throws {
        print("Running testSyntaxHighlighter...")
        let sample = """
        @startuml
        !theme cerulean
        ' Full-line comment
        participant "User's Gateway" as GW
        GW -> Auth : "User's Order" #2563EB
        @enduml
        """
        let tokens = PlantUMLSyntaxHighlighter.tokenize(sample)
        let ns = sample as NSString

        let directives = tokens.filter { $0.kind == .directive }.map { ns.substring(with: $0.range) }
        try assertTrue(directives.contains("@startuml") && directives.contains("@enduml"), "Must tokenize directives")

        let preprocs = tokens.filter { $0.kind == .preprocessor }.map { ns.substring(with: $0.range) }
        try assertTrue(preprocs.contains("!theme"), "Must tokenize !theme preprocessor")

        let comments = tokens.filter { $0.kind == .comment }.map { ns.substring(with: $0.range) }
        try assertEqual(comments.count, 1, "Only the full-line comment should be tokenized as comment")
        try assertTrue(comments[0].contains("Full-line comment"), "Comment text mismatch")

        let strings = tokens.filter { $0.kind == .string }.map { ns.substring(with: $0.range) }
        try assertTrue(strings.contains("\"User's Order\""), "Apostrophe inside string must stay a string token")

        let arrows = tokens.filter { $0.kind == .arrow }.map { ns.substring(with: $0.range) }
        try assertTrue(arrows.contains("->"), "Must tokenize -> arrow")

        let hexes = tokens.filter { $0.kind == .colorHex }.map { ns.substring(with: $0.range) }
        try assertTrue(hexes.contains("#2563EB"), "Must tokenize hex color")
        print("  PASS testSyntaxHighlighter")
    }

    static func testAutocompleteEngine() throws {
        print("Running testAutocompleteEngine...")
        // 1. Theme context
        let themeSrc = "@startuml\n!theme cer"
        let themeRes = PlantUMLAutocompleteEngine.complete(in: themeSrc, cursorUTF16Offset: (themeSrc as NSString).length)
        try assertTrue(themeRes.items.contains(where: { $0.label == "cerulean" }), "Should suggest cerulean after !theme")

        // 2. Skinparam context
        let skinSrc = "@startuml\nskinparam round"
        let skinRes = PlantUMLAutocompleteEngine.complete(in: skinSrc, cursorUTF16Offset: (skinSrc as NSString).length)
        try assertTrue(skinRes.items.contains(where: { $0.label == "roundCorner" }), "Should suggest roundCorner after skinparam")

        // 3. Declared document symbols
        let symSrc = "@startuml\nparticipant \"Order Service\" as OrderSvc\nOrder"
        let symRes = PlantUMLAutocompleteEngine.complete(in: symSrc, cursorUTF16Offset: (symSrc as NSString).length)
        try assertTrue(symRes.items.contains(where: { $0.label == "OrderSvc" && $0.category == .symbol }), "Should suggest declared OrderSvc symbol")

        // 4. Suppressed in comments
        let commentSrc = "@startuml\n' partic"
        let commentRes = PlantUMLAutocompleteEngine.complete(in: commentSrc, cursorUTF16Offset: (commentSrc as NSString).length)
        try assertTrue(commentRes.items.isEmpty, "Autocomplete must be suppressed inside comments")
        print("  PASS testAutocompleteEngine")
    }

    static func testWorkspaceScanner() throws {
        print("Running testWorkspaceScanner...")
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlantUMLScannerTest-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: root)
        }

        let dir02 = root.appendingPathComponent("02_services", isDirectory: true)
        let dir01 = root.appendingPathComponent("01_common", isDirectory: true)
        let dirDocs = root.appendingPathComponent("empty_docs", isDirectory: true)
        let dirGit = root.appendingPathComponent(".git", isDirectory: true)
        let dirModules = root.appendingPathComponent("node_modules/pkg", isDirectory: true)

        try FileManager.default.createDirectory(at: dir02, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir01, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dirDocs, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dirGit, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dirModules, withIntermediateDirectories: true)

        try "@startuml\nA -> B\n@enduml\n".write(to: dir02.appendingPathComponent("order.puml"), atomically: true, encoding: .utf8)
        try "@startuml\nskinparam shadowing false\n@enduml\n".write(to: dir01.appendingPathComponent("theme.iuml"), atomically: true, encoding: .utf8)
        try "# Notes\n".write(to: dirDocs.appendingPathComponent("notes.md"), atomically: true, encoding: .utf8)
        try "ref: refs/heads/main\n".write(to: dirGit.appendingPathComponent("HEAD"), atomically: true, encoding: .utf8)
        try "@startuml\nX -> Y\n@enduml\n".write(to: dirModules.appendingPathComponent("ignored.puml"), atomically: true, encoding: .utf8)
        try "@startuml\nRoot -> Leaf\n@enduml\n".write(to: root.appendingPathComponent("root_flow.puml"), atomically: true, encoding: .utf8)

        let scan = WorkspaceScanner.scan(rootURL: root)
        try assertEqual(scan.plantUMLFiles, 3, "Expected 3 non-ignored PlantUML files")
        try assertEqual(scan.totalFiles, 4, "Expected 4 total non-ignored files")

        let childNames = scan.rootNode.children.map(\.name)
        try assertEqual(childNames, ["01_common", "02_services", "empty_docs", "root_flow.puml"], "Expected folders sorted first naturally")

        // Filter: PlantUML only prunes empty_docs
        let pumlOnly = WorkspaceScanner.flattenVisible(
            root: scan.rootNode,
            expandedPaths: [],
            searchQuery: "",
            plantUMLOnly: true
        )
        let pumlTopNames = pumlOnly.map(\.node.name)
        try assertEqual(pumlTopNames, ["01_common", "02_services", "root_flow.puml"], "Empty/non-PUML folder must be pruned in PUML-only mode")

        // Search auto-expands nested matches even when expandedPaths is empty
        let searchEntries = WorkspaceScanner.flattenVisible(
            root: scan.rootNode,
            expandedPaths: [],
            searchQuery: "order",
            plantUMLOnly: false
        )
        let searchNames = searchEntries.map(\.node.name)
        try assertEqual(searchNames, ["02_services", "order.puml"], "Search should auto-expand matching nested folder")

        // Ancestor dirty descendant check
        let orderCanonical = WorkspaceScanner.canonicalPath(for: dir02.appendingPathComponent("order.puml"))
        let dir02Node = scan.rootNode.children.first { $0.name == "02_services" }!
        let dir01Node = scan.rootNode.children.first { $0.name == "01_common" }!
        try assertTrue(
            WorkspaceScanner.containsDescendant(in: dir02Node, matchingCanonicalPaths: [orderCanonical]),
            "02_services should report dirty descendant matching order.puml"
        )
        try assertTrue(
            !WorkspaceScanner.containsDescendant(in: dir01Node, matchingCanonicalPaths: [orderCanonical]),
            "01_common should not report dirty descendant for order.puml"
        )

        // All directory paths & Quick Open fuzzy matching
        let allDirs = WorkspaceScanner.allDirectoryPaths(in: scan.rootNode)
        try assertEqual(allDirs.count, 3, "Expected 3 non-ignored directories")

        let exactMatch = WorkspaceScanner.quickOpenMatches(root: scan.rootNode, query: "ord")
        try assertEqual(exactMatch.first?.relativePath, "02_services/order.puml", "Quick Open 'ord' must rank order.puml first")

        let fuzzyMatch = WorkspaceScanner.quickOpenMatches(root: scan.rootNode, query: "rfp")
        try assertTrue(fuzzyMatch.contains(where: { $0.relativePath == "root_flow.puml" }), "Quick Open fuzzy 'rfp' must match root_flow.puml")
        print("  PASS testWorkspaceScanner")
    }

    static func testDiagramSourceNavigator() throws {
        print("Running testDiagramSourceNavigator...")

        // 1. Sequence diagram with 2 leading comment lines -> sourceLineOffset = 2
        let seqSrc = """
        ' Leading comment 1

        @startuml
        participant "API Gateway" as GW
        participant "Auth Service" as Auth
        GW -> Auth : POST /oauth/token
        @enduml
        """
        let seqHit = DiagramHitContext(
            rawSourceLine: 3, // 0-based index from `@startuml`: line 6 (`GW -> Auth : POST /oauth/token`)
            qualifiedName: nil,
            clickedText: "POST /oauth/token",
            groupTexts: ["POST /oauth/token"],
            elementClass: "message"
        )
        let seqLoc = DiagramSourceNavigator.resolve(hit: seqHit, in: seqSrc, sourceLineOffset: 2)
        try assertEqual(seqLoc?.line, 6, "Sequence message with leading comment offset must resolve to line 6")

        // 2. ER Diagram entity header AND specific field click inside `{ ... }`
        let erSrc = TemplateStore.factoryBuiltIns.first(where: { $0.id == "er" })!.code
        let erHeaderHit = DiagramHitContext(
            rawSourceLine: 5, // line 6: entity "users" as users {
            qualifiedName: "users",
            clickedText: "users",
            groupTexts: ["users", "id : uuid «PK»", "email : varchar(255) «UK»"],
            elementClass: "entity"
        )
        let erHeaderLoc = DiagramSourceNavigator.resolve(hit: erHeaderHit, in: erSrc, sourceLineOffset: 0)
        try assertEqual(erHeaderLoc?.line, 6, "Clicking ER entity header must resolve to entity declaration line 6")

        let erFieldHit = DiagramHitContext(
            rawSourceLine: 5,
            qualifiedName: "users",
            clickedText: "email : varchar(255) «UK»",
            groupTexts: ["users", "id : uuid «PK»", "email : varchar(255) «UK»"],
            elementClass: "entity"
        )
        let erFieldLoc = DiagramSourceNavigator.resolve(hit: erFieldHit, in: erSrc, sourceLineOffset: 0)
        try assertEqual(erFieldLoc?.line, 9, "Clicking ER entity member field must refine to exact line 9 (* email)")

        // 3. Activity step (rawSourceLine == nil fallback)
        let actSrc = """
        @startuml
        start
        :Checkout & Build Artifacts;
        if (All Checks Green?) then (yes)
          :Deploy to Staging;
        endif
        stop
        @enduml
        """
        let actHit = DiagramHitContext(
            rawSourceLine: nil,
            qualifiedName: nil,
            clickedText: nil,
            groupTexts: ["Checkout & Build Artifacts"]
        )
        let actLoc = DiagramSourceNavigator.resolve(hit: actHit, in: actSrc, sourceLineOffset: 0)
        try assertEqual(actLoc?.line, 3, "Activity step fallback must resolve to line 3")

        // 4. MindMap node (rawSourceLine == nil fallback)
        let mmSrc = TemplateStore.factoryBuiltIns.first(where: { $0.id == "mindmap" })!.code
        let mmHit = DiagramHitContext(
            rawSourceLine: nil,
            qualifiedName: nil,
            clickedText: "Idempotency Keys",
            groupTexts: ["Idempotency Keys"]
        )
        let mmLoc = DiagramSourceNavigator.resolve(hit: mmHit, in: mmSrc, sourceLineOffset: 0)
        try assertEqual(mmLoc?.line, 4, "MindMap node fallback must resolve to line 4 (*** Idempotency Keys)")

        print("  PASS testDiagramSourceNavigator")
    }

    static func testBPMNSupport() throws {
        print("Running testBPMNSupport...")

        // 1. Document mode detection
        try assertEqual(BPMNSupport.detectMode(for: URL(fileURLWithPath: "/tmp/flow.bpmn"), content: ""), .bpmn, ".bpmn must detect .bpmn")
        try assertEqual(BPMNSupport.detectMode(for: URL(fileURLWithPath: "/tmp/flow.bpmn2"), content: ""), .bpmn, ".bpmn2 must detect .bpmn")
        try assertEqual(BPMNSupport.detectMode(for: URL(fileURLWithPath: "/tmp/seq.puml"), content: ""), .plantUML, ".puml must detect .plantUML")
        try assertEqual(
            BPMNSupport.detectMode(
                for: URL(fileURLWithPath: "/tmp/sample.xml"),
                content: "<bpmn:definitions xmlns:bpmn=\"http://www.omg.org/spec/BPMN/20100524/MODEL\"></bpmn:definitions>"
            ),
            .bpmn,
            "BPMN XML with .xml extension must detect .bpmn"
        )
        try assertEqual(
            BPMNSupport.detectMode(for: URL(fileURLWithPath: "/tmp/config.xml"), content: "<config><port>8080</port></config>"),
            .plantUML,
            "Generic XML must not misclassify as .bpmn"
        )
        try assertEqual(
            BPMNSupport.detectMode(for: nil, content: TemplateStore.blankBPMNTemplateCode),
            .bpmn,
            "Untitled BPMN buffer must detect .bpmn"
        )

        // 2. Built-in BPMN templates + blank template validation
        let bpmnTemplates = TemplateStore.factoryBuiltIns.filter { $0.kind == .bpmn }
        try assertTrue(bpmnTemplates.count >= 2, "Must provide at least 2 built-in BPMN 2.0 templates")
        for tpl in bpmnTemplates {
            try assertTrue(BPMNXMLValidator.validate(tpl.code) == nil, "Built-in BPMN template '\(tpl.name)' failed XML validation")
        }
        try assertTrue(BPMNXMLValidator.validate(TemplateStore.blankBPMNTemplateCode) == nil, "Blank BPMN template must validate cleanly")

        // 3. Malformed XML & non-BPMN root validation
        let badXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <bpmn:definitions>
          <bpmn:process id="P1">
            <bpmn:startEvent id="S1">
          </bpmn:process>
        </bpmn:definitions>
        """
        let badErr = BPMNXMLValidator.validate(badXML)
        try assertTrue(badErr != nil, "Mismatched closing XML tag must produce validation error")
        try assertTrue((badErr?.line ?? 0) >= 4, "Validation error line should point at or after unclosed tag")

        let wrongRootErr = BPMNXMLValidator.validate("<project><name>Demo</name></project>")
        try assertTrue(wrongRootErr != nil && wrongRootErr!.message.contains("definitions"), "Non-BPMN root must be rejected")

        // 4. XML syntax highlighting
        let xmlSample = "<!-- comment -->\n<bpmn:task id=\"Task_1\" name=\"Review\" />"
        let xmlTokens = XMLSyntaxHighlighter.tokenize(xmlSample)
        let nsXML = xmlSample as NSString
        try assertTrue(xmlTokens.contains { $0.kind == .comment && nsXML.substring(with: $0.range).contains("comment") }, "XML comment must tokenize")
        try assertTrue(xmlTokens.contains { $0.kind == .directive && nsXML.substring(with: $0.range) == "<bpmn:task" }, "XML tag must tokenize as directive")
        try assertTrue(xmlTokens.contains { $0.kind == .keyword && nsXML.substring(with: $0.range) == "id" }, "XML attribute must tokenize as keyword")
        try assertTrue(xmlTokens.contains { $0.kind == .string && nsXML.substring(with: $0.range) == "\"Task_1\"" }, "XML attribute value must tokenize as string")

        // 5. BPMN source navigator
        let procCode = bpmnTemplates.first(where: { $0.id == "bpmn-process" })!.code
        let startLine = BPMNSourceNavigator.resolveLine(elementID: "StartEvent_1", in: procCode)
        let reviewLine = BPMNSourceNavigator.resolveLine(elementID: "Activity_ReviewOrder", in: procCode)
        try assertTrue((startLine ?? 0) > 1, "Must locate StartEvent_1 line")
        try assertTrue((reviewLine ?? 0) > (startLine ?? 0), "Must locate Activity_ReviewOrder after StartEvent_1")

        // 6. Workspace scanner classification & filter retention for .bpmn / .bpmn2
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlantUMLBPMNScannerTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let flowsDir = root.appendingPathComponent("flows", isDirectory: true)
        try FileManager.default.createDirectory(at: flowsDir, withIntermediateDirectories: true)
        try TemplateStore.blankBPMNTemplateCode.write(to: flowsDir.appendingPathComponent("approval.bpmn"), atomically: true, encoding: .utf8)
        try TemplateStore.blankBPMNTemplateCode.write(to: flowsDir.appendingPathComponent("legacy.bpmn2"), atomically: true, encoding: .utf8)
        try "@startuml\nA -> B\n@enduml\n".write(to: root.appendingPathComponent("arch.puml"), atomically: true, encoding: .utf8)
        try "# Notes\n".write(to: root.appendingPathComponent("notes.md"), atomically: true, encoding: .utf8)

        let scan = WorkspaceScanner.scan(rootURL: root)
        try assertEqual(scan.plantUMLFiles, 3, "Diagram count should include 1 .puml + 2 BPMN files")
        let filtered = WorkspaceScanner.flattenVisible(root: scan.rootNode, expandedPaths: [WorkspaceScanner.canonicalPath(for: flowsDir)], searchQuery: "", plantUMLOnly: true)
        let names = filtered.map(\.node.name)
        try assertTrue(names.contains("approval.bpmn") && names.contains("legacy.bpmn2") && names.contains("arch.puml"), "Diagram filter must keep .bpmn, .bpmn2, and .puml")
        try assertTrue(!names.contains("notes.md"), "Diagram filter must hide non-diagram .md")

        // 6b. BPMN process indexing & <callActivity> target lookup
        let sampleWithComments = """
        <?xml version="1.0" encoding="UTF-8"?>
        <bpmn:definitions xmlns:bpmn="http://www.omg.org/spec/BPMN/20100524/MODEL">
          <!-- <bpmn:process id="CommentedOutProcess" name="Ignored" /> -->
          <bpmn:process id="Process_OrderApproval" name="Order &amp; Pay" isExecutable="false" />
        </bpmn:definitions>
        """
        let extracted = BPMNProcessIndexer.extractProcesses(from: sampleWithComments)
        try assertEqual(extracted.count, 1, "Must ignore commented-out process elements")
        try assertEqual(extracted.first?.id, "Process_OrderApproval", "Must extract BPMN process ID")
        try assertEqual(extracted.first?.name, "Order & Pay", "Must decode XML entities in process name")

        let nestedSubDir = flowsDir.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nestedSubDir, withIntermediateDirectories: true)
        let approvalURL = flowsDir.appendingPathComponent("approval.bpmn")
        let childURL = nestedSubDir.appendingPathComponent("child.bpmn")
        try sampleWithComments.write(to: approvalURL, atomically: true, encoding: .utf8)
        let childXML = TemplateStore.blankBPMNTemplateCode.replacingOccurrences(of: "id=\"Process_1\"", with: "id=\"Process_ChildSubflow\"")
        try childXML.write(to: childURL, atomically: true, encoding: .utf8)

        let indexedScan = WorkspaceScanner.scan(rootURL: root)
        let resolvedChild = BPMNProcessIndexer.resolve(processID: "Process_ChildSubflow", in: indexedScan.bpmnProcessIndex)
        try assertEqual(resolvedChild?.canonicalPath, WorkspaceScanner.canonicalPath(for: childURL), "Workspace scan must index nested BPMN process IDs")

        let tieBreakIndex: [String: [BPMNProcessIndexEntry]] = [
            "Shared_Proc": [
                BPMNProcessIndexEntry(processID: "Shared_Proc", processName: nil, fileURL: flowsDir.appendingPathComponent("a.bpmn"), canonicalPath: WorkspaceScanner.canonicalPath(for: flowsDir.appendingPathComponent("a.bpmn"))),
                BPMNProcessIndexEntry(processID: "Shared_Proc", processName: nil, fileURL: nestedSubDir.appendingPathComponent("b.bpmn"), canonicalPath: WorkspaceScanner.canonicalPath(for: nestedSubDir.appendingPathComponent("b.bpmn")))
            ]
        ]
        let preferredHit = BPMNProcessIndexer.resolve(processID: "Shared_Proc", in: tieBreakIndex, preferredDirectory: nestedSubDir)
        try assertEqual(preferredHit?.fileURL.lastPathComponent, "b.bpmn", "Resolver must prefer same directory when duplicate process IDs exist")

        // 7. Export metrics & PNG-to-JPEG compositing
        let metrics = PlantUMLRenderService.computeExportMetrics(baseWidth: 800, baseHeight: 400, sizingMode: .customPixelWidth(2400))
        try assertEqual(metrics.pixelWidth, 2400, "Custom pixel width mismatch")
        try assertEqual(metrics.pixelHeight, 1200, "Aspect ratio height mismatch")
        try assertEqual(metrics.effectiveDPI, 288, "DPI calculation mismatch")

        // Create a tiny 4x4 RGBA PNG in memory and composite to opaque white JPEG
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let cg = ctx.makeImage() else {
            throw TestFailure.assertion("Failed creating synthetic PNG CGImage")
        }
        let pngMut = NSMutableData()
        guard let pngDest = CGImageDestinationCreateWithData(pngMut as CFMutableData, "public.png" as CFString, 1, nil) else {
            throw TestFailure.assertion("Failed creating PNG destination")
        }
        CGImageDestinationAddImage(pngDest, cg, nil)
        try assertTrue(CGImageDestinationFinalize(pngDest), "Failed finalizing synthetic PNG")

        let jpegRes = try PlantUMLRenderService.compositePNGToJPEG(
            pngData: pngMut as Data,
            quality: 0.95,
            backgroundColorHex: "#FFFFFF",
            dpi: 288
        )
        try verifyJPEGPropertiesAndBackground(jpegData: jpegRes.jpegData, expectedDPI: 288)

        print("  PASS testBPMNSupport")
    }

    static func testLiveRenderAndJPEGExport() async throws {
        print("Running testLiveRenderAndJPEGExport...")
        let service = PlantUMLRenderService()
        defer {
            Task { await service.shutdown() }
        }

        // Warm-up + Render all built-in templates (including Sequence, ER Diagram, Class, Component, Use Case, Deployment, MindMap, WBS)
        let seq = TemplateStore.factoryBuiltIns.first(where: { $0.id == "sequence" })!.code
        let seqRes = try await service.renderSVG(source: seq)
        try assertTrue(seqRes.syntaxError == nil, "Sequence template should have no syntax error")
        try assertTrue(seqRes.svgString.contains("<svg"), "Sequence output must contain <svg")
        try assertTrue(seqRes.diagramWidth > 50 && seqRes.diagramHeight > 50, "Sequence dimensions must be > 50")

        for tpl in TemplateStore.factoryBuiltIns where tpl.id != "sequence" && tpl.kind.documentMode == .plantUML {
            let res = try await service.renderSVG(source: tpl.code)
            try assertTrue(res.syntaxError == nil, "Built-in template '\(tpl.name)' failed syntax check: \(String(describing: res.syntaxError))")
            try assertTrue(res.svgString.contains("<svg"), "Built-in template '\(tpl.name)' missing <svg output")
            try assertTrue(res.diagramWidth > 40 && res.diagramHeight > 40, "Built-in template '\(tpl.name)' rendered invalid dimensions \(res.diagramWidth)x\(res.diagramHeight)")
            if tpl.id == "component" {
                print("  Warm component diagram render took \(res.renderDurationMs) ms (size \(res.diagramWidth)x\(res.diagramHeight))")
                try assertTrue(res.renderDurationMs < 500, "Warm render should be fast (< 500ms)")
            }
        }

        // Verify diagram-specific parameters render cleanly without PlantUML deprecation/ignored warnings
        var seqParams = DiagramParameters()
        seqParams.autonumber = true
        seqParams.hideFootbox = true
        seqParams.sequenceMessageAlign = .center
        seqParams.lifelineStrategy = .nosolid
        seqParams.boxPadding = 12
        seqParams.participantPadding = 24
        seqParams.handwritten = true
        let styledSeq = DiagramParamsSyncEngine.apply(seqParams, to: seq)
        let styledSeqRes = try await service.renderSVG(source: styledSeq)
        try assertTrue(styledSeqRes.syntaxError == nil, "Sequence with diagram-specific params had syntax error: \(String(describing: styledSeqRes.syntaxError))")
        try assertTrue(!styledSeqRes.svgString.lowercased().contains("is ignored"), "Sequence SVG must not emit 'is ignored' warning banner")
        try assertTrue(!styledSeqRes.svgString.lowercased().contains("is deprecated"), "Sequence SVG must not emit 'is deprecated' warning banner")

        let mmCode = TemplateStore.factoryBuiltIns.first(where: { $0.id == "mindmap" })!.code
        var mmParams = DiagramParameters()
        mmParams.mindmapNodePadding = 12
        mmParams.mindmapNodeMargin = 10
        mmParams.wrapWidth = 220
        let styledMM = DiagramParamsSyncEngine.apply(mmParams, to: mmCode)
        let styledMMRes = try await service.renderSVG(source: styledMM)
        try assertTrue(styledMMRes.syntaxError == nil, "MindMap with params had syntax error: \(String(describing: styledMMRes.syntaxError))")

        let wbsCode = TemplateStore.factoryBuiltIns.first(where: { $0.id == "wbs" })!.code
        var wbsRenderParams = DiagramParameters()
        wbsRenderParams.mindmapNodePadding = 14
        wbsRenderParams.mindmapNodeMargin = 10
        let styledWbs = DiagramParamsSyncEngine.apply(wbsRenderParams, to: wbsCode)
        let styledWbsRes = try await service.renderSVG(source: styledWbs)
        try assertTrue(styledWbsRes.syntaxError == nil, "WBS with params had syntax error: \(String(describing: styledWbsRes.syntaxError))")
        try assertTrue(!styledWbsRes.svgString.lowercased().contains("is ignored"), "WBS SVG must not emit warning banner")

        // Syntax error detection with leading comment offset check
        let broken = """
        ' Leading comment line 1
        ' Leading comment line 2
        @startuml
        Alice -> Bob : OK
        invalid_unknown_token_xyz ???
        @enduml
        """
        let errRes = try await service.renderSVG(source: broken)
        try assertTrue(errRes.syntaxError != nil, "Broken syntax must produce syntaxError")
        if let err = errRes.syntaxError {
            print("  Detected syntax error at line \(err.line): \(err.message)")
            try assertEqual(err.line, 5, "Error line must map to exact 1-based editor line 5")
            try assertTrue(!err.message.isEmpty, "Error message must be non-empty")
        }

        // High-res JPEG Export: 3x (288 DPI)
        let opts3x = JPEGExportOptions(sizingMode: .scaleMultiplier(3.0), quality: 0.95, backgroundColorHex: "#FFFFFF")
        let jpeg3x = try await service.exportHighResJPEG(
            source: seq,
            baseWidth: seqRes.diagramWidth,
            options: opts3x
        )
        try assertTrue(jpeg3x.jpegData.count > 10_000, "3x JPEG data must be substantial")
        try assertEqual(jpeg3x.jpegData[0], 0xFF, "JPEG magic byte 0")
        try assertEqual(jpeg3x.jpegData[1], 0xD8, "JPEG magic byte 1")
        try assertEqual(jpeg3x.jpegData[2], 0xFF, "JPEG magic byte 2")
        try assertEqual(jpeg3x.effectiveDPI, 288, "3x DPI should be 288")

        // Verify opaque white background pixel (no transparent-to-black corruption)
        try verifyJPEGPropertiesAndBackground(jpegData: jpeg3x.jpegData, expectedDPI: 288)

        // High-res JPEG Export: Custom Pixel Width = 2400 (proves no 4x scale cap)
        let opts2400 = JPEGExportOptions(sizingMode: .customPixelWidth(2400), quality: 0.95, backgroundColorHex: "#FFFFFF")
        let jpeg2400 = try await service.exportHighResJPEG(
            source: seq,
            baseWidth: seqRes.diagramWidth,
            options: opts2400
        )
        print("  Custom 2400px JPEG exported at \(jpeg2400.pixelWidth)x\(jpeg2400.pixelHeight) px @ \(jpeg2400.effectiveDPI) DPI (\(jpeg2400.jpegData.count) bytes)")
        try assertTrue(jpeg2400.pixelWidth >= 2300 && jpeg2400.pixelWidth <= 2500, "Custom 2400px JPEG width should be ~2400px, got \(jpeg2400.pixelWidth)")
        try verifyJPEGPropertiesAndBackground(jpegData: jpeg2400.jpegData, expectedDPI: jpeg2400.effectiveDPI)

        await service.shutdown()
        print("  PASS testLiveRenderAndJPEGExport")
    }

    static func verifyJPEGPropertiesAndBackground(jpegData: Data, expectedDPI: Int) throws {
        guard let src = CGImageSourceCreateWithData(jpegData as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw TestFailure.assertion("Unable to decode exported JPEG via CGImageSource")
        }

        let dpiW = props[kCGImagePropertyDPIWidth] as? Int ?? 0
        try assertEqual(dpiW, expectedDPI, "Embedded JPEG DPI metadata mismatch")

        // Sample top-left pixel (0,0) in RGB
        var pixel = [UInt8](repeating: 0, count: 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else {
            throw TestFailure.assertion("Failed to create 1x1 pixel sampling context")
        }
        ctx.draw(img, in: CGRect(x: 0, y: -(img.height - 1), width: img.width, height: img.height))
        try assertTrue(pixel[0] >= 248 && pixel[1] >= 248 && pixel[2] >= 248, "Top-left background pixel must be white, got RGB(\(pixel[0]), \(pixel[1]), \(pixel[2]))")
    }

    static func testCLIArgumentParsing() throws {
        print("Running testCLIArgumentParsing...")
        guard case .help = try TopographCLI.parse(arguments: ["topograph"]) else {
            throw TestFailure.assertion("Empty CLI args should return .help")
        }
        guard case .version = try TopographCLI.parse(arguments: ["topograph", "--version"]) else {
            throw TestFailure.assertion("--version should return .version")
        }

        let cmd = try TopographCLI.parse(arguments: [
            "topograph", "render", "diagram.puml",
            "-o", "/tmp/out.jpg",
            "--width", "1800",
            "--quality", "0.9",
            "--background", "f8fafc",
            "--theme", "blueprint",
            "--direction", "lr",
            "--linetype", "ortho",
            "--no-shadow",
            "--json"
        ])
        guard case .render(let opts) = cmd else {
            throw TestFailure.assertion("Expected .render command")
        }
        try assertEqual(opts.inputPath ?? "", "diagram.puml", "Input path mismatch")
        try assertEqual(opts.outputPath ?? "", "/tmp/out.jpg", "Output path mismatch")
        try assertEqual(opts.format, .jpeg, "Inferred format must be .jpeg")
        try assertEqual(opts.customWidth ?? 0, 1800, "Custom width mismatch")
        try assertEqual(opts.backgroundColorHex ?? "", "#F8FAFC", "Normalized background hex mismatch")
        try assertEqual(opts.theme ?? "", "blueprint", "Theme mismatch")
        try assertEqual(opts.direction ?? .defaultDirection, .leftToRight, "Direction mismatch")
        try assertEqual(opts.lineType ?? .curvedDefault, .orthogonal, "Line type mismatch")
        try assertTrue(opts.noShadow, "--no-shadow must set noShadow=true")
        try assertTrue(opts.jsonOutput, "--json must set jsonOutput=true")

        guard case .validate(let valOpts) = try TopographCLI.parse(arguments: [
            "topograph", "validate", "--code", "@startuml\nA -> B\n@enduml", "--json"
        ]) else {
            throw TestFailure.assertion("Expected .validate command")
        }
        try assertTrue(valOpts.inlineCode != nil && valOpts.jsonOutput, "Validate inline code + --json must parse")

        guard case .encode(let encOpts) = try TopographCLI.parse(arguments: [
            "topograph", "encode", "--code", "@startuml\nA -> B\n@enduml"
        ]) else {
            throw TestFailure.assertion("Expected .encode command")
        }
        try assertTrue(encOpts.inlineCode != nil, "Encode inline code must parse")

        guard case .templates(let tplOpts) = try TopographCLI.parse(arguments: [
            "topograph", "templates", "--json"
        ]) else {
            throw TestFailure.assertion("Expected .templates command")
        }
        try assertTrue(tplOpts.jsonOutput, "Templates --json must parse")
        print("  PASS testCLIArgumentParsing")
    }

    static func testHeadlessCLIRenderAndValidate() async throws {
        print("Running testHeadlessCLIRenderAndValidate...")
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TopographCLITest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pumlURL = tempDir.appendingPathComponent("state_ru.puml")
        let pumlCode = """
        @startuml
        hide empty description
        state "Ожидает кода" as pending
        state "Завершён" as done
        [*] --> pending : старт
        pending --> done : успех
        @enduml
        """
        try pumlCode.write(to: pumlURL, atomically: true, encoding: .utf8)

        // 1. PNG render
        let pngURL = tempDir.appendingPathComponent("nested/state_ru.png")
        let pngExit = await TopographCLI.run(arguments: [
            "topograph", "render", "-i", pumlURL.path, "-o", pngURL.path, "--scale", "2", "--json"
        ])
        try assertEqual(pngExit, 0, "CLI PNG render must exit 0")
        let pngData = try Data(contentsOf: pngURL)
        try assertTrue(pngData.count > 2_000, "Rendered PNG must be non-trivial")
        try assertEqual(pngData[0], 0x89, "PNG magic byte 0")
        try assertEqual(pngData[1], 0x50, "PNG magic byte 1 (P)")
        try assertEqual(pngData[2], 0x4E, "PNG magic byte 2 (N)")
        try assertEqual(pngData[3], 0x47, "PNG magic byte 3 (G)")

        // 2. Custom-width JPEG render
        let jpgURL = tempDir.appendingPathComponent("state_ru.jpg")
        let jpgExit = await TopographCLI.run(arguments: [
            "topograph", "render", pumlURL.path, "-o", jpgURL.path, "--width", "1400"
        ])
        try assertEqual(jpgExit, 0, "CLI JPEG render must exit 0")
        let jpgData = try Data(contentsOf: jpgURL)
        try assertTrue(jpgData.count > 2_000, "Rendered JPEG must be non-trivial")
        try assertEqual(jpgData[0], 0xFF, "JPEG magic byte 0")
        try assertEqual(jpgData[1], 0xD8, "JPEG magic byte 1")
        try assertEqual(jpgData[2], 0xFF, "JPEG magic byte 2")
        if let src = CGImageSourceCreateWithData(jpgData as CFData, nil),
           let img = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            try assertTrue(img.width >= 1300 && img.width <= 1500, "JPEG custom width should be ~1400px, got \(img.width)")
        } else {
            throw TestFailure.assertion("Unable to decode CLI JPEG image")
        }

        // 3. SVG render
        let svgURL = tempDir.appendingPathComponent("state_ru.svg")
        let svgExit = await TopographCLI.run(arguments: [
            "topograph", "render", pumlURL.path, "-o", svgURL.path, "--format", "svg"
        ])
        try assertEqual(svgExit, 0, "CLI SVG render must exit 0")
        let svgText = try String(contentsOf: svgURL, encoding: .utf8)
        try assertTrue(svgText.contains("<svg"), "Rendered SVG must contain <svg")

        // 4. Validate valid & invalid diagrams (PlantUML & BPMN)
        let validExit = await TopographCLI.run(arguments: [
            "topograph", "validate", pumlURL.path, "--json"
        ])
        try assertEqual(validExit, 0, "CLI validate on valid diagram must exit 0")

        let badCode = "@startuml\nAlice -> Bob : ok\ninvalid_unknown_token_xyz ???\n@enduml"
        let invalidExit = await TopographCLI.run(arguments: [
            "topograph", "validate", "--code", badCode, "--json"
        ])
        try assertEqual(invalidExit, 2, "CLI validate on broken syntax must exit 2")

        let bpmnURL = tempDir.appendingPathComponent("process.bpmn")
        try TemplateStore.blankBPMNTemplateCode.write(to: bpmnURL, atomically: true, encoding: .utf8)
        let bpmnValidExit = await TopographCLI.run(arguments: [
            "topograph", "validate", bpmnURL.path, "--json"
        ])
        try assertEqual(bpmnValidExit, 0, "CLI validate on valid BPMN file must exit 0")

        // 5. Legacy PlantUML Studio parameter block migration check
        let legacySource = """
        @startuml
        ' === PlantUML Studio Parameters ===
        skinparam linetype ortho
        ' === End PlantUML Studio Parameters ===
        Alice -> Bob
        @enduml
        """
        let parsedLegacy = DiagramParamsSyncEngine.parse(from: legacySource)
        try assertEqual(parsedLegacy.lineType, .orthogonal, "Legacy parameter block must parse")
        let migratedSource = DiagramParamsSyncEngine.apply(parsedLegacy, to: legacySource)
        try assertTrue(!migratedSource.contains("PlantUML Studio Parameters"), "Legacy marker must be replaced cleanly")
        try assertTrue(migratedSource.contains(DiagramParamsSyncEngine.startMarker), "New Topograph marker must be emitted")
        print("  PASS testHeadlessCLIRenderAndValidate")
    }

    static func testBPMNDiffEngine() throws {
        print("Running testBPMNDiffEngine...")
        let baseXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <bpmn:definitions xmlns:bpmn="http://www.omg.org/spec/BPMN/20100524/MODEL"
                          xmlns:bpmndi="http://www.omg.org/spec/BPMN/20100524/DI"
                          xmlns:dc="http://www.omg.org/spec/DD/20100524/DC"
                          xmlns:di="http://www.omg.org/spec/DD/20100524/DI"
                          id="Defs_1">
          <bpmn:process id="Proc_1" isExecutable="false">
            <bpmn:startEvent id="Start_1" name="Start" />
            <bpmn:task id="Task_Keep" name="Validate Order" />
            <bpmn:task id="Task_Rename" name="Check Stock" />
            <bpmn:task id="Task_Move" name="Pack Box" />
            <bpmn:task id="Task_Old" name="Legacy Audit" />
            <bpmn:endEvent id="End_1" name="Done" />
          </bpmn:process>
          <bpmndi:BPMNDiagram id="Diag_1">
            <bpmndi:BPMNPlane id="Plane_1" bpmnElement="Proc_1">
              <bpmndi:BPMNShape id="S_Start" bpmnElement="Start_1"><dc:Bounds x="100" y="100" width="36" height="36" /></bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="S_Keep" bpmnElement="Task_Keep"><dc:Bounds x="200" y="80" width="100" height="80" /></bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="S_Rename" bpmnElement="Task_Rename"><dc:Bounds x="340" y="80" width="100" height="80" /></bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="S_Move" bpmnElement="Task_Move"><dc:Bounds x="480" y="80" width="100" height="80" /></bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="S_Old" bpmnElement="Task_Old"><dc:Bounds x="620" y="80" width="100" height="80" /></bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="S_End" bpmnElement="End_1"><dc:Bounds x="760" y="100" width="36" height="36" /></bpmndi:BPMNShape>
            </bpmndi:BPMNPlane>
          </bpmndi:BPMNDiagram>
        </bpmn:definitions>
        """

        // Shift all coordinates globally by (+150, +80), rename Task_Rename, move Task_Move by extra (+40, 0), remove Task_Old, add Task_New
        let targetXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <bpmn:definitions xmlns:bpmn="http://www.omg.org/spec/BPMN/20100524/MODEL"
                          xmlns:bpmndi="http://www.omg.org/spec/BPMN/20100524/DI"
                          xmlns:dc="http://www.omg.org/spec/DD/20100524/DC"
                          xmlns:di="http://www.omg.org/spec/DD/20100524/DI"
                          id="Defs_1">
          <bpmn:process id="Proc_1" isExecutable="false">
            <bpmn:startEvent id="Start_1" name="Start" />
            <bpmn:task id="Task_Keep" name="Validate Order" />
            <bpmn:task id="Task_Rename" name="Verify Inventory" />
            <bpmn:task id="Task_Move" name="Pack Box" />
            <bpmn:serviceTask id="Task_New" name="Notify Carrier" />
            <bpmn:endEvent id="End_1" name="Done" />
          </bpmn:process>
          <bpmndi:BPMNDiagram id="Diag_1">
            <bpmndi:BPMNPlane id="Plane_1" bpmnElement="Proc_1">
              <bpmndi:BPMNShape id="S_Start" bpmnElement="Start_1"><dc:Bounds x="250" y="180" width="36" height="36" /></bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="S_Keep" bpmnElement="Task_Keep"><dc:Bounds x="350" y="160" width="100" height="80" /></bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="S_Rename" bpmnElement="Task_Rename"><dc:Bounds x="490" y="160" width="100" height="80" /></bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="S_Move" bpmnElement="Task_Move"><dc:Bounds x="670" y="160" width="100" height="80" /></bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="S_New" bpmnElement="Task_New"><dc:Bounds x="810" y="160" width="100" height="80" /></bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="S_End" bpmnElement="End_1"><dc:Bounds x="910" y="180" width="36" height="36" /></bpmndi:BPMNShape>
            </bpmndi:BPMNPlane>
          </bpmndi:BPMNDiagram>
        </bpmn:definitions>
        """

        let report = BPMNDiffEngine.diff(baseXML: baseXML, targetXML: targetXML)
        try assertEqual(report.alignOffsetX, 150.0, "Global median alignOffsetX must be 150")
        try assertEqual(report.alignOffsetY, 80.0, "Global median alignOffsetY must be 80")
        try assertEqual(report.counts.added, 1, "Added count")
        try assertEqual(report.counts.removed, 1, "Removed count")
        try assertEqual(report.counts.modified, 1, "Modified count")
        try assertEqual(report.counts.moved, 1, "Moved count")
        try assertEqual(report.counts.unchanged, 3, "Start, Validate Order, Done should remain unchanged after global alignment")

        // Pass 2 structural fallback when IDs are regenerated
        let regenXML = baseXML
            .replacingOccurrences(of: "Task_Keep", with: "Task_Keep_Regen")
            .replacingOccurrences(of: "Task_Old", with: "Task_Old_Regen")
        let regenReport = BPMNDiffEngine.diff(baseXML: baseXML, targetXML: regenXML)
        try assertEqual(regenReport.counts.totalChanges, 0, "Regenerated IDs with same name/type/bounds must still match via Pass 2")
        print("  PASS testBPMNDiffEngine")
    }

    static func testPlantUMLDiffEngine() async throws {
        print("Running testPlantUMLDiffEngine...")
        let seqBase = """
        @startuml
        participant Client
        participant Gateway
        Client -> Gateway : POST /orders
        Gateway --> Client : 202 Accepted
        @enduml
        """
        let seqTarget = """
        @startuml
        participant Client
        participant Gateway
        participant Billing
        Client -> Gateway : POST /orders (v2)
        Gateway -> Billing : Reserve Funds
        Gateway --> Client : 202 Accepted
        @enduml
        """
        let seqMerge = PlantUMLDiffEngine.analyzeAndMerge(baseSource: seqBase, targetSource: seqTarget)
        try assertTrue(seqMerge.canUseUnifiedGraph, "Sequence diff should produce unified graph")
        try assertEqual(seqMerge.report.counts.added, 2, "Billing participant + Reserve Funds message added")
        try assertEqual(seqMerge.report.counts.modified, 1, "POST /orders message modified")

        let classBase = """
        @startuml
        class Order {
          +id: UUID
          +legacyFlag: Bool
        }
        class OldAudit
        Order --> OldAudit : logs
        @enduml
        """
        let classTarget = """
        @startuml
        class Order {
          +id: UUID
          +totalCents: Int
        }
        class Payment
        Order --> Payment : charges
        @enduml
        """
        let classMerge = PlantUMLDiffEngine.analyzeAndMerge(baseSource: classBase, targetSource: classTarget)
        try assertTrue(classMerge.canUseUnifiedGraph, "Class diff should produce unified graph")
        try assertTrue(classMerge.report.counts.added >= 2 && classMerge.report.counts.removed >= 2 && classMerge.report.counts.modified >= 1,
                       "Class diff counts mismatch: \(classMerge.report.counts)")

        // Render both synthesized merged sources through live PlantUML to ensure 0 syntax errors
        let service = PlantUMLRenderService()
        let seqRender = try await service.renderSVG(source: seqMerge.mergedSource!)
        try assertTrue(seqRender.syntaxError == nil, "Merged sequence diagram must render without syntax errors: \(String(describing: seqRender.syntaxError))")
        try assertTrue(seqRender.svgString.contains("<svg"), "Merged sequence SVG must be non-empty")

        let classRender = try await service.renderSVG(source: classMerge.mergedSource!)
        try assertTrue(classRender.syntaxError == nil, "Merged class diagram must render without syntax errors: \(String(describing: classRender.syntaxError))")
        try assertTrue(classRender.svgString.contains("<svg"), "Merged class SVG must be non-empty")
        await service.shutdown()

        // Safety gate fallback checks
        let mindmap = "@startmindmap\n* Root\n** Child\n@endmindmap"
        let mmRes = PlantUMLDiffEngine.analyzeAndMerge(baseSource: mindmap, targetSource: mindmap + "\n** Extra")
        try assertTrue(!mmRes.canUseUnifiedGraph, "Mindmap must fall back to SVG overlay")
        try assertEqual(mmRes.report.strategy, .plantUmlSvgOverlay, "Fallback strategy must be plantUmlSvgOverlay")
        try assertTrue(mmRes.report.counts.added >= 1, "Fallback report must still record added line")

        // Enterprise sequence diagram with database participants, autonumber, dividers, multiline labels, alt/else/end, and end note
        let enterpriseBase = """
        @startuml
        autonumber
        title orders-api (Accounts)
        actor "Клиент" as Client
        participant "orders-api" as Back
        database "Oracle" as Oracle
        database "Redis" as Redis
        == 1. Основные счета ==
        Client -> Back : POST /v2/api/Accounts/GetAccounts\\n[Authorize]
        Back -> Redis : Чтение GetAccounts_*
        Back -> Oracle : Чтение MOBILE.ACCOUNTS\\n(+ филиал 00444)
        alt Cache Hit
          Back --> Client : 200 OK
        else Fallback
          Back --> Client : 200 Empty
        end
        note over Client, Redis #FEF9C3
          Δ Дефекты кода:
          • Старый пункт 1
          • Неизменный пункт 2
        end note
        @enduml
        """
        let enterpriseTarget = """
        @startuml
        autonumber
        title orders-api (Accounts)
        actor "Клиент" as Client
        participant "orders-api" as Back
        database "Oracle" as Oracle
        database "Redis" as Redis
        == 1. Основные счета ==
        Client -> Back : POST /v2/api/Accounts/GetAccounts\\n[Authorize]
        Back -> Oracle : Чтение MOBILE.ACCOUNTS\\n(+ филиал 00444)
        alt Cache Hit
          Back --> Client : 200 OK
        else Fallback
          Back --> Client : 200 Empty
        end
        note over Client, Redis #FEF9C3
          Δ Дефекты кода:
          • Новый пункт 1
          • Неизменный пункт 2
        end note
        @enduml
        """
        let entMerge = PlantUMLDiffEngine.analyzeAndMerge(baseSource: enterpriseBase, targetSource: enterpriseTarget)
        try assertTrue(entMerge.canUseUnifiedGraph, "Sequence with database, autonumber, divider, alt/end, and note...end note must merge cleanly")
        try assertEqual(entMerge.report.strategy, .plantUmlUnifiedGraph, "Enterprise sequence strategy mismatch")
        try assertEqual(entMerge.report.counts.removed, 1, "Only Redis read message removed")
        try assertEqual(entMerge.report.counts.modified, 1, "Only Note body modified")
        try assertEqual(entMerge.report.counts.added, 0, "No false-positive added steps after autonumber shift")
        let mergedSrc = entMerge.mergedSource ?? ""
        try assertTrue(mergedSrc.contains("autonumber stop") && mergedSrc.contains("autonumber resume"), "Removed step must pause autonumber")
        try assertTrue(mergedSrc.contains("== <color:#64748B>1. Основные счета</color> =="), "Divider must remain in timeline")
        try assertTrue(mergedSrc.contains("end note"), "Multi-line note must stay balanced")

        let entRender = try await service.renderSVG(source: mergedSrc)
        try assertTrue(entRender.syntaxError == nil, "Merged enterprise sequence must render without syntax errors: \(String(describing: entRender.syntaxError))")
        try assertTrue(entRender.svgString.contains("<svg"), "Merged enterprise sequence SVG must be non-empty")

        print("  PASS testPlantUMLDiffEngine")
    }

    static func testGitService() throws {
        print("Running testGitService...")
        let fm = FileManager.default
        let nonGitDir = fm.temporaryDirectory.appendingPathComponent("TopographNonGit-\(UUID().uuidString)", isDirectory: true)
        let repoDir = fm.temporaryDirectory.appendingPathComponent("TopographGit-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: nonGitDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: repoDir, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: nonGitDir)
            try? fm.removeItem(at: repoDir)
        }

        let nonSnap = GitService.inspectRepository(workspaceURL: nonGitDir)
        try assertTrue(!nonSnap.isGitRepo, "Non-git folder must report isGitRepo == false")

        func runGitSync(_ args: [String]) throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            p.arguments = args
            p.currentDirectoryURL = repoDir
            try p.run()
            p.waitUntilExit()
            try assertEqual(p.terminationStatus, 0, "git \(args.joined(separator: " ")) failed")
        }

        try runGitSync(["init"])
        try runGitSync(["config", "user.name", "Topograph Test"])
        try runGitSync(["config", "user.email", "test@topograph.local"])

        let archURL = repoDir.appendingPathComponent("arch.puml")
        let subDir = repoDir.appendingPathComponent("flows", isDirectory: true)
        try fm.createDirectory(at: subDir, withIntermediateDirectories: true)
        let flowURL = subDir.appendingPathComponent("order.bpmn")

        let archV1 = "@startuml\nparticipant Gateway\nparticipant Auth\nGateway -> Auth : Validate\n@enduml\n"
        try archV1.write(to: archURL, atomically: true, encoding: .utf8)
        try TemplateStore.blankBPMNTemplateCode.write(to: flowURL, atomically: true, encoding: .utf8)
        try runGitSync(["add", "."])
        try runGitSync(["commit", "-m", "Initial diagrams"])

        let archV2 = "@startuml\nparticipant Gateway\nparticipant Auth\nparticipant Billing\nGateway -> Auth : Validate\nGateway -> Billing : Charge\n@enduml\n"
        try archV2.write(to: archURL, atomically: true, encoding: .utf8)
        try "Architecture notes\n".write(to: repoDir.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
        try runGitSync(["add", "."])
        try runGitSync(["commit", "-m", "Add Billing service"])

        let archV3 = archV2.replacingOccurrences(of: "Charge", with: "Capture")
        try archV3.write(to: archURL, atomically: true, encoding: .utf8)
        try "@startuml\nAlice -> Bob : Draft\n@enduml\n".write(to: repoDir.appendingPathComponent("new_seq.puml"), atomically: true, encoding: .utf8)

        let snap = GitService.inspectRepository(workspaceURL: repoDir)
        try assertTrue(snap.isGitRepo, "Initialized git directory must be detected")
        try assertTrue(!snap.branchName.isEmpty, "Branch name must be non-empty")
        try assertEqual(snap.recentCommits.count, 2, "Expected 2 commits")
        try assertEqual(snap.recentCommits[0].subject, "Add Billing service", "Latest commit subject mismatch")

        let archCanon = WorkspaceScanner.canonicalPath(for: archURL)
        let newCanon = WorkspaceScanner.canonicalPath(for: repoDir.appendingPathComponent("new_seq.puml"))
        try assertEqual(snap.statusByCanonicalPath[archCanon], .modified, "arch.puml must be modified")
        try assertEqual(snap.statusByCanonicalPath[newCanon], .untracked, "new_seq.puml must be untracked")

        // Subfolder inspection must still find repoRootURL & changes
        let subSnap = GitService.inspectRepository(workspaceURL: subDir)
        try assertTrue(subSnap.isGitRepo && subSnap.recentCommits.count == 2, "Subfolder must resolve parent git repo")

        let fileHistory = GitService.fileCommits(fileURL: archURL, repoRootURL: snap.repoRootURL!)
        try assertEqual(fileHistory.count, 2, "arch.puml must have 2 commits in file history")

        let commit2Files = GitService.commitFiles(hash: snap.recentCommits[0].hash, repoRootURL: snap.repoRootURL!)
        try assertTrue(commit2Files.contains(where: { $0.relativePath == "arch.puml" && $0.status == .modified }), "Commit 2 files must list modified arch.puml")
        try assertTrue(commit2Files.contains(where: { $0.relativePath == "notes.txt" && $0.status == .added }), "Commit 2 files must list added notes.txt")

        let headContent = GitService.fileContentAtRevision(revision: "HEAD", relativePath: "arch.puml", repoRootURL: snap.repoRootURL!)
        try assertEqual(headContent, archV2, "HEAD content of arch.puml must match v2")
        let parentHash = GitService.parentRevision(for: snap.recentCommits[0].hash, repoRootURL: snap.repoRootURL!)
        try assertTrue(parentHash != nil, "Commit 2 must have a parent revision")
        let v1Content = GitService.fileContentAtRevision(revision: parentHash!, relativePath: "arch.puml", repoRootURL: snap.repoRootURL!)
        try assertEqual(v1Content, archV1, "Parent revision content must match v1")

        // Write, branch & remote commands against a local bare remote
        let bareRemoteDir = fm.temporaryDirectory.appendingPathComponent("TopographBareRemote-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: bareRemoteDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: bareRemoteDir) }

        let initBare = Process()
        initBare.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        initBare.arguments = ["init", "--bare"]
        initBare.currentDirectoryURL = bareRemoteDir
        try initBare.run()
        initBare.waitUntilExit()
        try assertEqual(initBare.terminationStatus, 0, "git init --bare failed")

        try runGitSync(["remote", "add", "origin", bareRemoteDir.path])

        // Stage & unstage single file
        let stageOne = GitService.stageFiles(["arch.puml"], repoRootURL: repoDir)
        try assertTrue(stageOne.succeeded, "stageFiles failed: \(stageOne.displayMessage)")
        var afterStage = GitService.inspectRepository(workspaceURL: repoDir)
        try assertTrue(afterStage.changes.first(where: { $0.relativePath == "arch.puml" })?.isStaged == true, "arch.puml must be staged")

        let unstageOne = GitService.unstageFiles(["arch.puml"], repoRootURL: repoDir)
        try assertTrue(unstageOne.succeeded, "unstageFiles failed: \(unstageOne.displayMessage)")
        afterStage = GitService.inspectRepository(workspaceURL: repoDir)
        try assertTrue(afterStage.changes.first(where: { $0.relativePath == "arch.puml" })?.isStaged == false, "arch.puml must be unstaged")

        // Stage all & commit
        let stageAllRes = GitService.stageAll(repoRootURL: repoDir)
        try assertTrue(stageAllRes.succeeded, "stageAll failed: \(stageAllRes.displayMessage)")
        let commitRes = GitService.commit(message: "Capture payment flow", repoRootURL: repoDir)
        try assertTrue(commitRes.succeeded, "commit failed: \(commitRes.displayMessage)")

        let prePush = GitService.inspectRepository(workspaceURL: repoDir)
        try assertTrue(prePush.hasRemote, "hasRemote must be true after adding origin")
        try assertTrue(!prePush.hasUpstream, "hasUpstream must be false before first push")

        // Push (sets upstream automatically)
        let pushRes = GitService.push(repoRootURL: repoDir, setUpstreamIfNeeded: true)
        try assertTrue(pushRes.succeeded, "push failed: \(pushRes.displayMessage)")

        let postPush = GitService.inspectRepository(workspaceURL: repoDir)
        try assertTrue(postPush.hasUpstream, "hasUpstream must be true after push -u")
        try assertEqual(postPush.aheadCount, 0, "aheadCount must be 0 after push")

        let fetchRes = GitService.fetch(repoRootURL: repoDir)
        try assertTrue(fetchRes.succeeded, "fetch failed: \(fetchRes.displayMessage)")
        let pullRes = GitService.pull(repoRootURL: repoDir)
        try assertTrue(pullRes.succeeded, "pull failed: \(pullRes.displayMessage)")

        // Verify commit reached bare remote
        let remoteLog = Process()
        remoteLog.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        remoteLog.arguments = ["log", "-n", "1", "--format=%s", postPush.branchName]
        remoteLog.currentDirectoryURL = bareRemoteDir
        let pipe = Pipe()
        remoteLog.standardOutput = pipe
        try remoteLog.run()
        remoteLog.waitUntilExit()
        try assertEqual(remoteLog.terminationStatus, 0, "git log on bare remote failed")
        let remoteHeadMsg = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        try assertEqual(remoteHeadMsg, "Capture payment flow", "Bare remote HEAD must have pushed commit")

        // Create & switch branch
        let branchRes = GitService.checkoutBranch("feature/test", createNew: true, repoRootURL: repoDir)
        try assertTrue(branchRes.succeeded, "checkoutBranch failed: \(branchRes.displayMessage)")
        let branchSnap = GitService.inspectRepository(workspaceURL: repoDir)
        try assertEqual(branchSnap.branchName, "feature/test", "Active branch must switch to feature/test")
        try assertTrue(branchSnap.localBranches.contains("feature/test"), "localBranches must include feature/test")

        // Discard tracked & untracked changes
        try "// dirty\n".write(to: archURL, atomically: true, encoding: .utf8)
        let tempUntracked = repoDir.appendingPathComponent("scratch.txt")
        try "temp".write(to: tempUntracked, atomically: true, encoding: .utf8)
        let dirtySnap = GitService.inspectRepository(workspaceURL: repoDir)
        if let archChange = dirtySnap.changes.first(where: { $0.relativePath == "arch.puml" }) {
            let discTracked = GitService.discardFileChanges(archChange, repoRootURL: repoDir)
            try assertTrue(discTracked.succeeded, "discard tracked file failed: \(discTracked.displayMessage)")
        } else {
            throw TestFailure.assertion("Expected arch.puml in dirty snapshot")
        }
        if let scratchChange = dirtySnap.changes.first(where: { $0.relativePath == "scratch.txt" }) {
            let discUntracked = GitService.discardFileChanges(scratchChange, repoRootURL: repoDir)
            try assertTrue(discUntracked.succeeded, "discard untracked file failed: \(discUntracked.displayMessage)")
        } else {
            throw TestFailure.assertion("Expected scratch.txt in dirty snapshot")
        }
        try assertTrue(!fm.fileExists(atPath: tempUntracked.path), "Untracked file must be deleted on discard")

        print("  PASS testGitService")
    }

    static func testMarkdownAndSwaggerSupport() throws {
        print("Running testMarkdownAndSwaggerSupport...")

        // 1. WorkspaceScanner file classification
        let mdURL = URL(fileURLWithPath: "/tmp/README.md")
        let mdKind = WorkspaceScanner.classifyFile(url: mdURL, isDirectory: false)
        try assertEqual(mdKind, .markdown, ".md must classify as .markdown")
        let mdNode = FileTreeNode(id: mdURL.path, url: mdURL, name: "README.md", kind: .markdown)
        try assertTrue(!mdNode.isDiagramFile, "Markdown node must not count as diagram file")
        try assertTrue(mdNode.isEditableText, "Markdown node must be editable")

        for name in ["swagger.json", "api-contracts-swagger.json", "openapi.json"] {
            let url = URL(fileURLWithPath: "/tmp/\(name)")
            let kind = WorkspaceScanner.classifyFile(url: url, isDirectory: false)
            try assertEqual(kind, .swagger, "\(name) must classify as .swagger")
            let node = FileTreeNode(id: url.path, url: url, name: name, kind: .swagger)
            try assertTrue(!node.isDiagramFile, "\(name) must not count as diagram file")
            try assertTrue(node.isEditableText, "\(name) must be editable")
        }

        let plainJSONURL = URL(fileURLWithPath: "/tmp/package.json")
        try assertEqual(WorkspaceScanner.classifyFile(url: plainJSONURL, isDirectory: false), .jsonData, "package.json must classify as .jsonData")

        // 2. Mode detection
        try assertEqual(BPMNSupport.detectMode(for: mdURL, content: "# Title"), .markdown, "Markdown file must detect .markdown mode")
        try assertEqual(BPMNSupport.detectMode(for: URL(fileURLWithPath: "/tmp/swagger.json"), content: "{}"), .swagger, "swagger.json must detect .swagger mode")

        let openAPI3 = """
        {
          "openapi": "3.0.3",
          "info": { "title": "Orders API", "version": "1.0.0" },
          "paths": { "/orders": { "get": { "summary": "List" } } }
        }
        """
        let swagger2 = """
        {
          "swagger": "2.0",
          "info": { "title": "Legacy API", "version": "1.0" },
          "paths": {}
        }
        """
        let yamlSpec = """
        openapi: 3.0.0
        info:
          title: YAML API
          version: 1.0.0
        """
        let genericJSONURL = URL(fileURLWithPath: "/tmp/api.json")
        try assertEqual(BPMNSupport.detectMode(for: genericJSONURL, content: openAPI3), .swagger, "Generic .json with openapi 3.0 must detect .swagger")
        try assertEqual(BPMNSupport.detectMode(for: genericJSONURL, content: swagger2), .swagger, "Generic .json with swagger 2.0 must detect .swagger")
        try assertEqual(BPMNSupport.detectMode(for: URL(fileURLWithPath: "/tmp/api.yaml"), content: yamlSpec), .swagger, "YAML with openapi: must detect .swagger")

        // 3. SwaggerValidator
        try assertTrue(SwaggerValidator.validate(openAPI3) == nil, "Valid OpenAPI 3.0 JSON must pass validation")
        try assertTrue(SwaggerValidator.validate(swagger2) == nil, "Valid Swagger 2.0 JSON must pass validation")
        try assertTrue(SwaggerValidator.validate(#"{ "info": { "title": "Not Swagger" } }"#) != nil, "JSON missing openapi/swagger must fail validation")
        try assertTrue(SwaggerValidator.validate("{\n  \"openapi\": \"3.0.3\",\n  \"broken\": \n}") != nil, "Malformed JSON must fail validation")

        // 4. Highlighters
        let mdTokens = MarkdownSyntaxHighlighter.tokenize("# Heading\n\n`code` **bold** [link](https://example.com)")
        try assertTrue(!mdTokens.isEmpty, "Markdown highlighter must produce tokens")
        let jsonTokens = JSONSyntaxHighlighter.tokenize(openAPI3)
        try assertTrue(!jsonTokens.isEmpty, "JSON highlighter must produce tokens")

        print("  PASS testMarkdownAndSwaggerSupport")
    }

    static func testFileTypeFiltersWhiteboardAndFileCommits() throws {
        print("Running testFileTypeFiltersWhiteboardAndFileCommits...")

        // 1. Whiteboard detection & validation
        let drawioURL = URL(fileURLWithPath: "/tmp/arch.drawio")
        let topographURL = URL(fileURLWithPath: "/tmp/notes.topograph")
        try assertEqual(WorkspaceScanner.classifyFile(url: drawioURL, isDirectory: false), .whiteboard, ".drawio must classify as .whiteboard")
        try assertEqual(WorkspaceScanner.classifyFile(url: topographURL, isDirectory: false), .whiteboard, ".topograph must classify as .whiteboard")
        try assertEqual(BPMNSupport.detectMode(for: drawioURL, content: ""), .whiteboard, ".drawio must detect .whiteboard mode")
        try assertEqual(BPMNSupport.detectMode(for: topographURL, content: ""), .whiteboard, ".topograph must detect .whiteboard mode")
        try assertEqual(BPMNSupport.detectMode(for: nil, content: WhiteboardSupport.blankWhiteboardXML), .whiteboard, "<mxfile> content must detect .whiteboard mode")
        try assertTrue(WhiteboardXMLValidator.validate(WhiteboardSupport.starterArchitectureXML) == nil, "Starter whiteboard XML must validate cleanly")
        try assertTrue(WhiteboardXMLValidator.validate("<mxfile><broken") != nil, "Malformed whiteboard XML must return syntax error")
        try assertTrue(WhiteboardXMLValidator.validate("<otherRoot/>") != nil, "Wrong root XML element must return syntax error")

        // 2. WorkspaceFileTypeFilter & empty-directory pruning
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("TopographFilterTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        let pumlDir = tempRoot.appendingPathComponent("puml-only", isDirectory: true)
        let wbDir = tempRoot.appendingPathComponent("boards", isDirectory: true)
        let docsDir = tempRoot.appendingPathComponent("docs", isDirectory: true)
        try FileManager.default.createDirectory(at: pumlDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: wbDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)

        try "@startuml\nA -> B\n@enduml\n".write(to: pumlDir.appendingPathComponent("flow.puml"), atomically: true, encoding: .utf8)
        try WhiteboardSupport.blankWhiteboardXML.write(to: wbDir.appendingPathComponent("sketch.drawio"), atomically: true, encoding: .utf8)
        try "# Notes".write(to: docsDir.appendingPathComponent("readme.md"), atomically: true, encoding: .utf8)

        let scan = WorkspaceScanner.scan(rootURL: tempRoot)
        let allExpanded = WorkspaceScanner.allDirectoryPaths(in: scan.rootNode)

        let onlyWB = WorkspaceScanner.flattenVisible(
            root: scan.rootNode,
            expandedPaths: allExpanded,
            searchQuery: "",
            fileTypeFilter: .whiteboard
        )
        try assertTrue(onlyWB.contains(where: { $0.node.name == "sketch.drawio" }), "Whiteboard filter must include .drawio files")
        try assertTrue(!onlyWB.contains(where: { $0.node.name == "puml-only" }), "Whiteboard filter must prune directories without whiteboard files")
        try assertTrue(!onlyWB.contains(where: { $0.node.name == "flow.puml" }), "Whiteboard filter must exclude .puml files")

        let onlyMD = WorkspaceScanner.flattenVisible(
            root: scan.rootNode,
            expandedPaths: allExpanded,
            searchQuery: "",
            fileTypeFilter: .markdown
        )
        try assertTrue(onlyMD.contains(where: { $0.node.name == "readme.md" }), "Markdown filter must include .md files")
        try assertTrue(!onlyMD.contains(where: { $0.node.name == "sketch.drawio" }), "Markdown filter must exclude .drawio files")

        // 3. GitService.fetchFileLastCommits on real repo
        func runGit(_ args: [String]) throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            p.arguments = args
            p.currentDirectoryURL = tempRoot
            try p.run()
            p.waitUntilExit()
            try assertEqual(p.terminationStatus, 0, "git \(args.joined(separator: " ")) failed")
        }
        try runGit(["init"])
        try runGit(["config", "user.name", "Topograph Test"])
        try runGit(["config", "user.email", "test@topograph.local"])
        try runGit(["add", "puml-only/flow.puml"])
        try runGit(["commit", "-m", "Add sequence flow"])
        try runGit(["add", "boards/sketch.drawio"])
        try runGit(["commit", "-m", "Add whiteboard sketch"])

        let commitsByFile = GitService.fetchFileLastCommits(repoRootURL: tempRoot, maxCommits: 50)
        let flowKey = WorkspaceScanner.canonicalPath(for: pumlDir.appendingPathComponent("flow.puml"))
        let boardKey = WorkspaceScanner.canonicalPath(for: wbDir.appendingPathComponent("sketch.drawio"))
        try assertEqual(commitsByFile[flowKey]?.subject, "Add sequence flow", "flow.puml must map to its last commit subject")
        try assertEqual(commitsByFile[boardKey]?.subject, "Add whiteboard sketch", "sketch.drawio must map to its last commit subject")

        print("  PASS testFileTypeFiltersWhiteboardAndFileCommits")
    }

    static func testSQLDDLAndDBMLSupport() async throws {
        print("Running testSQLDDLAndDBMLSupport...")

        // 1. Classification & mode detection
        let sqlURL = URL(fileURLWithPath: "/tmp/schema.sql")
        let ddlURL = URL(fileURLWithPath: "/tmp/schema.ddl")
        let dbmlURL = URL(fileURLWithPath: "/tmp/schema.dbml")
        try assertEqual(WorkspaceScanner.classifyFile(url: sqlURL, isDirectory: false), .sqlDDL, ".sql must classify as .sqlDDL")
        try assertEqual(WorkspaceScanner.classifyFile(url: ddlURL, isDirectory: false), .sqlDDL, ".ddl must classify as .sqlDDL")
        try assertEqual(WorkspaceScanner.classifyFile(url: dbmlURL, isDirectory: false), .sqlDDL, ".dbml must classify as .sqlDDL")
        try assertEqual(BPMNSupport.detectMode(for: sqlURL, content: ""), .sqlDDL, ".sql must open in .sqlDDL mode")
        try assertEqual(BPMNSupport.detectMode(for: dbmlURL, content: ""), .sqlDDL, ".dbml must open in .sqlDDL mode")
        try assertEqual(BPMNSupport.detectMode(for: nil, content: SQLDDLSupport.starterEcommerceSQLDDL), .sqlDDL, "CREATE TABLE content must detect .sqlDDL mode")
        try assertEqual(BPMNSupport.detectMode(for: nil, content: SQLDDLSupport.starterEcommerceDBML), .sqlDDL, "DBML Table content must detect .sqlDDL mode")

        // 2. Syntax & dialect detection
        try assertEqual(SQLDDLSupport.detectSyntax(for: sqlURL, content: SQLDDLSupport.starterEcommerceSQLDDL), .sql, "SQL content must detect .sql syntax")
        try assertEqual(SQLDDLSupport.detectSyntax(for: dbmlURL, content: SQLDDLSupport.starterEcommerceDBML), .dbml, "DBML content must detect .dbml syntax")
        try assertEqual(SQLDDLSupport.detectDialect(from: SQLDDLSupport.starterEcommerceSQLDDL), .postgresql, "Starter SQL must detect PostgreSQL")
        try assertEqual(SQLDDLSupport.detectDialect(from: "CREATE TABLE [dbo].[users] (id UNIQUEIDENTIFIER PRIMARY KEY, name NVARCHAR(100));"), .sqlServer, "TSQL must detect SQL Server")
        try assertEqual(SQLDDLSupport.detectDialect(from: "CREATE TABLE users (id NUMBER(19) PRIMARY KEY, name VARCHAR2(100));"), .oracle, "Oracle DDL must detect Oracle")
        try assertEqual(SQLDDLSupport.detectDialect(from: "CREATE TABLE `users` (id BIGINT AUTO_INCREMENT PRIMARY KEY);"), .mysql, "MySQL DDL must detect MySQL")

        // 3. Validator & summary
        try assertTrue(SQLDDLValidator.validate(SQLDDLSupport.starterEcommerceSQLDDL) == nil, "Starter SQL DDL must validate cleanly")
        try assertTrue(SQLDDLValidator.validate(SQLDDLSupport.starterEcommerceDBML) == nil, "Starter DBML must validate cleanly")
        let unclosedParen = SQLDDLValidator.validate("CREATE TABLE broken (\n  id uuid PRIMARY KEY\n")
        try assertEqual(unclosedParen?.line, 1, "Unclosed paren must report opening line 1")
        let unclosedStr = SQLDDLValidator.validate("CREATE TABLE t (\n  s varchar(10) DEFAULT 'oops\n);")
        try assertEqual(unclosedStr?.line, 2, "Unclosed string literal must report line 2")

        let sqlSummary = SQLDDLValidator.quickSummary(SQLDDLSupport.starterEcommerceSQLDDL, url: sqlURL)
        try assertEqual(sqlSummary.syntax, .sql, "Quick summary syntax should be .sql")
        try assertEqual(sqlSummary.tableCount, 4, "Starter SQL DDL should report 4 tables")
        try assertEqual(sqlSummary.relationCount, 3, "Starter SQL DDL should report 3 foreign keys")

        let dbmlSummary = SQLDDLValidator.quickSummary(SQLDDLSupport.starterEcommerceDBML, url: dbmlURL)
        try assertEqual(dbmlSummary.syntax, .dbml, "Quick summary syntax should be .dbml")
        try assertEqual(dbmlSummary.tableCount, 4, "Starter DBML should report 4 tables")

        // 4. Syntax highlighting & context-aware autocomplete
        let tokens = SQLDDLSyntaxHighlighter.tokenize(SQLDDLSupport.starterEcommerceSQLDDL + "\n-- @topograph-layout {\"dialect\":\"postgresql\"}\n")
        try assertTrue(tokens.contains(where: { $0.kind == .directive }), "SQL highlighter must emit directives")
        try assertTrue(tokens.contains(where: { $0.kind == .typeKeyword }), "SQL highlighter must emit SQL types")
        try assertTrue(tokens.contains(where: { $0.kind == .preprocessor }), "SQL highlighter must emit @topograph-layout pragma")

        let refText = "CREATE TABLE users (id uuid PRIMARY KEY);\nCREATE TABLE orders (user_id uuid REFERENCES us"
        let ac = SQLDDLAutocompleteEngine.complete(in: refText, cursorUTF16Offset: (refText as NSString).length, forceTrigger: true)
        try assertTrue(ac.items.contains(where: { $0.insertText.contains("users (id)") }), "SQL autocomplete after REFERENCES must suggest declared users (id)")

        // 5. Built-in templates & CLI validation
        let builtIns = TemplateStore.factoryBuiltIns
        try assertTrue(builtIns.contains(where: { $0.id == "sql-ddl-ecommerce" && $0.kind == .sqlDDL }), "Built-in templates must include SQL DDL Schema")
        try assertTrue(builtIns.contains(where: { $0.id == "dbml-schema" && $0.kind == .dbml }), "Built-in templates must include DBML Schema")

        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("TopographSQLTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        let tempSQL = tempRoot.appendingPathComponent("commerce.sql")
        let tempDBML = tempRoot.appendingPathComponent("commerce.dbml")
        try SQLDDLSupport.starterEcommerceSQLDDL.write(to: tempSQL, atomically: true, encoding: .utf8)
        try SQLDDLSupport.starterEcommerceDBML.write(to: tempDBML, atomically: true, encoding: .utf8)

        let cliSQLCode = await TopographCLI.run(arguments: ["topograph", "validate", tempSQL.path, "--json"])
        try assertEqual(cliSQLCode, 0, "CLI validate must succeed on valid .sql schema")
        let cliDBMLCode = await TopographCLI.run(arguments: ["topograph", "validate", tempDBML.path, "--json"])
        try assertEqual(cliDBMLCode, 0, "CLI validate must succeed on valid .dbml schema")

        let scan = WorkspaceScanner.scan(rootURL: tempRoot)
        let onlySQL = WorkspaceScanner.flattenVisible(
            root: scan.rootNode,
            expandedPaths: WorkspaceScanner.allDirectoryPaths(in: scan.rootNode),
            searchQuery: "",
            fileTypeFilter: .sqlDDL
        )
        try assertEqual(onlySQL.count, 2, "Workspace .sqlDDL filter must show both .sql and .dbml files")

        print("  PASS testSQLDDLAndDBMLSupport")
    }

    static func testJSONDataAndAdjacentFormats() async throws {
        print("Running testJSONDataAndAdjacentFormats...")

        // 1. Swagger/OpenAPI precedence must remain intact for .json / .yaml / .yml
        let openAPIJSON = """
        {"openapi":"3.0.3","info":{"title":"Demo","version":"1.0"},"paths":{}}
        """
        let openAPIURL = URL(fileURLWithPath: "/tmp/api.json")
        try assertEqual(BPMNSupport.detectMode(for: openAPIURL, content: openAPIJSON), .swagger, "OpenAPI JSON must still route to .swagger")
        let swaggerYAMLURL = URL(fileURLWithPath: "/tmp/swagger.yaml")
        try assertEqual(BPMNSupport.detectMode(for: swaggerYAMLURL, content: "swagger: '2.0'\npaths: {}\n"), .swagger, "Swagger YAML must still route to .swagger")

        // 2. Non-Swagger JSON, JSONC, JSONL, YAML, HTTP, TOML, INI, JSON-line log
        try assertEqual(BPMNSupport.detectMode(for: URL(fileURLWithPath: "/tmp/data.json"), content: "{\"ok\":true}"), .jsonData, "Regular .json must route to .jsonData")
        try assertEqual(BPMNSupport.detectMode(for: URL(fileURLWithPath: "/tmp/app.yaml"), content: "service: billing\nport: 8080\n"), .jsonData, "Non-Swagger .yaml must route to .jsonData")
        try assertEqual(BPMNSupport.detectMode(for: URL(fileURLWithPath: "/tmp/req.http"), content: JSONDataSupport.starterHTTPRequests), .jsonData, ".http must route to .jsonData")
        try assertEqual(BPMNSupport.detectMode(for: URL(fileURLWithPath: "/tmp/app.log"), content: "{\"level\":\"info\",\"msg\":\"boot\"}\n"), .jsonData, "JSON-line .log must route to .jsonData")
        try assertEqual(BPMNSupport.detectMode(for: URL(fileURLWithPath: "/tmp/cfg.toml"), content: "[server]\nport = 8080\n"), .jsonData, ".toml must route to .jsonData")
        try assertEqual(BPMNSupport.detectMode(for: URL(fileURLWithPath: "/tmp/.eslintrc"), content: "{\"rules\":{}}"), .jsonData, ".eslintrc must route to .jsonData")

        // 3. Validators report line-numbered errors
        try assertTrue(JSONDataValidator.validate("{\n  \"a\": 1,\n}\n", flavor: .json) != nil, "Strict JSON must flag trailing comma")
        try assertTrue(JSONDataValidator.validate("{\n  // ok\n  \"a\": 1,\n}\n", flavor: .jsonc) == nil, "JSONC must allow comments and trailing commas")
        let badJSONL = JSONDataValidator.validate("{\"id\":1}\n{bad}\n", flavor: .jsonl)
        try assertEqual(badJSONL?.line, 2, "JSONL validator must report line 2 error")
        let badHTTP = """
        POST https://example.com/api
        Content-Type: application/json

        {
          "broken":
        }
        """
        try assertTrue(JSONDataValidator.validate(badHTTP, flavor: .http) != nil, ".http validator must catch invalid embedded JSON body")

        // 4. Formatter & highlighter
        let pretty = try JSONDataFormatter.prettyPrintJSON("{\"b\":2,\"a\":1}", sortedKeys: true)
        try assertTrue(pretty.contains("\"a\" : 1") || pretty.contains("\"a\": 1"), "Formatter must pretty-print and sort keys")
        let minified = try JSONDataFormatter.minifyJSON("{\n  \"a\": 1\n}")
        try assertEqual(minified, "{\"a\":1}", "Minify must compact JSON")
        let tokens = StructuredDataSyntaxHighlighter.tokenize("{\"key\": 42, \"ok\": true}", flavor: .json)
        try assertTrue(!tokens.isEmpty, "Syntax highlighter must emit tokens")

        // 5. CLI validate
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("TopographJSONTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        let jsonFile = tempRoot.appendingPathComponent("sample.json")
        try "{\"hello\":\"world\"}".write(to: jsonFile, atomically: true, encoding: .utf8)
        let cliCode = await TopographCLI.run(arguments: ["topograph", "validate", jsonFile.path, "--json"])
        try assertEqual(cliCode, 0, "CLI validate must succeed on valid .json")

        let scan = WorkspaceScanner.scan(rootURL: tempRoot)
        let filtered = WorkspaceScanner.flattenVisible(
            root: scan.rootNode,
            expandedPaths: WorkspaceScanner.allDirectoryPaths(in: scan.rootNode),
            searchQuery: "",
            fileTypeFilter: .jsonData
        )
        try assertEqual(filtered.count, 1, "Workspace .jsonData filter must include sample.json")

        print("  PASS testJSONDataAndAdjacentFormats")
    }

    static func testEFMigrationExtractorAndPGDocker() async throws {
        print("Running testEFMigrationExtractorAndPGDocker...")
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("TopographEFTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        let snapURL = tempRoot.appendingPathComponent("SampleDbContextModelSnapshot.cs")
        let snapCS = #"""
        using Microsoft.EntityFrameworkCore;
        using Microsoft.EntityFrameworkCore.Infrastructure;
        namespace Sample.Migrations {
          partial class SampleDbContextModelSnapshot : ModelSnapshot {
            protected override void BuildModel(ModelBuilder modelBuilder) {
              modelBuilder.HasDefaultSchema("sample_db");
              NpgsqlModelBuilderExtensions.HasPostgresEnum(modelBuilder, "sample_db", "item_status", new[] { "draft", "active" });
              modelBuilder.Entity("Sample.Order", b => {
                b.Property<long>("Id").ValueGeneratedOnAdd().HasColumnType("bigint").HasColumnName("id");
                NpgsqlPropertyBuilderExtensions.UseIdentityByDefaultColumn(b.Property<long>("Id"));
                b.Property<string>("Code").IsRequired().HasMaxLength(32).HasColumnType("character varying(32)").HasColumnName("code");
                b.Property<string>("Status").IsRequired().HasColumnType("item_status").HasColumnName("status").HasDefaultValue("draft");
                b.Property<uint>("RowVersion").IsConcurrencyToken().HasColumnType("xid").HasColumnName("xmin");
                b.OwnsOne("Sample.OrderMeta", "Meta", b1 => {
                  b1.ToJson("meta");
                });
                b.OwnsOne("Sample.OrderVersion", "Version", b1 => {
                  b1.Property<long>("OrderId").HasColumnType("bigint").HasColumnName("id");
                  b1.Property<int>("Major").HasColumnType("integer").HasColumnName("version_major");
                  b1.HasKey("OrderId");
                  b1.ToTable("orders", "sample_db");
                  b1.WithOwner().HasForeignKey("OrderId");
                });
                b.HasKey("Id");
                b.HasAlternateKey("Code");
                b.HasIndex("Status", "Id").IsDescending(false, true).HasFilter("status <> 'draft'").HasDatabaseName("ix_orders_status_id");
                b.ToTable("orders", "sample_db", t => {
                  t.HasComment("Customer orders");
                  t.HasCheckConstraint("ck_orders_code", "length(code) > 0");
                });
              });
              modelBuilder.Entity("Sample.OrderDetail", b => {
                b.Property<long>("OrderId").HasColumnType("bigint").HasColumnName("order_id");
                b.Property<string>("Note").HasColumnType("text").HasColumnName("note");
                b.HasKey("OrderId");
                b.ToTable("order_details", "sample_db");
              });
              modelBuilder.Entity("Sample.OrderDetail", b => {
                b.HasOne("Sample.Order", "Order").WithOne("Detail").HasForeignKey("Sample.OrderDetail", "OrderId").OnDelete(DeleteBehavior.Cascade).IsRequired();
              });
            }
          }
        }
        """#
        try snapCS.write(to: snapURL, atomically: true, encoding: .utf8)

        let res = try EFMigrationExtractor.extract(from: snapURL, idempotent: true)
        try assertEqual(res.tableCount, 2, "Should extract 2 tables")
        try assertEqual(res.relationCount, 1, "Should resolve 1:1 2-arg HasForeignKey")
        try assertEqual(res.enumCount, 1, "Should extract 1 PostgreSQL enum")
        try assertTrue(res.sql.contains("CREATE SCHEMA IF NOT EXISTS sample_db;"), "Must emit schema")
        try assertTrue(res.sql.contains("item_status"), "Must emit enum")
        try assertTrue(res.sql.contains("meta jsonb"), "Must emit OwnsOne.ToJson column")
        try assertTrue(res.sql.contains("version_major integer"), "Must emit inline OwnsOne column")
        let ordersBlock = res.sql.components(separatedBy: "CREATE TABLE IF NOT EXISTS sample_db.orders (").dropFirst().first?.components(separatedBy: ");").first ?? ""
        let idOccurrences = ordersBlock.components(separatedBy: "\n").filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("id ") }.count
        try assertEqual(idOccurrences, 1, "Inline OwnsOne owner PK must not duplicate id column in orders")
        try assertTrue(!res.sql.contains("xmin"), "Must omit PostgreSQL system column xmin")
        try assertTrue(res.sql.contains("CHECK (length(code) > 0)"), "Must emit check constraint")
        try assertTrue(res.sql.contains("UNIQUE (code)"), "Must emit alternate key")
        try assertTrue(res.sql.contains("DESC") && res.sql.contains("WHERE status <> 'draft'"), "Must emit descending + filtered index")
        try assertTrue(res.sql.contains("COMMENT ON TABLE sample_db.orders"), "Must emit table comment")
        try assertTrue(res.sql.contains("FOREIGN KEY (order_id) REFERENCES sample_db.orders (id)"), "Must emit deferred FK")

        // Dollar-quoted DO $$ blocks must pass SQLDDLValidator
        let err = SQLDDLValidator.validate(res.sql)
        try assertTrue(err == nil, "Extracted idempotent SQL DDL must pass SQLDDLValidator: \(String(describing: err?.message))")

        // CLI extract-ddl
        let outSQL = tempRoot.appendingPathComponent("extracted.sql")
        let cliCode = await TopographCLI.run(arguments: ["topograph", "extract-ddl", snapURL.path, "-o", outSQL.path, "--json"])
        try assertEqual(cliCode, 0, "CLI extract-ddl must succeed")
        try assertTrue(FileManager.default.fileExists(atPath: outSQL.path), "CLI extract-ddl must write output file")

        // DBeaver workbench helpers: statement extraction (quotes, comments, dollar-quotes, selection, line offset)
        let multiSQL = """
        -- header
        SELECT 'a;b' AS txt;

        SELECT id
        FROM sample_db.orders
        WHERE code = 'X';

        DO $$
        BEGIN
          PERFORM 1;
        END $$;
        """
        let nsMulti = multiSQL as NSString
        let secondOffset = nsMulti.range(of: "FROM sample_db.orders").location
        let st2 = PGSQLStatementHelper.extractStatement(in: multiSQL, selectedRange: NSRange(location: secondOffset, length: 0))
        try assertTrue(st2.sql.hasPrefix("SELECT id"), "Should extract second statement, got: \(st2.sql)")
        try assertEqual(st2.startLine, 4, "Second statement should start on line 4")

        let dollarOffset = nsMulti.range(of: "PERFORM 1").location
        let stDollar = PGSQLStatementHelper.extractStatement(in: multiSQL, selectedRange: NSRange(location: dollarOffset, length: 0))
        try assertTrue(stDollar.sql.hasPrefix("DO $$") && stDollar.sql.hasSuffix("$$;"), "Dollar-quoted block must stay intact")

        let selRange = nsMulti.range(of: "SELECT 'a;b'")
        let stSel = PGSQLStatementHelper.extractStatement(in: multiSQL, selectedRange: selRange)
        try assertEqual(stSel.sql, "SELECT 'a;b'", "Explicit selection must be returned verbatim")

        // Workbench mode auto-detection
        try assertEqual(SQLDDLSupport.detectRecommendedWorkbenchMode(for: nil, content: "CREATE TABLE t (id int);", syntax: .sql), .erDiagram, "DDL must default to ER mode")
        try assertEqual(SQLDDLSupport.detectRecommendedWorkbenchMode(for: nil, content: "-- CREATE TABLE fake\nSELECT * FROM t;", syntax: .sql), .console, "Query with comment must default to Console mode")
        try assertEqual(SQLDDLSupport.detectRecommendedWorkbenchMode(for: nil, content: "Table t { id int }", syntax: .dbml), .erDiagram, "DBML must default to ER mode")

        // NULL sentinel vs empty string in CSV output
        let csvOut = "a,b,c\n\(PGDockerRunner.nullSentinel),,42\n"
        let parsedCSV = PGDockerRunner.parseCSVOutput(csvOut)
        try assertEqual(parsedCSV.columns, ["a", "b", "c"], "CSV columns mismatch")
        try assertEqual(parsedCSV.rows.first?[0], PGDockerRunner.nullSentinel, "SQL NULL must remain sentinel")
        try assertEqual(parsedCSV.rows.first?[1], "", "Empty string must remain empty string")
        try assertEqual(parsedCSV.rows.first?[2], "42", "Numeric value mismatch")

        // Live catalog autocomplete (schema.table & alias.column)
        let mockCatalog = PGDatabaseCatalog(
            database: "demo",
            schemas: [
                PGSchemaNode(id: "demo.sales", name: "sales", tables: [
                    PGTableNode(id: "demo.sales.orders", schema: "sales", name: "orders", tableType: "TABLE", columns: [
                        PGColumnNode(id: "c1", name: "order_id", dataType: "uuid", isNullable: false, isPrimaryKey: true),
                        PGColumnNode(id: "c2", name: "total_cents", dataType: "bigint", isNullable: false, isPrimaryKey: false)
                    ])
                ])
            ]
        )
        let schemaQuery = "SELECT * FROM sales."
        let schemaComp = SQLDDLAutocompleteEngine.complete(in: schemaQuery, cursorUTF16Offset: (schemaQuery as NSString).length, forceTrigger: true, liveCatalog: mockCatalog)
        try assertTrue(schemaComp.items.contains(where: { $0.label == "orders" }), "schema. must suggest live table orders")

        let aliasQuery = "SELECT o. FROM sales.orders o"
        let dotCursor = (aliasQuery as NSString).range(of: "o.").location + 2
        let aliasComp = SQLDDLAutocompleteEngine.complete(in: aliasQuery, cursorUTF16Offset: dotCursor, forceTrigger: true, liveCatalog: mockCatalog)
        try assertTrue(aliasComp.items.contains(where: { $0.label == "order_id" }) && aliasComp.items.contains(where: { $0.label == "total_cents" }), "alias. must suggest live columns")

        print("  PASS testEFMigrationExtractorAndPGDocker")
    }

    static func testWorkspaceSearchEngine() throws {
        print("Running testWorkspaceSearchEngine...")
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("TopographSearchTest-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let pumlURL = dir.appendingPathComponent("auth.puml")
        let sqlURL = dir.appendingPathComponent("schema.sql")
        let mdURL = dir.appendingPathComponent("notes.md")
        try "@startuml\nClient -> AuthService : Login\nAuthService -> TokenStore : Save token\n@enduml\n"
            .write(to: pumlURL, atomically: true, encoding: .utf8)
        try "CREATE TABLE auth_sessions (id uuid PRIMARY KEY, token text);\n"
            .write(to: sqlURL, atomically: true, encoding: .utf8)
        try "# Notes\nReview auth flow with token rotation.\n"
            .write(to: mdURL, atomically: true, encoding: .utf8)

        let scan = WorkspaceScanner.scan(rootURL: dir)

        // Plain case-insensitive search
        let res1 = WorkspaceSearchEngine.search(root: scan.rootNode, options: WorkspaceSearchOptions(query: "auth"))
        try assertEqual(res1.files.count, 3, "Case-insensitive 'auth' should match all 3 files")
        try assertTrue(res1.regexError == nil, "Plain search must not report regex error")

        // Case-sensitive search
        let res2 = WorkspaceSearchEngine.search(root: scan.rootNode, options: WorkspaceSearchOptions(query: "AuthService", isCaseSensitive: true))
        try assertEqual(res2.files.count, 1, "Case-sensitive 'AuthService' should match only auth.puml")
        try assertEqual(res2.totalMatchCount, 2, "Expected 2 occurrences of AuthService in auth.puml")

        // Whole-word search
        let res3 = WorkspaceSearchEngine.search(root: scan.rootNode, options: WorkspaceSearchOptions(query: "auth", isWholeWord: true))
        try assertEqual(res3.files.count, 1, "Whole-word 'auth' should match only notes.md")

        // Regex search + file-type filter
        let res4 = WorkspaceSearchEngine.search(
            root: scan.rootNode,
            options: WorkspaceSearchOptions(query: "token\\s+\\w+", isRegex: true, fileTypeFilter: .sqlDDL)
        )
        try assertEqual(res4.files.count, 1, "Regex SQL filter should match only schema.sql")

        // Invalid regex returns error without crashing
        let res5 = WorkspaceSearchEngine.search(
            root: scan.rootNode,
            options: WorkspaceSearchOptions(query: "[unclosed(", isRegex: true)
        )
        try assertTrue(res5.regexError != nil, "Invalid regex must report regexError")
        try assertEqual(res5.totalMatchCount, 0, "Invalid regex must return 0 matches")

        // Unsaved buffer overrides disk contents
        let pumlCanon = WorkspaceScanner.canonicalPath(for: pumlURL)
        let res6 = WorkspaceSearchEngine.search(
            root: scan.rootNode,
            options: WorkspaceSearchOptions(query: "UnsavedNeedle"),
            unsavedContentsByCanonicalPath: [pumlCanon: "@startuml\nAlice -> Bob : UnsavedNeedle\n@enduml\n"]
        )
        try assertEqual(res6.files.count, 1, "Unsaved buffer content must be searched")
        try assertEqual(res6.files[0].matches[0].lineNumber, 2, "Match line number mismatch")

        print("  PASS testWorkspaceSearchEngine")
    }

    static func testMarkdownPlantUMLSupport() throws {
        print("Running testMarkdownPlantUMLSupport...")
        let md = """
        # ADR-001

        Some prose.

        ```plantuml
        Alice -> Bob : Hello
        ```

        ```sql
        SELECT 1;
        ```

        ~~~puml
        @startuml
        Bob -> Carol : Done
        @enduml
        ~~~

        ```json
        {"ok": true}
        ```
        """
        let blocks = MarkdownPlantUMLSupport.extractBlocks(from: md)
        try assertEqual(blocks.count, 2, "Expected 2 PlantUML blocks extracted from Markdown")
        try assertEqual(blocks[0].index, 0, "First block index must be 0")
        try assertEqual(blocks[0].startLine, 6, "First block body should start at line 6")
        try assertTrue(blocks[0].normalizedSource.hasPrefix("@startuml"), "Block without @startuml must be auto-wrapped")
        try assertTrue(blocks[0].normalizedSource.hasSuffix("@enduml"), "Block without @enduml must be auto-wrapped")
        try assertEqual(blocks[1].index, 1, "Second block index must be 1")
        try assertEqual(blocks[1].startLine, 14, "Second block body should start at line 14")
        try assertTrue(!blocks[1].normalizedSource.contains("@startuml\n@startuml"), "Block already having @startuml must not double-wrap")
        let hashRepeat = MarkdownPlantUMLSupport.sha256Hex(blocks[0].normalizedSource)
        try assertEqual(blocks[0].contentHash, hashRepeat, "Content hash must be deterministic")

        print("  PASS testMarkdownPlantUMLSupport")
    }

    static func testPlantUMLSyncShutdown() async throws {
        print("Running testPlantUMLSyncShutdown...")
        let service = PlantUMLRenderService(svgCache: nil)
        let result = try await service.renderSVG(source: "@startuml\nA -> B : Ping\n@enduml")
        try assertTrue(result.syntaxError == nil, "Simple diagram should render cleanly")
        guard let pid = service.activeServerPID else {
            throw TestFailure.assertion("Expected activeServerPID to be recorded after PicoWeb render")
        }
        try assertTrue(Darwin.kill(pid, 0) == 0, "PicoWeb JVM PID \(pid) should be alive before shutdown")
        service.terminateSynchronously()
        try assertTrue(service.activeServerPID == nil, "activeServerPID must be cleared after terminateSynchronously")
        try assertTrue(Darwin.kill(pid, 0) != 0, "PicoWeb JVM PID \(pid) must be terminated after terminateSynchronously")
        print("  PASS testPlantUMLSyncShutdown")
    }

    static func testManualCatalogBundle() throws {
        print("Running testManualCatalogBundle...")
        let fm = FileManager.default
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        let candidates = [
            cwd.appendingPathComponent("../shared/manual", isDirectory: true),
            cwd.appendingPathComponent("shared/manual", isDirectory: true)
        ]
        guard let manualDir = candidates.first(where: { fm.fileExists(atPath: $0.appendingPathComponent("manifest.json").path) }) else {
            throw TestFailure.assertion("shared/manual/manifest.json not found from \(cwd.path)")
        }
        struct Entry: Codable { let id: String; let title: String; let icon: String; let file: String; let summary: String }
        let data = try Data(contentsOf: manualDir.appendingPathComponent("manifest.json"))
        let entries = try JSONDecoder().decode([Entry].self, from: data)
        try assertTrue(entries.count >= 8, "Expected at least 8 manual chapters")
        var ids = Set<String>()
        for entry in entries {
            try assertTrue(!ids.contains(entry.id), "Duplicate manual chapter id: \(entry.id)")
            ids.insert(entry.id)
            let chapterURL = manualDir.appendingPathComponent(entry.file)
            try assertTrue(fm.fileExists(atPath: chapterURL.path), "Missing manual chapter file: \(entry.file)")
            let text = try String(contentsOf: chapterURL, encoding: .utf8)
            try assertTrue(text.trimmingCharacters(in: .whitespacesAndNewlines).count > 100, "Manual chapter \(entry.file) looks empty")
        }
        // Verify PlantUML chapter includes an extractable embedded diagram
        let pumlChapter = try String(contentsOf: manualDir.appendingPathComponent("02-plantuml.md"), encoding: .utf8)
        let blocks = MarkdownPlantUMLSupport.extractBlocks(from: pumlChapter)
        try assertTrue(!blocks.isEmpty, "02-plantuml.md should contain at least one embedded PlantUML block")
        print("  PASS testManualCatalogBundle")
    }

    static func testSQLSchemaDiffAndReverseEngineering() throws {
        print("Running testSQLSchemaDiffAndReverseEngineering...")
        let baseSQL = """
        CREATE TABLE users (
          id uuid NOT NULL PRIMARY KEY,
          email varchar(120) NOT NULL,
          legacy_flag boolean DEFAULT false
        );

        CREATE TABLE legacy_logs (
          id integer PRIMARY KEY
        );
        """
        let targetSQL = """
        CREATE TABLE users (
          id uuid NOT NULL PRIMARY KEY,
          email varchar(255) NOT NULL,
          display_name text
        );

        CREATE TABLE orders (
          id uuid NOT NULL PRIMARY KEY,
          user_id uuid NOT NULL,
          FOREIGN KEY (user_id) REFERENCES users (id)
        );

        CREATE INDEX idx_orders_user_id ON orders (user_id);
        """
        let result = SQLSchemaDiffEngine.diff(baseSource: baseSQL, targetSource: targetSQL)
        try assertEqual(result.report.strategy, .sqlSchemaDiff, "Should report sqlSchemaDiff strategy")
        try assertTrue(result.report.items.contains(where: { $0.kind == .added && $0.label == "orders" }), "Should detect added table orders")
        try assertTrue(result.report.items.contains(where: { $0.kind == .removed && $0.label == "legacy_logs" }), "Should detect dropped table legacy_logs")
        try assertTrue(result.report.items.contains(where: { $0.kind == .added && $0.label == "users.display_name" }), "Should detect added column")
        try assertTrue(result.report.items.contains(where: { $0.kind == .removed && $0.label == "users.legacy_flag" }), "Should detect dropped column")
        try assertTrue(result.report.items.contains(where: { $0.kind == .modified && $0.label == "users.email" }), "Should detect modified column type")
        try assertTrue(result.migrationSQL.contains("CREATE TABLE orders"), "Migration SQL should create orders")
        try assertTrue(result.migrationSQL.contains("ALTER TABLE users ADD COLUMN"), "Migration SQL should add display_name")
        try assertTrue(result.migrationSQL.contains("ALTER TABLE users ALTER COLUMN") && result.migrationSQL.contains("TYPE varchar(255)"), "Migration SQL should alter email type")
        try assertTrue(result.migrationSQL.contains("DROP TABLE IF EXISTS legacy_logs"), "Migration SQL should drop legacy_logs")
        try assertTrue(result.migrationSQL.contains("REVIEW (destructive)"), "Destructive operations must include review comment")
        try assertTrue(result.migrationSQL.contains("CREATE INDEX IF NOT EXISTS"), "Migration SQL should create index")

        // DBML parsing smoke test
        let dbmlBase = """
        Table accounts {
          id int [pk]
          name varchar(50)
        }
        """
        let dbmlTarget = """
        Table accounts {
          id int [pk]
          name varchar(120)
          status varchar(20)
        }
        """
        let dbmlDiff = SQLSchemaDiffEngine.diff(baseSource: dbmlBase, targetSource: dbmlTarget)
        try assertTrue(dbmlDiff.report.items.contains(where: { $0.kind == .added && $0.label == "accounts.status" }), "DBML diff should detect added column")
        try assertTrue(dbmlDiff.report.items.contains(where: { $0.kind == .modified && $0.label == "accounts.name" }), "DBML diff should detect modified column")

        // Live PG catalog reverse-engineering round-trip
        let catalog = PGDatabaseCatalog(
            database: "sandbox",
            schemas: [
                PGSchemaNode(
                    id: "public",
                    name: "public",
                    tables: [
                        PGTableNode(
                            id: "public.customers",
                            schema: "public",
                            name: "customers",
                            tableType: "BASE TABLE",
                            columns: [
                                PGColumnNode(id: "c1", name: "id", dataType: "uuid", isNullable: false, isPrimaryKey: true),
                                PGColumnNode(id: "c2", name: "name", dataType: "text", isNullable: false, isPrimaryKey: false)
                            ]
                        ),
                        PGTableNode(
                            id: "public.invoices",
                            schema: "public",
                            name: "invoices",
                            tableType: "BASE TABLE",
                            columns: [
                                PGColumnNode(id: "i1", name: "id", dataType: "uuid", isNullable: false, isPrimaryKey: true),
                                PGColumnNode(id: "i2", name: "customer_id", dataType: "uuid", isNullable: false, isPrimaryKey: false, foreignKeyTarget: "public.customers(id)")
                            ]
                        )
                    ]
                )
            ]
        )
        let ddl = SQLSchemaDiffEngine.generateDDL(from: catalog)
        try assertTrue(ddl.contains("CREATE TABLE customers"), "Generated DDL must include customers table")
        try assertTrue(ddl.contains("REFERENCES public.customers (id)"), "Generated DDL must include FK constraint")
        let parsed = SQLSchemaParser.parse(ddl)
        try assertEqual(parsed.tables.count, 2, "Generated DDL should round-trip cleanly into 2 tables")
        print("  PASS testSQLSchemaDiffAndReverseEngineering")
    }

    static func testOpenAPIAndStructuredDataDiff() throws {
        print("Running testOpenAPIAndStructuredDataDiff...")
        // OpenAPI JSON diff
        let apiBaseJSON = """
        {
          "openapi": "3.0.3",
          "paths": {
            "/users": {
              "get": {
                "parameters": [{ "name": "limit", "in": "query", "required": false, "schema": { "type": "integer" } }],
                "responses": { "200": { "description": "OK" } }
              },
              "delete": {
                "responses": { "204": { "description": "Deleted" } }
              }
            }
          }
        }
        """
        let apiTargetJSON = """
        {
          "openapi": "3.0.3",
          "paths": {
            "/users": {
              "get": {
                "parameters": [
                  { "name": "limit", "in": "query", "required": true, "schema": { "type": "integer" } },
                  { "name": "tenantId", "in": "header", "required": true, "schema": { "type": "string" } }
                ],
                "responses": { "200": { "description": "OK" } }
              },
              "post": {
                "responses": { "201": { "description": "Created" } }
              }
            }
          }
        }
        """
        let apiReport = OpenAPIDiffEngine.diff(baseSource: apiBaseJSON, targetSource: apiTargetJSON)
        try assertEqual(apiReport.strategy, .openApiDiff, "Should report openApiDiff strategy")
        try assertTrue(apiReport.items.contains(where: { $0.elementType.hasPrefix("BREAKING") && $0.label == "DELETE /users" }), "Removed endpoint must be BREAKING")
        try assertTrue(apiReport.items.contains(where: { $0.elementType.hasPrefix("BREAKING") && $0.label.contains("tenantId") }), "New required param must be BREAKING")
        try assertTrue(apiReport.items.contains(where: { $0.elementType.hasPrefix("NON-BREAKING") && $0.label == "POST /users" }), "Added endpoint must be NON-BREAKING")
        try assertTrue(apiReport.items.first?.elementType.hasPrefix("BREAKING") == true, "Breaking changes should be sorted first")

        // OpenAPI YAML diff
        let apiBaseYAML = """
        openapi: 3.0.3
        paths:
          /orders:
            get:
              responses:
                '200':
                  description: OK
        """
        let apiTargetYAML = """
        openapi: 3.0.3
        paths:
          /orders:
            post:
              responses:
                '201':
                  description: Created
        """
        let yamlAPIReport = OpenAPIDiffEngine.diff(baseSource: apiBaseYAML, targetSource: apiTargetYAML)
        try assertTrue(yamlAPIReport.items.contains(where: { $0.elementType.hasPrefix("BREAKING") && $0.label == "GET /orders" }), "YAML OpenAPI diff should flag removed GET /orders as BREAKING")
        try assertTrue(yamlAPIReport.items.contains(where: { $0.elementType.hasPrefix("NON-BREAKING") && $0.label == "POST /orders" }), "YAML OpenAPI diff should flag added POST /orders as NON-BREAKING")

        // JSON structural diff
        let jBase = """
        { "service": "payments", "retries": 3, "tags": ["v1", "core"] }
        """
        let jTarget = """
        { "service": "payments", "retries": 5, "timeoutMs": 2000, "tags": ["v2", "core"] }
        """
        let jReport = StructuredDataDiffEngine.diff(baseSource: jBase, targetSource: jTarget)
        try assertTrue(jReport.items.contains(where: { $0.kind == .modified && $0.label == "$.retries" }), "JSON diff should detect modified $.retries")
        try assertTrue(jReport.items.contains(where: { $0.kind == .added && $0.label == "$.timeoutMs" }), "JSON diff should detect added $.timeoutMs")
        try assertTrue(jReport.items.contains(where: { $0.kind == .modified && $0.label == "$.tags[0]" }), "JSON diff should detect array element change")

        // YAML structural diff
        let yBase = """
        host: localhost
        port: 5432
        features:
          audit: false
        """
        let yTarget = """
        host: localhost
        port: 6432
        features:
          audit: true
          cache: true
        """
        let yReport = StructuredDataDiffEngine.diff(baseSource: yBase, targetSource: yTarget)
        try assertTrue(yReport.warnings.isEmpty, "YAML should parse structurally without text fallback warning")
        try assertTrue(yReport.items.contains(where: { $0.kind == .modified && $0.label == "$.port" }), "YAML diff should detect $.port change")
        try assertTrue(yReport.items.contains(where: { $0.kind == .modified && $0.label == "$.features.audit" }), "YAML diff should detect $.features.audit change")
        try assertTrue(yReport.items.contains(where: { $0.kind == .added && $0.label == "$.features.cache" }), "YAML diff should detect $.features.cache addition")
        print("  PASS testOpenAPIAndStructuredDataDiff")
    }

    static func testMarkdownFormatter() throws {
        print("Running testMarkdownFormatter...")
        // Empty selection bold inserts placeholder & selects placeholder
        let r1 = MarkdownFormatter.computeEdit(for: .bold, in: "", selectedRange: NSRange(location: 0, length: 0))
        try assertEqual(r1.replacementText, "**bold text**", "Empty bold should insert placeholder")
        try assertEqual((r1.replacementText as NSString).substring(with: r1.newSelectedRange), "bold text", "Placeholder must be selected")

        // Wrap and unwrap bold (inside and surrounding)
        let src = "Hello world"
        let r2 = MarkdownFormatter.computeEdit(for: .bold, in: src, selectedRange: NSRange(location: 6, length: 5))
        try assertEqual(r2.replacementText, "**world**", "Bold should wrap selected word")

        let bolded = "Hello **world**!"
        let r3 = MarkdownFormatter.computeEdit(for: .bold, in: bolded, selectedRange: NSRange(location: 8, length: 5))
        try assertEqual(r3.replacementRange, NSRange(location: 6, length: 9), "Unwrap should expand over surrounding **")
        try assertEqual(r3.replacementText, "world", "Unwrap should leave inner text")

        let r3b = MarkdownFormatter.computeEdit(for: .bold, in: bolded, selectedRange: NSRange(location: 6, length: 9))
        try assertEqual(r3b.replacementText, "world", "Unwrap should work when markers are inside selection")

        // Italic does not accidentally strip bold **
        let rBoldItalic = MarkdownFormatter.computeEdit(for: .italic, in: bolded, selectedRange: NSRange(location: 8, length: 5))
        try assertEqual(rBoldItalic.replacementText, "*world*", "Italic inside **bold** should wrap cleanly")

        // Heading H1 -> H2 replacement and H2 toggle off
        let h1 = "# Overview"
        let h2Res = MarkdownFormatter.computeEdit(for: .heading2, in: h1, selectedRange: NSRange(location: 3, length: 0))
        try assertEqual(h2Res.replacementText, "## Overview", "Switching H1 to H2 must replace prefix")
        let h2Off = MarkdownFormatter.computeEdit(for: .heading2, in: "## Overview", selectedRange: NSRange(location: 3, length: 0))
        try assertEqual(h2Off.replacementText, "Overview", "Repeating H2 must remove heading prefix")

        // Multi-line lists & toggle off
        let lines = "alpha\nbeta"
        let bulletRes = MarkdownFormatter.computeEdit(for: .bulletList, in: lines, selectedRange: NSRange(location: 0, length: (lines as NSString).length))
        try assertEqual(bulletRes.replacementText, "- alpha\n- beta", "Bullet list should prefix each line")
        let bulletOff = MarkdownFormatter.computeEdit(for: .bulletList, in: bulletRes.replacementText, selectedRange: NSRange(location: 0, length: (bulletRes.replacementText as NSString).length))
        try assertEqual(bulletOff.replacementText, "alpha\nbeta", "Bullet list toggle off should remove prefixes")

        let numRes = MarkdownFormatter.computeEdit(for: .numberedList, in: lines, selectedRange: NSRange(location: 0, length: (lines as NSString).length))
        try assertEqual(numRes.replacementText, "1. alpha\n2. beta", "Numbered list should increment indices")
        let numOff = MarkdownFormatter.computeEdit(for: .numberedList, in: numRes.replacementText, selectedRange: NSRange(location: 0, length: (numRes.replacementText as NSString).length))
        try assertEqual(numOff.replacementText, "alpha\nbeta", "Numbered list toggle off should remove numbers")

        let taskRes = MarkdownFormatter.computeEdit(for: .taskList, in: lines, selectedRange: NSRange(location: 0, length: (lines as NSString).length))
        try assertEqual(taskRes.replacementText, "- [ ] alpha\n- [ ] beta", "Task checklist should prefix lines")

        // URL-aware link formatting
        let urlSrc = "https://example.com"
        let urlLink = MarkdownFormatter.computeEdit(for: .link, in: urlSrc, selectedRange: NSRange(location: 0, length: (urlSrc as NSString).length))
        try assertEqual(urlLink.replacementText, "[link text](https://example.com)", "URL selection should populate link destination")

        let textLink = MarkdownFormatter.computeEdit(for: .link, in: "Docs", selectedRange: NSRange(location: 0, length: 4))
        try assertEqual(textLink.replacementText, "[Docs](https://)", "Text selection should populate link label")

        // PlantUML block & table insertion
        let pumlBlock = MarkdownFormatter.computeEdit(for: .plantUMLBlock, in: "Intro", selectedRange: NSRange(location: 5, length: 0))
        try assertTrue(pumlBlock.replacementText.hasPrefix("\n```plantuml\n@startuml\n"), "PlantUML block must start on new fenced line")
        try assertTrue(MarkdownPlantUMLSupport.extractBlocks(from: "Intro" + pumlBlock.replacementText).count == 1, "Inserted PlantUML block must be extracted for live preview")

        let tableRes = MarkdownFormatter.computeEdit(for: .table, in: "", selectedRange: NSRange(location: 0, length: 0))
        try assertTrue(tableRes.replacementText.contains("| Column 1 | Column 2 | Column 3 |"), "Table must insert GFM header")

        // Unicode / emoji NSRange safety
        let emojiSrc = "🚀 Launch"
        let emojiLen = (emojiSrc as NSString).length
        let emojiBold = MarkdownFormatter.computeEdit(for: .bold, in: emojiSrc, selectedRange: NSRange(location: 3, length: emojiLen - 3))
        try assertEqual(emojiBold.replacementText, "**Launch**", "Formatter must be UTF-16 NSRange safe with emojis")

        print("  PASS testMarkdownFormatter")
    }

    static func testWorkspaceLintEngineAndCLI() async throws {
        print("Running testWorkspaceLintEngineAndCLI...")
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("TopographLintTest-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        // Config enabling design-code rules
        let cfg = """
        {
          "plantUMLRequiredFont": "Inter",
          "plantUMLRequireTitle": true,
          "plantUMLDisallowHandwritten": true
        }
        """
        try cfg.write(to: tempDir.appendingPathComponent(".topograph.json"), atomically: true, encoding: .utf8)

        // PlantUML with broken include, missing font, missing title, handwritten true
        let badPUML = """
        @startuml
        !include missing-lib.puml
        !include <C4/C4_Context>
        skinparam handwritten true
        Alice -> Bob : Hi
        @enduml
        """
        let pumlURL = tempDir.appendingPathComponent("arch.puml")
        try badPUML.write(to: pumlURL, atomically: true, encoding: .utf8)

        // BPMN with unresolved callActivity
        let badBPMN = """
        <?xml version="1.0" encoding="UTF-8"?>
        <bpmn:definitions xmlns:bpmn="http://www.omg.org/spec/BPMN/20100524/MODEL" id="Def_1">
          <bpmn:process id="MainProcess" isExecutable="true">
            <bpmn:callActivity id="Call_1" calledElement="MissingSubProcess" />
            <bpmn:callActivity id="Call_Dyn" calledElement="${dynamicProc}" />
          </bpmn:process>
        </bpmn:definitions>
        """
        let bpmnURL = tempDir.appendingPathComponent("flow.bpmn")
        try badBPMN.write(to: bpmnURL, atomically: true, encoding: .utf8)

        // SQL with missing PK and unindexed FK
        let badSQL = """
        CREATE TABLE parents (
          id int PRIMARY KEY
        );
        CREATE TABLE children (
          parent_id int NOT NULL,
          FOREIGN KEY (parent_id) REFERENCES parents (id)
        );
        """
        let sqlURL = tempDir.appendingPathComponent("schema.sql")
        try badSQL.write(to: sqlURL, atomically: true, encoding: .utf8)

        // OpenAPI JSON with broken $ref and valid $ref
        let badAPI = """
        {
          "openapi": "3.0.3",
          "info": { "title": "Demo", "version": "1.0" },
          "paths": {
            "/items": {
              "get": {
                "responses": {
                  "200": {
                    "description": "OK",
                    "content": {
                      "application/json": {
                        "schema": { "$ref": "#/components/schemas/Ghost" }
                      }
                    }
                  }
                }
              }
            }
          },
          "components": { "schemas": { "Item": { "type": "object" } } }
        }
        """
        let apiURL = tempDir.appendingPathComponent("openapi.json")
        try badAPI.write(to: apiURL, atomically: true, encoding: .utf8)

        let report = WorkspaceLintEngine.lintWorkspace(
            rootURL: tempDir,
            files: [pumlURL, bpmnURL, sqlURL, apiURL]
        )
        try assertEqual(report.scannedFileCount, 4, "Should scan 4 files")
        try assertTrue(report.issues.contains(where: { $0.ruleID == "puml-broken-include" && $0.severity == .error }), "Must flag broken !include")
        try assertTrue(!report.issues.contains(where: { $0.message.contains("C4_Context") }), "Must ignore stdlib <C4/...> include")
        try assertTrue(report.issues.contains(where: { $0.ruleID == "puml-design-code" && $0.message.contains("Inter") }), "Must flag missing required font")
        try assertTrue(report.issues.contains(where: { $0.ruleID == "puml-design-code" && $0.message.contains("title") }), "Must flag missing title")
        try assertTrue(report.issues.contains(where: { $0.ruleID == "puml-design-code" && $0.message.contains("Handwritten") }), "Must flag handwritten style")
        try assertTrue(report.issues.contains(where: { $0.ruleID == "bpmn-unresolved-call-activity" && $0.message.contains("MissingSubProcess") }), "Must flag unresolved callActivity")
        try assertTrue(!report.issues.contains(where: { $0.message.contains("${dynamicProc}") }), "Must ignore dynamic BPMN expression")
        try assertTrue(report.issues.contains(where: { $0.ruleID == "sql-missing-pk" && $0.message.contains("children") }), "Must flag table missing PK")
        try assertTrue(report.issues.contains(where: { $0.ruleID == "sql-unindexed-fk" && $0.message.contains("parent_id") }), "Must flag unindexed FK")
        try assertTrue(report.issues.contains(where: { $0.ruleID == "openapi-broken-ref" && $0.message.contains("Ghost") }), "Must flag broken OpenAPI $ref")

        // CLI directory validate should return exit code 2 on errors
        let cliExitFail = await TopographCLI.run(arguments: ["topograph", "validate", tempDir.path, "--json"])
        try assertEqual(cliExitFail, 2, "CLI directory validate must return 2 when lint errors exist")

        // Clean directory should return 0
        let cleanDir = fm.temporaryDirectory.appendingPathComponent("TopographLintClean-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: cleanDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: cleanDir) }
        try "CREATE TABLE ok (id int PRIMARY KEY);".write(to: cleanDir.appendingPathComponent("ok.sql"), atomically: true, encoding: .utf8)
        let cliExitOK = await TopographCLI.run(arguments: ["topograph", "validate", cleanDir.path, "--strict", "--json"])
        try assertEqual(cliExitOK, 0, "CLI directory validate must return 0 on clean workspace")

        print("  PASS testWorkspaceLintEngineAndCLI")
    }

    static func testIteration1EdgeCases() throws {
        print("Running testIteration1EdgeCases...")
        // JSON Pointer unescaping (~1 -> /, ~0 -> ~)
        let doc: [String: Any] = [
            "components": [
                "schemas": [
                    "a/b~c": ["type": "string"]
                ]
            ]
        ]
        try assertTrue(WorkspaceLintEngine.resolveJSONPointer("#/components/schemas/a~1b~0c", in: doc), "JSON Pointer must unescape ~1 and ~0")
        try assertTrue(!WorkspaceLintEngine.resolveJSONPointer("#/components/schemas/missing", in: doc), "Missing JSON Pointer must return false")

        // Quoted !include with !section suffix
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("TopographIter1-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        try "@startuml\n@enduml".write(to: dir.appendingPathComponent("shared.puml"), atomically: true, encoding: .utf8)
        let pumlWithSection = "@startuml\n!include \"shared.puml\" ' comment\n!include shared.puml!MySub\n@enduml"
        let issues = WorkspaceLintEngine.lintFile(url: dir.appendingPathComponent("main.puml"), content: pumlWithSection, workspaceRoot: dir)
        try assertTrue(issues.isEmpty, "Valid quoted and sectioned !include directives must not trigger errors")

        // CRLF Markdown heading & list formatting preservation
        let crlfDoc = "# Title\r\nBody line\r\n"
        let h2 = MarkdownFormatter.computeEdit(for: .heading2, in: crlfDoc, selectedRange: NSRange(location: 2, length: 0))
        try assertEqual(h2.replacementText, "## Title\r\n", "CRLF line endings must be preserved when switching heading level")

        // Out-of-bounds NSRange clamping
        let clamped = MarkdownFormatter.computeEdit(for: .bold, in: "hi", selectedRange: NSRange(location: 99, length: 50))
        try assertEqual(clamped.replacementText, "**bold text**", "Out-of-bounds selection must clamp safely")

        print("  PASS testIteration1EdgeCases")
    }

    static func testEditorUtilitiesAndMarkdownOutline() throws {
        print("Running testEditorUtilitiesAndMarkdownOutline...")
        // Indent & dedent multi-line
        let lines = "line1\nline2"
        let ind = EditorTextUtilities.indentSelection(in: lines, selectedRange: NSRange(location: 0, length: (lines as NSString).length))
        try assertEqual(ind.replacementText, "  line1\n  line2", "Multi-line indent must add 2 spaces per line")
        let ded = EditorTextUtilities.dedentSelection(in: ind.replacementText, selectedRange: NSRange(location: 0, length: (ind.replacementText as NSString).length))
        try assertEqual(ded.replacementText, "line1\nline2", "Multi-line dedent must remove 2 spaces per line")

        // Mode-aware line comments
        let pumlComment = EditorTextUtilities.toggleLineComment(in: "A -> B", selectedRange: NSRange(location: 0, length: 0), mode: .plantUML)
        try assertEqual(pumlComment.replacementText, "' A -> B", "PlantUML comment uses '")
        let pumlUncomment = EditorTextUtilities.toggleLineComment(in: pumlComment.replacementText, selectedRange: NSRange(location: 0, length: 0), mode: .plantUML)
        try assertEqual(pumlUncomment.replacementText, "A -> B", "Uncomment restores PlantUML line")

        let sqlComment = EditorTextUtilities.toggleLineComment(in: "SELECT 1;", selectedRange: NSRange(location: 0, length: 0), mode: .sqlDDL)
        try assertEqual(sqlComment.replacementText, "-- SELECT 1;", "SQL comment uses --")

        let mdComment = EditorTextUtilities.toggleLineComment(in: "Draft note", selectedRange: NSRange(location: 0, length: 0), mode: .markdown)
        try assertEqual(mdComment.replacementText, "<!-- Draft note -->", "Markdown comment uses HTML comment")

        // Duplicate line
        let dup = EditorTextUtilities.duplicateLineOrSelection(in: "one\ntwo", selectedRange: NSRange(location: 2, length: 0))
        try assertEqual(dup.replacementText, "one\none\n", "Duplicate line should repeat current line")

        // Move line up / down
        let movedDown = EditorTextUtilities.moveLines(in: "first\nsecond\nthird", selectedRange: NSRange(location: 1, length: 0), direction: .down)
        try assertEqual(movedDown?.replacementText, "second\nfirst\n", "Move down should swap first two lines")
        let movedUp = EditorTextUtilities.moveLines(in: "first\nsecond\nthird", selectedRange: NSRange(location: 7, length: 0), direction: .up)
        try assertEqual(movedUp?.replacementText, "second\nfirst\n", "Move up should swap second line with first")

        // Smart Markdown newline
        let smartNum = EditorTextUtilities.markdownSmartNewline(in: "1. First step", selectedRange: NSRange(location: 13, length: 0))
        try assertEqual(smartNum?.replacementText, "\n2. ", "Numbered list Return should auto-increment")
        let smartTask = EditorTextUtilities.markdownSmartNewline(in: "- [x] Done task", selectedRange: NSRange(location: 15, length: 0))
        try assertEqual(smartTask?.replacementText, "\n- [ ] ", "Task list Return should insert unchecked box")
        let smartExit = EditorTextUtilities.markdownSmartNewline(in: "- ", selectedRange: NSRange(location: 2, length: 0))
        try assertEqual(smartExit?.replacementText, "", "Return on empty list marker should clear marker")

        // Markdown Outline parser (must ignore # comments inside fenced code blocks!)
        let mdDoc = """
        # Architecture Overview
        Intro words here.

        ```bash
        # Not a heading inside code fence
        echo hello
        ```

        ## Data Flow
        ### Retry Policy
        """
        let outline = MarkdownOutlineParser.parse(mdDoc)
        try assertEqual(outline.headings.count, 3, "Outline must ignore # comment inside fenced code block")
        try assertEqual(outline.headings[0].level, 1, "First heading H1")
        try assertEqual(outline.headings[1].title, "Data Flow", "Second heading title")
        try assertEqual(outline.headings[2].level, 3, "Third heading H3")
        try assertTrue(outline.wordCount > 0 && outline.readingMinutes >= 1, "Word count & reading time must be computed")

        let linkedMD = """
        # Epic: [MAD-544](https://example.com/browse/MAD-544)
        ### 1. [MAD-545](https://example.com/browse/MAD-545) — `Payments` **Flow**
        """
        let linkedOutline = MarkdownOutlineParser.parse(linkedMD)
        try assertEqual(linkedOutline.headings.count, 2, "Linked outline heading count")
        try assertEqual(linkedOutline.headings[0].title, "Epic: MAD-544", "Outline must strip markdown link URL")
        try assertEqual(linkedOutline.headings[1].title, "1. MAD-545 — Payments Flow", "Outline must strip inline code and bold markers")

        print("  PASS testEditorUtilitiesAndMarkdownOutline")
    }

    static func testPhase1TopologyProvenanceAndMCP() async throws {
        print("Running testPhase1TopologyProvenanceAndMCP...")
        // 1. Optional Markdown Frontmatter parsing
        let fmDoc = """
        ---
        module: payments
        repos: [payments-service, api-gateway]
        notes:
          - Draft flow
          - Check timeout
        ---
        # Payments
        Overview body.
        """
        let parsed = MarkdownFrontmatterParser.parse(fmDoc)
        try assertTrue(parsed.hasFrontmatter, "Frontmatter must be detected")
        try assertEqual(parsed.dictionary["module"], "payments", "module key mismatch")
        try assertEqual(parsed.dictionary["repos"], "payments-service, api-gateway", "array value mismatch")
        try assertTrue(parsed.body.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("# Payments"), "Body must strip frontmatter")

        let noFM = MarkdownFrontmatterParser.parse("# Plain Doc\nNo header.")
        try assertTrue(!noFM.hasFrontmatter, "Plain markdown has no frontmatter")

        // 2. Workspace topology, lint rules, Git promote & provenance
        let fm = FileManager.default
        let ws = fm.temporaryDirectory.appendingPathComponent("TopographPhase1-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: ws.appendingPathComponent("common/design-code"), withIntermediateDirectories: true)
        try fm.createDirectory(at: ws.appendingPathComponent("sandbox"), withIntermediateDirectories: true)
        try fm.createDirectory(at: ws.appendingPathComponent("billing/sandbox"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: ws) }

        func runGit(_ args: [String]) throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
            p.arguments = args
            p.currentDirectoryURL = ws
            try p.run()
            p.waitUntilExit()
            try assertEqual(p.terminationStatus, 0, "git \(args.joined(separator: " ")) failed")
        }

        try runGit(["init"])
        try runGit(["config", "user.name", "Topograph Test"])
        try runGit(["config", "user.email", "test@topograph.local"])

        let cfgJSON = """
        {
          "enabled": true,
          "sandboxFolderName": "sandbox",
          "commonFolderName": "common",
          "designCodePath": "common/design-code",
          "checkMarkdownLinks": true,
          "plantUMLRequireStandalone": true,
          "plantUMLRequireSmetanaForGraphvizDiagrams": true
        }
        """
        try cfgJSON.write(to: ws.appendingPathComponent(".topograph.json"), atomically: true, encoding: .utf8)
        let baselineURL = ws.appendingPathComponent("billing/pay.puml")
        try "@startuml\nparticipant A\nparticipant B\nA -> B : Old\n@enduml\n".write(to: baselineURL, atomically: true, encoding: .utf8)
        let readmeURL = ws.appendingPathComponent("billing/README.md")
        try "---\nmodule: billing\n---\n# Billing\nSee [Pay](pay.puml) and [Missing](nope.md)\n".write(to: readmeURL, atomically: true, encoding: .utf8)
        try "@startuml\nstate Idle\nstate Done\nIdle --> Done\n@enduml\n".write(to: ws.appendingPathComponent("billing/state.puml"), atomically: true, encoding: .utf8)
        try "@startuml\n!include other.puml\nA -> B : hi\n@enduml\n".write(to: ws.appendingPathComponent("billing/inc.puml"), atomically: true, encoding: .utf8)

        let sandboxURL = ws.appendingPathComponent("billing/sandbox/pay.puml")
        try "@startuml\nparticipant A\nparticipant B\nA -> B : New Promoted\n@enduml\n".write(to: sandboxURL, atomically: true, encoding: .utf8)

        try runGit(["add", "."])
        try runGit(["commit", "-m", "initial baseline"])

        // Topology role: ONLY top-level sandbox/ is commonSandbox; module files are .module
        let (cfg, _) = TopographLintConfig.load(workspaceURL: ws)
        try assertEqual(WorkspaceTopology.role(for: ws.appendingPathComponent("sandbox/notes.md"), workspaceURL: ws, config: cfg), .commonSandbox, "Root sandbox must be .commonSandbox")
        try assertEqual(WorkspaceTopology.role(for: baselineURL, workspaceURL: ws, config: cfg), .module(name: "billing"), "Module file must be .module")
        try assertEqual(WorkspaceTopology.role(for: sandboxURL, workspaceURL: ws, config: cfg), .module(name: "billing"), "No module sandbox role anymore")

        // Lint rules
        let stateIssues = WorkspaceLintEngine.lintFile(url: ws.appendingPathComponent("billing/state.puml"), content: try String(contentsOf: ws.appendingPathComponent("billing/state.puml"), encoding: .utf8), workspaceRoot: ws, config: cfg)
        try assertTrue(stateIssues.contains(where: { $0.ruleID == "puml-smetana-required" }), "Must flag missing smetana pragma on state diagram")

        let incIssues = WorkspaceLintEngine.lintFile(url: ws.appendingPathComponent("billing/inc.puml"), content: try String(contentsOf: ws.appendingPathComponent("billing/inc.puml"), encoding: .utf8), workspaceRoot: ws, config: cfg)
        try assertTrue(incIssues.contains(where: { $0.ruleID == "puml-standalone" }), "Must flag !include under standalone rule")

        let mdIssues = WorkspaceLintEngine.lintFile(url: readmeURL, content: try String(contentsOf: readmeURL, encoding: .utf8), workspaceRoot: ws, config: cfg)
        try assertTrue(mdIssues.contains(where: { $0.ruleID == "md-broken-link" && $0.message.contains("nope.md") }), "Must flag broken relative markdown link")
        try assertTrue(!mdIssues.contains(where: { $0.message.contains("pay.puml") }), "Valid relative markdown link must pass")

        // Catalog check
        let catalog = WorkspaceTopology.catalog(workspaceURL: ws, includeGit: true)
        try assertEqual(catalog.modules.first?.name, "billing", "Catalog must include billing module")
        try assertTrue((catalog.modules.first?.files.count ?? 0) >= 4, "Catalog must list billing files")

        // MCP server JSON-RPC dispatch tests
        let mcp = TopographMCPServer()
        let initReq = #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05"}}"#
        let initRespData = await mcp.handleJSONLine(Data(initReq.utf8))
        let initResp = try JSONSerialization.jsonObject(with: initRespData ?? Data()) as? [String: Any]
        try assertTrue((initResp?["result"] as? [String: Any])?["serverInfo"] != nil, "MCP initialize must return serverInfo")

        let listReq = #"{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}"#
        let listRespData = await mcp.handleJSONLine(Data(listReq.utf8))
        let listResp = try JSONSerialization.jsonObject(with: listRespData ?? Data()) as? [String: Any]
        let tools = ((listResp?["result"] as? [String: Any])?["tools"] as? [[String: Any]]) ?? []
        try assertTrue(tools.count >= 20, "MCP must expose >= 20 tools, got \(tools.count)")

        let diffCall: [String: Any] = [
            "jsonrpc": "2.0",
            "id": 3,
            "method": "tools/call",
            "params": [
                "name": "topograph_diff",
                "arguments": [
                    "base_path": baselineURL.path,
                    "target_path": sandboxURL.path,
                    "format": "markdown"
                ]
            ]
        ]
        let diffRespData = await mcp.handleJSONLine(try JSONSerialization.data(withJSONObject: diffCall))
        let diffRespStr = String(data: diffRespData ?? Data(), encoding: .utf8) ?? ""
        try assertTrue(diffRespStr.contains("Compare Report"), "MCP topograph_diff markdown output missing")
        await mcp.shutdown()

        let prov = GitService.fileProvenance(fileURL: baselineURL, repoRootURL: ws)
        try assertTrue(prov?.latestCommit?.hash.count == 40, "Provenance must include full 40-char commit SHA")

        // CLI parsing checks for new subcommands
        if case .mcp = try TopographCLI.parse(arguments: ["topograph", "mcp"]) {} else {
            throw TestFailure.assertion("Expected .mcp command")
        }
        if case .diff(let d) = try TopographCLI.parse(arguments: ["topograph", "diff", "a.puml", "b.puml", "--json"]) {
            try assertEqual(d.basePath, "a.puml", "diff basePath mismatch")
            try assertTrue(d.jsonOutput, "diff json flag mismatch")
        } else {
            throw TestFailure.assertion("Expected .diff command")
        }

        print("  PASS testPhase1TopologyProvenanceAndMCP")
    }

    static func testPhase2DesignCodeAndPinnedFiles() throws {
        print("Running testPhase2DesignCodeAndPinnedFiles...")
        let tpl = """
        @startuml
        ' === Topograph Parameters ===
        autonumber
        <style>
          document {
            BackgroundColor #F4F5F7
          }
          element {
            FontName Avenir Next
          }
        </style>
        ' === End Topograph Parameters ===
        ' === Design Code Overrides ===
        <style>
          title {
            FontSize 13
          }
        </style>
        ' === End Design Code Overrides ===
        title Template
        """
        let target = """
        @startuml
        ' Repo: sample-repo
        ' State: as-is
        title My Flow
        participant A
        participant B
        A -> B : Ping
        @enduml
        """
        let applied = DiagramParamsSyncEngine.applyDesignCode(from: tpl, to: target)
        try assertTrue(applied.contains("BackgroundColor #F4F5F7"), "Applied template must inject Topograph Parameters")
        try assertTrue(applied.contains("' === Design Code Overrides ==="), "Applied template must inject Design Code Overrides")
        try assertTrue(applied.contains("' Repo: sample-repo"), "Traceability comments must be preserved")
        try assertTrue(applied.contains("title My Flow"), "Target title must be preserved")
        try assertTrue(applied.contains("A -> B : Ping"), "Target diagram body must be preserved")

        // PinnedFilesStore test
        let fm = FileManager.default
        let ws = fm.temporaryDirectory.appendingPathComponent("TopographPinTest-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: ws, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: ws) }
        let file = ws.appendingPathComponent("README.md")
        try "# Hi".write(to: file, atomically: true, encoding: .utf8)
        let canon = WorkspaceScanner.canonicalPath(for: file)
        let suite = UserDefaults(suiteName: "com.topograph.test.pins.\(UUID().uuidString)")!
        let pinned = PinnedFilesStore.togglePin(canonicalPath: canon, for: ws, userDefaults: suite)
        try assertEqual(pinned, [canon], "Pin must persist existing file")
        let loaded = PinnedFilesStore.loadPinnedPaths(for: ws, userDefaults: suite)
        try assertEqual(loaded, [canon], "Reloaded pin must match")
        let unpinned = PinnedFilesStore.togglePin(canonicalPath: canon, for: ws, userDefaults: suite)
        try assertTrue(unpinned.isEmpty, "Second toggle must unpin")
        suite.removePersistentDomain(forName: suite.description)

        print("  PASS testPhase2DesignCodeAndPinnedFiles")
    }

    static func testPhase3MermaidSupport() throws {
        print("Running testPhase3MermaidSupport...")
        try assertEqual(BPMNSupport.detectMode(for: URL(fileURLWithPath: "/tmp/arch.mmd"), content: ""), .mermaid, ".mmd must detect as mermaid")
        try assertEqual(BPMNSupport.detectMode(for: nil, content: MermaidSupport.sequenceTemplate), .mermaid, "sequenceDiagram content must detect as mermaid")
        try assertTrue(MermaidValidator.validate(MermaidSupport.blankFlowchart) == nil, "Valid flowchart must pass validation")
        try assertTrue(MermaidValidator.validate(MermaidSupport.sequenceTemplate) == nil, "Valid sequenceDiagram must pass validation")
        try assertTrue(MermaidValidator.validate(MermaidSupport.stateTemplate) == nil, "Valid stateDiagram-v2 must pass validation")
        try assertTrue(MermaidValidator.validate(MermaidSupport.erTemplate) == nil, "Valid erDiagram must pass validation")
        try assertTrue(MermaidValidator.validate("notadiagram\nA --> B") != nil, "Invalid header must fail validation")
        try assertTrue(MermaidValidator.validate("flowchart LR\nsubgraph G\nA --> B") != nil, "Unclosed subgraph must fail validation")

        let base = "sequenceDiagram\nparticipant A\nparticipant B\nA->>B: Old\n"
        let target = "sequenceDiagram\nparticipant A\nparticipant B\nparticipant C\nA->>B: New\nB->>C: Notify\n"
        let report = MermaidDiffEngine.diff(baseSource: base, targetSource: target)
        try assertEqual(report.counts.added, 2, "Expected 2 added Mermaid elements (node C + edge B->C)")
        try assertEqual(report.counts.modified, 1, "Expected 1 modified Mermaid edge label")

        let store = TemplateStore(storageURL: FileManager.default.temporaryDirectory.appendingPathComponent("tpl-mmd-\(UUID().uuidString).json"))
        let mmdTemplates = store.loadTemplates().filter { $0.kind == .mermaid }
        try assertTrue(mmdTemplates.count >= 4, "Expected at least 4 built-in Mermaid templates, got \(mmdTemplates.count)")
        print("  PASS testPhase3MermaidSupport")
    }

    static func testLikeC4Support() throws {
        print("Running testLikeC4Support...")
        try assertEqual(BPMNSupport.detectMode(for: URL(fileURLWithPath: "/tmp/model.c4"), content: ""), .likeC4, ".c4 must detect as likeC4")
        try assertEqual(BPMNSupport.detectMode(for: URL(fileURLWithPath: "/tmp/model.likec4"), content: ""), .likeC4, ".likec4 must detect as likeC4")
        try assertEqual(BPMNSupport.detectMode(for: nil, content: LikeC4Support.blankModel), .likeC4, "LikeC4 content must detect as likeC4")
        try assertTrue(LikeC4Validator.validate(LikeC4Support.blankModel) == nil, "Valid LikeC4 model must pass validation")
        try assertTrue(LikeC4Validator.validate(LikeC4Support.systemLandscapeTemplate) == nil, "Valid LikeC4 landscape must pass validation")
        try assertTrue(LikeC4Validator.validate("model {\n  a = system 'Test'\n") != nil, "Unclosed brace must fail LikeC4 validation")
        try assertTrue(LikeC4Validator.validate("model {\n  a = system 'Unclosed\n}") != nil, "Unclosed string must fail LikeC4 validation")

        let base = "model {\n  a = system 'Alpha'\n  b = system 'Beta'\n  a -> b 'Old'\n}\n"
        let target = "model {\n  a = system 'Alpha'\n  b = system 'Beta'\n  c = system 'Gamma'\n  a -> b 'New'\n  b -> c 'Calls'\n}\n"
        let report = LikeC4DiffEngine.diff(baseSource: base, targetSource: target)
        try assertEqual(report.counts.added, 2, "Expected 2 added LikeC4 elements (c + b->c)")
        try assertEqual(report.counts.modified, 1, "Expected 1 modified LikeC4 relationship label")

        let tokens = LikeC4SyntaxHighlighter.tokenize("model { #ToBe a = system 'Test' }")
        try assertTrue(!tokens.isEmpty, "LikeC4 highlighter should emit tokens")

        let store = TemplateStore(storageURL: FileManager.default.temporaryDirectory.appendingPathComponent("tpl-lc4-\(UUID().uuidString).json"))
        let lc4Templates = store.loadTemplates().filter { $0.kind == .likeC4 }
        try assertTrue(lc4Templates.count >= 2, "Expected at least 2 built-in LikeC4 templates, got \(lc4Templates.count)")
        print("  PASS testLikeC4Support")
    }

    static func testPhase4BridgesAndImpactMap() throws {
        print("Running testPhase4BridgesAndImpactMap...")
        let fm = FileManager.default
        let ws = fm.temporaryDirectory.appendingPathComponent("TopographImpact-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: ws.appendingPathComponent("modA/sandbox"), withIntermediateDirectories: true)
        try fm.createDirectory(at: ws.appendingPathComponent("modB"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: ws) }

        try "# Mod A\nSee [Mod B](../modB/README.md)\n".write(to: ws.appendingPathComponent("modA/README.md"), atomically: true, encoding: .utf8)
        try "# Mod B\nBack to [Mod A](../modA/README.md)\n".write(to: ws.appendingPathComponent("modB/README.md"), atomically: true, encoding: .utf8)
        let flowURL = ws.appendingPathComponent("modA/flow.puml")
        try "@startuml\nparticipant A\n@enduml\n".write(to: flowURL, atomically: true, encoding: .utf8)
        let manifest = DiagramLensManifest(diagramPath: "flow.puml", lenses: [
            DiagramLens(id: "core", title: "Core", steps: [
                DiagramLensStep(stepIndex: 0, label: "Step 1", codeTargets: [
                    LensCodeTarget(repoAlias: "backend", filePath: "Payment.swift")
                ])
            ])
        ])
        try DiagramLensStore.save(manifest, for: flowURL)

        let graph = WorkspaceImpactEngine.buildGraph(workspaceURL: ws)
        try assertTrue(graph.edges.contains(where: { $0.kind == .markdownLink && $0.from == "modA/README.md" && $0.to == "modB/README.md" }), "Impact graph must include markdown links")
        try assertTrue(graph.edges.contains(where: { $0.kind == .codeLensTarget && $0.from == "modA/flow.puml" && $0.to == "backend:Payment.swift" }), "Impact graph must include diagram-to-code lens edges")
        let sub = graph.neighborhood(around: "modA/README.md", maxHops: 2)
        try assertTrue(sub.nodes.count >= 2, "Cycle-safe neighborhood traversal must terminate cleanly")

        let openapi = """
        openapi: "3.0.3"
        info:
          title: Orders API
          version: "2.0"
        paths:
          /v2/orders:
            post:
              tags: [Orders]
              summary: Create order
        components:
          schemas:
            Order:
              type: object
              required: [id]
              properties:
                id:
                  type: string
        """
        let puml = try OpenAPIToPlantUMLConverter.convert(specSource: openapi)
        try assertTrue(puml.contains("!pragma layout smetana"), "Generated PlantUML must include smetana pragma")
        try assertTrue(puml.contains("POST /v2/orders"), "Generated PlantUML must include endpoint")
        try assertTrue(puml.contains("* id : string"), "Generated PlantUML must include required schema field")

        let diffReport = MermaidDiffEngine.diff(baseSource: "flowchart LR\nA-->B\n", targetSource: "flowchart LR\nA-->B\nB-->C\n")
        let md = CompareReportExporter.toMarkdown(report: diffReport, baseLabel: "v1.mmd", targetLabel: "v2.mmd")
        let html = CompareReportExporter.toHTML(report: diffReport, baseLabel: "v1.mmd", targetLabel: "v2.mmd")
        try assertTrue(md.contains("# Compare Report: v1.mmd → v2.mmd"), "Markdown compare report header mismatch")
        try assertTrue(html.contains("<table>"), "HTML compare report table missing")

        print("  PASS testPhase4BridgesAndImpactMap")
    }
}
