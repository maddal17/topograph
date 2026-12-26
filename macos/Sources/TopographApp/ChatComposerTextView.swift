import AppKit
import SwiftUI

/// Native AppKit auto-growing composer with Enter / Cmd+Enter / Shift+Enter / Escape support,
/// placeholder rendering, and IME composition safety.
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

        let textView = ComposerNSTextView(frame: NSRect(x: 0, y: 0, width: 320, height: minHeight))
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.isRichText = false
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
        textView.font = NSFont.systemFont(ofSize: fontSize)
        textView.textColor = NSColor.labelColor
        textView.placeholderString = placeholder
        textView.string = text
        textView.isEditable = !isDisabled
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
        textView.font = NSFont.systemFont(ofSize: fontSize)
        textView.hasEscapeHandler = (onEscape != nil)

        if textView.string != text {
            context.coordinator.isSyncingFromSwiftUI = true
            textView.string = text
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

        init(parent: ChatComposerTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard !isSyncingFromSwiftUI, let textView else { return }
            let updated = textView.string
            if parent.text != updated {
                parent.text = updated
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
    var placeholderString: String = ""
    var onSubmit: (() -> Void)?
    var onCmdSubmit: (() -> Void)?
    var onEscape: (() -> Void)?
    var onPasteImageData: ((Data, String) -> Void)?
    var hasEscapeHandler: Bool = false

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
        super.paste(sender)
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
        if string.isEmpty && !placeholderString.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font ?? NSFont.systemFont(ofSize: 13),
                .foregroundColor: NSColor.placeholderTextColor
            ]
            let padding = (textContainer?.lineFragmentPadding ?? 0) + textContainerInset.width
            let origin = NSPoint(x: padding, y: textContainerInset.height)
            (placeholderString as NSString).draw(at: origin, withAttributes: attrs)
        }
    }
}
