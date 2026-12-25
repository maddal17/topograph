import AppKit
import TopographCore
import SwiftUI

struct CodeEditorView: NSViewRepresentable {
    let text: String
    let documentIdentity: String
    var documentMode: DiagramDocumentMode = .plantUML
    var jsonDataFlavor: StructuredDataFlavor = .json
    var isDark: Bool = true
    var errorLine: Int?
    var jumpToLineTrigger: (line: Int, nonce: UUID)?
    var livePGCatalog: PGDatabaseCatalog? = nil
    var insertTextTrigger: (text: String, nonce: UUID)? = nil
    var markdownFormatTrigger: (action: MarkdownFormatAction, nonce: UUID)? = nil
    var editorUtilityTrigger: (action: EditorTextUtilityAction, nonce: UUID)? = nil
    var onSelectionChanged: ((NSRange) -> Void)? = nil
    var onRunStatementShortcut: (() -> Void)? = nil
    var onRunScriptShortcut: (() -> Void)? = nil
    var onTextEdited: (String) -> Void
    var onCursorPositionChanged: ((Int, Int) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> EditorHostView {
        let palette = EditorThemePalette.palette(isDark: isDark)
        let host = EditorHostView(frame: NSRect(x: 0, y: 0, width: 520, height: 640), palette: palette)
        let textView = host.textView
        textView.delegate = context.coordinator
        textView.autocompleteDelegate = context.coordinator

        context.coordinator.hostView = host
        context.coordinator.textView = textView
        context.coordinator.gutterView = host.gutterView
        context.coordinator.lastDocumentIdentity = documentIdentity
        context.coordinator.lastDocumentMode = documentMode
        context.coordinator.lastIsDark = isDark

        textView.string = text
        context.coordinator.rebuildLineStartOffsets(for: text as NSString)
        context.coordinator.applyHighlighting(errorLine: errorLine)
        host.gutterView.errorLine = errorLine
        host.syncTextViewWidthAndGutter()
        context.coordinator.notifyCursorPosition()

        if let trigger = jumpToLineTrigger {
            context.coordinator.lastJumpNonce = trigger.nonce
            let targetLine = trigger.line
            let coordinator = context.coordinator
            DispatchQueue.main.async {
                coordinator.scrollToLine(targetLine)
            }
        }

        if let fmt = markdownFormatTrigger {
            context.coordinator.lastMarkdownFormatNonce = fmt.nonce
            let action = fmt.action
            let coordinator = context.coordinator
            DispatchQueue.main.async {
                coordinator.applyMarkdownFormat(action)
            }
        }

        if let util = editorUtilityTrigger {
            context.coordinator.lastEditorUtilityNonce = util.nonce
            let action = util.action
            let coordinator = context.coordinator
            DispatchQueue.main.async {
                coordinator.applyEditorUtility(action)
            }
        }

        if let ins = insertTextTrigger {
            context.coordinator.lastInsertNonce = ins.nonce
            let textToInsert = ins.text
            let coordinator = context.coordinator
            DispatchQueue.main.async {
                coordinator.insertTextAtCursor(textToInsert)
            }
        }

        return host
    }

    static func dismantleNSView(_ nsView: EditorHostView, coordinator: Coordinator) {
        coordinator.cancelPendingHighlight()
        coordinator.dismissAutocomplete()
    }

    func updateNSView(_ host: EditorHostView, context: Context) {
        context.coordinator.parent = self
        let textView = host.textView
        let gutter = host.gutterView

        let didSwitchDocument = context.coordinator.lastDocumentIdentity != documentIdentity
        let didSwitchMode = context.coordinator.lastDocumentMode != documentMode
        let didSwitchTheme = context.coordinator.lastIsDark != isDark

        if didSwitchTheme {
            context.coordinator.lastIsDark = isDark
            host.applyTheme(EditorThemePalette.palette(isDark: isDark))
        }

        if didSwitchDocument {
            context.coordinator.lastDocumentIdentity = documentIdentity
            context.coordinator.lastDocumentMode = documentMode
            context.coordinator.dismissAutocomplete()
            context.coordinator.isApplyingExternalUpdate = true
            textView.string = text
            // Reset undo stack per file switch so Cmd+Z never reverts into another file's buffer.
            textView.undoManager?.removeAllActions()
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.scrollRangeToVisible(NSRange(location: 0, length: 0))
            context.coordinator.isApplyingExternalUpdate = false
            context.coordinator.rebuildLineStartOffsets(for: textView.string as NSString)
            context.coordinator.applyHighlighting(errorLine: errorLine)
            host.syncTextViewWidthAndGutter()
            context.coordinator.notifyCursorPosition()
        } else if textView.string != text {
            context.coordinator.lastDocumentMode = documentMode
            context.coordinator.isApplyingExternalUpdate = true
            let selected = textView.selectedRanges
            let fullRange = NSRange(location: 0, length: (textView.string as NSString).length)
            if textView.shouldChangeText(in: fullRange, replacementString: text) {
                textView.textStorage?.replaceCharacters(in: fullRange, with: text)
                textView.didChangeText()
            } else {
                textView.string = text
            }
            let newLen = (textView.string as NSString).length
            let clamped = selected.compactMap { val -> NSValue? in
                let r = val.rangeValue
                let loc = min(r.location, newLen)
                let len = min(r.length, max(0, newLen - loc))
                return NSValue(range: NSRange(location: loc, length: len))
            }
            if !clamped.isEmpty {
                textView.setSelectedRanges(clamped, affinity: .downstream, stillSelecting: false)
            }
            context.coordinator.isApplyingExternalUpdate = false
            context.coordinator.rebuildLineStartOffsets(for: textView.string as NSString)
            context.coordinator.applyHighlighting(errorLine: errorLine)
            host.syncTextViewWidthAndGutter()
            context.coordinator.notifyCursorPosition()
        } else if context.coordinator.lastHighlightedErrorLine != errorLine || didSwitchMode || didSwitchTheme {
            context.coordinator.lastDocumentMode = documentMode
            context.coordinator.applyHighlighting(errorLine: errorLine)
        }

        if gutter.errorLine != errorLine {
            gutter.errorLine = errorLine
            gutter.needsDisplay = true
        }

        if let trigger = jumpToLineTrigger, trigger.nonce != context.coordinator.lastJumpNonce {
            context.coordinator.lastJumpNonce = trigger.nonce
            context.coordinator.scrollToLine(trigger.line)
        }

        if let ins = insertTextTrigger, ins.nonce != context.coordinator.lastInsertNonce {
            context.coordinator.lastInsertNonce = ins.nonce
            let textToInsert = ins.text
            let coordinator = context.coordinator
            DispatchQueue.main.async {
                coordinator.insertTextAtCursor(textToInsert)
            }
        }

        if let fmt = markdownFormatTrigger, fmt.nonce != context.coordinator.lastMarkdownFormatNonce {
            context.coordinator.lastMarkdownFormatNonce = fmt.nonce
            let action = fmt.action
            let coordinator = context.coordinator
            DispatchQueue.main.async {
                coordinator.applyMarkdownFormat(action)
            }
        }

        if let util = editorUtilityTrigger, util.nonce != context.coordinator.lastEditorUtilityNonce {
            context.coordinator.lastEditorUtilityNonce = util.nonce
            let action = util.action
            let coordinator = context.coordinator
            DispatchQueue.main.async {
                coordinator.applyEditorUtility(action)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, PlantUMLTextViewAutocompleteDelegate {
        var parent: CodeEditorView
        weak var hostView: EditorHostView?
        weak var textView: PlantUMLTextView?
        weak var gutterView: LineNumberGutterView?
        var isApplyingExternalUpdate = false
        var lastDocumentIdentity: String?
        var lastDocumentMode: DiagramDocumentMode = .plantUML
        var lastIsDark: Bool = true
        var lastHighlightedErrorLine: Int?
        var lastJumpNonce: UUID?
        var lastInsertNonce: UUID?
        var lastMarkdownFormatNonce: UUID?
        var lastEditorUtilityNonce: UUID?
        private var lastReportedCursor: (line: Int, col: Int) = (1, 1)
        private var lineStartOffsets: [Int] = [0]
        private var highlightDebounceWorkItem: DispatchWorkItem?
        private var cachedLineOffsetsLength: Int = -1

        private lazy var autocompletePanel = AutocompletePopupController { [weak self] item in
            self?.acceptCompletion(item)
        }
        private var currentReplacementRange = NSRange(location: 0, length: 0)
        private var dismissedForOffset: Int?

        init(parent: CodeEditorView) {
            self.parent = parent
        }

        func cancelPendingHighlight() {
            highlightDebounceWorkItem?.cancel()
            highlightDebounceWorkItem = nil
        }

        func rebuildLineStartOffsets(for nsText: NSString) {
            let len = nsText.length
            var offsets: [Int] = [0]
            offsets.reserveCapacity(max(16, len / 32))
            var i = 0
            while i < len {
                let ch = nsText.character(at: i)
                if ch == 10 { // \n
                    offsets.append(i + 1)
                    i += 1
                } else if ch == 13 { // \r or \r\n
                    if i + 1 < len && nsText.character(at: i + 1) == 10 {
                        offsets.append(i + 2)
                        i += 2
                    } else {
                        offsets.append(i + 1)
                        i += 1
                    }
                } else {
                    i += 1
                }
            }
            lineStartOffsets = offsets
            cachedLineOffsetsLength = len
        }

        private func binarySearchLineIndex(for offset: Int) -> Int {
            var low = 0
            var high = lineStartOffsets.count - 1
            var result = 0
            while low <= high {
                let mid = (low + high) >> 1
                if lineStartOffsets[mid] <= offset {
                    result = mid
                    low = mid + 1
                } else {
                    high = mid - 1
                }
            }
            return result
        }

        func dismissAutocomplete() {
            autocompletePanel.hide()
        }

        func dismissAutocompletePopup() {
            dismissAutocomplete()
        }

        func handleRunStatementShortcut() -> Bool {
            guard parent.documentMode == .sqlDDL, let handler = parent.onRunStatementShortcut else { return false }
            handler()
            return true
        }

        func handleRunScriptShortcut() -> Bool {
            guard parent.documentMode == .sqlDDL, let handler = parent.onRunScriptShortcut else { return false }
            handler()
            return true
        }

        func activeDocumentMode() -> DiagramDocumentMode {
            parent.documentMode
        }

        func applyEditorUtility(_ action: EditorTextUtilityAction) {
            guard let textView else { return }
            let result: EditorTextEditResult?
            switch action {
            case .indent:
                result = EditorTextUtilities.indentSelection(in: textView.string, selectedRange: textView.selectedRange())
            case .dedent:
                result = EditorTextUtilities.dedentSelection(in: textView.string, selectedRange: textView.selectedRange())
            case .toggleComment:
                result = EditorTextUtilities.toggleLineComment(
                    in: textView.string,
                    selectedRange: textView.selectedRange(),
                    mode: parent.documentMode,
                    jsonFlavor: parent.jsonDataFlavor
                )
            case .duplicateLine:
                result = EditorTextUtilities.duplicateLineOrSelection(in: textView.string, selectedRange: textView.selectedRange())
            case .moveLineUp:
                result = EditorTextUtilities.moveLines(in: textView.string, selectedRange: textView.selectedRange(), direction: .up)
            case .moveLineDown:
                result = EditorTextUtilities.moveLines(in: textView.string, selectedRange: textView.selectedRange(), direction: .down)
            }
            guard let result else { return }
            if textView.shouldChangeText(in: result.replacementRange, replacementString: result.replacementText) {
                textView.textStorage?.replaceCharacters(in: result.replacementRange, with: result.replacementText)
                textView.didChangeText()
                textView.setSelectedRange(result.newSelectedRange)
                textView.scrollRangeToVisible(result.newSelectedRange)
            }
            textView.window?.makeFirstResponder(textView)
        }

        func insertTextAtCursor(_ text: String) {
            guard let textView else { return }
            let range = textView.selectedRange()
            if textView.shouldChangeText(in: range, replacementString: text) {
                textView.textStorage?.replaceCharacters(in: range, with: text)
                textView.didChangeText()
                let newLoc = range.location + (text as NSString).length
                textView.setSelectedRange(NSRange(location: newLoc, length: 0))
            }
            textView.window?.makeFirstResponder(textView)
        }

        func applyMarkdownFormat(_ action: MarkdownFormatAction) {
            guard let textView else { return }
            let result = MarkdownFormatter.computeEdit(
                for: action,
                in: textView.string,
                selectedRange: textView.selectedRange()
            )
            if textView.shouldChangeText(in: result.replacementRange, replacementString: result.replacementText) {
                textView.textStorage?.replaceCharacters(in: result.replacementRange, with: result.replacementText)
                textView.didChangeText()
                textView.setSelectedRange(result.newSelectedRange)
                textView.scrollRangeToVisible(result.newSelectedRange)
            }
            textView.window?.makeFirstResponder(textView)
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingExternalUpdate, let textView else { return }
            let updated = textView.string
            let ns = updated as NSString
            rebuildLineStartOffsets(for: ns)
            if ns.length > 8_192 {
                cancelPendingHighlight()
                let errLine = parent.errorLine
                let work = DispatchWorkItem { [weak self] in
                    self?.applyHighlighting(errorLine: errLine)
                }
                highlightDebounceWorkItem = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: work)
            } else {
                cancelPendingHighlight()
                applyHighlighting(errorLine: parent.errorLine)
            }
            gutterView?.needsDisplay = true
            parent.onTextEdited(updated)
            dismissedForOffset = nil
            refreshAutocomplete(forceTrigger: false)
            notifyCursorPosition()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            gutterView?.needsDisplay = true
            if let tv = textView {
                let sel = tv.selectedRange()
                let selCB = parent.onSelectionChanged
                DispatchQueue.main.async {
                    selCB?(sel)
                }
            }
            if autocompletePanel.isVisible {
                refreshAutocomplete(forceTrigger: false)
            }
            notifyCursorPosition()
        }

        func notifyCursorPosition() {
            guard let textView else { return }
            let nsText = textView.string as NSString
            if cachedLineOffsetsLength != nsText.length || lineStartOffsets.isEmpty {
                rebuildLineStartOffsets(for: nsText)
            }
            let offset = min(max(0, textView.selectedRange().location), nsText.length)
            let zeroBasedLine = binarySearchLineIndex(for: offset)
            let line = zeroBasedLine + 1
            let lineStart = lineStartOffsets[zeroBasedLine]
            let col = (offset - lineStart) + 1
            gutterView?.activeLine = line
            if lastReportedCursor.line != line || lastReportedCursor.col != col {
                lastReportedCursor = (line, col)
                let cb = parent.onCursorPositionChanged
                DispatchQueue.main.async {
                    cb?(line, col)
                }
            }
        }

        func triggerAutocompleteManually() {
            dismissedForOffset = nil
            refreshAutocomplete(forceTrigger: true)
        }

        func handleAutocompleteNavigation(_ action: AutocompleteKeyAction) -> Bool {
            guard autocompletePanel.isVisible else { return false }
            switch action {
            case .moveDown:
                autocompletePanel.moveSelection(delta: 1)
                return true
            case .moveUp:
                autocompletePanel.moveSelection(delta: -1)
                return true
            case .accept:
                if let selected = autocompletePanel.selectedItem {
                    acceptCompletion(selected)
                    return true
                }
                return false
            case .dismiss:
                dismissedForOffset = textView?.selectedRange().location
                autocompletePanel.hide()
                return true
            }
        }

        private func refreshAutocomplete(forceTrigger: Bool) {
            guard parent.documentMode == .plantUML || parent.documentMode == .sqlDDL else {
                autocompletePanel.hide()
                return
            }
            guard let textView else { return }
            let caret = textView.selectedRange()
            guard caret.length == 0 else {
                autocompletePanel.hide()
                return
            }
            if !forceTrigger, dismissedForOffset == caret.location {
                return
            }

            let result: (replacementRange: NSRange, items: [CompletionItem])
            if parent.documentMode == .sqlDDL {
                result = SQLDDLAutocompleteEngine.complete(
                    in: textView.string,
                    cursorUTF16Offset: caret.location,
                    forceTrigger: forceTrigger,
                    liveCatalog: parent.livePGCatalog
                )
            } else {
                result = PlantUMLAutocompleteEngine.complete(
                    in: textView.string,
                    cursorUTF16Offset: caret.location,
                    forceTrigger: forceTrigger
                )
            }
            guard !result.items.isEmpty else {
                autocompletePanel.hide()
                return
            }

            currentReplacementRange = result.replacementRange
            let screenRect = caretScreenRect(in: textView, at: result.replacementRange.location)
            autocompletePanel.show(items: result.items, anchoredAtScreenRect: screenRect, parentWindow: textView.window)
        }

        private func acceptCompletion(_ item: CompletionItem) {
            guard let textView else { return }
            let currentLen = (textView.string as NSString).length
            let loc = min(currentReplacementRange.location, currentLen)
            let len = min(currentReplacementRange.length, max(0, currentLen - loc))
            let safeRange = NSRange(location: loc, length: len)

            autocompletePanel.hide()

            if textView.shouldChangeText(in: safeRange, replacementString: item.insertText) {
                textView.textStorage?.replaceCharacters(in: safeRange, with: item.insertText)
                textView.didChangeText()
                let newCaret = loc + (item.insertText as NSString).length
                textView.setSelectedRange(NSRange(location: newCaret, length: 0))
            }
        }

        private func caretScreenRect(in textView: NSTextView, at offset: Int) -> NSRect {
            let safeLoc = min(offset, (textView.string as NSString).length)
            var actual = NSRange()
            let rect = textView.firstRect(forCharacterRange: NSRange(location: safeLoc, length: 0), actualRange: &actual)
            if rect != .zero {
                return rect
            }
            if let window = textView.window {
                let winPt = textView.convert(NSPoint(x: 20, y: 20), to: nil)
                let screenPt = window.convertPoint(toScreen: winPt)
                return NSRect(origin: screenPt, size: NSSize(width: 2, height: 16))
            }
            return .zero
        }

        func scrollToLine(_ oneBasedLine: Int) {
            guard let textView else { return }
            let nsText = textView.string as NSString
            guard nsText.length > 0 else { return }
            if cachedLineOffsetsLength != nsText.length || lineStartOffsets.isEmpty {
                rebuildLineStartOffsets(for: nsText)
            }

            let clampedIdx = min(max(0, oneBasedLine - 1), max(0, lineStartOffsets.count - 1))
            let offset = lineStartOffsets[clampedIdx]
            let safeLoc = min(offset, max(0, nsText.length - 1))
            let fullLineRange = nsText.lineRange(for: NSRange(location: safeLoc, length: 0))
            var contentRange = NSRange(location: fullLineRange.location, length: 0)
            var end = NSMaxRange(fullLineRange)
            while end > fullLineRange.location {
                let ch = nsText.character(at: end - 1)
                if ch == 10 || ch == 13 {
                    end -= 1
                } else {
                    break
                }
            }
            contentRange = NSRange(location: fullLineRange.location, length: max(0, end - fullLineRange.location))

            textView.scrollRangeToVisible(fullLineRange)
            textView.setSelectedRange(contentRange)
            textView.window?.makeFirstResponder(textView)
            if contentRange.length > 0 {
                textView.showFindIndicator(for: contentRange)
            }
        }

        func applyHighlighting(errorLine: Int?) {
            lastHighlightedErrorLine = errorLine
            guard let textView, let storage = textView.textStorage else { return }
            let palette = EditorThemePalette.palette(isDark: parent.isDark)
            let text = textView.string
            let fullRange = NSRange(location: 0, length: (text as NSString).length)

            let savedSelection = textView.selectedRanges
            storage.beginEditing()
            storage.setAttributes([
                .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular),
                .foregroundColor: palette.foreground
            ], range: fullRange)

            let tokens: [HighlightToken]
            if fullRange.length > 250_000 {
                tokens = []
            } else {
                switch parent.documentMode {
                case .bpmn, .whiteboard:
                    tokens = XMLSyntaxHighlighter.tokenize(text)
                case .mermaid:
                    tokens = MermaidSyntaxHighlighter.tokenize(text)
                case .likeC4:
                    tokens = LikeC4SyntaxHighlighter.tokenize(text)
                case .sqlDDL:
                    tokens = SQLDDLSyntaxHighlighter.tokenize(text)
                case .plantUML:
                    tokens = PlantUMLSyntaxHighlighter.tokenize(text)
                case .markdown:
                    tokens = MarkdownSyntaxHighlighter.tokenize(text)
                case .swagger:
                    tokens = JSONSyntaxHighlighter.tokenize(text)
                case .jsonData:
                    tokens = StructuredDataSyntaxHighlighter.tokenize(text, flavor: parent.jsonDataFlavor)
                }
            }
            for token in tokens {
                guard NSMaxRange(token.range) <= fullRange.length else { continue }
                storage.addAttributes(attributes(for: token.kind, palette: palette), range: token.range)
            }

            if let errorLine, errorLine >= 1 {
                let nsText = text as NSString
                var currentLine = 1
                var pos = 0
                while pos < nsText.length {
                    let lr = nsText.lineRange(for: NSRange(location: pos, length: 0))
                    if currentLine == errorLine {
                        storage.addAttribute(.backgroundColor, value: NSColor.systemRed.withAlphaComponent(0.22), range: lr)
                        break
                    }
                    pos = NSMaxRange(lr)
                    currentLine += 1
                }
            }

            storage.endEditing()
            textView.selectedRanges = savedSelection
            if let layoutManager = textView.layoutManager, let container = textView.textContainer {
                layoutManager.ensureLayout(for: container)
            }
            hostView?.syncTextViewWidthAndGutter()
            textView.setNeedsDisplay(textView.bounds)
            textView.needsDisplay = true
            gutterView?.needsDisplay = true
        }

        private func attributes(for kind: PlantUMLTokenKind, palette: EditorThemePalette) -> [NSAttributedString.Key: Any] {
            switch kind {
            case .directive:
                return [
                    .foregroundColor: palette.directive,
                    .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)
                ]
            case .preprocessor:
                return [
                    .foregroundColor: palette.preprocessor,
                    .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)
                ]
            case .typeKeyword:
                return [
                    .foregroundColor: palette.typeKeyword,
                    .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .medium)
                ]
            case .keyword:
                return [
                    .foregroundColor: palette.keyword,
                    .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .medium)
                ]
            case .skinparam:
                return [
                    .foregroundColor: palette.skinparam,
                    .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)
                ]
            case .arrow:
                return [
                    .foregroundColor: palette.arrow,
                    .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .bold)
                ]
            case .string:
                return [.foregroundColor: palette.string]
            case .comment:
                return [.foregroundColor: palette.comment]
            case .colorHex:
                return [
                    .foregroundColor: palette.colorHex,
                    .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .medium)
                ]
            }
        }
    }
}

