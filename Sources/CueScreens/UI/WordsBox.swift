import AppKit
import SwiftUI

/// A plain box to type a slide's words in, as tall as the words are. The app's own Undo looks after what is typed
/// in it, a spell of typing at a time, so its text view keeps none of its own. While the words wait for Save
/// (`waits`) there is nothing in the library to take back yet, so then it does.
struct WordsBox: NSViewRepresentable {
    var text: String
    var size: CGFloat = 15
    /// The least it takes up, so a click anywhere in the box puts the cursor in it.
    var least: CGFloat = 40
    var waits = false
    /// Puts the cursor in it as soon as it is on screen.
    var takesFocus = false
    var name: String
    var changed: (String) -> Void
    var focused: (Bool) -> Void

    static let inset = NSSize(width: 11, height: 9)

    static func font(_ size: CGFloat) -> NSFont { NSFont(name: "Figtree-Regular", size: size) ?? .systemFont(ofSize: size) }

    /// How tall the box is for these words at this width.
    static func height(_ text: String, width: CGFloat, size: CGFloat) -> CGFloat {
        let shown = text.isEmpty || text.hasSuffix("\n") ? text + " " : text
        let room = CGSize(width: max(40, width - inset.width * 2), height: .greatestFiniteMagnitude)
        let words = NSAttributedString(string: shown, attributes: attributes(size))
        return ceil(words.boundingRect(with: room, options: [.usesLineFragmentOrigin, .usesFontLeading]).height) + inset.height * 2 + 2
    }

    static func attributes(_ size: CGFloat) -> [NSAttributedString.Key: Any] {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 3
        return [.font: font(size), .paragraphStyle: p, .foregroundColor: NSColor(Signal.ink)]
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WordsTextView {
        let v = WordsTextView(frame: .zero)
        v.isRichText = false
        v.importsGraphics = false
        v.drawsBackground = false
        v.isVerticallyResizable = false
        v.isHorizontallyResizable = false
        v.textContainerInset = Self.inset
        v.textContainer?.lineFragmentPadding = 0
        v.textContainer?.widthTracksTextView = true
        v.insertionPointColor = NSColor(Signal.accent)
        v.typingAttributes = Self.attributes(size)
        v.defaultParagraphStyle = Self.attributes(size)[.paragraphStyle] as? NSParagraphStyle
        v.font = Self.font(size)
        v.textColor = NSColor(Signal.ink)
        v.delegate = context.coordinator
        v.onFocus = { [weak c = context.coordinator] on in c?.box.focused(on) }
        return v
    }

    func updateNSView(_ v: WordsTextView, context: Context) {
        context.coordinator.box = self
        if v.allowsUndo != waits { v.allowsUndo = waits; context.coordinator.own.removeAllActions() }
        // What an Undo or another window changed shows here, but never in the middle of a character being composed.
        if v.string != text, !v.hasMarkedText() {
            let at = v.selectedRange()
            v.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: Self.attributes(size)))
            v.setSelectedRange(NSRange(location: min(at.location, (text as NSString).length), length: 0))
            context.coordinator.own.removeAllActions()
        }
        v.typingAttributes = Self.attributes(size)
        v.setAccessibilityLabel(name)
        if takesFocus, !v.tookFocus {
            v.tookFocus = true
            DispatchQueue.main.async { v.window?.makeFirstResponder(v) }
        } else if !takesFocus { v.tookFocus = false }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: WordsTextView, context: Context) -> CGSize? {
        guard let w = proposal.width, w.isFinite, w > 0 else { return nil }
        return CGSize(width: w, height: max(least, Self.height(text, width: w, size: size)))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var box: WordsBox
        let own = UndoManager()
        init(_ box: WordsBox) { self.box = box }
        func textDidChange(_ n: Notification) {
            guard let v = n.object as? NSTextView else { return }
            box.changed(v.string)
        }
        func undoManager(for view: NSTextView) -> UndoManager? { own }
        func textView(_ v: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertTab(_:)): v.window?.selectNextKeyView(v)
            case #selector(NSResponder.insertBacktab(_:)): v.window?.selectPreviousKeyView(v)
            case #selector(NSResponder.cancelOperation(_:)): v.window?.makeFirstResponder(nil)
            default: return false
            }
            return true
        }
    }
}

final class WordsTextView: NSTextView {
    var onFocus: ((Bool) -> Void)?
    var tookFocus = false

    // The page scrolls, not the box.
    override func scrollWheel(with e: NSEvent) { nextResponder?.scrollWheel(with: e) }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { DispatchQueue.main.async { [weak self] in self?.onFocus?(true) } }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok {
            setSelectedRange(NSRange(location: selectedRange().location, length: 0))
            DispatchQueue.main.async { [weak self] in self?.onFocus?(false) }
        }
        return ok
    }
}
