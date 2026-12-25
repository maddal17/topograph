import AppKit
import TopographCore
import SwiftUI
import WebKit

enum SQLDDLResourceLocator {
    static func sqlddlDirectoryURL() -> URL? {
        let fm = FileManager.default
        if let resourceURL = Bundle.main.resourceURL {
            let bundled = resourceURL.appendingPathComponent("sqlddl", isDirectory: true)
            if fm.fileExists(atPath: bundled.appendingPathComponent("sqlddl.html").path) {
                return bundled
            }
        }

        let candidates = [
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("shared/sqlddl", isDirectory: true),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("../shared/sqlddl", isDirectory: true),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("Resources/sqlddl", isDirectory: true),
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .appendingPathComponent("Resources/sqlddl", isDirectory: true),
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("shared/sqlddl", isDirectory: true)
        ]
        for candidate in candidates {
            if fm.fileExists(atPath: candidate.appendingPathComponent("sqlddl.html").path) {
                return candidate
            }
        }
        return nil
    }
}

final class SQLDDLAssetSchemeHandler: NSObject, WKURLSchemeHandler, @unchecked Sendable {
    private let rootDirectoryURL: URL?

    init(rootDirectoryURL: URL? = SQLDDLResourceLocator.sqlddlDirectoryURL()) {
        self.rootDirectoryURL = rootDirectoryURL?.resolvingSymlinksInPath().standardizedFileURL
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              let rootDir = rootDirectoryURL else {
            urlSchemeTask.didFailWithError(NSError(domain: "SQLDDLResourceError", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Bundled SQL DDL Designer resources were not found."
            ]))
            return
        }

        var relPath = url.path
        while relPath.hasPrefix("/") {
            relPath.removeFirst()
        }
        if relPath.isEmpty {
            relPath = "sqlddl.html"
        }

        let targetURL = rootDir.appendingPathComponent(relPath, isDirectory: false)
            .resolvingSymlinksInPath()
            .standardizedFileURL

        let rootPrefix = rootDir.path.hasSuffix("/") ? rootDir.path : rootDir.path + "/"
        guard targetURL.path == rootDir.path || targetURL.path.hasPrefix(rootPrefix),
              let data = try? Data(contentsOf: targetURL) else {
            urlSchemeTask.didFailWithError(NSError(domain: "SQLDDLResourceError", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Missing SQL DDL resource: \(relPath)"
            ]))
            return
        }

        let mimeType = Self.mimeType(forPathExtension: targetURL.pathExtension.lowercased())
        let response = URLResponse(
            url: url,
            mimeType: mimeType,
            expectedContentLength: data.count,
            textEncodingName: (mimeType.hasPrefix("text/") || mimeType == "application/javascript") ? "utf-8" : nil
        )
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}

    private static func mimeType(forPathExtension ext: String) -> String {
        switch ext {
        case "html", "htm": return "text/html"
        case "js": return "application/javascript"
        case "css": return "text/css"
        case "svg": return "image/svg+xml"
        case "json": return "application/json"
        default: return "application/octet-stream"
        }
    }
}

@MainActor
public struct SQLDDLInspectorState: Equatable, Sendable {
    public struct ViewOptions: Equatable, Sendable {
        public var showTypes: Bool = true
        public var showConstraints: Bool = true
        public var showIndexes: Bool = true
        public var showEnums: Bool = true
        public var routing: String = "orthogonal"
        public init() {}
    }

    public struct TableSummary: Identifiable, Equatable, Sendable {
        public var id: String { key }
        public var key: String
        public var name: String
        public var columns: [String]
    }

    public struct ColumnInfo: Identifiable, Equatable, Sendable {
        public var id: String
        public var index: Int
        public var name: String
        public var type: String
        public var pk: Bool
        public var notNull: Bool
        public var unique: Bool
        public var increment: Bool
        public var defaultValue: String
        public var note: String
    }

    public struct IndexInfo: Identifiable, Equatable, Sendable {
        public var id: String
        public var index: Int
        public var name: String
        public var columns: [String]
        public var unique: Bool
        public var type: String
    }

