import SwiftUI
import CoreText

/// The Notes feed: a screen that sends the live notes slide as a panel down the left of the picture, for OBS to
/// put beside a camera. Notes are far longer than a verse, so they get a panel of their own and never reach the
/// Scripture Wave bar; a verse that goes live while this feed is on air is shown in the same panel.
///
/// What a notes slide is made of is decided here once, and the feed, the check on the Screens page and Claude's
/// make_notes tool all follow it.
enum StreamNotes {
    /// The screen's name, and its NDI source's, when the Screens page adds it.
    static let screenName = "Notes"

    // MARK: The format

    /// The panel, and the words inside it, on the 1920 by 1080 picture. The camera has the 740 to its right.
    static let panel = CGRect(x: 0, y: 0, width: 1180, height: 1080), headHeight = 132.0
    static let body = CGRect(x: 64, y: 164, width: 1052, height: 868)
    /// The words are drawn as large as fits. Under `readable` they are hard to read on a phone, and the slide
    /// should be split; under `smallest` they are not sent at all.
    static let largest = 64, readable = 36, smallest = 26
    static let headingLimit = 45

    struct Point: Equatable {
        var bullet: Bool
        var key: String             // the opening phrase drawn in gold, with the mark that ends it; empty for none
        var words: String           // what follows it
    }

    struct Page: Equatable {
        var heading: String
        var points: [Point]
    }

    enum State: Equatable {
        case show(Page, size: Int)
        case clear(String)          // nothing to show, and why; the panel is sent without words
        case fault(String)
    }

    private static let bullets = Set("•-–*▪●")

    /// A line of notes: its bullet taken off, and the phrase that opens it, up to the first full stop or colon,
    /// kept apart when more words follow.
    static func point(_ line: String) -> Point {
        var t = line.trimmingCharacters(in: .whitespaces)
        var bullet = false
        if let f = t.first, bullets.contains(f), t.count > 1 {
            let rest = t.dropFirst()
            if f == "•" || f == "▪" || f == "●" || rest.first == " " { bullet = true; t = rest.trimmingCharacters(in: .whitespaces) }
        }
        if let end = t.firstIndex(where: { $0 == "." || $0 == ":" }) {
            let after = t.index(after: end), length = t.distance(from: t.startIndex, to: end)
            // A small letter opens one only as a word being defined ("hupakouo: to listen").
            guard t.first?.isUppercase == true || (t[end] == ":" && ScriptureWave.wordCount(String(t[..<end])) <= 2) else { return Point(bullet: bullet, key: "", words: t) }
            if (4...48).contains(length), after < t.endIndex, t[after] == " " {
                return Point(bullet: bullet, key: String(t[...end]), words: t[after...].trimmingCharacters(in: .whitespaces))
            }
        }
        return Point(bullet: bullet, key: "", words: t)
    }

