import Foundation
import CoreGraphics

/// The Scripture Wave feed: a screen that shows nothing but the live Bible slide, drawn as the Wave lower bar on a
/// clear picture, so OBS or a switcher can lay it over a camera. The bar's design is the church's own
/// ("05 Wave" in its overlay chooser); the measurements are in `ScriptureWaveLayout`.
///
/// Everything here works from the slide that is live (`Live.shared.slide`), never from what is selected or
/// being edited, so looking through a service can't put words on air. A slide counts as scripture when the
/// Bible made it (`Slide.scripture`), or when it is in a Scripture presentation and carries its own reference;
/// nothing else is ever read as a verse.
enum ScriptureWave {
    /// The screen's name, and its NDI source's, when the Screens page adds it.
    static let screenName = "Scripture Wave"

    /// How solid the bar's background is when a screen doesn't say: the look the church approved, which its
    /// chooser called 25% transparency.
    static let defaultOpacity = 0.75
    /// The strengths the Screens page offers. 0.25 is for a church that wants the bar a quarter solid instead.
    static let opacityChoices: [Double] = [1, 0.75, 0.5, 0.25]

    static func opacity(of screen: ScreenConfig?) -> Double {
        min(1, max(0.05, screen?.plateOpacity ?? defaultOpacity))
    }

    /// "75% solid (25% see-through)": both numbers, since the chooser named the see-through one and people say the other.
    static func opacityTitle(_ o: Double) -> String {
        let solid = Int((o * 100).rounded())
        return "\(solid)% solid (\(100 - solid)% see-through)"
    }

    // MARK: Reading a slide

    /// A Bible slide as the bar shows it.
    struct Reading: Equatable {
        var book: String            // "Psalm", "1 Corinthians"; drawn in capitals
        var passage: String         // "107:20", "13:4–7", or "23" for a whole chapter
        var translation: String     // the short name the slide gives; empty when it gives none (never guessed)
        var body: String            // the slide's words as they are now, without its reference line
        var words: Int              // the count the size comes from: the whole verse's, for a divided verse
        var reference: String { passage.isEmpty ? book : book + " " + passage }
    }

    enum Outcome: Equatable {
        case reading(Reading)
        case notScripture               // a song, a message: the bar stays clear, and that is no fault
        case problem(String)            // scripture the bar can't show; the words say why
    }

    static func wordCount(_ s: String) -> Int { s.split(whereSeparator: \.isWhitespace).count }

    /// The size the verse is drawn at, as a share of full size, from how many words the whole verse has.
    static let barSizes = [100, 95, 90, 81, 72]
    static func percent(words: Int) -> Int {
        barSizes[words >= 80 ? 4 : words >= 60 ? 3 : words >= 41 ? 2 : words >= 25 ? 1 : 0]
    }
    static func sidePercent(words: Int) -> Int { words >= 60 ? 85 : words >= 41 ? 90 : words >= 25 ? 95 : 100 }