    public struct RelationSummary: Identifiable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var otherTable: String
        public var fromColumns: [String]
        public var toColumns: [String]
        public var cardinality: String
        public var onDelete: String
    }

    public struct TableDetail: Equatable, Sendable {
        public var key: String
        public var schema: String
        public var name: String
        public var color: String
        public var note: String
        public var group: String
        public var collapsed: Bool
        public var line: Int
        public var columns: [ColumnInfo]
        public var indexes: [IndexInfo]
        public var outgoingRelations: [RelationSummary]
        public var incomingRelations: [RelationSummary]
    }

    public struct RelationDetail: Equatable, Sendable {
        public var id: String
        public var name: String
        public var fromTable: String
        public var fromColumns: [String]
        public var toTable: String
        public var toColumns: [String]
        public var cardinality: String
        public var onDelete: String
        public var onUpdate: String
    }

    public struct EnumDetail: Equatable, Sendable {
        public var key: String
        public var schema: String
        public var name: String
        public var values: [String]
    }

    public var selectedType: String = "none"
    public var selectedId: String = ""
    public var syntax: SQLSchemaSyntax = .sql
    public var dialect: SQLDialect = .postgresql
    public var tableCount: Int = 0
    public var relationCount: Int = 0
    public var enumCount: Int = 0
    public var allTables: [TableSummary] = []
    public var allEnums: [String] = []
    public var viewOptions: ViewOptions = ViewOptions()
    public var selectedTable: TableDetail?
    public var selectedRelation: RelationDetail?
    public var selectedEnum: EnumDetail?

    public init() {}

    static func parse(from dict: [String: Any]) -> SQLDDLInspectorState {
        var s = SQLDDLInspectorState()
        s.selectedType = dict["selectedType"] as? String ?? "none"
        s.selectedId = dict["selectedId"] as? String ?? ""
        if let rawSyntax = dict["syntax"] as? String, let syn = SQLSchemaSyntax(rawValue: rawSyntax) {
            s.syntax = syn
        }
        if let rawDialect = dict["dialect"] as? String, let d = SQLDialect(rawValue: rawDialect) {
            s.dialect = d
        }
        s.tableCount = (dict["tableCount"] as? NSNumber)?.intValue ?? 0
        s.relationCount = (dict["relationCount"] as? NSNumber)?.intValue ?? 0
        s.enumCount = (dict["enumCount"] as? NSNumber)?.intValue ?? 0
        s.allEnums = dict["allEnums"] as? [String] ?? []

        if let tablesArr = dict["allTables"] as? [[String: Any]] {
            s.allTables = tablesArr.compactMap { item in
                guard let key = item["key"] as? String, let name = item["name"] as? String else { return nil }
                return TableSummary(key: key, name: name, columns: item["columns"] as? [String] ?? [])
            }
        }

        if let vo = dict["viewOptions"] as? [String: Any] {
            s.viewOptions.showTypes = (vo["showTypes"] as? NSNumber)?.boolValue ?? true
            s.viewOptions.showConstraints = (vo["showConstraints"] as? NSNumber)?.boolValue ?? true
            s.viewOptions.showIndexes = (vo["showIndexes"] as? NSNumber)?.boolValue ?? true
            s.viewOptions.showEnums = (vo["showEnums"] as? NSNumber)?.boolValue ?? true
            s.viewOptions.routing = vo["routing"] as? String ?? "orthogonal"
        }

        if let td = dict["selectedTable"] as? [String: Any], let key = td["key"] as? String {
            let cols: [ColumnInfo] = (td["columns"] as? [[String: Any]] ?? []).map { c in
                ColumnInfo(
                    id: c["id"] as? String ?? UUID().uuidString,
                    index: (c["index"] as? NSNumber)?.intValue ?? 0,
                    name: c["name"] as? String ?? "",
                    type: c["type"] as? String ?? "",
                    pk: (c["pk"] as? NSNumber)?.boolValue ?? false,
                    notNull: (c["notNull"] as? NSNumber)?.boolValue ?? false,
                    unique: (c["unique"] as? NSNumber)?.boolValue ?? false,
                    increment: (c["increment"] as? NSNumber)?.boolValue ?? false,
                    defaultValue: c["defaultValue"] as? String ?? "",
                    note: c["note"] as? String ?? ""
                )
            }
            let indexes: [IndexInfo] = (td["indexes"] as? [[String: Any]] ?? []).map { ix in
                IndexInfo(
                    id: ix["id"] as? String ?? UUID().uuidString,
                    index: (ix["index"] as? NSNumber)?.intValue ?? 0,
                    name: ix["name"] as? String ?? "",
                    columns: ix["columns"] as? [String] ?? [],
                    unique: (ix["unique"] as? NSNumber)?.boolValue ?? false,
                    type: ix["type"] as? String ?? "btree"
                )
            }
            let outRels: [RelationSummary] = (td["outgoingRelations"] as? [[String: Any]] ?? []).map { r in
                RelationSummary(
                    id: r["id"] as? String ?? UUID().uuidString,
                    name: r["name"] as? String ?? "",
                    otherTable: r["toTable"] as? String ?? "",
                    fromColumns: r["fromColumns"] as? [String] ?? [],
                    toColumns: r["toColumns"] as? [String] ?? [],
                    cardinality: r["cardinality"] as? String ?? "N:1",
                    onDelete: r["onDelete"] as? String ?? "NO ACTION"
                )
            }
            let inRels: [RelationSummary] = (td["incomingRelations"] as? [[String: Any]] ?? []).map { r in
                RelationSummary(
                    id: r["id"] as? String ?? UUID().uuidString,
                    name: r["name"] as? String ?? "",
                    otherTable: r["fromTable"] as? String ?? "",
                    fromColumns: r["fromColumns"] as? [String] ?? [],
                    toColumns: r["toColumns"] as? [String] ?? [],
                    cardinality: r["cardinality"] as? String ?? "N:1",
                    onDelete: ""
                )
            }
            s.selectedTable = TableDetail(
                key: key,
                schema: td["schema"] as? String ?? "",
                name: td["name"] as? String ?? "",
                color: td["color"] as? String ?? "#2563EB",
                note: td["note"] as? String ?? "",
                group: td["group"] as? String ?? "",
                collapsed: (td["collapsed"] as? NSNumber)?.boolValue ?? false,
                line: (td["line"] as? NSNumber)?.intValue ?? 1,
                columns: cols,
                indexes: indexes,
                outgoingRelations: outRels,
                incomingRelations: inRels
            )
        }

        if let rd = dict["selectedRelation"] as? [String: Any], let id = rd["id"] as? String {
            s.selectedRelation = RelationDetail(
                id: id,
                name: rd["name"] as? String ?? "",
                fromTable: rd["fromTable"] as? String ?? "",
                fromColumns: rd["fromColumns"] as? [String] ?? [],
                toTable: rd["toTable"] as? String ?? "",
                toColumns: rd["toColumns"] as? [String] ?? [],
                cardinality: rd["cardinality"] as? String ?? "N:1",
                onDelete: rd["onDelete"] as? String ?? "NO ACTION",
                onUpdate: rd["onUpdate"] as? String ?? "NO ACTION"
            )
        }

        if let ed = dict["selectedEnum"] as? [String: Any], let key = ed["key"] as? String {
            s.selectedEnum = EnumDetail(
                key: key,
                schema: ed["schema"] as? String ?? "",
                name: ed["name"] as? String ?? "",
                values: ed["values"] as? [String] ?? []
            )
        }

        return s
    }
}

