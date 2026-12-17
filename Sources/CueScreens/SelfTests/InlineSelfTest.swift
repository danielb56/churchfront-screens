#if DEBUG
import SwiftUI
import AppKit

@MainActor
enum InlineSelfTest {
    @Observable final class Sample {
        var slide: Slide
        init(_ slide: Slide) { self.slide = slide }
    }

    struct CanvasSample: View {
        @Bindable var sample: Sample
        let theme: Theme
        let id: UUID
        var body: some View {
            SlideCanvasEditor(slide: $sample.slide, theme: theme, selection: .constant([id]), editingText: id)
        }
    }

    static func run(_ dir: URL) async -> [String: Bool] {
        var result: [String: Bool] = [:]
        var theme = Theme(name: "Inline", text: TextStyle(), background: RGBA(r: 0.04, g: 0.14, b: 0.30))
        theme.text.size = 136
        theme.text.lineSpacing = 20
        theme.text.tracking = 3
        theme.text.uppercase = true
        theme.textBox = Box(x: 220, y: 200, w: 1480, h: 680)
        let words = "Sunday gathering\nDoors open at five"
        var e = SlideElement(text: words)
        e.spans = RichText.apply(nil, text: words, range: NSRange(location: 0, length: 6)) {
            $0.color = RGBA(r: 1, g: 0.8, b: 0.4)
            $0.scale = 1.15
        }
        let sample = Sample(Slide(elements: [e]))
        let editor = CanvasSample(sample: sample, theme: theme, id: e.id)
        let frame = NSRect(x: 0, y: 0, width: 960, height: 540)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: editor.frame(width: frame.width, height: frame.height))
        window.contentView = host
        defer { window.close() }
        func settle() async {
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(nanoseconds: 250_000_000)
            host.layoutSubtreeIfNeeded()
        }
        @discardableResult
        func capture(_ v: NSView, _ name: String) -> NSBitmapImageRep? {
            guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return nil }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name + ".png"))
            return rep
        }
        func input(_ v: NSView) -> RichTextEditor.TextView? {
            if let tv = v as? RichTextEditor.TextView { return tv }
            for child in v.subviews { if let found = input(child) { return found } }
            return nil
        }
        await settle()
        guard let tv = input(host), let layout = tv.owner?.parent.slideLayout else { return ["inline.input": false] }
        result["inline.input"] = tv.string == words && abs(tv.bounds.width - 740) < 1 && abs(tv.bounds.height - 340) < 1
        let second = (words as NSString).range(of: "Doors").location
        result["inline.lines"] = layout.caret(second).midY > layout.caret(0).midY
        result["inline.hit"] = layout.index(at: CGPoint(x: layout.caret(3).minX, y: layout.caret(3).midY)) == 3
        let down = layout.vertical(0, down: true)
        result["inline.vertical"] = layout.caret(down).midY > layout.caret(0).midY && layout.caret(down).midY < layout.caret(second).midY
        result["inline.paragraphs"] = layout.caret(second - 1).midY < layout.caret(second).midY
            && layout.cells.filter { $0.range.location < 6 }.allSatisfy { $0.line == 0 }
            && layout.cells.contains { $0.range.location == second && $0.line == 2 }
        let click = layout.caret(3)
        let point = tv.convert(CGPoint(x: click.minX / 2, y: click.midY / 2), to: nil)
        if let event = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
            tv.mouseDown(with: event)
        }
        result["inline.click"] = tv.selectedRange() == NSRange(location: 3, length: 0)
        tv.setSelectedRange(NSRange(location: 0, length: 6))
        await settle()
        capture(host, "inline-selected")
        tv.insertText(" today", replacementRange: NSRange(location: words.utf16.count, length: 0))
        await settle()
        let updated = sample.slide.elements[0]
        result["inline.edit"] = updated.text == words + " today" && updated.spans?.first == e.spans?.first
        tv.setSelectedRange(NSRange(location: tv.string.utf16.count, length: 0))
        await settle()
        let typing = capture(host, "inline-typing")
        let caret = tv.owner?.parent.slideLayout?.caret(tv.string.utf16.count)
        let editedSlide = sample.slide
        let live = NSHostingView(rootView: CanvasFit { SlideCanvas(slide: editedSlide, theme: theme, live: true) }
            .frame(width: frame.width, height: frame.height))
        var blank = updated
        blank.text = "First\n\nThird 🎵"
        blank.spans = nil
        blank.style = TextStyle()
        blank.style?.list = .number
        blank.style?.hAlign = .trailing
        blank.style?.vAlign = .bottom
        blank.fill = RGBA(r: 0.15, g: 0.1, b: 0.2)
        sample.slide.elements[0] = blank
        await settle()
        if let mapped = tv.owner?.parent.slideLayout {
            result["inline.blank"] = mapped.caret(5).midY < mapped.caret(6).midY && mapped.caret(6).midY < mapped.caret(7).midY
            result["inline.list"] = mapped.cells.first?.range.location == 0 && mapped.cells.last?.range == (blank.text as NSString).range(of: "🎵")
            result["inline.aligned"] = abs(mapped.caret(blank.text.utf16.count).minX - (theme.textBox.w - 16)) < 3
            tv.setSelectedRange(NSRange(location: 7, length: 5))
            capture(host, "inline-list")
        }
        window.contentView = live
        live.frame = frame
        live.layoutSubtreeIfNeeded()
        let output = capture(live, "inline-output")
        result["inline.matchesOutput"] = false
        if let typing, let output, let caret, let a = typing.bitmapData, let b = output.bitmapData,
           typing.pixelsWide == output.pixelsWide, typing.pixelsHigh == output.pixelsHigh,
           typing.bitsPerPixel == output.bitsPerPixel {
            // Compare the same window at the same scale, excluding the editor border and caret.
            let scale = CGFloat(typing.pixelsWide) / canvasSize.width
            let inside = theme.textBox.rect.insetBy(dx: 6, dy: 6)
            let cursorX = theme.textBox.x + caret.midX
            let stride = typing.bitsPerPixel / 8
            var equal = true
            for y in Int(inside.minY * scale)..<Int(inside.maxY * scale) {
                let rowA = a + y * typing.bytesPerRow
                let rowB = b + y * output.bytesPerRow
                for x in Int(inside.minX * scale)..<Int(inside.maxX * scale) {
                    if abs(CGFloat(x) / scale - cursorX) < 6 { continue }
                    if memcmp(rowA + x * stride, rowB + x * stride, stride) != 0 { equal = false; break }
                }
                if !equal { break }
            }
            result["inline.matchesOutput"] = equal
        }
        WordPick.shared.set(nil, NSRange(location: 0, length: 0))
        return result
    }
}
#endif