    /// The heading lines and the rest. A heading is a short first line with no bullet and no full stop, with more
    /// under it. When a numbered line follows ("2. Control") that one is the heading, and the first is the series'.
    static func parts(_ text: String) -> (heading: [String], lines: [String]) {
        var lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        func title(_ l: String) -> Bool { !point(l).bullet && l.count <= headingLimit + 15 && !".,;\"”".contains(l.last ?? ".") }
        func number(_ l: String) -> Int? { l.range(of: #"^\d+[.)] "#, options: .regularExpression).flatMap { Int(l[$0].dropLast(2)) } }
        // A numbered line is a point in a list, not a heading, when the next numbered line carries its count on.
        func inList(_ i: Int) -> Bool {
            guard let n = number(lines[i]) else { return false }
            return lines[(i + 1)...].compactMap(number).first == n + 1
        }
        guard lines.count > 1, title(lines[0]), !inList(0) else { return ([], lines) }
        var heading = [lines.removeFirst()]
        if lines.count > 1, title(lines[0]), number(lines[0]) != nil, !inList(0) { heading.append(lines.removeFirst()) }
        return (heading, lines)
    }

    /// The live slide as the panel shows it. Nil with the reason for one that isn't notes.
    static func page(of slide: Slide, in p: Presentation) -> (page: Page?, why: String) {
        switch ScriptureWave.reading(of: slide, in: p) {
        case .reading(let r):
            return (Page(heading: r.reference + (r.translation.isEmpty ? "" : " " + r.translation), points: r.body.components(separatedBy: .newlines)
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map { Point(bullet: false, key: "", words: $0) }), "")
        case .problem(let why): return (nil, why)
        case .notScripture: break
        }
        guard p.kind == .message || p.kind == .other else { return (nil, "The live slide isn't notes or scripture.") }
        let (heading, lines) = parts(marked(slide))
        guard !lines.isEmpty else { return (nil, "The live slide has no words. Use the Picture scene for pictures.") }
        var title = heading.last ?? p.name
        // Slides side by side under one heading say which of them this is.
        if let own = heading.last, let g = p.groups.first(where: { $0.slides.contains { $0.id == slide.id } }), let i = g.slides.firstIndex(where: { $0.id == slide.id }) {
            func same(_ s: Slide) -> Bool { s.enabled && parts(marked(s)).heading.last == own }
            var a = i, z = i
            while a > 0, same(g.slides[a - 1]) { a -= 1 }
            while z + 1 < g.slides.count, same(g.slides[z + 1]) { z += 1 }
            if z > a { title += " (\(i - a + 1) of \(z - a + 1))" }
        }
        return (Page(heading: title, points: lines.map(point)), "")
    }

    /// A slide's words with the bullets or numbers its List setting draws before each line.
    private static func marked(_ slide: Slide) -> String {
        var s = slide
        for i in s.elements.indices {
            guard let list = s.elements[i].style?.list, list != ListStyle.none else { continue }
            var n = 0
            s.elements[i].text = s.elements[i].text.components(separatedBy: .newlines).map { line in
                guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return line }
                defer { n += 1 }
                return list.marker(n) + line
            }.joined(separator: "\n")
        }
        return words(of: s)
    }

    static func words(of slide: Slide) -> String {
        slide.elements.filter { $0.kind == .text }.map(\.text).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.joined(separator: "\n")
    }

    /// The size the page is drawn at: the largest that fits. Nil when it doesn't fit at the smallest.
    static func size(of page: Page) -> Int? {
        stride(from: largest, through: smallest, by: -1).first { StreamNotesRenderer.height(page.points, size: Double($0)) <= body.height }
    }

    static func state(of slide: Slide, in p: Presentation) -> State {
        let (page, why) = page(of: slide, in: p)
        guard let page else { return .clear(why) }
        guard let size = size(of: page) else { return .fault("\(page.heading) is too long for the panel. Split the slide.") }
        return .show(page, size: size)
    }

    @MainActor static func liveState(for screen: ScreenConfig) -> State {
        let live = Live.shared, store = Store.shared
        guard store.liveLook(for: screen.id).layers.contains(.slide) else { return .clear("This look leaves slides off this screen.") }
        guard let cue = live.slide, let ps = live.playSlide(cue), let p = live.presentation(for: cue) else { return .clear("No slide is live.") }
        return state(of: ps.slide, in: p)
    }

    /// Whether a slide is notes the stream should make room for: a verse has the bar, and a title of a few words
    /// has no need of the panel.
    static let wordsForPanel = 12
    static func callsForPanel(_ slide: Slide, in p: Presentation) -> Bool {
        guard ScriptureWave.reading(of: slide, in: p) == .notScripture, case .show = state(of: slide, in: p) else { return false }
        return ScriptureWave.wordCount(words(of: slide)) >= wordsForPanel
    }

    @MainActor static func liveCallsForPanel(for screen: ScreenConfig) -> Bool {
        let live = Live.shared
        guard Store.shared.liveLook(for: screen.id).layers.contains(.slide),
              let cue = live.slide, let ps = live.playSlide(cue), let p = live.presentation(for: cue) else { return false }
        return callsForPanel(ps.slide, in: p)
    }

    // MARK: Splitting

    /// A slide's words as several slides' words, each readable in the panel and under the same heading. Cut
    /// between points; a point too long by itself is cut where a clause ends. No word is changed or dropped.
    static func split(_ text: String) -> [String] {
        let (heading, lines) = parts(text)
        func fits(_ l: [String]) -> Bool { StreamNotesRenderer.height(l.map(point), size: Double(readable)) <= body.height }
        guard !lines.isEmpty, !fits(lines) else { return [text] }
        let pieces = lines.flatMap { l in
            guard !fits([l]) else { return [l] }
            let mark = point(l).bullet ? "• " : ""
            return ScriptureWave.clauseSplits(mark.isEmpty ? l : String(l.dropFirst()).trimmingCharacters(in: .whitespaces)) { fits([mark + $0]) }.map { mark + $0 }
        }
        var pages: [[String]] = [[]]
        for l in pieces {
            if !pages[pages.count - 1].isEmpty, !fits(pages[pages.count - 1] + [l]) { pages.append([]) }
            pages[pages.count - 1].append(l)
        }
        // The last points moved along while that evens the last two slides out.
        if pages.count > 1 {
            let n = pages.count
            func count(_ i: Int) -> Int { pages[i].reduce(0) { $0 + $1.count } }
            while pages[n - 2].count > 1, let l = pages[n - 2].last, count(n - 1) + l.count <= count(n - 2) - l.count, fits([l] + pages[n - 1]) {
                pages[n - 1].insert(pages[n - 2].removeLast(), at: 0)
            }
        }
        return pages.map { (heading + (heading.isEmpty ? [] : [""]) + [$0.joined(separator: "\n\n")]).joined(separator: "\n") }
    }

    /// Splits a slide of a presentation in place, as one undo step.
    @MainActor static func splitInPlace(slide id: UUID, in presentation: UUID) {
        let store = Store.shared
        if let made = store.presentation(presentation).flatMap({ splitting(slide: id, in: $0) }) { store.update(made) }
    }

    /// The presentation with one slide made into shorter ones where it is, or nil when there is nothing to split. The
    /// first keeps the slide's cues.
    static func splitting(slide id: UUID, in presentation: Presentation) -> Presentation? {
        var p = presentation
        guard let g = p.groups.firstIndex(where: { $0.slides.contains { $0.id == id } }),
              let i = p.groups[g].slides.firstIndex(where: { $0.id == id }) else { return nil }
        let slide = p.groups[g].slides[i], texts = slide.elements.indices.filter { slide.elements[$0].kind == .text && !slide.elements[$0].text.isEmpty }
        let pieces = split(words(of: slide))
        guard pieces.count > 1, texts.count == 1 else { return nil }
        // Each word keeps its own look: the heading's in every piece, the rest in turn.
        let whole = slide.elements[texts[0]].text, head = ScriptureWave.wordCount(parts(whole).heading.joined(separator: " "))
        let counts = pieces.map { ScriptureWave.wordCount($0) - head }, same = head + counts.reduce(0, +) == ScriptureWave.wordCount(whole)
        var at = head
        p.groups[g].slides.replaceSubrange(i...i, with: pieces.enumerated().map { n, words in
            var s = slide
            if n > 0 { s.id = UUID(); s.actions = []; s.audio = nil; for e in s.elements.indices { s.elements[e].id = UUID() } }
            // A picture or a loop carries on behind every piece; what plays once would start again.
            if n > 0, let m = s.media, m.kind == .audio || (m.kind == .video && m.endBehavior != .loop) { s.media = nil }
            s.elements[texts[0]].text = words
            s.elements[texts[0]].spans = same ? RichText.cut(slide.elements[texts[0]].spans, of: whole, words: Array(0..<head) + Array(at..<(at + counts[n])), to: words) : nil
            at += counts[n]
            return s
        })
        return p
    }

    // MARK: Checking a service

    struct Finding: Identifiable, Equatable {
        var id: UUID
        var presentation: UUID
        var title: String
        var words: Int
        var hidden: Bool            // too long to be sent at all, not just small
        var splits: Bool
    }

    /// Notes slides that would be hard to read on a phone, or not sent at all.
    static func check(_ presentations: [Presentation]) -> (findings: [Finding], total: Int) {
        var out: [Finding] = [], total = 0
        for p in presentations where p.kind == .message || p.kind == .other {
            for s in p.groups.flatMap(\.slides) where s.enabled {
                guard s.scripture == nil, let page = page(of: s, in: p).page else { continue }
                total += 1
                let size = size(of: page)
                guard size ?? 0 < readable else { continue }
                out.append(Finding(id: s.id, presentation: p.id, title: page.heading, words: ScriptureWave.wordCount(words(of: s)), hidden: size == nil,
                                   splits: s.elements.filter { $0.kind == .text && !$0.text.isEmpty }.count == 1 && split(words(of: s)).count > 1))
            }
        }
        return (out, total)
    }

    /// Adds the Notes screen, sending over NDI. Run again, it changes nothing.
    @MainActor @discardableResult static func setUp() -> UUID {
        let store = Store.shared
        if let s = store.show.screens.first(where: { $0.content == .notes }) { return s.id }
        var sc = ScreenConfig(name: screenName, role: .audience)
        sc.output = .ndi(name: screenName, alpha: true)
        sc.content = .notes
        sc.lightsShare = "off"
        store.editShow { $0.screens.append(sc) }
        OutputWindows.shared.sync()
        return sc.id
    }
}

/// Draws the Notes panel, in the Wave bar's own colors, wave and typefaces.
enum StreamNotesRenderer {
    private typealias Wave = ScriptureWaveRenderer
    private static let gold = Wave.rgb(0xf6ca81)

