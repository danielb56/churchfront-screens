import SwiftUI

/// Glyph bounds in the box's design coordinates. Only the active editor requests these.
struct SlideTextLayout: Equatable {
    struct Cell: Equatable {
        var range: NSRange
        var rect: CGRect
        var rtl: Bool
        var line: Int
        var leading: CGFloat { rtl ? rect.maxX : rect.minX }
        var trailing: CGFloat { rtl ? rect.minX : rect.maxX }
    }
    var cells: [Cell] = []
    var emptyCaret = CGRect.zero

    /// A generated list marker and an expanded capital occupy space without adding editable characters.
    static func sourceOffsets(_ text: String, displayed: String, style: TextStyle) -> [Int] {
        let original = text.utf16
        if original.count == displayed.utf16.count { return Array(0...original.count) }
        var offsets = [0], position = 0
        for ch in text {
            let length = String(ch).utf16.count
            let count = style.cased(String(ch)).utf16.count
            for i in 1...max(1, count) {
                offsets.append(position + (i == count ? length : min(i, length)))
            }
            position += length
        }
        let cased = Array(style.cased(text).utf16)
        if offsets.count != cased.count + 1 { offsets = (0...cased.count).map { min($0, original.count) } }
        if displayed.utf16.count != cased.count {
            let diff = Array(displayed.utf16).difference(from: cased)
            for change in diff {
                switch change {
                case .remove(let at, _, _): offsets.remove(at: at + 1)
                case .insert(let at, _, _): offsets.insert(offsets[at], at: at)
                }
            }
        }
        offsets[offsets.count - 1] = original.count
        return offsets
    }

    init() {}

    @MainActor init(_ anchored: Text.LayoutKey.AnchoredLayout?, proxy: GeometryProxy, element: SlideElement, style: TextStyle) {
        let pad: CGFloat = element.fill == nil ? 0 : 16
        let size = proxy.size
        let height = min(size.height, style.size * 1.2)
        let x = style.hAlign == .center ? size.width / 2 : (style.hAlign == .leading ? pad : size.width - pad)
        let y = style.vAlign == .middle ? (size.height - height) / 2 : (style.vAlign == .top ? pad : size.height - height - pad)
        emptyCaret = CGRect(x: x, y: y, width: 0, height: height)
        guard let anchored, !element.text.isEmpty else { return }
        let origin = proxy[anchored.origin]
        let words = element.text
        let rendered = StyledText(text: words, style: style, spans: element.spans)
        let displayed = rendered.runs(now: TextTokens.ticks(words) ? Date() : nil).map(\.text).joined()
        let offsets = Self.sourceOffsets(words, displayed: displayed, style: style)
        // SwiftUI numbers glyphs within each paragraph. Soft wraps continue the offsets,
        // whereas a hard return starts at zero again. Blank paragraphs have no glyphs.
        let paragraphs = (displayed as NSString).paragraphRanges
        let first = anchored.layout.lazy.flatMap { $0 }.flatMap { $0.characterIndices }.min()
        let source = words as NSString
        var paragraph = 0
        for (lineNumber, line) in anchored.layout.enumerated() {
            let row = line.typographicBounds.rect.offsetBy(dx: origin.x, dy: origin.y)
            let indices = line.flatMap { $0.characterIndices }
            if lineNumber > 0 && (indices.isEmpty || indices.min() == first) { paragraph += 1 }
            guard paragraphs.indices.contains(paragraph) else { break }
            let block = paragraphs[paragraph]
            guard let first, !indices.isEmpty else {
                let blank = CGRect(x: x, y: row.minY, width: 0, height: row.height)
                cells.append(Cell(range: NSRange(location: offsets[block.location], length: 0), rect: blank, rtl: false, line: lineNumber))
                continue
            }
            for run in line {
                for glyph in run {
                    guard let index = glyph.characterIndices.first else { continue }
                    let local = first.distance(to: index)
                    guard local >= 0, local < block.length else { continue }
                    let start = offsets[block.location + local]
                    guard start < source.length else { continue }
                    if style.list != .none && offsets[block.location + local + 1] == start { continue }
                    let composed = source.rangeOfComposedCharacterSequence(at: start)
                    var rect = glyph.typographicBounds.rect.offsetBy(dx: origin.x, dy: origin.y)
                    rect.origin.y = row.minY
                    rect.size.height = row.height
                    if let last = cells.last, last.line == lineNumber, last.range == composed {
                        cells[cells.count - 1].rect = last.rect.union(rect)
                    } else {
                        cells.append(Cell(range: composed, rect: rect, rtl: run.layoutDirection == .rightToLeft, line: lineNumber))
                    }
                }
            }
        }
        cells.sort { $0.range.location < $1.range.location }
    }