@MainActor
public final class SQLDDLCanvasBridge {
    weak var webView: DiagramCanvasWebView?

    init(webView: DiagramCanvasWebView? = nil) {
        self.webView = webView
    }

    public func runAction(_ action: String, payload: Any? = nil) {
        guard let webView else { return }
        var args: [String: Any] = ["action": action]
        if let payload {
            args["payload"] = payload
        }
        webView.callAsyncJavaScript(
            payload != nil ? "window.runSQLDDLAction(action, payload);" : "window.runSQLDDLAction(action);",
            arguments: args,
            in: nil,
            in: .page,
            completionHandler: nil
        )
    }

    public func exportPlantUMLER() async throws -> String {
        guard let webView else {
            throw PlantUMLServiceError.exportFailed("SQL Schema Designer canvas is not mounted.")
        }
        let raw = try await webView.callAsyncJavaScript(
            "return window.exportPlantUMLER();",
            arguments: [:],
            in: nil,
            contentWorld: .page
        )
        guard let str = raw as? String, !str.isEmpty else {
            throw PlantUMLServiceError.exportFailed("Failed to generate PlantUML ER diagram from schema.")
        }
        return str
    }

    public func exportFormattedSQL(dialect: String? = nil) async throws -> String {
        guard let webView else {
            throw PlantUMLServiceError.exportFailed("SQL Schema Designer canvas is not mounted.")
        }
        let raw = try await webView.callAsyncJavaScript(
            "return window.exportFormattedSQL(dialect);",
            arguments: ["dialect": dialect ?? ""],
            in: nil,
            contentWorld: .page
        )
        guard let str = raw as? String else {
            throw PlantUMLServiceError.exportFailed("Failed to export formatted SQL DDL.")
        }
        return str
    }

