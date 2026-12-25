import AppKit
import SwiftUI

/// Native AppKit auto-growing chat composer with Enter-to-send, Shift+Enter newline,
/// Cmd+Enter send, placeholder rendering, and IME composition safety.
struct ChatComposerTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var dynamicHeight: CGFloat
    var placeholder: String = "Ask anything about this branch… (/ for commands, @ for files)"
    var isDisabled: Bool = false
    var focusNonce: UUID? = nil
    var onSubmit: () -> Void

    static let minHeight: CGFloat = 34
    static let maxHeight: CGFloat = 156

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

        let textView = ComposerNSTextView(frame: NSRect(x: 0, y: 0, width: 320, height: Self.minHeight))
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
        textView.font = NSFont.systemFont(ofSize: 13)
        textView.textColor = NSColor.labelColor
        textView.placeholderString = placeholder
        textView.string = text
        textView.isEditable = !isDisabled
        textView.onSubmit = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onSubmit()
        }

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
            let clamped = min(ChatComposerTextView.maxHeight, max(ChatComposerTextView.minHeight, desired))
            if abs(parent.dynamicHeight - clamped) > 0.5 {
                parent.dynamicHeight = clamped
            }
        }
    }
}

final class ComposerNSTextView: NSTextView {
    var placeholderString: String = ""
    var onSubmit: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        let isReturn = (event.keyCode == 36 || event.keyCode == 76)
        if isReturn && !hasMarkedText() {
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            // Cmd+Enter always sends; plain Enter sends; Shift+Enter inserts a newline.
            if mods.contains(.command) || (!mods.contains(.shift) && !mods.contains(.control) && !mods.contains(.option)) {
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
