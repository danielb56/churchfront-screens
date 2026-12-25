import Foundation

/// Finds presentations as someone types: by name first, then by the words on their slides. Capitals, accents and
/// punctuation don't matter, and neither does a space in a name ("way maker" finds Waymaker).
enum LibrarySearch {
    /// How well one matched, best first.
    enum Match: Int, Comparable {
        case name, nameStart, nameWord, inName, nameWords, words, someWords
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
        /// Found by what is on its slides, not by what it is called.
        var byWords: Bool { self >= .words }
    }

    struct Hit {
        var presentation: Presentation
        var match: Match
        /// The line it was found by, when that was the words on a slide.
        var line: String?
    }

    /// The best match first, and by name where two match as well as each other. An empty search finds everything.
    static func hits(_ all: [Presentation], _ query: String) -> [Hit] {
        let q = Folded(query)
        let found: [Hit] = q.text.isEmpty ? all.map { Hit(presentation: $0, match: .name) } : all.compactMap { p in
            if let m = byName(Folded(p.name), q) { return Hit(presentation: p, match: m) }
            return byWords(p, q)
        }
        return found.sorted { a, b in
            a.match != b.match ? a.match < b.match : a.presentation.name.localizedCaseInsensitiveCompare(b.presentation.name) == .orderedAscending
        }
    }

    private static func byName(_ name: Folded, _ q: Folded) -> Match? {
        if name.text == q.text || name.tight == q.tight { return .name }
        if name.text.hasPrefix(q.text) || name.tight.hasPrefix(q.tight) { return .nameStart }
        if name.spaced.contains(" " + q.text) { return .nameWord }
        if name.text.contains(q.text) { return .inName }
        return q.words.count > 1 && q.words.allSatisfy({ name.spaced.contains(" " + $0) }) ? .nameWords : nil
    }

    /// The words as typed on one slide, across its lines, or else all of them somewhere on the same slide.
    private static func byWords(_ p: Presentation, _ q: Folded) -> Hit? {
        var near: Hit?
        for slide in p.groups.lazy.flatMap(\.slides) {
            let text = slide.plainText
            guard !text.isEmpty else { continue }
            let words = Folded(text)
            if words.text.contains(q.text) { return Hit(presentation: p, match: .words, line: line(of: text, q)) }
            if near == nil, q.words.count > 1, q.words.allSatisfy({ words.spaced.contains(" " + $0) }) {
                near = Hit(presentation: p, match: .someWords, line: line(of: text, q))
            }
        }
        return near
    }

    /// The line to show: the one with the search in it, else the one with the most of its words.
    private static func line(of text: String, _ q: Folded) -> String? {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let folded = lines.map(Folded.init)
        if let i = folded.firstIndex(where: { $0.text.contains(q.text) }) { return lines[i] }
        let most = folded.map { l in q.words.filter { l.spaced.contains(" " + $0) }.count }
        guard let top = most.max(), let i = most.firstIndex(of: top) else { return nil }
        return lines[i]
    }

    /// Words made plain to compare: small letters, no accents, no apostrophes, and one space for anything else.
    struct Folded {
        var text: String
        var spaced: String { " " + text }
        var tight: String { text.replacingOccurrences(of: " ", with: "") }
        var words: [Substring] { text.split(separator: " ") }

        init(_ s: String) {
            var out = String.UnicodeScalarView(), gap = false
            for u in s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).unicodeScalars {
                if u == "'" || u == "\u{2019}" || u == "\u{2018}" { continue }
                if CharacterSet.alphanumerics.contains(u) {
                    if gap, !out.isEmpty { out.append(" ") }
                    out.append(u); gap = false
                } else { gap = true }
            }
            text = String(out)
        }
    }
}