    public func exportFormattedDBML() async throws -> String {
        guard let webView else {
            throw PlantUMLServiceError.exportFailed("SQL Schema Designer canvas is not mounted.")
        }
        let raw = try await webView.callAsyncJavaScript(
            "return window.exportFormattedDBML();",
            arguments: [:],
            in: nil,
            contentWorld: .page
        )
        guard let str = raw as? String else {
            throw PlantUMLServiceError.exportFailed("Failed to export formatted DBML.")
        }
        return str
    }

    public func exportSVG() async throws -> (svg: String, width: Int, height: Int) {
        guard let webView else {
            throw PlantUMLServiceError.exportFailed("SQL Schema Designer canvas is not mounted.")
        }
        let raw = try await webView.callAsyncJavaScript(
            "return await window.exportSQLDDLSVG();",
            arguments: [:],
            in: nil,
            contentWorld: .page
        )
        guard let jsonString = raw as? String,
              let data = jsonString.data(using: .utf8),
              let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let svg = dict["svg"] as? String else {
            throw PlantUMLServiceError.exportFailed("Failed to extract SVG from SQL ER diagram.")
        }
        let width = (dict["width"] as? NSNumber)?.intValue ?? 800
        let height = (dict["height"] as? NSNumber)?.intValue ?? 600
        return (svg, max(1, width), max(1, height))
    }

    public func rasterizePNG(targetWidth: Int, targetHeight: Int, backgroundHex: String?) async throws -> Data {
        guard let webView else {
            throw PlantUMLServiceError.exportFailed("SQL Schema Designer canvas is not mounted.")
        }
        let raw = try await webView.callAsyncJavaScript(
            "return await window.rasterizeSQLDDLPNG(targetWidth, targetHeight, backgroundHex);",
            arguments: [
                "targetWidth": max(1, targetWidth),
                "targetHeight": max(1, targetHeight),
                "backgroundHex": backgroundHex ?? ""
            ],
            in: nil,
            contentWorld: .page
        )
        guard let b64 = raw as? String,
              let pngData = Data(base64Encoded: b64),
              !pngData.isEmpty else {
            throw PlantUMLServiceError.exportFailed("Failed to rasterize SQL ER diagram to PNG.")
        }
        return pngData
    }
}

struct SQLDDLPreviewWebView: NSViewRepresentable {
    var ddlSource: String
    var importRevision: UInt64
    var documentIdentity: String
    var syntaxHint: SQLSchemaSyntax
    var zoomPercent: Int
    var backdrop: CanvasBackdrop
    var zoomFitNonce: UUID
    var reloadNonce: UUID

    var onAttachBridge: (SQLDDLCanvasBridge?) -> Void
    var onCodeChangedFromCanvas: (String, SQLSchemaSyntax, SQLDialect, CGSize, Int, Int) -> Void
    var onRendered: (CGSize, Int, Int, Int, Int, SQLSchemaSyntax, SQLDialect) -> Void
    var onImportError: (DiagramSyntaxError) -> Void
    var onSelectionChanged: (SQLDDLInspectorState) -> Void
    var onNavigateToLine: (Int, String) -> Void
    var onOpenPlantUMLER: (String) -> Void
    var onZoomChangedFromViewport: (Int) -> Void
    var onReloadRequested: () -> Void

    private static let messageNames = [
        "sqlDDLCodeChanged",
        "sqlDDLRendered",
        "sqlDDLImportError",
        "sqlDDLSelectionChanged",
        "sqlDDLNavigateToLine",
        "sqlDDLOpenPlantUMLER",
        "zoomChanged"
    ]

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> DiagramCanvasWebView {
        let config = TopographWebKit.makeConfiguration()
        config.setURLSchemeHandler(SQLDDLAssetSchemeHandler(), forURLScheme: "topograph-sqlddl")

        let userContentController = WKUserContentController()
        let proxy = WeakScriptMessageProxy(target: context.coordinator)
        for name in Self.messageNames {
            userContentController.add(proxy, name: name)
        }
        config.userContentController = userContentController

        let webView = DiagramCanvasWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 640), configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.onSafeReload = { [weak coordinator = context.coordinator] in
            coordinator?.handleSafeReloadFromWebView()
        }

