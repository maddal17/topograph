import AppKit
import Foundation
import TopographCore
import UniformTypeIdentifiers

extension StudioViewModel {
    private struct ComparePayloadEnvelope: Codable {
        let format: String
        let strategy: String
        let baseLabel: String
        let targetLabel: String
        let baseSVG: String?
        let targetSVG: String?
        let mergedSVG: String?
        let baseXML: String?
        let targetXML: String?
        let diffReport: DiagramDiffReport
    }

    public var filteredCompareDiffItems: [DiagramDiffItem] {
        guard let report = compareReport else { return [] }
        return report.items.filter { item in
            switch item.kind {
            case .added: return compareShowAdded
            case .removed: return compareShowRemoved
            case .modified: return compareShowModified
            case .moved: return compareShowMoved
            }
        }
    }

    public var canCompareSavedOnDisk: Bool {
        hasActiveDocument && (currentFileURL != nil || (currentSavedBaseline != nil && isDirty))
    }

    public func openCompareFilePanel() {
        guard documentMode.supportsCompareMode else {
            showTransientStatus("Compare Mode is available for PlantUML, BPMN, SQL/DBML, OpenAPI, and JSON/YAML files")
            return
        }
        let panel = NSOpenPanel()
        panel.title = "Compare Against \(documentMode.displayName) File (Base)"
        panel.message = "Choose a \(documentMode.displayName) file to compare with your active document"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = compareAllowedTypes(for: documentMode)
        panel.directoryURL = currentFileURL?.deletingLastPathComponent() ?? workspaceFolderURL

        if panel.runModal() == .OK, let url = panel.url {
            startCompareWithFile(url)
        }
    }

    public func startCompareWithFile(_ url: URL) {
        guard documentMode.supportsCompareMode else {
            showTransientStatus("Compare Mode is available for PlantUML, BPMN, SQL/DBML, OpenAPI, and JSON/YAML files")
            return
        }
        let standardized = url.standardizedFileURL
        let canonical = WorkspaceScanner.canonicalPath(for: standardized)

        let baseContent: String
        if canonical == activeCanonicalFilePath {
            baseContent = sourceCode
        } else if let buf = unsavedBuffers[canonical] {
            baseContent = buf.content
        } else {
            do {
                baseContent = try String(contentsOf: standardized, encoding: .utf8)
            } catch {
                presentErrorAlert(title: "Could Not Open Compare File", message: error.localizedDescription)
                return
            }
        }

        let detected = BPMNSupport.detectMode(for: standardized, content: baseContent)
        let isCompatible = detected == documentMode
            || (documentMode == .jsonData && detected == .swagger)
            || (documentMode == .swagger && detected == .swagger)
        guard isCompatible else {
            presentErrorAlert(
                title: "Incompatible Document Format",
                message: "Cannot compare \(standardized.lastPathComponent) (\(detected.displayName)) with the active \(documentMode.displayName) document."
            )
            return
        }

        let suffix = unsavedBuffers[canonical] != nil ? " (Unsaved)" : ""
        enterCompareMode(
            baseDescriptor: CompareSideDescriptor(
                kind: .file,
                label: standardized.lastPathComponent + suffix,
                fileURL: standardized,
                canonicalPath: canonical
            ),
            targetDescriptor: activeSideDescriptor(),
            baseSource: baseContent,
            targetSource: sourceCode,
            baseFileURL: standardized,
            targetFileURL: currentFileURL
        )
    }