    private static let referencePattern = try? NSRegularExpression(
        pattern: #"^((?:[1-3] ?)?\p{L}[\p{L}\p{M} ]*?) +(\d+(?::\d+)?(?: ?[–—-] ?\d+(?::\d+)?)?)$"#)

    /// A reference in two parts, the book and its numbers: "1 Corinthians 13:4–7" is ("1 Corinthians", "13:4–7").
    /// Nil for anything that isn't a book of the Bible followed by a chapter, a verse or a range.
    /// `recorded`: the Bible wrote this reference, so its book isn't looked up.
    static func parseReference(_ text: String, recorded: Bool = false) -> (book: String, passage: String)? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard let m = referencePattern?.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
              let b = Range(m.range(at: 1), in: t), let n = Range(m.range(at: 2), in: t) else { return nil }
        let book = t[b].trimmingCharacters(in: .whitespaces)
        guard recorded || isBook(book) else { return nil }
        let passage = t[n].replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "-", with: "–").replacingOccurrences(of: "—", with: "–")
        return (book, passage)
    }

    /// True for the name of a book the Bible has, as the app prints it or as people shorten it.
    private static func isBook(_ name: String) -> Bool {
        Bible.kjv.bookIndex(name) != nil || Bible.current.bookIndex(name) != nil
    }

    /// The marks a translation's short name can have beside its letters and digits: "NIV-UK", "NASB'95".
    private static let nameMarks = Set("-–'’.&/_()®™")

    /// A slide's last line when it is a reference: the line the Bible wrote for this slide, whatever its
    /// translation is called (an added Bible can have any name), or a reference alone or followed by a
    /// translation's short name in one word ("John 3:16 NIV-UK").
    private static func referenceLine(_ line: String, tag: ScriptureSource?) -> (book: String, passage: String, translation: String?)? {
        let t = line.trimmingCharacters(in: .whitespaces)
        if let r = parseReference(t) { return (r.book, r.passage, nil) }
        if let tag, !tag.translation.isEmpty, t == tag.reference + " " + tag.translation, let r = parseReference(tag.reference, recorded: true) {
            return (r.book, r.passage, tag.translation)
        }
        guard let cut = t.lastIndex(of: " ") else { return nil }
        let short = t[t.index(after: cut)...]
        guard !short.isEmpty, short.count <= 12, short.allSatisfy({ $0.isLetter || $0.isNumber || nameMarks.contains($0) }), short.contains(where: \.isLetter),
              let r = parseReference(String(t[..<cut])) else { return nil }
        return (r.book, r.passage, String(short))
    }

    /// What the bar shows for a slide of a presentation.
    static func reading(of slide: Slide, in p: Presentation) -> Outcome {
        let tag = slide.scripture
        guard tag != nil || p.kind == .scripture else { return .notScripture }
        let texts = slide.elements.filter { $0.kind == .text && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map(\.text)
        guard !texts.isEmpty else { return .problem("This Bible slide has no words.") }

        // The words: the box that ends in a reference line, or the only box there is.
        var body = "", found: (book: String, passage: String, translation: String?)?
        for t in texts {
            guard let cut = t.lastIndex(of: "\n"), let line = referenceLine(String(t[t.index(after: cut)...]), tag: tag) else { continue }
            body = String(t[..<cut]); found = line
            break
        }
        if found == nil {
            guard texts.count == 1 else { return .problem("This Bible slide has more than one box of words, and none ends with its reference.") }
            body = texts[0]
        }
        body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return .problem("This Bible slide has no words.") }
        // A verse's slide reused for other words, its reference line gone, isn't that verse any more.
        if found == nil, p.kind != .scripture, let tag, !stillSays(body, tag) { return .notScripture }

        // The reference: the slide's own last line when it has one, else what the Bible recorded, else its label.
        let book: String, passage: String
        var translation = tag?.translation ?? ""
        if let f = found {
            book = f.book; passage = f.passage
            if let t = f.translation { translation = t }
        } else if let r = parseReference(tag?.reference ?? slide.label, recorded: tag != nil) ?? parseReference(slide.label) {
            book = r.book; passage = r.passage
        } else {
            return .problem("This Bible slide doesn't say which verse it is.")
        }
        let count = wordsOfWholeVerse(slide, in: p) ?? bodyWords(body, tag: tag, passage: passage)
        return .reading(Reading(book: book, passage: passage, translation: translation, body: body, words: count))
    }

    /// Whether at least half of these words are in the verse a slide was made from. True when that can't be looked up.
    private static func stillSays(_ body: String, _ tag: ScriptureSource) -> Bool {
        guard let verses = try? (Bible.named(tag.translation) ?? .kjv).passages(tag.reference).flatMap(\.verses) else { return true }
        func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter }.map(String.init) }
        let verse = Set(verses.flatMap { words($0.text) }), now = words(body)
        return now.isEmpty || now.filter(verse.contains).count * 2 >= now.count
    }

    /// A slide's own words counted, without the verse numbers the Bible wrote into them.
    static func bodyWords(_ body: String, tag: ScriptureSource?, passage: String) -> Int {
        var tokens = body.split(whereSeparator: \.isWhitespace).map(String.init)
        if let numbers = tag?.numbers {
            for n in numbers { if let i = tokens.firstIndex(of: String(n)) { tokens.remove(at: i) } }
        } else if tag == nil, let first = tokens.first, first == firstVerse(passage) {
            // A slide from before sources were kept, made with verse numbers: it opens with its own verse's number.
            tokens.removeFirst()
        }
        return tokens.count
    }

    /// The verse a passage starts at: "16" for "3:16–18". Nil for a whole chapter.
    private static func firstVerse(_ passage: String) -> String? {
        guard let colon = passage.firstIndex(of: ":") else { return nil }
        let digits = passage[passage.index(after: colon)...].prefix(while: \.isNumber)
        return digits.isEmpty ? nil : String(digits)
    }

    /// For a slide that is one piece of a divided verse, the whole verse's word count, so every piece is drawn
    /// at one size: the pieces' words as they are now when all of them are still there, else the count kept
    /// when the verse was divided. Nil for a slide that is a verse (or several) by itself.
    private static func wordsOfWholeVerse(_ slide: Slide, in p: Presentation) -> Int? {
        if let tag = slide.scripture, let id = tag.split {
            let pieces = p.groups.flatMap(\.slides).filter { $0.scripture?.split == id }
            guard pieces.count > 1, pieces.count == tag.parts else { return tag.words > 0 ? tag.words : nil }
            return pieces.reduce(0) { $0 + ownWords($1) }
        }
        guard let run = untaggedRun(slide, in: p) else { return nil }
        return p.groups[run.group].slides[run.slides].reduce(0) { $0 + ownWords($1) }
    }

    /// Before sources were kept, a divided verse's pieces sat side by side under one label: where the pieces of
    /// this slide's verse are. Nil when the slide has a source, or is a verse by itself.
    private static func untaggedRun(_ slide: Slide, in p: Presentation) -> (group: Int, slides: ClosedRange<Int>)? {
        guard slide.scripture == nil, p.kind == .scripture else { return nil }
        for (gi, g) in p.groups.enumerated() {
            guard let i = g.slides.firstIndex(where: { $0.id == slide.id }) else { continue }
            let label = slide.label.trimmingCharacters(in: .whitespaces)
            guard !label.isEmpty, parseReference(label) != nil else { return nil }
            func same(_ s: Slide) -> Bool { s.scripture == nil && s.label.trimmingCharacters(in: .whitespaces) == label }
            var a = i, z = i
            while a > 0, same(g.slides[a - 1]) { a -= 1 }
            while z + 1 < g.slides.count, same(g.slides[z + 1]) { z += 1 }
            return a == z ? nil : (gi, a...z)
        }
        return nil
    }

    /// One slide's own words, without its reference line or generated verse numbers.
    private static func ownWords(_ s: Slide) -> Int {
        for e in s.elements where e.kind == .text {
            let t = e.text
            if let cut = t.lastIndex(of: "\n"), let line = referenceLine(String(t[t.index(after: cut)...]), tag: s.scripture) {
                return bodyWords(String(t[..<cut]), tag: s.scripture, passage: line.passage)
            }
        }
        let passage = parseReference(s.scripture?.reference ?? s.label)?.passage ?? ""
        return bodyWords(s.plainText, tag: s.scripture, passage: passage)
    }

    // MARK: What is on air

    /// Everything the bar draws, as plain values taken at one moment.
    struct Content: Equatable {
        var reading: Reading
        var percent: Int
        var opacity: Double
        var left = false
    }

    enum State: Equatable {
        case show(Content)
        case clear(String)              // nothing to show, and why, in the operator's words
        case fault(String)              // scripture is live but can't be shown: the picture stays clear

        var content: Content? { if case .show(let c) = self { return c }; return nil }
        var isClear: Bool { if case .clear = self { return true }; return false }
    }

    static func fitted(_ r: Reading, opacity: Double, lines: Int?, left: Bool = false) -> Content {
        fittedLayout(r, opacity: opacity, lines: lines, left: left).content
    }

    /// The reading laid out at the size it is drawn. Auto preserves the approved word-count sizing. A line
    /// target never truncates the verse.
    static func fittedLayout(_ r: Reading, opacity: Double, lines: Int?, left: Bool = false) -> ScriptureWaveLayout {
        var c = Content(reading: r, percent: percent(words: r.words), opacity: opacity, left: left)
        if left {
            let target = lines ?? 9
            let start = lines == nil ? sidePercent(words: r.words) : 100
            var layout: ScriptureWaveLayout?
            for size in [100, 95, 90, 85] where size <= start {
                c.percent = size
                let l = ScriptureWaveLayout(c)
                layout = l
                if l.fits && l.lines.count <= target { break }
            }
            return layout ?? ScriptureWaveLayout(c)
        }
        if let lines, (2...6).contains(lines) {
            // Only the count is needed to choose the size; the lines are evened out once, at the size chosen.
            c.percent = barSizes.first { ScriptureWaveLayout.lineCount(r.body, percent: $0) <= lines } ?? barSizes[barSizes.count - 1]
        }
        return ScriptureWaveLayout(c)
    }

    /// What a Scripture Wave screen shows now. Only the live slide counts.
    @MainActor static func liveState(for screen: ScreenConfig) -> State {
        let live = Live.shared, store = Store.shared
        guard store.liveLook(for: screen.id).layers.contains(.slide) else { return .clear("This look leaves slides off this screen.") }
        guard let cue = live.slide, let ps = live.playSlide(cue), let p = live.presentation(for: cue) else { return .clear("No slide is live.") }
        return state(of: ps.slide, in: p, opacity: opacity(of: screen), lines: screen.waveLeft == true ? screen.waveSideLines : screen.waveLines, left: screen.waveLeft == true)
    }

    /// What the bar would show for a slide, live or not: the same answer the output gives.
    static func state(of slide: Slide, in p: Presentation, opacity: Double = defaultOpacity, lines: Int? = nil, left: Bool = false) -> State {
        switch reading(of: slide, in: p) {
        case .notScripture: return .clear("The live slide isn't scripture.")
        case .problem(let why): return .fault(why)
        case .reading(let r):
            let layout = fittedLayout(r, opacity: opacity, lines: lines, left: left)
            guard layout.fits else {
                return .fault("\(r.reference) is too long for the bar. Split the slide into shorter ones.")
            }
            return .show(layout.content)
        }
    }

    /// Says once, in the activity log, when live scripture can't be shown, and once when it can again.
    @MainActor static func note(_ state: State, screen: UUID) {
        var line: String?
        if case .fault(let why) = state { line = why }
        guard noted[screen] ?? nil != line else { return }
        noted[screen] = line
        Live.shared.log("Scripture Wave: " + (line.map { "nothing sent. " + $0 } ?? "ready"))
    }
    @MainActor private static var noted: [UUID: String?] = [:]

    // MARK: Setting up

    /// Adds the Scripture Wave screen, sending to the network with alpha. Run again, it changes nothing: the
    /// screen it made is found by what it draws, whatever it has been renamed to, and one that was turned off
    /// stays off.
    @MainActor @discardableResult static func setUp() -> UUID {
        let store = Store.shared
        if let s = store.show.screens.first(where: { $0.content == .scriptureWave }) { return s.id }
        var sc = ScreenConfig(name: screenName, role: .audience)
        sc.output = .ndi(name: screenName, alpha: true)
        sc.content = .scriptureWave
        sc.lightsShare = "off"                       // a key for the stream, not a picture of the room
        store.editShow { $0.screens.append(sc) }
        OutputWindows.shared.sync()
        return sc.id
    }

    // MARK: Checking a service before it goes to air

    /// A Bible slide that needs a look before the service: too long for the bar, unreadable, or tall.
    struct Finding: Identifiable, Equatable {
        enum Kind: Equatable { case tooLong, unreadable(String), tall(lines: Int, height: Double) }
        var id: UUID { slideID }
        var slideID: UUID
        var presentationID: UUID
        var title: String               // "Esther 8:9 KJV", or the presentation's name when the slide doesn't say
        var kind: Kind
        var mustFix: Bool { if case .tall = kind { return false }; return true }
    }

    /// A bar this much of the picture's height or more is worth a look, though it fits.
    static let tallShare = 1.0 / 3

    /// Every Bible slide in the presentations given, in order, that won't show or shows tall. `total` is how
    /// many Bible slides were looked at.
    static func check(_ presentations: [Presentation], lines: Int? = nil, left: Bool = false) -> (findings: [Finding], total: Int) {
        var out: [Finding] = [], total = 0
        for p in presentations {
            for s in p.groups.flatMap(\.slides) where s.enabled {
                switch reading(of: s, in: p) {
                case .notScripture: continue
                case .problem(let why):
                    total += 1
                    out.append(Finding(slideID: s.id, presentationID: p.id, title: s.label.isEmpty ? p.name : s.label, kind: .unreadable(why)))
                case .reading(let r):
                    total += 1
                    let layout = fittedLayout(r, opacity: defaultOpacity, lines: lines, left: left)
                    let title = r.reference + (r.translation.isEmpty ? "" : " " + r.translation)
                    if !layout.fits {
                        out.append(Finding(slideID: s.id, presentationID: p.id, title: title, kind: .tooLong))
                    } else if !left && layout.plate.height >= ScriptureWaveLayout.frame.height * tallShare {
                        out.append(Finding(slideID: s.id, presentationID: p.id, title: title, kind: .tall(lines: layout.lines.count, height: layout.plate.height)))
                    }
                }
            }
        }
        return (out, total)
    }

    /// The presentations the services use, each once, in service order.
    @MainActor static func serviceReadings() -> [Presentation] {
        let store = Store.shared
        var seen = Set<UUID>(), out: [Presentation] = []
        for pl in store.show.playlists {
            for item in pl.items {
                guard case .presentation(let id) = item.kind, !seen.contains(id), let p = store.presentation(id) else { continue }
                seen.insert(id); out.append(p)
            }
        }
        return out
    }

    // MARK: Splitting a long verse at its clauses

    /// A verse's words in the fewest pieces that each fit the standard bar, cut only where a clause ends (after
    /// a full stop, comma, semicolon, colon, question or exclamation mark, or a dash), and as even as that
    /// allows. One piece when the words already fit. A clause too long by itself is cut between words.
    /// `percent` is the size every piece is drawn at: the whole verse's.
    static func clauseSplits(_ body: String, percent: Int) -> [String] {
        clauseSplits(body) { ScriptureWaveLayout.verseHeight(of: $0, percent: percent) <= ScriptureWaveLayout.verseLimit + 0.5 }
    }

    /// `clauseSplits` for any layout: `fits` says whether a run of words fits by itself.
    static func clauseSplits(_ body: String, fits: (String) -> Bool) -> [String] {
        let text = body.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty else { return [] }
        if fits(text) { return [text] }

        // Clauses, each keeping the mark that ends it. A clause that can't fit alone is cut between words.
        var clauses: [String] = []
        var cur = ""
        for word in text.split(separator: " ") {
            cur += (cur.isEmpty ? "" : " ") + word
            let end = word.trimmingCharacters(in: CharacterSet(charactersIn: "\"'’”)"))
            if let last = end.last, ".,;:?!—–".contains(last) { clauses.append(cur); cur = "" }
        }
        if !cur.isEmpty { clauses.append(cur) }
        clauses = clauses.flatMap { c -> [String] in
            guard !fits(c) else { return [c] }
            var parts: [String] = [], piece = ""
            for word in c.split(separator: " ") {
                let longer = piece.isEmpty ? String(word) : piece + " " + word
                if !piece.isEmpty, !fits(longer) { parts.append(piece); piece = String(word) } else { piece = longer }
            }
            if !piece.isEmpty { parts.append(piece) }
            return parts
        }

        // The fewest pieces, then the split of that many whose longest piece is shortest.
        let n = clauses.count
        func joined(_ a: Int, _ z: Int) -> String { clauses[a..<z].joined(separator: " ") }
        var ok = Array(repeating: Array(repeating: false, count: n + 1), count: n + 1)
        for a in 0..<n { for z in (a + 1)...n { ok[a][z] = fits(joined(a, z)); if !ok[a][z] { break } } }
        let far = Int.max / 2
        // best[k][i]: the longest piece's length when the first i clauses make k pieces; `from` is where the last piece starts.
        var best = Array(repeating: Array(repeating: far, count: n + 1), count: n + 1)
        var from = Array(repeating: Array(repeating: 0, count: n + 1), count: n + 1)
        best[0][0] = 0
        var pieces = 0
        for k in 1...n {
            for i in k...n {
                for j in (k - 1)..<i where ok[j][i] && best[k - 1][j] < far {
                    let longest = max(best[k - 1][j], joined(j, i).count)
                    if longest < best[k][i] { best[k][i] = longest; from[k][i] = j }
                }
            }
            if best[k][n] < far { pieces = k; break }
        }
        guard pieces > 0 else { return clauses }
        var out: [String] = [], i = n
        for k in stride(from: pieces, to: 0, by: -1) { let j = from[k][i]; out.insert(joined(j, i), at: 0); i = j }
        return out
    }

    /// A long Bible slide as several, cut at its clauses so each fits the layout it is shown in: the standard
    /// bar (`lines` is its line target), or the left panel. Each new slide keeps the first's look and reference
    /// line, and records that it is a piece of one verse, so all of them are sized by the whole verse. A slide
    /// that is already a piece stays with the other pieces. Nil when the slide isn't scripture or already fits.
    static func split(_ slide: Slide, in p: Presentation, lines: Int? = nil, left: Bool = false) -> [Slide]? {
        guard case .reading(let r) = reading(of: slide, in: p) else { return nil }
        let pieces = clauseSplits(r.body) { words in
            var piece = r
            piece.body = words
            let layout = fittedLayout(piece, opacity: defaultOpacity, lines: lines, left: left)
            return layout.fits && (left || layout.verseHeight <= ScriptureWaveLayout.verseLimit + 0.5)
        }
        guard pieces.count > 1, let at = slide.elements.firstIndex(where: { $0.kind == .text && $0.text.contains(r.body.prefix(12)) })
                ?? slide.elements.firstIndex(where: { $0.kind == .text }) else { return nil }
        let whole = slide.elements[at].text
        // The reference line under the words, kept as it is written.
        var tail = ""
        if let cut = whole.lastIndex(of: "\n"), referenceLine(String(whole[whole.index(after: cut)...]), tag: slide.scripture) != nil { tail = String(whole[cut...]) }
        let id = slide.scripture?.split ?? UUID()
        let others = (slide.scripture?.parts ?? 1) - 1, first = slide.scripture?.part ?? 1
        var numbers = (slide.scripture?.numbers ?? [])[...]
        // Each word keeps its own look: the verse's in turn, the reference line's in every piece.
        let end = wordCount(tail), total = wordCount(whole), same = pieces.reduce(end) { $0 + wordCount($1) } == total
        var word = 0
        return pieces.enumerated().map { i, piece in
            var s = slide
            // The picture stays on every piece, so each has it however it is come to; a sound plays once.
            if i > 0 { s.id = UUID(); s.notes = ""; s.actions = []; s.audio = nil }
            // A picture or a loop carries on behind every piece; what plays once would start again.
            if i > 0, let m = s.media, m.kind == .audio || (m.kind == .video && m.endBehavior != .loop) { s.media = nil }
            s.elements[at].text = piece + tail
            let n = wordCount(piece)
            s.elements[at].spans = same ? RichText.cut(slide.elements[at].spans, of: whole, words: Array(word..<(word + n)) + Array((total - end)..<total), to: piece + tail) : nil
            word += n
            if i > 0 { s.elements[at].id = UUID() }
            var tag = slide.scripture ?? ScriptureSource(reference: r.reference, translation: r.translation)
            tag.words = r.words
            // Each verse number stays with the piece it is written in, so it is never counted as a word.
            let tokens = Set(piece.split(separator: " ").map(String.init))
            let here = numbers.prefix { tokens.contains(String($0)) }
            numbers = numbers.dropFirst(here.count)
            tag.numbers = here.isEmpty ? nil : Array(here)
            tag.split = id; tag.part = first + i; tag.parts = others + pieces.count
            s.scripture = tag
            return s
        }
    }

    /// The presentation with one slide split where it is, the other pieces of its verse renumbered to match.
    /// Nil when there is nothing to split.
    static func splitting(slide id: UUID, in presentation: Presentation, lines: Int? = nil, left: Bool = false) -> Presentation? {
        var p = presentation
        guard let g = p.groups.firstIndex(where: { $0.slides.contains { $0.id == id } }),
              let i = p.groups[g].slides.firstIndex(where: { $0.id == id }) else { return nil }
        // Pieces from before sources were kept are given theirs first, or the ones left would forget the rest.
        if let run = untaggedRun(p.groups[g].slides[i], in: p) {
            let verse = UUID(), count = run.slides.count
            var tagged = p.groups[run.group].slides
            for (n, at) in run.slides.enumerated() {
                guard case .reading(let r) = reading(of: tagged[at], in: presentation) else { return nil }
                let opening = r.body.split(whereSeparator: \.isWhitespace).first.map(String.init)
                let number = opening == firstVerse(r.passage) ? opening.flatMap { Int($0) } : nil
                tagged[at].scripture = ScriptureSource(reference: r.reference, translation: r.translation, words: r.words,
                                                       numbers: number.map { [$0] }, split: verse, part: n + 1, parts: count)
            }
            p.groups[run.group].slides = tagged
        }
        let slide = p.groups[g].slides[i]
        guard let made = split(slide, in: p, lines: lines, left: left) else { return nil }
        // Every piece learns the new count, so all of them go on being sized by the same whole verse.
        if let verse = slide.scripture?.split, let was = slide.scripture?.parts, let part = slide.scripture?.part {
            for g in p.groups.indices {
                for i in p.groups[g].slides.indices where p.groups[g].slides[i].scripture?.split == verse {
                    p.groups[g].slides[i].scripture?.parts = was + made.count - 1
                    if let n = p.groups[g].slides[i].scripture?.part, n > part { p.groups[g].slides[i].scripture?.part = n + made.count - 1 }
                }
            }
        }
        p.groups[g].slides.replaceSubrange(i...i, with: made)
        return p
    }

    /// Replaces a long Bible slide with its clause pieces, where it is, as one change that Undo takes back.
    /// Refused while that presentation is on screen, so nothing on air changes under the operator.
    @MainActor @discardableResult static func splitInPlace(slide id: UUID, in presentation: UUID, lines: Int? = nil, left: Bool = false) -> Bool {
        let store = Store.shared, live = Live.shared
        guard live.slide?.presentationID != presentation, live.announcement?.presentationID != presentation,
              let p = store.presentation(presentation), let made = splitting(slide: id, in: p, lines: lines, left: left) else { return false }
        store.update(made)
        return true
    }
}