// MARK: - Explicit-Geometry Host View (Gutter + ScrollView + NSTextView)

@MainActor
final class EditorHostView: NSView {
    static let gutterWidth: CGFloat = 44

    let gutterView: LineNumberGutterView
    let scrollView: NSScrollView
    let textView: PlantUMLTextView
    private var didAutoFocusOnce = false

    override var isFlipped: Bool { true }

    init(frame frameRect: NSRect, palette: EditorThemePalette) {
        let initialWidth = max(320, frameRect.width)
        let initialHeight = max(240, frameRect.height)
        let scrollWidth = max(160, initialWidth - Self.gutterWidth)

        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)

        let textContainer = NSTextContainer(containerSize: NSSize(width: scrollWidth - 16, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        textContainer.heightTracksTextView = false
        layoutManager.addTextContainer(textContainer)

        let tv = PlantUMLTextView(frame: NSRect(x: 0, y: 0, width: scrollWidth, height: initialHeight), textContainer: textContainer)
        tv.palette = palette
        tv.isEditable = true
        tv.isSelectable = true
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.minSize = NSSize(width: 100, height: 100)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainerInset = NSSize(width: 8, height: 12)
        tv.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        tv.textColor = palette.foreground
        tv.backgroundColor = palette.background
        tv.drawsBackground = true
        tv.insertionPointColor = palette.caret
        tv.selectedTextAttributes = [
            .backgroundColor: palette.selectionBackground
        ]

        // Disable prose smart-substitutions so PlantUML quotes and `--` arrows stay raw.
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.isGrammarCheckingEnabled = false
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        self.textView = tv

        let sv = NSScrollView(frame: NSRect(x: Self.gutterWidth, y: 0, width: scrollWidth, height: initialHeight))
        sv.hasVerticalScroller = true
        sv.hasHorizontalScroller = false
        sv.autohidesScrollers = true
        sv.borderType = .noBorder
        sv.findBarPosition = .aboveContent
        sv.drawsBackground = true
        sv.backgroundColor = palette.background
        sv.documentView = tv
        sv.contentView.postsBoundsChangedNotifications = true
        sv.contentView.postsFrameChangedNotifications = true
        self.scrollView = sv

        self.gutterView = LineNumberGutterView(textView: tv, scrollView: sv, palette: palette)

        super.init(frame: frameRect)

        wantsLayer = true
        layer?.backgroundColor = palette.background.cgColor

        addSubview(gutterView)
        addSubview(sv)

        let nc = NotificationCenter.default
        nc.addObserver(
            self,
            selector: #selector(handleClipViewNotification(_:)),
            name: NSView.boundsDidChangeNotification,
            object: sv.contentView
        )
        nc.addObserver(
            self,
            selector: #selector(handleClipViewNotification(_:)),
            name: NSView.frameDidChangeNotification,
            object: sv.contentView
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func handleClipViewNotification(_ notification: Notification) {
        if notification.name == NSView.boundsDidChangeNotification {
            textView.autocompleteDelegate?.dismissAutocompletePopup()
        }
        syncTextViewWidthAndGutter()
    }

    override func layout() {
        super.layout()
        let h = max(100, bounds.height)
        let w = max(180, bounds.width)
        gutterView.frame = NSRect(x: 0, y: 0, width: Self.gutterWidth, height: h)
        scrollView.frame = NSRect(x: Self.gutterWidth, y: 0, width: max(100, w - Self.gutterWidth), height: h)
        syncTextViewWidthAndGutter()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window, !didAutoFocusOnce else { return }
        didAutoFocusOnce = true
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window else { return }
            if !(window.firstResponder is NSTextView) {
                window.makeFirstResponder(self.textView)
            }
            self.syncTextViewWidthAndGutter()
        }
    }

    func applyTheme(_ palette: EditorThemePalette) {
        layer?.backgroundColor = palette.background.cgColor
        scrollView.backgroundColor = palette.background
        textView.palette = palette
        textView.backgroundColor = palette.background
        textView.textColor = palette.foreground
        textView.insertionPointColor = palette.caret
        textView.selectedTextAttributes = [
            .backgroundColor: palette.selectionBackground
        ]
        gutterView.palette = palette
        textView.setNeedsDisplay(textView.visibleRect)
        textView.needsDisplay = true
        gutterView.needsDisplay = true
    }

    func syncTextViewWidthAndGutter() {
        let contentSize = scrollView.contentSize
        let targetWidth = max(100, contentSize.width)
        let minHeight = max(100, contentSize.height)

        let containerWidth = max(60, targetWidth - textView.textContainerInset.width * 2)
        if let container = textView.textContainer, abs(container.containerSize.width - containerWidth) > 0.5 {
            container.containerSize = NSSize(width: containerWidth, height: CGFloat.greatestFiniteMagnitude)
        }

        var usedHeight = minHeight
        if let layoutManager = textView.layoutManager, let container = textView.textContainer {
            layoutManager.ensureLayout(for: container)
            let usedRect = layoutManager.usedRect(for: container)
            let extraRect = layoutManager.extraLineFragmentRect
            let contentBottom = max(usedRect.maxY, extraRect.maxY)
            usedHeight = ceil(contentBottom + textView.textContainerInset.height * 2)
        }

        let targetHeight = max(minHeight, usedHeight)
        if abs(textView.frame.width - targetWidth) > 0.5 || abs(textView.frame.height - targetHeight) > 0.5 {
            textView.frame = NSRect(
                x: 0,
                y: 0,
                width: targetWidth,
                height: targetHeight
            )
        }

        textView.setNeedsDisplay(textView.visibleRect)
        gutterView.needsDisplay = true
    }
}

// MARK: - Custom NSTextView with Autocomplete & Smart Indentation

enum AutocompleteKeyAction {
    case moveUp
    case moveDown
    case accept
    case dismiss
}

@MainActor
protocol PlantUMLTextViewAutocompleteDelegate: AnyObject {
    func triggerAutocompleteManually()
    func handleAutocompleteNavigation(_ action: AutocompleteKeyAction) -> Bool
    func dismissAutocompletePopup()
    func handleRunStatementShortcut() -> Bool
    func handleRunScriptShortcut() -> Bool
    func activeDocumentMode() -> DiagramDocumentMode
    func applyEditorUtility(_ action: EditorTextUtilityAction)
}

final class PlantUMLTextView: NSTextView {
    weak var autocompleteDelegate: PlantUMLTextViewAutocompleteDelegate?
    var palette: EditorThemePalette = EditorThemePalette.palette(isDark: true)

    override func draw(_ dirtyRect: NSRect) {
        palette.background.setFill()
        dirtyRect.fill()
        super.draw(dirtyRect)
    }

    override func didChangeText() {
        super.didChangeText()
        setNeedsDisplay(bounds)
    }

    override func resignFirstResponder() -> Bool {
        autocompleteDelegate?.dismissAutocompletePopup()
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            autocompleteDelegate?.dismissAutocompletePopup()
        }
    }

    override func keyDown(with event: NSEvent) {
        // Control+Space manually opens autocomplete
        if event.modifierFlags.contains(.control) && event.charactersIgnoringModifiers == " " {
            autocompleteDelegate?.triggerAutocompleteManually()
            return
        }
        // Cmd+Return runs current SQL statement; Shift+Cmd+Return runs full script
        if event.modifierFlags.contains(.command) && (event.keyCode == 36 || event.keyCode == 76) {
            if event.modifierFlags.contains(.shift) {
                if autocompleteDelegate?.handleRunScriptShortcut() == true { return }
            } else {
                if autocompleteDelegate?.handleRunStatementShortcut() == true { return }
            }
        }
        // Option+Up / Option+Down move active line(s) up or down
        if event.modifierFlags.contains(.option) && !event.modifierFlags.contains(.command) {
            if event.keyCode == 126 { // Up arrow
                autocompleteDelegate?.applyEditorUtility(.moveLineUp)
                return
            }
            if event.keyCode == 125 { // Down arrow
                autocompleteDelegate?.applyEditorUtility(.moveLineDown)
                return
            }
        }
        super.keyDown(with: event)
    }

    override func moveDown(_ sender: Any?) {
        if autocompleteDelegate?.handleAutocompleteNavigation(.moveDown) == true { return }
        super.moveDown(sender)
    }

    override func moveUp(_ sender: Any?) {
        if autocompleteDelegate?.handleAutocompleteNavigation(.moveUp) == true { return }
        super.moveUp(sender)
    }

    override func insertTab(_ sender: Any?) {
        if autocompleteDelegate?.handleAutocompleteNavigation(.accept) == true { return }
        let sel = selectedRange()
        if sel.length > 0 && (string as NSString).substring(with: sel).contains("\n") {
            autocompleteDelegate?.applyEditorUtility(.indent)
            return
        }
        insertText("  ", replacementRange: sel)
    }

    override func insertBacktab(_ sender: Any?) {
        autocompleteDelegate?.applyEditorUtility(.dedent)
    }

    override func insertNewline(_ sender: Any?) {
        if autocompleteDelegate?.handleAutocompleteNavigation(.accept) == true { return }

        if autocompleteDelegate?.activeDocumentMode() == .markdown,
           let smart = EditorTextUtilities.markdownSmartNewline(in: string, selectedRange: selectedRange()) {
            if shouldChangeText(in: smart.replacementRange, replacementString: smart.replacementText) {
                textStorage?.replaceCharacters(in: smart.replacementRange, with: smart.replacementText)
                didChangeText()
                setSelectedRange(smart.newSelectedRange)
                scrollRangeToVisible(smart.newSelectedRange)
            }
            return
        }

        // Preserve leading indentation of the current line
        let nsText = string as NSString
        let sel = selectedRange()
        let lineRange = nsText.lineRange(for: NSRange(location: min(sel.location, nsText.length), length: 0))
        let line = nsText.substring(with: lineRange)
        var indent = ""
        for ch in line {
            if ch == " " || ch == "\t" {
                indent.append(ch)
            } else {
                break
            }
        }
        super.insertNewline(sender)
        if !indent.isEmpty {
            insertText(indent, replacementRange: selectedRange())
        }
    }

    override func cancelOperation(_ sender: Any?) {
        if autocompleteDelegate?.handleAutocompleteNavigation(.dismiss) == true { return }
        super.cancelOperation(sender)
    }
}

// MARK: - Line Number Gutter (Flipped NSView Synced to ClipView Scroll)

@MainActor
final class LineNumberGutterView: NSView {
    private weak var textView: NSTextView?
    private weak var scrollView: NSScrollView?
    var palette: EditorThemePalette
    var errorLine: Int?
    var activeLine: Int = 1