    public func startCompareWithSavedOnDisk() {
        guard documentMode.supportsCompareMode else {
            showTransientStatus("Compare Mode is available for PlantUML, BPMN, SQL/DBML, OpenAPI, and JSON/YAML files")
            return
        }
        let diskContent: String
        let label: String
        if let url = currentFileURL {
            do {
                diskContent = try String(contentsOf: url, encoding: .utf8)
                label = "\(url.lastPathComponent) (Saved)"
            } catch {
                guard let baseline = currentSavedBaseline else {
                    presentErrorAlert(title: "Could Not Read Saved File", message: error.localizedDescription)
                    return
                }
                diskContent = baseline
                label = "\(url.lastPathComponent) (Baseline)"
            }
        } else if let baseline = currentSavedBaseline {
            diskContent = baseline
            label = "Initial Baseline"
        } else {
            showTransientStatus("No saved version available to compare", isWarning: true)
            return
        }

        enterCompareMode(
            baseDescriptor: CompareSideDescriptor(
                kind: .savedOnDisk,
                label: label,
                fileURL: currentFileURL,
                canonicalPath: activeCanonicalFilePath
            ),
            targetDescriptor: activeSideDescriptor(),
            baseSource: diskContent,
            targetSource: sourceCode,
            baseFileURL: currentFileURL,
            targetFileURL: currentFileURL
        )
    }

    public func openCompareSnapshotSheet() {
        guard documentMode.supportsCompareMode else {
            showTransientStatus("Compare Mode is available for PlantUML, BPMN, SQL/DBML, OpenAPI, and JSON/YAML files")
            return
        }
        isCompareSnapshotSheetPresented = true
    }

    public func startCompareWithPastedSnapshot(source: String, label: String = "Pasted Snapshot") {
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Pasted Snapshot" : label.trimmingCharacters(in: .whitespacesAndNewlines)
        if !documentMode.isStructuredCompareMode {
            let detected = BPMNSupport.detectMode(for: nil, content: source)
            guard detected == documentMode else {
                presentErrorAlert(
                    title: "Incompatible Diagram Format",
                    message: "Pasted diagram looks like \(detected.displayName), which does not match the active \(documentMode.displayName) diagram."
                )
                return
            }
        }
        enterCompareMode(
            baseDescriptor: CompareSideDescriptor(kind: .pastedSnapshot, label: cleanLabel),
            targetDescriptor: activeSideDescriptor(),
            baseSource: source,
            targetSource: sourceCode,
            baseFileURL: currentFileURL,
            targetFileURL: currentFileURL
        )
    }

    public func captureSnapshotAndCompare() {
        guard documentMode.supportsCompareMode else {
            showTransientStatus("Compare Mode is available for PlantUML, BPMN, SQL/DBML, OpenAPI, and JSON/YAML files")
            return
        }
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        let stamp = fmt.string(from: Date())
        enterCompareMode(
            baseDescriptor: CompareSideDescriptor(kind: .capturedSnapshot, label: "Snapshot (\(stamp))"),
            targetDescriptor: activeSideDescriptor(),
            baseSource: sourceCode,
            targetSource: sourceCode,
            baseFileURL: currentFileURL,
            targetFileURL: currentFileURL
        )
        showTransientStatus("Captured current \(documentMode.displayName) as Base — edit to see live diff")
    }

    public func swapCompareSides() {
        guard isCompareModeActive else { return }
        let oldBaseDesc = compareBaseDescriptor
        let oldBaseSrc = compareBaseSource
        let oldBaseURL = compareBaseFileURL

        compareBaseDescriptor = compareTargetDescriptor
        compareBaseSource = compareTargetSource
        compareBaseFileURL = compareTargetFileURL

        compareTargetDescriptor = oldBaseDesc
        compareTargetSource = oldBaseSrc
        compareTargetFileURL = oldBaseURL

        recomputeCompare(debounceNs: 0)
        showTransientStatus("Swapped Base ↔ Target")
    }

