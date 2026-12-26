import AppKit
import SwiftUI
import TopographCore

/// Crisp Retina inline pill attachment (`❝ excerpt`) inside the chat composer.
final class InlineQuoteTextAttachment: NSTextAttachment {
    let quoteID: String
    let label: String
    let fullExcerpt: String

    init(quoteID: String, excerpt: String) {
        self.quoteID = quoteID
        self.fullExcerpt = excerpt
        self.label = ChatMarkdownParser.shortQuoteLabel(for: excerpt, maxChars: 28)
        super.init(data: nil, ofType: nil)

        let pillImage = Self.renderPillImage(label: self.label)
        self.image = pillImage
        self.bounds = NSRect(x: 0, y: -4.5, width: pillImage.size.width, height: pillImage.size.height)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func renderPillImage(label: String) -> NSImage {
        let iconFont = NSFont.systemFont(ofSize: 12.5, weight: .bold)
        let textFont = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        let accent = NSColor.controlAccentColor

        let iconStr = "❝ "
        let iconAttrs: [NSAttributedString.Key: Any] = [.font: iconFont, .foregroundColor: accent]
        let textAttrs: [NSAttributedString.Key: Any] = [.font: textFont, .foregroundColor: accent]
        let iconSize = (iconStr as NSString).size(withAttributes: iconAttrs)
        let textSize = (label as NSString).size(withAttributes: textAttrs)

        let padX: CGFloat = 7
        let height: CGFloat = 20
        let width = ceil(padX * 2 + iconSize.width + textSize.width)
        let size = NSSize(width: max(36, width), height: height)

        let img = NSImage(size: size, flipped: false) { rect in
            let insetRect = rect.insetBy(dx: 0.75, dy: 0.75)
            let path = NSBezierPath(roundedRect: insetRect, xRadius: 5.5, yRadius: 5.5)
            accent.withAlphaComponent(0.14).setFill()
            path.fill()
            accent.withAlphaComponent(0.32).setStroke()
            path.lineWidth = 1.0
            path.stroke()

            let iconY = (rect.height - iconSize.height) / 2.0 - 0.5
            let textY = (rect.height - textSize.height) / 2.0
            (iconStr as NSString).draw(at: NSPoint(x: padX, y: iconY), withAttributes: iconAttrs)
            (label as NSString).draw(at: NSPoint(x: padX + iconSize.width, y: textY), withAttributes: textAttrs)
            return true
        }
        return img
    }
}

/// Native AppKit auto-growing composer with Enter / Cmd+Enter / Shift+Enter / Escape support,
/// inline `❝ excerpt` pill attachments, placeholder rendering, and IME composition safety.
/// - When `onCmdSubmit` is `nil` (main chat composer): Enter & Cmd+Enter call `onSubmit`; Shift+Enter inserts newline.
/// - When `onCmdSubmit` is set (comment composers): Enter calls `onSubmit` (queue pending), Cmd+Enter calls `onCmdSubmit` (send immediately), Shift+Enter inserts newline.
struct ChatComposerTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var dynamicHeight: CGFloat
    var placeholder: String = "Ask anything about this branch… (/ for commands, @ for files)"
    var isDisabled: Bool = false
    var focusNonce: UUID? = nil
    var minHeight: CGFloat = 34
    var maxHeight: CGFloat = 156
    var fontSize: CGFloat = 13
    var inlineQuotesByID: [String: String] = [:]
    var insertQuoteRequest: (id: String, excerpt: String, nonce: UUID)? = nil
    var onReferencedQuoteIDsChanged: ((Set<String>) -> Void)? = nil
    var onSubmit: () -> Void
    var onCmdSubmit: (() -> Void)? = nil
    var onEscape: (() -> Void)? = nil
    var onPasteImageData: ((Data, String) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let enableRichQuotes = (onReferencedQuoteIDsChanged != nil)
        let textView = ComposerNSTextView(frame: NSRect(x: 0, y: 0, width: 320, height: minHeight))
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.isRichText = enableRichQuotes
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = NSSize(width: 2, height: 6)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 2
        textView.baseFontSize = fontSize
        textView.font = NSFont.systemFont(ofSize: fontSize)
        textView.textColor = NSColor.labelColor
        textView.resetTypingAttributesToPlain()
        textView.placeholderString = placeholder
        textView.isEditable = !isDisabled
        textView.applySerializedString(text, quotesByID: inlineQuotesByID, fontSize: fontSize)
        textView.onSubmit = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onSubmit()
        }
        textView.onCmdSubmit = { [weak coordinator = context.coordinator] in
            guard let parent = coordinator?.parent else { return }
            if let cmd = parent.onCmdSubmit {
                cmd()
            } else {
                parent.onSubmit()
            }
        }
        textView.onEscape = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onEscape?()
        }
        textView.onPasteImageData = { [weak coordinator = context.coordinator] data, ext in
            coordinator?.parent.onPasteImageData?(data, ext)
        }
        textView.hasEscapeHandler = (onEscape != nil)

        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        context.coordinator.lastFocusNonce = focusNonce
        context.coordinator.lastInsertQuoteNonce = insertQuoteRequest?.nonce

        DispatchQueue.main.async {
            context.coordinator.recalculateHeight()
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }

        textView.placeholderString = placeholder
        textView.isEditable = !isDisabled
        textView.baseFontSize = fontSize
        textView.font = NSFont.systemFont(ofSize: fontSize)
        textView.hasEscapeHandler = (onEscape != nil)

        if let req = insertQuoteRequest, req.nonce != context.coordinator.lastInsertQuoteNonce {
            context.coordinator.lastInsertQuoteNonce = req.nonce
            context.coordinator.isSyncingFromSwiftUI = true
            textView.insertInlineQuote(id: req.id, excerpt: req.excerpt)
            context.coordinator.isSyncingFromSwiftUI = false
            let serialized = textView.serializedString()
            if text != serialized {
                DispatchQueue.main.async {
                    context.coordinator.parent.text = serialized
                    context.coordinator.recalculateHeight()
                }
            } else {
                DispatchQueue.main.async {
                    context.coordinator.recalculateHeight()
                }
            }
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
            }
            return
        }

        if textView.serializedString() != text {
            context.coordinator.isSyncingFromSwiftUI = true
            textView.applySerializedString(text, quotesByID: inlineQuotesByID, fontSize: fontSize)
            textView.needsDisplay = true
            context.coordinator.isSyncingFromSwiftUI = false
            DispatchQueue.main.async {
                context.coordinator.recalculateHeight()
            }
        }

        if let focusNonce, focusNonce != context.coordinator.lastFocusNonce {
            context.coordinator.lastFocusNonce = focusNonce
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ChatComposerTextView
        weak var textView: ComposerNSTextView?
        weak var scrollView: NSScrollView?
        var isSyncingFromSwiftUI = false
        var lastFocusNonce: UUID?
        var lastInsertQuoteNonce: UUID?

        init(parent: ChatComposerTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard !isSyncingFromSwiftUI, let textView else { return }
            textView.resetTypingAttributesToPlain()
            let updated = textView.serializedString()
            if parent.text != updated {
                parent.text = updated
            }
            if let onRefs = parent.onReferencedQuoteIDsChanged {
                onRefs(textView.referencedQuoteIDs())
            }
            textView.needsDisplay = true
            recalculateHeight()
        }

        func recalculateHeight() {
            guard let textView, let layoutManager = textView.layoutManager, let container = textView.textContainer else {
                return
            }
            layoutManager.ensureLayout(for: container)
            let used = layoutManager.usedRect(for: container).height
            let insetH = textView.textContainerInset.height * 2
            let desired = ceil(used + insetH + 2)
            let clamped = min(parent.maxHeight, max(parent.minHeight, desired))
            if abs(parent.dynamicHeight - clamped) > 0.5 {
                parent.dynamicHeight = clamped
            }
        }
    }
}