    /// The points as one block of type: bullets hang, and each opening phrase is gold.
    private static func text(_ points: [StreamNotes.Point], size: Double) -> CTFramesetter {
        let out = NSMutableAttributedString()
        let plain = ScriptureWaveFonts.font("Manrope", size: size, weight: 660), strong = ScriptureWaveFonts.font("Manrope", size: size, weight: 750)
        for (i, p) in points.enumerated() {
            var indent = p.bullet ? size * 0.95 : 0, line = size * 1.3, gap = i + 1 < points.count ? size * 0.5 : 0
            let tab = [CTTextTabCreate(.left, indent, nil)] as CFArray
            let style = withUnsafePointer(to: &indent) { indent in withUnsafePointer(to: &line) { line in withUnsafePointer(to: &gap) { gap in withUnsafePointer(to: tab) { tab in
                CTParagraphStyleCreate([
                    CTParagraphStyleSetting(spec: .headIndent, valueSize: MemoryLayout<CGFloat>.size, value: indent),
                    CTParagraphStyleSetting(spec: .minimumLineHeight, valueSize: MemoryLayout<CGFloat>.size, value: line),
                    CTParagraphStyleSetting(spec: .maximumLineHeight, valueSize: MemoryLayout<CGFloat>.size, value: line),
                    CTParagraphStyleSetting(spec: .paragraphSpacing, valueSize: MemoryLayout<CGFloat>.size, value: gap),
                    CTParagraphStyleSetting(spec: .tabStops, valueSize: MemoryLayout<CFArray>.size, value: tab),
                ], p.bullet ? 5 : 4)
            } } } }
            func add(_ s: String, _ font: CTFont, _ color: CGColor) {
                guard !s.isEmpty else { return }
                out.append(NSAttributedString(string: s, attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
                    NSAttributedString.Key(kCTParagraphStyleAttributeName as String): style, NSAttributedString.Key(kCTKernAttributeName as String): -size / 90,
                ]))
            }
            if p.bullet { add("•\t", plain, Wave.verseColor) }
            add(p.key, strong, gold)
            add((p.key.isEmpty || p.words.isEmpty ? "" : " ") + p.words + (i + 1 < points.count ? "\n" : ""), plain, Wave.verseColor)
        }
        return CTFramesetterCreateWithAttributedString(out)
    }