    public func exitCompareMode() {
        guard isCompareModeActive else { return }
        compareTask?.cancel()
        compareTask = nil
        isCompareModeActive = false
        isCompareComputing = false
        isCompareBlinkingBase = false
        compareErrorMessage = nil
        compareReport = nil
        compareGeneratedMigrationSQL = nil
        comparePayloadJSON = ""
        compareLayoutDriftPx = 0
        selectedDiffItemID = nil
        focusDiffItemRequest = nil
        whiteboardCompareRasterizer.tearDown()

        if let saved = savedPaneVisibilityBeforeCompare {
            isTextVisible = saved.text
            isDiagramVisible = saved.diagram
            isInspectorVisible = saved.inspector
            savedPaneVisibilityBeforeCompare = nil
        }
    }

    public func selectDiffItem(_ id: String) {
        selectedDiffItemID = id
        focusDiffItemRequest = (id, UUID())
    }

    public func stepDiffItem(delta: Int) {
        let items = filteredCompareDiffItems
        guard !items.isEmpty else { return }
        let nextIndex: Int
        if let currentId = selectedDiffItemID, let idx = items.firstIndex(where: { $0.id == currentId }) {
            nextIndex = (idx + delta + items.count) % items.count
        } else {
            nextIndex = delta >= 0 ? 0 : (items.count - 1)
        }
        selectDiffItem(items[nextIndex].id)
    }

    public func jumpToDiffItemCode(_ item: DiagramDiffItem) {
        let targetLine = item.targetLine ?? item.baseLine
        guard let line = targetLine else { return }
        if !isTextVisible {
            isTextVisible = true
        }
        jumpToLineTrigger = (line, UUID())
    }

    public func handleCompareReady(strategy: String?, layoutDriftPx: Double) {
        compareLayoutDriftPx = layoutDriftPx
    }

    public func handleCompareError(_ message: String) {
        compareErrorMessage = message
    }

    public func syncActiveDocumentIntoCompareIfNeeded() {
        guard isCompareModeActive else { return }
        if compareTargetDescriptor?.kind == .activeDocument {
            compareTargetSource = sourceCode
            compareTargetDescriptor = activeSideDescriptor()
            compareTargetFileURL = currentFileURL
        }
        if compareBaseDescriptor?.kind == .activeDocument {
            compareBaseSource = sourceCode
            compareBaseDescriptor = activeSideDescriptor()
            compareBaseFileURL = currentFileURL
        }
        recomputeCompare(debounceNs: 260_000_000)
    }

    public func setComparePreferUnifiedPlantUML(_ prefer: Bool) {
        guard comparePreferUnifiedPlantUML != prefer else { return }
        comparePreferUnifiedPlantUML = prefer
        recomputeCompare(debounceNs: 0)
    }