    func caret(_ index: Int) -> CGRect {
        guard let cell = cells.last(where: { $0.range.location <= index }) ?? cells.first else { return emptyCaret }
        let x = index >= NSMaxRange(cell.range) ? cell.trailing : cell.leading
        return CGRect(x: x, y: cell.rect.minY, width: 0, height: cell.rect.height)
    }

    func index(at p: CGPoint) -> Int {
        guard let near = cells.min(by: { abs($0.rect.midY - p.y) < abs($1.rect.midY - p.y) }) else { return 0 }
        var closest = 0, distance = CGFloat.infinity
        for c in cells where c.line == near.line {
            for (x, i) in [(c.leading, c.range.location), (c.trailing, NSMaxRange(c.range))] {
                if abs(x - p.x) < distance { closest = i; distance = abs(x - p.x) }
            }
        }
        return closest
    }

    func vertical(_ index: Int, down: Bool) -> Int {
        let r = caret(index)
        let rows = cells.filter { down ? $0.rect.midY > r.maxY : $0.rect.midY < r.minY }
        guard let next = rows.min(by: { abs($0.rect.midY - r.midY) < abs($1.rect.midY - r.midY) }) else {
            return down ? cells.map { NSMaxRange($0.range) }.max() ?? 0 : 0
        }
        return self.index(at: CGPoint(x: r.minX, y: next.rect.midY))
    }
}

struct SlideLayoutKey: PreferenceKey {
    static let defaultValue = SlideTextLayout()
    static func reduce(value: inout SlideTextLayout, nextValue: () -> SlideTextLayout) { value = nextValue() }
}

/// Measure at design size. Keeping the layout query separate means the visible slide
/// follows the same rendering path whether the insertion point is active or not.
struct SlideTextLayoutReader: View {
    var element: SlideElement
    var style: TextStyle
    var box: Box

    var body: some View {
        Group {
            if let scroll = style.scroll, !(element.source != nil && element.sourceFillsText) {
                ScrollingText(element: element, style: style, scroll: scroll, size: box.rect.size, live: false)
            } else {
                StyledText(text: element.text, style: style, spans: element.spans)
                    .padding(element.fill == nil ? 0 : 16)
            }
        }
        .frame(width: box.w, height: box.h, alignment: style.frameAlignment)
        .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
            GeometryReader { proxy in
                Color.clear.preference(key: SlideLayoutKey.self, value:
                    SlideTextLayout(style.scroll == nil ? layouts.last : layouts.first, proxy: proxy, element: element, style: style))
            }
        }
        .hidden()
        .allowsHitTesting(false)
    }
}

private extension NSString {
    var paragraphRanges: [NSRange] {
        var ranges: [NSRange] = []
        var start = 0
        while start < length {
            var end = 0, contents = 0
            getParagraphStart(nil, end: &end, contentsEnd: &contents, for: NSRange(location: start, length: 0))
            ranges.append(NSRange(location: start, length: contents - start))
            start = end
        }
        if ranges.last.map({ NSMaxRange($0) }) != length { ranges.append(NSRange(location: length, length: 0)) }
        return ranges
    }
}