    static func height(_ points: [StreamNotes.Point], size: Double) -> Double {
        CTFramesetterSuggestFrameSizeWithConstraints(text(points, size: size), CFRange(), nil, CGSize(width: StreamNotes.body.width, height: 100_000), nil).height
    }

    static func image(_ state: StreamNotes.State, scale: CGFloat) -> CGImage? {
        guard let ctx = Wave.canvas(scale) else { return nil }
        draw(state, in: ctx)
        return ctx.makeImage()
    }

    /// The panel, with its words when there are any. Without them it is still sent, so the picture beside the
    /// camera is never a hole.
    static func draw(_ state: StreamNotes.State, in ctx: CGContext) {
        let p = StreamNotes.panel, head = CGRect(x: 0, y: 0, width: p.width, height: StreamNotes.headHeight)
        ctx.saveGState(); defer { ctx.restoreGState() }
        Wave.quality(ctx)
        ctx.saveGState()
        ctx.clip(to: p)
        Wave.background(ctx, in: p)
        ctx.clip(to: head)
        Wave.wave(ctx, in: CGRect(x: p.maxX - 1128, y: 0, width: 1128, height: head.height))
        ctx.restoreGState()
        ctx.setFillColor(Wave.rgb(0xdceafe, 0.32))
        ctx.fill(CGRect(x: 0, y: head.maxY - 2, width: p.width, height: 2))
        Wave.mark(right: p.maxX - 34, middle: head.midY, width: 72, ctx: ctx)
        guard case .show(let page, let size) = state else { return }

        // The heading in one line, smaller when it is long, ending before the wave.
        let room = 830.0
        func heading(_ size: Double) -> CTLine {
            CTLineCreateWithAttributedString(ScriptureWaveLayout.attributed(page.heading, font: Wave.numerals(ScriptureWaveFonts.font("Fraunces", size: size, weight: 600, opticalSize: size)), tracking: 0, color: gold))
        }
        var line = heading(44), width = CTLineGetTypographicBounds(line, nil, nil, nil)
        if width > room { line = heading(max(26, 44 * room / width)); width = CTLineGetTypographicBounds(line, nil, nil, nil) }
        if width > room, let cut = CTLineCreateTruncatedLine(line, room, .end, CTLineCreateWithAttributedString(ScriptureWaveLayout.attributed("…", font: ScriptureWaveFonts.font("Fraunces", size: 26, weight: 600), tracking: 0, color: gold))) { line = cut }
        var ascent: CGFloat = 0, descent: CGFloat = 0
        CTLineGetTypographicBounds(line, &ascent, &descent, nil)
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.textPosition = CGPoint(x: StreamNotes.body.minX, y: head.midY + (ascent - descent) / 2)
        CTLineDraw(line, ctx)

        // The body is set upright: Core Text lays a frame out from its bottom left, y running up.
        // A short page sits in the middle of the panel; a longer one starts at the top, so slides don't jump about.
        var b = StreamNotes.body
        let used = height(page.points, size: Double(size))
        if used < b.height * 0.6 { b = b.offsetBy(dx: 0, dy: (b.height - used) / 2 - 20) }
        ctx.saveGState()
        ctx.translateBy(x: b.minX, y: b.maxY); ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        CTFrameDraw(CTFramesetterCreateFrame(text(page.points, size: Double(size)), CFRange(), CGPath(rect: CGRect(x: 0, y: -40, width: b.width, height: b.height + 40), transform: nil), nil), ctx)
        ctx.restoreGState()
    }
}