    private static let emptyCompareBPMNXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <bpmn:definitions xmlns:bpmn="http://www.omg.org/spec/BPMN/20100524/MODEL"
                          xmlns:bpmndi="http://www.omg.org/spec/BPMN/20100524/DI"
                          id="Definitions_CompareEmpty"
                          targetNamespace="http://topograph.app/schema/bpmn">
          <bpmn:process id="Process_CompareEmpty" isExecutable="false" />
          <bpmndi:BPMNDiagram id="BPMNDiagram_CompareEmpty">
            <bpmndi:BPMNPlane id="BPMNPlane_CompareEmpty" bpmnElement="Process_CompareEmpty" />
          </bpmndi:BPMNDiagram>
        </bpmn:definitions>
        """

    private static let emptyComparePlantUMLSource = "@startuml\n@enduml"
    private static let emptyComparePlaceholderSVG = "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"16\" height=\"16\" viewBox=\"0 0 16 16\"></svg>"

    public func recomputeCompare(debounceNs: UInt64 = 0) {
        guard isCompareModeActive else { return }
        compareRevision &+= 1
        let rev = compareRevision
        let mode = compareDocumentMode
        let rawBaseSrc = compareBaseSource
        let rawTargetSrc = compareTargetSource
        let baseURL = compareBaseFileURL
        let targetURL = compareTargetFileURL
        let baseLabel = compareBaseDescriptor?.label ?? "Base"
        let targetLabel = compareTargetDescriptor?.label ?? "Target"
        let preferUnified = comparePreferUnifiedPlantUML
        let isDarkCanvas = (canvasBackdrop == .dark)

        compareTask?.cancel()
        isCompareComputing = true
        compareErrorMessage = nil

        compareTask = Task { [weak self] in
            if debounceNs > 0 {
                do {
                    try await Task.sleep(nanoseconds: debounceNs)
                } catch {
                    return
                }
            }
            guard let self, !Task.isCancelled else { return }

            if mode == .sqlDDL {
                let result = await Task.detached(priority: .userInitiated) {
                    SQLSchemaDiffEngine.diff(baseSource: rawBaseSrc, targetSource: rawTargetSrc)
                }.value
                guard !Task.isCancelled, rev == self.compareRevision else { return }
                self.compareGeneratedMigrationSQL = result.migrationSQL
                self.compareReport = result.report
                self.compareCanToggleUnifiedPlantUML = false
                self.isCompareComputing = false
                return
            }

            if mode == .swagger {
                let report = await Task.detached(priority: .userInitiated) {
                    OpenAPIDiffEngine.diff(baseSource: rawBaseSrc, targetSource: rawTargetSrc)
                }.value
                guard !Task.isCancelled, rev == self.compareRevision else { return }
                self.compareGeneratedMigrationSQL = nil
                self.compareReport = report
                self.compareCanToggleUnifiedPlantUML = false
                self.isCompareComputing = false
                return
            }

            if mode == .mermaid {
                let report = await Task.detached(priority: .userInitiated) {
                    MermaidDiffEngine.diff(baseSource: rawBaseSrc, targetSource: rawTargetSrc)
                }.value
                guard !Task.isCancelled, rev == self.compareRevision else { return }
                self.compareGeneratedMigrationSQL = nil
                self.compareReport = report
                self.compareCanToggleUnifiedPlantUML = false
                self.isCompareComputing = false
                return
            }

            if mode == .likeC4 {
                let report = await Task.detached(priority: .userInitiated) {
                    LikeC4DiffEngine.diff(baseSource: rawBaseSrc, targetSource: rawTargetSrc)
                }.value
                guard !Task.isCancelled, rev == self.compareRevision else { return }
                self.compareGeneratedMigrationSQL = nil
                self.compareReport = report
                self.compareCanToggleUnifiedPlantUML = false
                self.isCompareComputing = false
                return
            }

            if mode == .jsonData {
                let report = await Task.detached(priority: .userInitiated) {
                    StructuredDataDiffEngine.diff(baseSource: rawBaseSrc, targetSource: rawTargetSrc)
                }.value
                guard !Task.isCancelled, rev == self.compareRevision else { return }
                self.compareGeneratedMigrationSQL = nil
                self.compareReport = report
                self.compareCanToggleUnifiedPlantUML = false
                self.isCompareComputing = false
                return
            }

            if mode == .whiteboard {
                self.compareGeneratedMigrationSQL = nil
                let baseIsEmpty = rawBaseSrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let targetIsEmpty = rawTargetSrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                let baseSrc = baseIsEmpty ? WhiteboardSupport.blankWhiteboardXML : rawBaseSrc
                let targetSrc = targetIsEmpty ? WhiteboardSupport.blankWhiteboardXML : rawTargetSrc

                if !baseIsEmpty, let err = WhiteboardXMLValidator.validate(baseSrc) {
                    self.isCompareComputing = false
                    self.compareErrorMessage = "Base Whiteboard XML error (Line \(err.line)): \(err.message)"
                    return
                }
                if !targetIsEmpty, let err = WhiteboardXMLValidator.validate(targetSrc) {
                    self.isCompareComputing = false
                    self.compareErrorMessage = "Target Whiteboard XML error (Line \(err.line)): \(err.message)"
                    return
                }

                let report = await Task.detached(priority: .userInitiated) {
                    WhiteboardDiffEngine.diff(baseXML: baseSrc, targetXML: targetSrc)
                }.value

                guard !Task.isCancelled, rev == self.compareRevision else { return }

                do {
                    let baseSVG = baseIsEmpty
                        ? Self.emptyComparePlaceholderSVG
                        : try await self.whiteboardCompareRasterizer.renderSVG(xml: baseSrc)
                    guard !Task.isCancelled, rev == self.compareRevision else { return }
                    let targetSVG = targetIsEmpty
                        ? Self.emptyComparePlaceholderSVG
                        : try await self.whiteboardCompareRasterizer.renderSVG(xml: targetSrc)
                    guard !Task.isCancelled, rev == self.compareRevision else { return }

                    let envelope = ComparePayloadEnvelope(
                        format: "whiteboard",
                        strategy: report.strategy.rawValue,
                        baseLabel: baseLabel,
                        targetLabel: targetLabel,
                        baseSVG: baseSVG,
                        targetSVG: targetSVG,
                        mergedSVG: nil,
                        baseXML: baseSrc,
                        targetXML: targetSrc,
                        diffReport: report
                    )
                    self.publishCompareEnvelope(envelope, canToggleUnified: false)
                } catch is CancellationError {
                    return
                } catch {
                    guard rev == self.compareRevision else { return }
                    self.isCompareComputing = false
                    self.compareErrorMessage = "Failed to render Draw.io comparison: \(error.localizedDescription)"
                }
                return
            }

            if mode == .bpmn {
                self.compareGeneratedMigrationSQL = nil
                let baseSrc = rawBaseSrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? Self.emptyCompareBPMNXML
                    : rawBaseSrc
                let targetSrc = rawTargetSrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? Self.emptyCompareBPMNXML
                    : rawTargetSrc

                if let err = BPMNXMLValidator.validate(baseSrc) {
                    self.isCompareComputing = false
                    self.compareErrorMessage = "Base BPMN XML error (Line \(err.line)): \(err.message)"
                    return
                }
                if let err = BPMNXMLValidator.validate(targetSrc) {
                    self.isCompareComputing = false
                    self.compareErrorMessage = "Target BPMN XML error (Line \(err.line)): \(err.message)"
                    return
                }

                let report = await Task.detached(priority: .userInitiated) {
                    BPMNDiffEngine.diff(baseXML: baseSrc, targetXML: targetSrc)
                }.value

                guard !Task.isCancelled, rev == self.compareRevision else { return }
                let envelope = ComparePayloadEnvelope(
                    format: "bpmn",
                    strategy: report.strategy.rawValue,
                    baseLabel: baseLabel,
                    targetLabel: targetLabel,
                    baseSVG: nil,
                    targetSVG: nil,
                    mergedSVG: nil,
                    baseXML: baseSrc,
                    targetXML: targetSrc,
                    diffReport: report
                )
                self.publishCompareEnvelope(envelope, canToggleUnified: false)
                return
            }

            // PlantUML Hybrid Compare (supporting empty base or empty target for added/deleted files)
            self.compareGeneratedMigrationSQL = nil
            let baseIsEmpty = rawBaseSrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let targetIsEmpty = rawTargetSrc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let baseSrc = baseIsEmpty ? Self.emptyComparePlantUMLSource : rawBaseSrc
            let targetSrc = targetIsEmpty ? Self.emptyComparePlantUMLSource : rawTargetSrc

            let mergeResult = await Task.detached(priority: .userInitiated) {
                PlantUMLDiffEngine.analyzeAndMerge(
                    baseSource: baseSrc,
                    targetSource: targetSrc,
                    isDarkCanvas: isDarkCanvas
                )
            }.value

            guard !Task.isCancelled, rev == self.compareRevision else { return }

            do {
                let placeholderResult = RenderResult(
                    svgData: Data(Self.emptyComparePlaceholderSVG.utf8),
                    svgString: Self.emptyComparePlaceholderSVG,
                    diagramWidth: 16,
                    diagramHeight: 16,
                    diagramDescription: nil,
                    syntaxError: nil,
                    renderDurationMs: 0,
                    sourceLineOffset: 0
                )
                async let baseRenderTask: RenderResult = baseIsEmpty
                    ? placeholderResult
                    : self.renderService.renderSVG(source: baseSrc, documentURL: baseURL)
                async let targetRenderTask: RenderResult = targetIsEmpty
                    ? placeholderResult
                    : self.renderService.renderSVG(source: targetSrc, documentURL: targetURL)

                let baseRender = try await baseRenderTask
                let targetRender = try await targetRenderTask

                if let err = baseRender.syntaxError {
                    guard rev == self.compareRevision else { return }
                    self.isCompareComputing = false
                    self.compareErrorMessage = "Base PlantUML error (Line \(err.line)): \(err.message)"
                    return
                }
                if let err = targetRender.syntaxError {
                    guard rev == self.compareRevision else { return }
                    self.isCompareComputing = false
                    self.compareErrorMessage = "Target PlantUML error (Line \(err.line)): \(err.message)"
                    return
                }

                var finalReport = mergeResult.report
                var mergedSVG: String?
                var canToggleUnified = false

                if !baseIsEmpty && !targetIsEmpty && mergeResult.canUseUnifiedGraph, let mergedSrc = mergeResult.mergedSource {
                    canToggleUnified = true
                    if preferUnified {
                        let mergedRender = try await self.renderService.renderSVG(source: mergedSrc, documentURL: targetURL)
                        if mergedRender.syntaxError == nil && !mergedRender.svgString.isEmpty {
                            mergedSVG = mergedRender.svgString
                            finalReport = finalReport.withStrategy(.plantUmlUnifiedGraph)
                        } else {
                            canToggleUnified = false
                            finalReport = finalReport.withStrategy(
                                .plantUmlSvgOverlay,
                                appendingWarning: "Merged graph could not be rendered; using Aligned SVG Overlay."
                            )
                        }
                    } else {
                        finalReport = finalReport.withStrategy(.plantUmlSvgOverlay)
                    }
                } else {
                    finalReport = finalReport.withStrategy(
                        .plantUmlSvgOverlay,
                        appendingWarning: (baseIsEmpty || targetIsEmpty)
                            ? "One side is empty — showing Aligned SVG Overlay."
                            : mergeResult.fallbackReason
                    )
                }

                guard !Task.isCancelled, rev == self.compareRevision else { return }

                let envelope = ComparePayloadEnvelope(
                    format: "plantUML",
                    strategy: finalReport.strategy.rawValue,
                    baseLabel: baseLabel,
                    targetLabel: targetLabel,
                    baseSVG: baseRender.svgString,
                    targetSVG: targetRender.svgString,
                    mergedSVG: mergedSVG,
                    baseXML: nil,
                    targetXML: nil,
                    diffReport: finalReport
                )
                self.publishCompareEnvelope(envelope, canToggleUnified: canToggleUnified)
            } catch is CancellationError {
                return
            } catch {
                guard rev == self.compareRevision else { return }
                self.isCompareComputing = false
                self.compareErrorMessage = error.localizedDescription
            }
        }
    }

    func enterCompareMode(
        baseDescriptor: CompareSideDescriptor,
        targetDescriptor: CompareSideDescriptor,
        baseSource: String,
        targetSource: String,
        baseFileURL: URL?,
        targetFileURL: URL?,
        documentMode explicitMode: DiagramDocumentMode? = nil
    ) {
        if !isCompareModeActive {
            savedPaneVisibilityBeforeCompare = (isTextVisible, isDiagramVisible, isInspectorVisible)
            compareSessionNonce = UUID()
        }
        if isBPMNSimulationActive {
            isBPMNSimulationActive = false
            bpmnSimulationToggleNonce = UUID()
        }
        isDiagramVisible = true
        isInspectorVisible = true
        isCompareModeActive = true
        compareDocumentMode = explicitMode ?? documentMode
        compareLens = .diff
        compareBaseDescriptor = baseDescriptor
        compareTargetDescriptor = targetDescriptor
        compareBaseSource = baseSource
        compareTargetSource = targetSource
        compareBaseFileURL = baseFileURL
        compareTargetFileURL = targetFileURL
        selectedDiffItemID = nil
        compareLayoutDriftPx = 0
        recomputeCompare(debounceNs: 0)
    }

    private func publishCompareEnvelope(_ envelope: ComparePayloadEnvelope, canToggleUnified: Bool) {
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(envelope),
              let json = String(data: data, encoding: .utf8) else {
            isCompareComputing = false
            compareErrorMessage = "Failed to serialize compare payload."
            return
        }
        compareReport = envelope.diffReport
        compareCanToggleUnifiedPlantUML = canToggleUnified
        comparePayloadJSON = json
        comparePayloadRevision &+= 1
        isCompareComputing = false
    }

    func activeSideDescriptor() -> CompareSideDescriptor {
        let name = currentFileURL?.lastPathComponent ?? defaultUntitledFilename
        let label = isDirty ? "\(name) (Active • Unsaved)" : "\(name) (Active)"
        return CompareSideDescriptor(
            kind: .activeDocument,
            label: label,
            fileURL: currentFileURL,
            canonicalPath: activeCanonicalFilePath
        )
    }

    public func openCompareMigrationSQL() {
        guard let sql = compareGeneratedMigrationSQL,
              !sql.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showTransientStatus("No migration SQL generated for this compare session", isWarning: true)
            return
        }
        exitCompareMode()
        guard confirmDiscardUntitledIfDirty() else { return }
        sqlDDLSyntax = .sql
        sqlDDLDialect = .postgresql
        openGeneratedContent(
            sql,
            stem: "migration",
            preferredMode: .sqlDDL,
            status: "Opened generated ALTER TABLE migration SQL"
        )
        isTextVisible = true
    }

    private func compareAllowedTypes(for mode: DiagramDocumentMode) -> [UTType] {
        switch mode {
        case .bpmn:
            var types = Array(WorkspaceScanner.bpmnExtensions).compactMap { UTType(filenameExtension: $0) }
            types.append(contentsOf: [.xml, .plainText])
            return types
        case .plantUML:
            let exts = Array(WorkspaceScanner.plantUMLExtensions)
            var types = exts.compactMap { UTType(filenameExtension: $0) }
            types.append(.plainText)
            return types
        case .mermaid:
            var types = Array(MermaidSupport.extensions).compactMap { UTType(filenameExtension: $0) }
            types.append(.plainText)
            return types
        case .likeC4:
            var types = Array(LikeC4Support.extensions).compactMap { UTType(filenameExtension: $0) }
            types.append(.plainText)
            return types
        case .sqlDDL:
            var types = Array(SQLDDLSupport.extensions).compactMap { UTType(filenameExtension: $0) }
            types.append(.plainText)
            return types
        case .swagger:
            var types: [UTType] = [.json, .plainText]
            for ext in ["yaml", "yml"] {
                if let t = UTType(filenameExtension: ext) {
                    types.append(t)
                }
            }
            return types
        case .jsonData:
            var types = Array(JSONDataSupport.allExtensions).compactMap { UTType(filenameExtension: $0) }
            types.append(contentsOf: [.json, .plainText])
            return types
        case .whiteboard:
            var types = ["drawio", "topograph"].compactMap { UTType(filenameExtension: $0) }
            types.append(contentsOf: [.xml, .plainText])
            return types
        case .markdown:
            return [.plainText]
        }
    }
}
