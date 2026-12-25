import Foundation
import Observation

// Words formatted one by one: bold, italic, underline, strikethrough, a color, a highlight, a size and a font on
// any run of words, over the text box's own style. The words stay plain in `SlideElement.text` (stage displays, sync,
// search and the remotes read that); `SlideElement.spans` lays the formatting over them. When the words change
// somewhere that doesn't know about formatting (Edit as text, the assistant, a sync), the spans follow the edit:
// what is kept keeps its look, new words take the look of the words before them.

/// A run of words and how it differs from the box's style. Nil means "as the box".
struct TextSpan: Codable, Hashable {
    var text: String
    var bold: Bool? = nil
    var italic: Bool? = nil
    var underline: Bool? = nil
    var strike: Bool? = nil
    var color: RGBA? = nil
    var highlight: RGBA? = nil
    var scale: Double? = nil             // size, as a share of the box's size
    var font: String? = nil

    init(text: String, look: RunLook = RunLook()) {
        self.text = text
        bold = look.bold; italic = look.italic; underline = look.underline; strike = look.strike
        color = look.color; highlight = look.highlight; scale = look.scale; font = look.font
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = (try? c.decode(String.self, forKey: .text)) ?? ""
        bold = try? c.decode(Bool.self, forKey: .bold)
        italic = try? c.decode(Bool.self, forKey: .italic)
        underline = try? c.decode(Bool.self, forKey: .underline)
        strike = try? c.decode(Bool.self, forKey: .strike)
        color = try? c.decode(RGBA.self, forKey: .color)
        highlight = try? c.decode(RGBA.self, forKey: .highlight)
        scale = try? c.decode(Double.self, forKey: .scale)
        font = try? c.decode(String.self, forKey: .font)
    }

    var look: RunLook {
        RunLook(bold: bold, italic: italic, underline: underline, strike: strike, color: color, highlight: highlight, scale: scale, font: font)
    }
}

/// A span's look without its words.
struct RunLook: Hashable {
    var bold: Bool? = nil
    var italic: Bool? = nil
    var underline: Bool? = nil
    var strike: Bool? = nil
    var color: RGBA? = nil
    var highlight: RGBA? = nil
    var scale: Double? = nil
    var font: String? = nil

    var isPlain: Bool { self == RunLook() }
}

enum RichText {
    /// The look of each UTF-16 unit of `text` (NSTextView and NSRange count in those).
    static func looks(_ spans: [TextSpan], text: String) -> [RunLook] {
        let fitted = fit(spans, to: text)
        var out: [RunLook] = []
        out.reserveCapacity(text.utf16.count)
        for s in fitted { out.append(contentsOf: Array(repeating: s.look, count: s.text.utf16.count)) }
        return out
    }

    /// Runs of the same look, merged. Nil when nothing is formatted.
    static func spans(_ text: String, looks: [RunLook]) -> [TextSpan]? {
        let units = Array(text.utf16)
        guard units.count == looks.count, looks.contains(where: { !$0.isPlain }) else { return nil }
        var out: [TextSpan] = []
        var start = 0
        while start < units.count {
            var end = start + 1
            while end < units.count && looks[end] == looks[start] { end += 1 }
            // Never split a surrogate pair.
            if end < units.count, UTF16.isTrailSurrogate(units[end]) { end += 1 }
            let piece = String(utf16CodeUnits: Array(units[start..<end]), count: end - start)
            out.append(TextSpan(text: piece, look: looks[start]))
            start = end
        }
        return out
    }

    /// The spans laid over `text`: as they are when they spell it, else carried across the edit.
    static func fit(_ spans: [TextSpan], to text: String) -> [TextSpan] {
        let joined = spans.map(\.text).joined()
        if joined == text { return spans }
        return reconcile(spans, to: text) ?? [TextSpan(text: text)]
    }

    /// Carries formatting across an edit, however many places it touched: a diff of the old and new words keeps
    /// every unchanged character's look, and new characters take the look of the one before them (or after, at the
    /// very start).
    static func reconcile(_ spans: [TextSpan], to text: String) -> [TextSpan]? {
        let old = Array(spans.map(\.text).joined().utf16)
        var looks: [RunLook] = []
        for s in spans { looks.append(contentsOf: Array(repeating: s.look, count: s.text.utf16.count)) }
        let new = Array(text.utf16)
        let diff = new.difference(from: old)
        var inserted = Set<Int>()
        for change in diff.removals.reversed() {
            if case .remove(let at, _, _) = change, at < looks.count { looks.remove(at: at) }
        }
        for change in diff.insertions {
            if case .insert(let at, _, _) = change {
                let fill = at > 0 && at - 1 < looks.count ? looks[at - 1] : (looks.first ?? RunLook())
                looks.insert(fill, at: min(at, looks.count))
                inserted.insert(at)
            }
        }
        // An insertion at the very start takes the look after it.
        if inserted.contains(0), let next = looks.indices.first(where: { !inserted.contains($0) }) {
            for i in 0..<next { looks[i] = looks[next] }
        }
        guard looks.count == new.count else { return nil }
        return Self.spans(text, looks: looks) ?? []
    }