        let bridge = SQLDDLCanvasBridge(webView: webView)
        context.coordinator.bridge = bridge
        context.coordinator.webView = webView
        context.coordinator.pendingSource = ddlSource
        context.coordinator.pendingDocIdentity = documentIdentity
        context.coordinator.pendingImportRevision = importRevision
        context.coordinator.pendingSyntaxHint = syntaxHint
        context.coordinator.lastImportRevision = importRevision
        context.coordinator.lastDocIdentity = documentIdentity
        context.coordinator.pendingZoom = zoomPercent
        context.coordinator.pendingBackdrop = backdrop
        context.coordinator.lastReloadNonce = reloadNonce

        onAttachBridge(bridge)

        if let url = URL(string: "topograph-sqlddl://local/sqlddl.html") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateNSView(_ webView: DiagramCanvasWebView, context: Context) {
        context.coordinator.parent = self

        if context.coordinator.lastBackdrop != backdrop {
            context.coordinator.applyBackdrop(backdrop)
        }

        if context.coordinator.lastReloadNonce != reloadNonce {
            context.coordinator.lastReloadNonce = reloadNonce
            context.coordinator.pendingSource = ddlSource
            context.coordinator.pendingDocIdentity = documentIdentity
            context.coordinator.pendingImportRevision = importRevision
            context.coordinator.pendingSyntaxHint = syntaxHint
            context.coordinator.reloadHTML()
            return
        }

        let docChanged = context.coordinator.lastDocIdentity != documentIdentity
        let revisionChanged = context.coordinator.lastImportRevision != importRevision
        if docChanged || revisionChanged {
            context.coordinator.importSource(
                ddlSource,
                documentIdentity: documentIdentity,
                revision: importRevision,
                syntaxHint: syntaxHint
            )
        }

        if context.coordinator.lastZoom != zoomPercent {
            context.coordinator.applyZoom(zoomPercent)
        }

        if context.coordinator.lastZoomFitNonce != zoomFitNonce {
            context.coordinator.lastZoomFitNonce = zoomFitNonce
            context.coordinator.triggerZoomToFit()
        }
    }