/// What a Notes screen shows now, for a preview, a window or a display.
struct StreamNotesScreen: View {
    var screenID: UUID
    @State private var live = Live.shared
    @State private var store = Store.shared

    var body: some View {
        let state = store.show.screens.first { $0.id == screenID }.map { StreamNotes.liveState(for: $0) } ?? .clear("")
        // Read here so a change to the live slide or its words redraws the panel.
        let _ = live.slide
        let _ = store.presentations
        Canvas(opaque: false, rendersAsynchronously: false) { ctx, size in
            ctx.withCGContext { cg in
                cg.scaleBy(x: size.width / ScriptureWaveLayout.frame.width, y: size.height / ScriptureWaveLayout.frame.height)
                StreamNotesRenderer.draw(state, in: cg)
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
    }
}

/// Tells the camera follower that runs beside OBS when notes go up and when they come down, so the stream can make
/// room for them at once. It is a notification on this Mac alone, and carries only yes or no and how to frame the speaker: no words, no picture.
/// Nothing is sent unless a Notes screen is going out.
@MainActor final class NotesCue {
    static let shared = NotesCue()
    /// A library opened for a test has a name of its own, so trying something out can never move the real stream, nor
    /// another test running beside it.
    nonisolated static let name = "org.hshw.stream-notes" + (ProcessInfo.processInfo.environment["CUESCREENS_LIBRARY"].map { ".test." + $0.utf8.reduce(UInt64(5381)) { $0 &* 33 &+ UInt64($1) }.description } ?? "")
    private(set) var up = false
    private var asked: NSObjectProtocol?
    private var lowering: DispatchWorkItem?

    /// Answers a follower that starts, or finds OBS again, while notes are already up.
    func start() {
        guard asked == nil else { return }
        asked = DistributedNotificationCenter.default().addObserver(forName: .init(Self.name + ".ask"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { NotesCue.shared.post() }
        }
        SpeakerFollow.shared.start()
        post()
    }

    func stop() {
        guard let a = asked else { return }
        DistributedNotificationCenter.default().removeObserver(a)
        asked = nil
        lowering?.cancel(); lowering = nil
        if up { up = false; post() }
        SpeakerFollow.shared.stop()
    }

    /// Says again how things stand, for a follower setting that has changed. Nothing unless a Notes screen is going out.
    func tell() { if asked != nil { post() } }

    /// Up is told at once. Down waits a moment, so going from one notes slide to the next never drops the panel.
    func set(_ on: Bool) {
        guard asked != nil else { return }
        if on {
            lowering?.cancel(); lowering = nil
            if !up { up = true; post() }
        } else if up, lowering == nil {
            let w = DispatchWorkItem { MainActor.assumeIsolated { NotesCue.shared.lowering = nil; NotesCue.shared.up = false; NotesCue.shared.post() } }
            lowering = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
        }
    }

    private func post() {
        DistributedNotificationCenter.default().postNotificationName(.init(Self.name), object: nil,
            userInfo: SpeakerFollow.shared.info.merging(["up": up ? "1" : "0", "pid": String(ProcessInfo.processInfo.processIdentifier)]) { $1 }, deliverImmediately: true)
    }
}
