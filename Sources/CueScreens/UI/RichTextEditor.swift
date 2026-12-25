import AppKit
import SwiftUI

/// A text box's words with their formatting: select words and make them bold, italic, underlined, crossed
/// out, a color, highlighted, bigger or smaller, or another font. Command-B, I and U work while typing. The words
/// stay plain in `text`; the looks live in `spans` and follow every edit.
struct RichTextEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var spans: [TextSpan]?
    @Binding var selection: NSRange
    var fontName = "Figtree"
    var fontSize: CGFloat = 15
    var textColor: NSColor = .white
    var centered = false
    /// The inherited weight determines whether Command-B adds or removes bold.
    var weight: Int? = nil
    var italic = false
    var align: NSTextAlignment? = nil
    var lineSpacing: CGFloat = 0
    /// Takes the keyboard as soon as it appears (typing on the slide).
    var autoFocus = false
    /// Called when typing ends (Esc, or the words lose the keyboard), so the slide drops out of typing.
    var onEnd: (() -> Void)? = nil

    var slideLayout: SlideTextLayout? = nil
    var canvasScale: CGFloat = 1
    var entryPoint: CGPoint? = nil

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RichTextEditor
        var applying = false
        init(_ p: RichTextEditor) { parent = p }

        func textDidChange(_ n: Notification) {
            guard !applying, let tv = n.object as? NSTextView else { return }
            let new = tv.string
            let old = parent.spans ?? [TextSpan(text: parent.text)]
            let fitted = RichText.reconcile(RichText.fit(old, to: parent.text), to: new)
            parent.text = new
            parent.spans = (fitted?.isEmpty ?? true) || fitted?.allSatisfy({ $0.look.isPlain }) == true ? nil : fitted
            if parent.slideLayout == nil, !tv.hasMarkedText() { restyle(tv) }     // never while a character is being composed
            tv.needsDisplay = true
        }

        func textDidEndEditing(_ n: Notification) {
            if let end = parent.onEnd { DispatchQueue.main.async { end() } }
        }

        func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool {
            if let layout = parent.slideLayout, !tv.hasMarkedText(),
               sel == #selector(NSResponder.moveUp(_:)) || sel == #selector(NSResponder.moveDown(_:)) {
                let next = layout.vertical(tv.selectedRange().location, down: sel == #selector(NSResponder.moveDown(_:)))
                tv.setSelectedRange(NSRange(location: min(next, tv.string.utf16.count), length: 0))
                return true
            }
            if sel == #selector(NSResponder.cancelOperation(_:)), let end = parent.onEnd {
                tv.window?.makeFirstResponder(nil); end(); return true
            }
            return false
        }

        func textViewDidChangeSelection(_ n: Notification) {
            guard !applying, let tv = n.object as? NSTextView else { return }
            tv.needsDisplay = true
            let r = tv.selectedRange()
            if r != parent.selection { DispatchQueue.main.async { self.parent.selection = r } }
        }

        func restyle(_ tv: NSTextView) {
            applying = true
            let sel = tv.selectedRange()
            if parent.slideLayout != nil { tv.string = parent.text }
            else { tv.textStorage?.setAttributedString(parent.shown) }
            tv.setSelectedRange(NSRange(location: min(sel.location, (tv.string as NSString).length), length: 0))
            if sel.length > 0, sel.location + sel.length <= (tv.string as NSString).length { tv.setSelectedRange(sel) }
            applying = false
        }

        /// Command-B, I and U on the selection.
        func toggle(_ tv: NSTextView, _ key: String) {
            let r = tv.selectedRange()
            let range = r.length > 0 ? r : NSRange(location: 0, length: (parent.text as NSString).length)
            let now = RichText.common(parent.spans, text: parent.text, range: range)
            parent.spans = RichText.apply(parent.spans, text: parent.text, range: range) { l in
                switch key {
                case "b":
                    let weight = parent.weight ?? 400
                    l.bold = RichText.bold(!(now.bold ?? (weight >= 600)), boxWeight: weight)
                case "i": l.italic = now.italic == true ? nil : true
                default: l.underline = now.underline == true ? nil : true
                }
            }
            if parent.slideLayout == nil { restyle(tv) }
        }
    }

    final class TextView: NSTextView {
        weak var owner: Coordinator?
        private var anchor = 0
        private var placed = false

        func placeInitialSelection() {
            guard !placed, window?.firstResponder === self, let parent = owner?.parent else { return }
            if let point = parent.entryPoint {
                guard let layout = parent.slideLayout, !layout.cells.isEmpty || string.isEmpty else { return }
                placed = true
                setSelectedRange(NSRange(location: min(string.utf16.count, layout.index(at: point)), length: 0))
            } else {
                placed = true
                selectAll(nil)
            }
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let parent = owner?.parent, let layout = parent.slideLayout else { super.draw(dirtyRect); return }
            let s = parent.canvasScale
            let selection = selectedRange()
            if selection.length == 0 {
                let r = layout.caret(selection.location)
                let bar = CGRect(x: r.minX * s - 1, y: r.minY * s, width: 2, height: r.height * s)
                NSColor.black.withAlphaComponent(0.8).setFill()
                bar.insetBy(dx: -0.75, dy: 0).fill()
                NSColor.white.setFill()
                bar.fill()
            } else {
                NSColor.selectedTextBackgroundColor.withAlphaComponent(0.35).setFill()
                for cell in layout.cells where NSIntersectionRange(cell.range, selection).length > 0 {
                    cell.rect.applying(CGAffineTransform(scaleX: s, y: s)).fill()
                }
            }
        }

        private func offset(_ event: NSEvent) -> Int? {
            guard let parent = owner?.parent, let layout = parent.slideLayout, parent.canvasScale > 0 else { return nil }
            let point = convert(event.locationInWindow, from: nil)
            return min(string.utf16.count, layout.index(at: CGPoint(x: point.x / parent.canvasScale, y: point.y / parent.canvasScale)))
        }

        override func mouseDown(with event: NSEvent) {
            guard let i = offset(event) else { super.mouseDown(with: event); return }
            placed = true
            window?.makeFirstResponder(self)
            if event.modifierFlags.contains(.shift) {
                let range = selectedRange()
                anchor = i < range.location ? NSMaxRange(range) : range.location
                extend(to: i)
            } else {
                anchor = i
                setSelectedRange(NSRange(location: i, length: 0))
                if event.clickCount == 2 { selectWord(nil) }
                if event.clickCount >= 3 { selectParagraph(nil) }
            }
        }

        override func mouseDragged(with event: NSEvent) {
            guard let i = offset(event) else { super.mouseDragged(with: event); return }
            extend(to: i)
        }

        private func extend(to index: Int) {
            anchor = min(string.utf16.count, anchor)
            setSelectedRange(NSRange(location: min(anchor, index), length: abs(index - anchor)))
        }

        override func scrollRangeToVisible(_ range: NSRange) {
            if owner?.parent.slideLayout == nil { super.scrollRangeToVisible(range) }
        }

        override func performKeyEquivalent(with e: NSEvent) -> Bool {
            if e.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, let k = e.charactersIgnoringModifiers?.lowercased(),
               ["b", "i", "u"].contains(k), window?.firstResponder === self, let owner {
                owner.toggle(self, k)
                return true
            }
            return super.performKeyEquivalent(with: e)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = slideLayout == nil
        scroll.drawsBackground = false
        let tv = TextView()
        tv.owner = context.coordinator
        tv.isRichText = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.delegate = context.coordinator
        tv.textContainerInset = NSSize(width: 4, height: 6)
        tv.isVerticallyResizable = slideLayout == nil
        tv.autoresizingMask = slideLayout == nil ? [.width] : [.width, .height]
        if slideLayout != nil {
            tv.frame = scroll.contentView.bounds
            tv.textContainerInset = .zero
            tv.focusRingType = .none
        }
        tv.textContainer?.widthTracksTextView = true
        tv.insertionPointColor = slideLayout == nil ? textColor : .clear
        scroll.documentView = tv
        context.coordinator.restyle(tv)
        if autoFocus {
            DispatchQueue.main.async { tv.window?.makeFirstResponder(tv); tv.placeInitialSelection() }
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = scroll.documentView as? TextView else { return }
        if slideLayout != nil {
            if entryPoint != nil { tv.placeInitialSelection() }
            if tv.string != text && !tv.hasMarkedText() { context.coordinator.restyle(tv) }
            tv.needsDisplay = true
        } else if !tv.hasMarkedText(), tv.string != text || !(tv.textStorage?.isEqual(to: shown) ?? true) {
            context.coordinator.restyle(tv)
        }
    }

    var shown: NSAttributedString {
        RichTextEditor.attributed(text, spans, name: fontName, size: fontSize, color: textColor, centered: centered,
                                  weight: weight, italic: italic, align: align, lineSpacing: lineSpacing)
    }

    /// The words as the editor shows them: each run's look in a readable size.
    static func attributed(_ text: String, _ spans: [TextSpan]?, name: String, size: CGFloat, color: NSColor, centered: Bool,
                           weight: Int? = nil, italic: Bool = false, align: NSTextAlignment? = nil, lineSpacing: CGFloat = 0) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let para = NSMutableParagraphStyle()
        para.alignment = align ?? (centered ? .center : .natural)
        para.lineSpacing = lineSpacing
        for sp in RichText.fit(spans ?? [TextSpan(text: text)], to: text) {
            let s = CGFloat(sp.scale ?? 1) * size
            let family = sp.font ?? name
            var font: NSFont
            if let w = weight {
                // The style names a family and a 100-900 weight; AppKit weights run 0-15 (5 regular, 9 bold).
                // Words with bold taken off in a bold box are drawn regular, as the screens draw them.
                let own: Int = sp.bold == false ? min(w, 400) : w
                let aw = max(1, min(14, Int((Double(own) - 400) / 100 * 1.4 + 5)))
                font = NSFontManager.shared.font(withFamily: family, traits: italic ? .italicFontMask : [], weight: aw, size: s)
                    ?? NSFont(name: family, size: s) ?? NSFont.systemFont(ofSize: s)
            } else {
                font = NSFont(name: family, size: s) ?? NSFont.systemFont(ofSize: s)
            }
            var traits: NSFontTraitMask = []
            if sp.bold == true { traits.insert(.boldFontMask) }
            if sp.italic == true { traits.insert(.italicFontMask) }
            if !traits.isEmpty { font = NSFontManager.shared.convert(font, toHaveTrait: traits) }
            if sp.bold == false { font = NSFontManager.shared.convert(font, toNotHaveTrait: .boldFontMask) }
            var a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: sp.color.map { NSColor($0.color) } ?? color, .paragraphStyle: para]
            if sp.underline == true { a[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            if sp.strike == true { a[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let h = sp.highlight { a[.backgroundColor] = NSColor(h.color) }
            out.append(NSAttributedString(string: sp.text, attributes: a))
        }
        return out
    }
}

/// The format bar over a rich text box: applies to the selected words, or the whole box when nothing is selected.
struct RichFormatBar: View {
    @Binding var text: String
    @Binding var spans: [TextSpan]?
    var selection: NSRange
    var fonts = TextStyleEditor.families

    private var range: NSRange {
        selection.length > 0 ? selection : NSRange(location: 0, length: (text as NSString).length)
    }
    private var now: RunLook { RichText.common(spans, text: text, range: range) }

    var body: some View {
        HStack(spacing: 4) {
            toggle("bold", "B", now.bold == true) { $0.bold = now.bold == true ? nil : true }
            toggle("italic", "I", now.italic == true) { $0.italic = now.italic == true ? nil : true }
            toggle("underline", "U", now.underline == true) { $0.underline = now.underline == true ? nil : true }
            toggle("strikethrough", "S", now.strike == true) { $0.strike = now.strike == true ? nil : true }
            Divider().frame(height: 16)
            ColorPicker("", selection: Binding(get: { now.color?.color ?? .white }, set: { c in change { $0.color = RGBA(c) } }))
                .labelsHidden().help("Colour")
            Menu {
                ForEach([("Yellow", RGBA(r: 1, g: 0.85, b: 0.1, a: 0.85)), ("Blue", RGBA(r: 0.2, g: 0.5, b: 1, a: 0.85)),
                         ("Black", RGBA(r: 0, g: 0, b: 0, a: 0.75)), ("White", RGBA(r: 1, g: 1, b: 1, a: 0.9))], id: \.0) { name, c in
                    Button(name) { change { $0.highlight = c } }
                }
                Divider()
                Button("No highlight") { change { $0.highlight = nil } }
            } label: { Image(systemName: "highlighter") }
            .fixedSize().help("Highlight")
            Menu {
                ForEach([0.5, 0.75, 0.9, 1.0, 1.25, 1.5, 2.0], id: \.self) { s in
                    Button(s == 1 ? "As the box (100%)" : "\(Int(s * 100))%") { change { $0.scale = s == 1 ? nil : s } }
                }
            } label: { Text(now.scale.map { "\(Int($0 * 100))%" } ?? "Size") }
            .fixedSize().help("Size")
            Menu {
                Button("As the box") { change { $0.font = nil } }
                Divider()
                ForEach(fonts.prefix(80), id: \.self) { f in Button(f) { change { $0.font = f } } }
            } label: { Text(now.font ?? "Font") }
            .fixedSize()
            Spacer()
            Button("Clear") { change { $0 = RunLook() } }.buttonStyle(.link).help("Back to the box's look")
        }
        .controlSize(.small)
        .font(Signal.sans(12))
    }

    private func toggle(_ help: String, _ label: String, _ on: Bool, _ f: @escaping (inout RunLook) -> Void) -> some View {
        Button { change(f) } label: {
            Text(label)
                .font(.system(size: 12, weight: label == "B" ? .heavy : .medium))
                .italic(label == "I").underline(label == "U").strikethrough(label == "S")
                .frame(width: 22, height: 20)
                .background(RoundedRectangle(cornerRadius: 4).fill(on ? Signal.accentSoft : Color.clear))
        }
        .buttonStyle(.plain).help(help.capitalized)
    }

    private func change(_ f: (inout RunLook) -> Void) {
        spans = RichText.apply(spans, text: text, range: range, f)
    }
}