    static func dismantleNSView(_ nsView: DiagramCanvasWebView, coordinator: Coordinator) {
        nsView.onSafeReload = nil
        for name in messageNames {
            nsView.configuration.userContentController.removeScriptMessageHandler(forName: name)
        }
        coordinator.parent.onAttachBridge(nil)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: SQLDDLPreviewWebView
        weak var webView: DiagramCanvasWebView?
        var bridge: SQLDDLCanvasBridge?
        var isLoaded = false

        var lastImportRevision: UInt64 = 0
        var lastDocIdentity: String = ""
        var lastZoom: Int = 100
        var lastBackdrop: CanvasBackdrop = .grid
        var lastZoomFitNonce: UUID?
        var lastReloadNonce: UUID?

        var pendingSource: String = ""
        var pendingDocIdentity: String = ""
        var pendingImportRevision: UInt64 = 0
        var pendingSyntaxHint: SQLSchemaSyntax = .sql
        var pendingZoom: Int = 100
        var pendingBackdrop: CanvasBackdrop = .grid

        init(parent: SQLDDLPreviewWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            applyBackdrop(pendingBackdrop)
            importSource(
                pendingSource,
                documentIdentity: pendingDocIdentity,
                revision: pendingImportRevision,
                syntaxHint: pendingSyntaxHint
            )
        }

        func reloadHTML() {
            guard let webView, let url = URL(string: "topograph-sqlddl://local/sqlddl.html") else { return }
            isLoaded = false
            webView.load(URLRequest(url: url))
        }

        func handleSafeReloadFromWebView() {
            parent.onReloadRequested()
        }

        func importSource(_ source: String, documentIdentity: String, revision: UInt64, syntaxHint: SQLSchemaSyntax) {
            lastDocIdentity = documentIdentity
            lastImportRevision = revision
            pendingSource = source
            pendingDocIdentity = documentIdentity
            pendingImportRevision = revision
            pendingSyntaxHint = syntaxHint

            guard isLoaded, let webView else { return }
            webView.callAsyncJavaScript(
                "window.importSQLDDL(source, docId, revision, syntaxHint);",
                arguments: [
                    "source": source,
                    "docId": documentIdentity,
                    "revision": Int(revision),
                    "syntaxHint": syntaxHint.rawValue
                ],
                in: nil,
                in: .page,
                completionHandler: nil
            )
        }

        func applyZoom(_ zoom: Int) {
            lastZoom = zoom
            pendingZoom = zoom
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.setZoomPercent(\(zoom));", completionHandler: nil)
        }

        func applyBackdrop(_ mode: CanvasBackdrop) {
            lastBackdrop = mode
            pendingBackdrop = mode
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.setBackdrop('\(mode.rawValue.lowercased())');", completionHandler: nil)
        }

        func triggerZoomToFit() {
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.zoomToFit();", completionHandler: nil)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            switch message.name {
            case "sqlDDLCodeChanged":
                guard let body = message.body as? [String: Any],
                      let code = body["code"] as? String else { return }
                let syn = SQLSchemaSyntax(rawValue: body["syntax"] as? String ?? "sql") ?? .sql
                let dia = SQLDialect(rawValue: body["dialect"] as? String ?? "postgresql") ?? .postgresql
                let w = (body["width"] as? NSNumber)?.doubleValue ?? 0
                let h = (body["height"] as? NSNumber)?.doubleValue ?? 0
                let tables = (body["tableCount"] as? NSNumber)?.intValue ?? 0
                let rels = (body["relationCount"] as? NSNumber)?.intValue ?? 0
                parent.onCodeChangedFromCanvas(code, syn, dia, CGSize(width: w, height: h), tables, rels)

            case "sqlDDLRendered":
                guard let body = message.body as? [String: Any] else { return }
                let w = (body["width"] as? NSNumber)?.doubleValue ?? 0
                let h = (body["height"] as? NSNumber)?.doubleValue ?? 0
                let durationMs = (body["durationMs"] as? NSNumber)?.intValue ?? 0
                let zoomPct = (body["zoomPercent"] as? NSNumber)?.intValue ?? 100
                let tables = (body["tableCount"] as? NSNumber)?.intValue ?? 0
                let rels = (body["relationCount"] as? NSNumber)?.intValue ?? 0
                let syn = SQLSchemaSyntax(rawValue: body["syntax"] as? String ?? "sql") ?? .sql
                let dia = SQLDialect(rawValue: body["dialect"] as? String ?? "postgresql") ?? .postgresql
                lastZoom = zoomPct
                parent.onRendered(CGSize(width: w, height: h), durationMs, zoomPct, tables, rels, syn, dia)

            case "sqlDDLImportError":
                guard let body = message.body as? [String: Any] else { return }
                let line = max(1, (body["line"] as? NSNumber)?.intValue ?? 1)
                let msg = (body["message"] as? String) ?? "Failed to parse SQL / DBML schema."
                parent.onImportError(DiagramSyntaxError(line: line, message: msg))

            case "sqlDDLSelectionChanged":
                guard let body = message.body as? [String: Any] else { return }
                parent.onSelectionChanged(SQLDDLInspectorState.parse(from: body))

            case "sqlDDLNavigateToLine":
                guard let body = message.body as? [String: Any] else { return }
                let line = max(1, (body["line"] as? NSNumber)?.intValue ?? 1)
                let label = (body["label"] as? String) ?? "Table"
                parent.onNavigateToLine(line, label)

            case "sqlDDLOpenPlantUMLER":
                guard let body = message.body as? [String: Any],
                      let code = body["code"] as? String else { return }
                parent.onOpenPlantUMLER(code)

            case "zoomChanged":
                if let body = message.body as? [String: Any],
                   let value = (body["zoomPercent"] as? NSNumber)?.intValue {
                    lastZoom = value
                    parent.onZoomChangedFromViewport(value)
                } else if let value = (message.body as? NSNumber)?.intValue {
                    lastZoom = value
                    parent.onZoomChangedFromViewport(value)
                }

            default:
                break
            }
        }
    }
}