    /// The looks of some of a text's words, for a slide cut into shorter ones: `at` says which word of `whole` each
    /// word of `text` is. Nil, all plain, when they don't line up.
    static func cut(_ spans: [TextSpan]?, of whole: String, words at: [Int], to text: String) -> [TextSpan]? {
        guard let spans else { return nil }
        func places(_ s: String) -> [Range<Int>] {
            s.split(whereSeparator: \.isWhitespace).map { w -> Range<Int> in
                let r = NSRange(w.startIndex..<w.endIndex, in: s)
                return r.location..<(r.location + r.length)
            }
        }
        let looks = Self.looks(spans, text: whole), from = places(whole), to = places(text)
        guard looks.count == whole.utf16.count, to.count == at.count, at.allSatisfy({ from.indices.contains($0) }) else { return nil }
        var out = Array(repeating: RunLook(), count: text.utf16.count)
        for (n, word) in to.enumerated() {
            let was = from[at[n]]
            for i in 0..<word.count { out[word.lowerBound + i] = looks[was.lowerBound + min(i, was.count - 1)] }
            // The space after a word looks as it did, so a line under several words has no gaps.
            if n + 1 < to.count, was.upperBound < looks.count { for i in word.upperBound..<to[n + 1].lowerBound { out[i] = looks[was.upperBound] } }
        }
        return Self.spans(text, looks: out)
    }

    /// Changes the look of `range` (UTF-16) and returns the new spans.
    static func apply(_ spans: [TextSpan]?, text: String, range: NSRange, _ change: (inout RunLook) -> Void) -> [TextSpan]? {
        var looks = Self.looks(spans ?? [TextSpan(text: text)], text: text)
        let lo = max(0, min(range.location, looks.count)), hi = max(lo, min(range.location + range.length, looks.count))
        for i in lo..<hi { change(&looks[i]) }
        return Self.spans(text, looks: looks)
    }

    /// The look shared by every unit of `range`, for the format bar (a field differs → nil there).
    static func common(_ spans: [TextSpan]?, text: String, range: NSRange) -> RunLook {
        guard let spans else { return RunLook() }
        let looks = Self.looks(spans, text: text)
        let lo = max(0, min(range.location, looks.count)), hi = max(lo, min(range.location + range.length, looks.count))
        let slice = lo < hi ? Array(looks[lo..<hi]) : (lo > 0 ? [looks[lo - 1]] : Array(looks.prefix(1)))
        guard var c = slice.first else { return RunLook() }
        for l in slice.dropFirst() {
            if l.bold != c.bold { c.bold = nil }
            if l.italic != c.italic { c.italic = nil }
            if l.underline != c.underline { c.underline = nil }
            if l.strike != c.strike { c.strike = nil }
            if l.color != c.color { c.color = nil }
            if l.highlight != c.highlight { c.highlight = nil }
            if l.scale != c.scale { c.scale = nil }
            if l.font != c.font { c.font = nil }
        }
        return c
    }
}

/// The words selected while typing on a slide, so the bar above the slide can change only them.
@MainActor @Observable
final class WordPick {
    static let shared = WordPick()
    /// The text box being typed in, and what is selected in it (UTF-16, as NSTextView counts).
    var element: UUID?
    var range = NSRange(location: 0, length: 0)

    func set(_ element: UUID?, _ range: NSRange) {
        if self.element != element { self.element = element }
        if self.range != range { self.range = range }
    }

    /// The part of `text` the bar should change by itself: some of the words, not none and not all of
    /// them. With nothing selected, or everything (as when typing starts), the bar changes the whole box.
    static func part(_ range: NSRange, of text: String) -> NSRange? {
        let length = (text as NSString).length
        guard range.length > 0, range.location >= 0, range.location + range.length <= length, range.length < length else { return nil }
        return range
    }

    /// The selected words of this slide's box, when only they should change.
    func words(in slide: Slide) -> (index: Int, range: NSRange)? {
        guard let id = element, let i = slide.elements.firstIndex(where: { $0.id == id }), slide.elements[i].kind == .text,
              let part = Self.part(range, of: slide.elements[i].text) else { return nil }
        return (i, part)
    }
}

extension RichText {
    /// Bold on a run of words, against the box they are in: nil when it is what the box does anyway.
    static func bold(_ on: Bool, boxWeight: Int) -> Bool? { on == (boxWeight >= 600) ? nil : on }

    /// A size in points for a run of words, as a share of the box's size: nil when it is the box's own.
    static func scale(points: Double, boxSize: Double) -> Double? {
        guard boxSize > 0 else { return nil }
        let share = max(8, points) / boxSize
        return abs(share - 1) < 0.001 ? nil : share
    }
}