final class ComposerNSTextView: NSTextView {
    var baseFontSize: CGFloat = 13
    var placeholderString: String = ""
    var onSubmit: (() -> Void)?
    var onCmdSubmit: (() -> Void)?
    var onEscape: (() -> Void)?
    var onPasteImageData: ((Data, String) -> Void)?
    var hasEscapeHandler: Bool = false

    private var plainTypingAttributes: [NSAttributedString.Key: Any] {
        [
            .font: NSFont.systemFont(ofSize: baseFontSize),
            .foregroundColor: NSColor.labelColor
        ]
    }

    func resetTypingAttributesToPlain() {
        typingAttributes = plainTypingAttributes
    }

    func serializedString() -> String {
        guard let storage = textStorage, storage.length > 0 else { return "" }
        var out = ""
        storage.enumerateAttributes(in: NSRange(location: 0, length: storage.length), options: []) { attrs, range, _ in
            if let att = attrs[.attachment] as? InlineQuoteTextAttachment {
                out += ChatMarkdownParser.makeInlineQuoteToken(id: att.quoteID)
            } else {
                out += storage.attributedSubstring(from: range).string
            }
        }
        return out
    }

    func referencedQuoteIDs() -> Set<String> {
        var ids = Set<String>()
        guard let storage = textStorage, storage.length > 0 else { return ids }
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length), options: []) { value, _, _ in
            if let att = value as? InlineQuoteTextAttachment {
                ids.insert(att.quoteID)
            }
        }
        return ids
    }

    func applySerializedString(_ raw: String, quotesByID: [String: String], fontSize: CGFloat) {
        guard let storage = textStorage else {
            string = raw
            return
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize),
            .foregroundColor: NSColor.labelColor
        ]
        let ns = raw as NSString
        let matches = ChatMarkdownParser.inlineQuoteTokenRegex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        let result = NSMutableAttributedString()
        var cursor = 0
        for m in matches where m.numberOfRanges >= 2 {
            let full = m.range(at: 0)
            let idRange = m.range(at: 1)
            if full.location > cursor {
                let plain = ns.substring(with: NSRange(location: cursor, length: full.location - cursor))
                result.append(NSAttributedString(string: plain, attributes: attrs))
            }
            let qID = ns.substring(with: idRange)
            if let excerpt = quotesByID[qID], !excerpt.isEmpty {
                let att = InlineQuoteTextAttachment(quoteID: qID, excerpt: excerpt)
                result.append(NSAttributedString(attachment: att))
            }
            cursor = full.location + full.length
        }
        if cursor < ns.length {
            result.append(NSAttributedString(string: ns.substring(from: cursor), attributes: attrs))
        }
        storage.setAttributedString(result)
        resetTypingAttributesToPlain()
        let end = storage.length
        setSelectedRange(NSRange(location: end, length: 0))
    }

    func insertInlineQuote(id: String, excerpt: String) {
        guard let storage = textStorage else { return }
        let insertion = NSMutableAttributedString()
        let sel = selectedRange()
        let safeLoc = max(0, min(sel.location, storage.length))
        if safeLoc > 0 {
            let prev = (storage.string as NSString).substring(with: NSRange(location: safeLoc - 1, length: 1))
            if prev.trimmingCharacters(in: .whitespacesAndNewlines) != "" {
                insertion.append(NSAttributedString(string: " ", attributes: plainTypingAttributes))
            }
        }
        let att = InlineQuoteTextAttachment(quoteID: id, excerpt: excerpt)
        insertion.append(NSAttributedString(attachment: att))
        insertion.append(NSAttributedString(string: " ", attributes: plainTypingAttributes))

        let replaceRange = NSRange(location: safeLoc, length: min(sel.length, storage.length - safeLoc))
        storage.replaceCharacters(in: replaceRange, with: insertion)
        resetTypingAttributesToPlain()
        let newCursor = safeLoc + insertion.length
        setSelectedRange(NSRange(location: newCursor, length: 0))
        needsDisplay = true
    }

    override func paste(_ sender: Any?) {
        if let onPasteImageData {
            let pb = NSPasteboard.general
            let imageExts: Set<String> = ["png", "jpg", "jpeg", "webp", "gif", "heic", "heif", "tiff", "tif", "bmp"]
            if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
                let imageURLs = urls.filter { imageExts.contains($0.pathExtension.lowercased()) }
                if !imageURLs.isEmpty {
                    var handled = false
                    for url in imageURLs {
                        if let data = try? Data(contentsOf: url) {
                            onPasteImageData(data, url.pathExtension.lowercased())
                            handled = true
                        }
                    }
                    if handled { return }
                }
            }
            let hasPlainText = (pb.string(forType: .string)?.isEmpty == false)
            if !hasPlainText {
                if let png = pb.data(forType: .png), !png.isEmpty {
                    onPasteImageData(png, "png")
                    return
                }
                if let tiff = pb.data(forType: .tiff),
                   let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    onPasteImageData(png, "png")
                    return
                }
                if let img = pb.readObjects(forClasses: [NSImage.self], options: nil)?.first as? NSImage,
                   let tiff = img.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    onPasteImageData(png, "png")
                    return
                }
            }
        }
        // Always paste plain text so inline rich text composer never inherits foreign fonts/colors.
        pasteAsPlainText(sender)
        resetTypingAttributesToPlain()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 && hasEscapeHandler && !hasMarkedText() {
            onEscape?()
            return
        }
        let isReturn = (event.keyCode == 36 || event.keyCode == 76)
        if isReturn && !hasMarkedText() {
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            if mods.contains(.command) {
                (onCmdSubmit ?? onSubmit)?()
                return
            }
            if !mods.contains(.shift) && !mods.contains(.control) && !mods.contains(.option) {
                onSubmit?()
                return
            }
        }
        super.keyDown(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let isEmpty = (textStorage?.length ?? 0) == 0
        if isEmpty && !placeholderString.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font ?? NSFont.systemFont(ofSize: baseFontSize),
                .foregroundColor: NSColor.placeholderTextColor
            ]
            let padding = (textContainer?.lineFragmentPadding ?? 0) + textContainerInset.width
            let origin = NSPoint(x: padding, y: textContainerInset.height)
            (placeholderString as NSString).draw(at: origin, withAttributes: attrs)
        }
    }
}