    override var isFlipped: Bool { true }

    init(textView: NSTextView, scrollView: NSScrollView, palette: EditorThemePalette) {
        self.textView = textView
        self.scrollView = scrollView
        self.palette = palette
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        palette.gutterBackground.setFill()
        bounds.fill()

        palette.gutterHairline.setFill()
        NSRect(x: bounds.width - 1, y: 0, width: 1, height: bounds.height).fill()

        guard let textView,
              let scrollView,
              let layoutManager = textView.layoutManager,
              let container = textView.textContainer else { return }

        layoutManager.ensureLayout(for: container)

        // Clip and map line positions relative to contentView so toggling the Find Bar shifts numbers in lockstep.
        let clipRect = convert(scrollView.contentView.bounds, from: scrollView.contentView)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSRect(x: 0, y: clipRect.minY, width: bounds.width - 1, height: clipRect.height).clip()

        let visibleRect = scrollView.contentView.bounds
        let containerRect = visibleRect.offsetBy(
            dx: -textView.textContainerInset.width,
            dy: -textView.textContainerInset.height
        )
        let glyphRange = layoutManager.glyphRange(forBoundingRect: containerRect, in: container)
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)

        let nsText = textView.string as NSString
        var lineNumber = 1
        var scanIdx = 0
        while scanIdx < charRange.location && scanIdx < nsText.length {
            let lr = nsText.lineRange(for: NSRange(location: scanIdx, length: 0))
            scanIdx = NSMaxRange(lr)
            lineNumber += 1
        }

        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        let normalAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: palette.gutterText
        ]
        let activeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
            .foregroundColor: palette.activeGutterText
        ]
        let errorAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .bold),
            .foregroundColor: NSColor.systemRed
        ]

        if nsText.length == 0 {
            let y = convert(NSPoint(x: 0, y: textView.textContainerInset.height), from: textView).y
            ("1" as NSString).draw(at: NSPoint(x: bounds.width - 16, y: y), withAttributes: normalAttrs)
            return
        }

        let totalGlyphs = layoutManager.numberOfGlyphs
        var index = charRange.location
        let endIndex = max(charRange.location, NSMaxRange(charRange))

        while index <= endIndex && index <= nsText.length {
            let safeIndex = min(index, max(0, nsText.length - 1))
            let lineRange = nsText.lineRange(for: NSRange(location: safeIndex, length: 0))

            let y: CGFloat
            let lineHeight: CGFloat
            if totalGlyphs > 0 {
                let glyphIdx = min(
                    layoutManager.glyphRange(forCharacterRange: NSRange(location: lineRange.location, length: 0), actualCharacterRange: nil).location,
                    totalGlyphs - 1
                )
                let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIdx, effectiveRange: nil)
                y = convert(NSPoint(x: 0, y: lineRect.minY + textView.textContainerInset.height), from: textView).y
                lineHeight = lineRect.height
            } else {
                y = convert(NSPoint(x: 0, y: textView.textContainerInset.height), from: textView).y
                lineHeight = 16
            }

            if errorLine == lineNumber {
                NSColor.systemRed.withAlphaComponent(0.22).setFill()
                NSRect(x: 0, y: y, width: bounds.width - 1, height: lineHeight).fill()
            }

            let label = "\(lineNumber)" as NSString
            let attrs = (errorLine == lineNumber) ? errorAttrs : (activeLine == lineNumber ? activeAttrs : normalAttrs)
            let size = label.size(withAttributes: attrs)
            label.draw(
                at: NSPoint(x: bounds.width - size.width - 10, y: y + (lineHeight - size.height) * 0.5),
                withAttributes: attrs
            )

            lineNumber += 1
            let nextIndex = NSMaxRange(lineRange)
            if nextIndex <= index { break }
            index = nextIndex
            if index == nsText.length { break }
        }

        if nsText.length > 0 && nsText.character(at: nsText.length - 1) == 10 {
            let extraRect = layoutManager.extraLineFragmentRect
            if extraRect.height > 0 {
                let y = extraRect.minY + textView.textContainerInset.height - visibleRect.origin.y
                if errorLine == lineNumber {
                    NSColor.systemRed.withAlphaComponent(0.22).setFill()
                    NSRect(x: 0, y: y, width: bounds.width - 1, height: extraRect.height).fill()
                }
                let label = "\(lineNumber)" as NSString
                let attrs = (errorLine == lineNumber) ? errorAttrs : (activeLine == lineNumber ? activeAttrs : normalAttrs)
                let size = label.size(withAttributes: attrs)
                label.draw(
                    at: NSPoint(x: bounds.width - size.width - 10, y: y + (extraRect.height - size.height) * 0.5),
                    withAttributes: attrs
                )
            }
        }
    }
}

