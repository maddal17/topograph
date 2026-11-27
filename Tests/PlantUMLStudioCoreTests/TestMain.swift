import CoreGraphics
import Foundation
import ImageIO
import PlantUMLStudioCore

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
            try testCLIArgumentParsing()
            try await testLiveRenderAndJPEGExport()
            try await testHeadlessCLIRenderAndValidate()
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
        try assertTrue(applied.contains("autonumber"), "autonumber directive missing")
        try assertTrue(applied.contains("hide circle"), "hide circle directive missing")
        try assertTrue(applied.contains("skinparam packageStyle folder"), "packageStyle skinparam missing")
        try assertTrue(applied.contains("GW -> Auth : Authenticate"), "Diagram content must remain intact")

        let reparsed = DiagramParamsSyncEngine.parse(from: applied)
        try assertEqual(reparsed, params, "Reparsed parameters must match applied parameters exactly")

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

        for tpl in TemplateStore.factoryBuiltIns where tpl.id != "sequence" {
            let res = try await service.renderSVG(source: tpl.code)
            try assertTrue(res.syntaxError == nil, "Built-in template '\(tpl.name)' failed syntax check: \(String(describing: res.syntaxError))")
            try assertTrue(res.svgString.contains("<svg"), "Built-in template '\(tpl.name)' missing <svg output")
            try assertTrue(res.diagramWidth > 40 && res.diagramHeight > 40, "Built-in template '\(tpl.name)' rendered invalid dimensions \(res.diagramWidth)x\(res.diagramHeight)")
            if tpl.id == "component" {
                print("  Warm component diagram render took \(res.renderDurationMs) ms (size \(res.diagramWidth)x\(res.diagramHeight))")
                try assertTrue(res.renderDurationMs < 500, "Warm render should be fast (< 500ms)")
            }
        }

        // Verify diagram-specific parameters render cleanly on Sequence and MindMap diagrams
        var seqParams = DiagramParameters()
        seqParams.autonumber = true
        seqParams.hideFootbox = true
        seqParams.sequenceMessageAlign = .center
        seqParams.lifelineStrategy = .nosolid
        let styledSeq = DiagramParamsSyncEngine.apply(seqParams, to: seq)
        let styledSeqRes = try await service.renderSVG(source: styledSeq)
        try assertTrue(styledSeqRes.syntaxError == nil, "Sequence with diagram-specific params had syntax error: \(String(describing: styledSeqRes.syntaxError))")

        let mmCode = TemplateStore.factoryBuiltIns.first(where: { $0.id == "mindmap" })!.code
        var mmParams = DiagramParameters()
        mmParams.mindmapNodePadding = 12
        mmParams.mindmapNodeMargin = 10
        mmParams.wrapWidth = 220
        let styledMM = DiagramParamsSyncEngine.apply(mmParams, to: mmCode)
        let styledMMRes = try await service.renderSVG(source: styledMM)
        try assertTrue(styledMMRes.syntaxError == nil, "MindMap with params had syntax error: \(String(describing: styledMMRes.syntaxError))")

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
        try assertTrue(PlantUMLStudioCLI.shouldHandle(arguments: ["plantuml-studio", "render", "a.puml"]), "shouldHandle render")
        try assertTrue(PlantUMLStudioCLI.shouldHandle(arguments: ["plantuml-studio", "validate", "a.puml"]), "shouldHandle validate")
        try assertTrue(PlantUMLStudioCLI.shouldHandle(arguments: ["plantuml-studio", "--version"]), "shouldHandle --version")
        try assertTrue(!PlantUMLStudioCLI.shouldHandle(arguments: ["PlantUMLStudioApp", "-psn_0_123"]), "GUI PSN arg must not trigger CLI")
        try assertTrue(!PlantUMLStudioCLI.shouldHandle(arguments: ["PlantUMLStudioApp", "--self-test-ui"]), "GUI self-test arg must not trigger CLI")

        guard case .render(let inferred) = try PlantUMLStudioCLI.parse(arguments: [
            "plantuml-studio", "render", "/tmp/flow.puml", "-o", "/tmp/out/flow.jpg", "--theme", "cerulean", "--json"
        ]) else {
            throw TestFailure.assertion("Expected .render command")
        }
        try assertEqual(inferred.format, .jpeg, "Should infer JPEG format from .jpg extension")
        try assertEqual(inferred.theme, "cerulean", "Should parse --theme")
        try assertTrue(inferred.jsonOutput, "Should parse --json")

        guard case .render(let defaultOut) = try PlantUMLStudioCLI.parse(arguments: [
            "plantuml-studio", "render", "/tmp/state.puml"
        ]) else {
            throw TestFailure.assertion("Expected .render command with default output")
        }
        try assertEqual(defaultOut.format, .png, "Default format should be PNG")
        try assertEqual(defaultOut.outputPath, "/tmp/state.png", "Default output should sit next to input file")

        var mutualExclFailed = false
        do {
            _ = try PlantUMLStudioCLI.parse(arguments: ["plantuml-studio", "render", "a.puml", "--scale", "2", "--width", "1200"])
        } catch {
            mutualExclFailed = true
        }
        try assertTrue(mutualExclFailed, "Combining --scale and --width must fail")

        var stdoutJSONFailed = false
        do {
            _ = try PlantUMLStudioCLI.parse(arguments: ["plantuml-studio", "render", "a.puml", "-o", "-", "--json"])
        } catch {
            stdoutJSONFailed = true
        }
        try assertTrue(stdoutJSONFailed, "Combining -o - and --json must fail")

        guard case .validate(let valOpts) = try PlantUMLStudioCLI.parse(arguments: [
            "plantuml-studio", "validate", "--code", "@startuml\nA -> B\n@enduml", "--json"
        ]) else {
            throw TestFailure.assertion("Expected .validate command")
        }
        try assertTrue(valOpts.inlineCode != nil && valOpts.jsonOutput, "Validate inline code + --json must parse")

        guard case .encode(let encOpts) = try PlantUMLStudioCLI.parse(arguments: [
            "plantuml-studio", "encode", "--code", "@startuml\nA -> B\n@enduml"
        ]) else {
            throw TestFailure.assertion("Expected .encode command")
        }
        try assertTrue(encOpts.inlineCode != nil, "Encode inline code must parse")

        guard case .templates(let tplOpts) = try PlantUMLStudioCLI.parse(arguments: [
            "plantuml-studio", "templates", "--json"
        ]) else {
            throw TestFailure.assertion("Expected .templates command")
        }
        try assertTrue(tplOpts.jsonOutput, "Templates --json must parse")
        print("  PASS testCLIArgumentParsing")
    }

    static func testHeadlessCLIRenderAndValidate() async throws {
        print("Running testHeadlessCLIRenderAndValidate...")
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PlantUMLStudioCLITest-\(UUID().uuidString)", isDirectory: true)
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
        let pngExit = await PlantUMLStudioCLI.run(arguments: [
            "plantuml-studio", "render", "-i", pumlURL.path, "-o", pngURL.path, "--scale", "2", "--json"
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
        let jpgExit = await PlantUMLStudioCLI.run(arguments: [
            "plantuml-studio", "render", pumlURL.path, "-o", jpgURL.path, "--width", "1400"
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
        let svgExit = await PlantUMLStudioCLI.run(arguments: [
            "plantuml-studio", "render", pumlURL.path, "-o", svgURL.path, "--format", "svg"
        ])
        try assertEqual(svgExit, 0, "CLI SVG render must exit 0")
        let svgText = try String(contentsOf: svgURL, encoding: .utf8)
        try assertTrue(svgText.contains("<svg"), "Rendered SVG must contain <svg")

        // 4. Validate valid & invalid diagrams
        let validExit = await PlantUMLStudioCLI.run(arguments: [
            "plantuml-studio", "validate", pumlURL.path, "--json"
        ])
        try assertEqual(validExit, 0, "CLI validate on valid diagram must exit 0")

        let badCode = "@startuml\nAlice -> Bob : ok\ninvalid_unknown_token_xyz ???\n@enduml"
        let invalidExit = await PlantUMLStudioCLI.run(arguments: [
            "plantuml-studio", "validate", "--code", badCode, "--json"
        ])
        try assertEqual(invalidExit, 2, "CLI validate on broken syntax must exit 2")
        print("  PASS testHeadlessCLIRenderAndValidate")
    }
}