// MARK: - Non-Activating Autocomplete Popup

@MainActor
final class AutocompletePopupController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private let panel: NSPanel
    private let tableView: NSTableView
    private var items: [CompletionItem] = []
    private let onSelect: (CompletionItem) -> Void

    var isVisible: Bool { panel.isVisible }

    var selectedItem: CompletionItem? {
        let row = tableView.selectedRow
        guard row >= 0 && row < items.count else { return nil }
        return items[row]
    }

    init(onSelect: @escaping (CompletionItem) -> Void) {
        self.onSelect = onSelect
        self.panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 390, height: 210),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.tableView = NSTableView()
        super.init()

        panel.level = .floating
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = true

        let visualEffect = NSVisualEffectView()
        visualEffect.material = .popover
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 8
        visualEffect.layer?.borderWidth = 1
        visualEffect.layer?.borderColor = NSColor.separatorColor.cgColor

        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("completion"))
        col.width = 374
        tableView.addTableColumn(col)
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.headerView = nil
        tableView.rowHeight = 26
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .regular
        tableView.dataSource = self
        tableView.delegate = self
        tableView.doubleAction = #selector(handleDoubleClick)
        tableView.target = self

        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false

        visualEffect.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor, constant: 4),
            scroll.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor, constant: -4),
            scroll.topAnchor.constraint(equalTo: visualEffect.topAnchor, constant: 4),
            scroll.bottomAnchor.constraint(equalTo: visualEffect.bottomAnchor, constant: -4)
        ])

        panel.contentView = visualEffect
    }

    func show(items: [CompletionItem], anchoredAtScreenRect caretRect: NSRect, parentWindow: NSWindow?) {
        self.items = items
        tableView.reloadData()
        if !items.isEmpty {
            tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            tableView.scrollRowToVisible(0)
        }

        let visibleRows = min(items.count, 8)
        let height = CGFloat(visibleRows) * 26 + 10
        let width: CGFloat = 390

        var originX = caretRect.minX
        var originY = caretRect.minY - height - 4

        if let screenFrame = parentWindow?.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
            if originX + width > screenFrame.maxX {
                originX = screenFrame.maxX - width - 8
            }
            if originY < screenFrame.minY {
                originY = caretRect.maxY + 4
            }
        }

        panel.setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: true)
        if !panel.isVisible {
            parentWindow?.addChildWindow(panel, ordered: .above)
            panel.orderFront(nil)
        }
    }

    func hide() {
        if let parent = panel.parent {
            parent.removeChildWindow(panel)
        }
        panel.orderOut(nil)
    }

    func moveSelection(delta: Int) {
        guard !items.isEmpty else { return }
        let current = tableView.selectedRow
        let next = max(0, min(items.count - 1, (current < 0 ? 0 : current) + delta))
        tableView.selectRowIndexes(IndexSet(integer: next), byExtendingSelection: false)
        tableView.scrollRowToVisible(next)
    }

    @objc private func handleDoubleClick() {
        if let selected = selectedItem {
            onSelect(selected)
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        items.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < items.count else { return nil }
        let item = items[row]

        let cell = NSTableCellView()
        let badge = NSTextField(labelWithString: item.category.rawValue.prefix(3).uppercased())
        badge.font = NSFont.monospacedSystemFont(ofSize: 9, weight: .bold)
        badge.textColor = .secondaryLabelColor
        badge.translatesAutoresizingMaskIntoConstraints = false

        let title = NSTextField(labelWithString: item.label)
        title.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .medium)
        title.lineBreakMode = .byTruncatingTail
        title.translatesAutoresizingMaskIntoConstraints = false

        let detail = NSTextField(labelWithString: item.detail)
        detail.font = NSFont.systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingTail
        detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        detail.translatesAutoresizingMaskIntoConstraints = false

        cell.addSubview(badge)
        cell.addSubview(title)
        cell.addSubview(detail)

        NSLayoutConstraint.activate([
            badge.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
            badge.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            badge.widthAnchor.constraint(equalToConstant: 28),

            title.leadingAnchor.constraint(equalTo: badge.trailingAnchor, constant: 6),
            title.centerYAnchor.constraint(equalTo: cell.centerYAnchor),

            detail.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: 8),
            detail.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -16),
            detail.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])

        return cell
    }
}
