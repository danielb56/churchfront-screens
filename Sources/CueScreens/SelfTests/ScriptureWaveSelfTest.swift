// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit
import SwiftUI
import CoreImage
import CoreVideo
import ImageIO
import NDIBridge
import UniformTypeIdentifiers

/// Checks for the Scripture Wave feed (`ScriptureWave`, `ScriptureWaveLayout`, `ScriptureWaveRenderer` and the
/// compositor's path for it). Part of the main regression suite (`BugfixSelfTest`). The verses are from the King
/// James Version; made-up words stand in where only a count matters. Nothing is sent to the network: the
/// outputs are off while the screen exists, and frames are read straight from the compositor.
///
/// With CUESCREENS_WAVE_PICTURES=<folder> the frames it draws are also saved there as PNGs, and each entry of
/// that folder's fixtures.json ([{"name", "book", "passage", "translation", "body", "words", "opacity"}]) is drawn
/// to <name>.png, to lay beside the design.
extension BugfixSelfTest {
    static func scriptureWave(_ check: (String, Bool) -> Void) {
        let store = Store.shared, live = Live.shared
        let pictures = ProcessInfo.processInfo.environment["CUESCREENS_WAVE_PICTURES"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        func words(_ n: Int) -> String { Array(repeating: "mercy", count: n).joined(separator: " ") }
        func scripture(_ slides: [Slide], kind: PresentationKind = .scripture, name: String = "Wave check") -> Presentation {
            Presentation(name: name, kind: kind, groups: [SlideGroup(name: "Reading", color: .white, slides: slides)])
        }
        func reading(_ s: Slide, _ p: Presentation) -> ScriptureWave.Reading? {
            if case .reading(let r) = ScriptureWave.reading(of: s, in: p) { return r }
            return nil
        }
        func shown(_ s: Slide, _ p: Presentation) -> ScriptureWave.Content? { ScriptureWave.state(of: s, in: p).content }

        // MARK: Size from the word count

        check("wave.size.steps", [1, 24, 25, 40, 41, 59, 60, 79, 80, 200].map(ScriptureWave.percent) == [100, 100, 95, 95, 90, 90, 81, 81, 72, 72])
        var boundaries = true
        for (n, pct) in [(24, 100), (25, 95), (40, 95), (41, 90), (59, 90), (60, 81), (79, 81), (80, 72)] {
            let s = Slide.text(words(n) + "\nJohn 3:16 KJV", label: "John 3:16")
            let c = shown(s, scripture([s]))
            boundaries = boundaries && c?.percent == pct && c?.reading.words == n
        }
        check("wave.size.boundaries", boundaries)
        let layout100 = ScriptureWaveLayout(ScriptureWave.Content(reading: .init(book: "John", passage: "3:16", translation: "KJV", body: words(24), words: 24), percent: 100, opacity: 0.75))
        let layout85 = ScriptureWaveLayout(ScriptureWave.Content(reading: .init(book: "John", passage: "3:16", translation: "KJV", body: words(60), words: 60), percent: 85, opacity: 0.75))
        check("wave.size.points", abs(layout100.fontSize - 49) < 0.001 && abs(layout85.fontSize - 41.65) < 0.001
              && abs(ScriptureWaveLayout.verseSize * 0.95 - 46.55) < 0.001 && abs(ScriptureWaveLayout.verseSize * 0.9 - 44.1) < 0.001)

        // MARK: Made by the Bible

        let kjv = Bible.kjv
        if let passages = try? kjv.passages("John 3:16"), let verse = passages.first?.verses.first {
            let p = kjv.presentation(passages)
            let s = p.groups[0].slides[0]
            let count = ScriptureWave.wordCount(verse.text)
            check("wave.bible.source", s.scripture?.reference == "John 3:16" && s.scripture?.translation == "KJV" && s.scripture?.words == count && s.scripture?.split == nil)
            let r = reading(s, p)
            check("wave.bible.reading", r?.book == "John" && r?.passage == "3:16" && r?.translation == "KJV" && r?.body == verse.text && r?.words == count)
            // Its notes hold the whole passage for the stage: none of that is in what the bar shows.
            check("wave.bible.notesKeptOut", !s.notes.isEmpty && r?.body.hasPrefix("16 ") == false)

            // With verse numbers: the number is on the slide and in the bar, but isn't one of the words counted.
            let numbered = kjv.presentation(passages, verseNumbers: true)
            let n = reading(numbered.groups[0].slides[0], numbered)
            check("wave.bible.numberNotCounted", n?.body.hasPrefix("16 ") == true && n?.words == count && numbered.groups[0].slides[0].scripture?.numbers == [16])

            // A slide from before sources were kept: the same words, read back from its own reference line.
            var old = s
            old.scripture = nil
            let legacy = scripture([old])
            let l = reading(old, legacy)
            check("wave.legacy.reading", l?.book == "John" && l?.passage == "3:16" && l?.translation == "KJV" && l?.body == verse.text && l?.words == count)
            var oldNumbered = numbered.groups[0].slides[0]
            oldNumbered.scripture = nil
            check("wave.legacy.numberNotCounted", reading(oldNumbered, scripture([oldNumbered]))?.words == count)
            // The same words in a song are lyrics: only a Scripture presentation or the Bible's own mark makes a verse.
            check("wave.legacy.notInASong", ScriptureWave.reading(of: old, in: scripture([old], kind: .song)) == .notScripture)
            // A Bible slide placed among a message's own slides still goes to the bar.
            let mixed = scripture([Slide.text("Three things to remember", label: "Point 1"), s], kind: .message)
            check("wave.mixed.bibleSlide", reading(s, mixed)?.passage == "3:16"
                  && ScriptureWave.reading(of: mixed.groups[0].slides[0], in: mixed) == .notScripture)

            // Edits: the words as they are now, counted again.
            var edited = s
            edited.elements[0].text = "For God so loved the world\nJohn 3:16 KJV"
            let e = reading(edited, p)
            check("wave.edit.words", e?.body == "For God so loved the world" && e?.words == 6)
            // The reference line taken off the slide: the Bible's record still names the verse and translation.
            var bare = s
            bare.elements[0].text = verse.text
            let b = reading(bare, p)
            check("wave.edit.lineRemoved", b?.passage == "3:16" && b?.translation == "KJV" && b?.body == verse.text)
            var reused = s
            reused.elements[0].text = "Thank you for giving today"
            check("wave.edit.reused", ScriptureWave.reading(of: reused, in: scripture([reused], kind: .message)) == .notScripture)
            check("wave.edit.lineRemovedInNotes", reading(bare, scripture([bare], kind: .message))?.passage == "3:16")
            // The translation retyped on the slide is the one shown.
            var retyped = s
            retyped.elements[0].text = verse.text + "\nJohn 3:16 NKJV"
            check("wave.edit.translationOnSlide", reading(retyped, p)?.translation == "NKJV")
        } else {
            check("wave.bible.source", false)
        }

        // MARK: Translation and reference

        let none = Slide.text(words(8) + "\nJohn 3:16", label: "John 3:16")
        check("wave.translation.neverGuessed", reading(none, scripture([none]))?.translation == "")
        let noLine = Slide.text(words(8), label: "Romans 8:28")
        let nl = reading(noLine, scripture([noLine]))
        check("wave.reference.fromLabel", nl?.book == "Romans" && nl?.passage == "8:28" && nl?.translation == "")
        var other = Slide.text("palabras\nGénesis 1:1 RVX", label: "Génesis 1:1")
        other.scripture = ScriptureSource(reference: "Génesis 1:1", translation: "RVX")
        check("wave.reference.accents", reading(other, scripture([other]))?.book == "Génesis")
        func parsed(_ s: String) -> String? { ScriptureWave.parseReference(s).map { $0.book + "|" + $0.passage } }
        check("wave.reference.parse", parsed("John 3:16") == "John|3:16" && parsed("1 Corinthians 13:4–7") == "1 Corinthians|13:4–7"
              && parsed("Song of Solomon 2:1") == "Song of Solomon|2:1" && parsed("Psalm 23") == "Psalm|23"
              && parsed("Psalms 23:1–24:2") == "Psalms|23:1–24:2" && parsed("john 3:16-18") == "john|3:16–18" && parsed("2 Kings 16:15") == "2 Kings|16:15")
        check("wave.reference.notOne", parsed("Verse 1") == nil && parsed("Welcome home") == nil && parsed("Point 2") == nil
              && parsed("Amen 3:16") == nil && parsed("") == nil && parsed("John") == nil)
        let range = Slide.text(words(30) + "\n1 Corinthians 13:4–7 ESV", label: "1 Corinthians 13:4–7")
        let rr = reading(range, scripture([range]))
        check("wave.reference.rangeAndBook", rr?.book == "1 Corinthians" && rr?.passage == "13:4–7" && rr?.translation == "ESV" && rr?.words == 30)
        // The words' last line only counts as a reference when it is one: a closing line of the verse stays.
        let closing = Slide.text(words(5) + "\nAmen and amen", label: "Psalm 41:13")
        check("wave.reference.lastLineKept", reading(closing, scripture([closing]))?.body == words(5) + "\nAmen and amen")
        // Scripture the bar can't name, or with nothing to say, is not shown, and says why.
        let unnamed = Slide.text(words(6), label: "Slide 1")
        let empty = Slide.text("\nJohn 3:16 KJV", label: "John 3:16")
        var isFault = false
        if case .fault = ScriptureWave.state(of: unnamed, in: scripture([unnamed])) { isFault = true }
        var emptyFault = false
        if case .fault = ScriptureWave.state(of: empty, in: scripture([empty])) { emptyFault = true }
        check("wave.unreadable.cleared", isFault && emptyFault)

        // MARK: A verse divided across slides is one size

        if let passages = try? kjv.passages("Esther 8:9"), let verse = passages.first?.verses.first {
            let whole = ScriptureWave.wordCount(verse.text)
            let divided = kjv.presentation(passages, maxChars: 140)
            let parts = divided.groups[0].slides
            let sizes = parts.compactMap { shown($0, divided)?.percent }
            check("wave.split.bible", parts.count > 2 && sizes.count == parts.count && Set(sizes) == [ScriptureWave.percent(words: whole)]
                  && Set(parts.compactMap { $0.scripture?.split }).count == 1 && parts.allSatisfy { $0.scripture?.words == whole && $0.scripture?.parts == parts.count })
            // The same pieces from before sources were kept: side by side under one label.
            let oldParts = parts.map { s -> Slide in var t = s; t.scripture = nil; return t }
            let oldDivided = scripture(oldParts)
            check("wave.split.legacy", Set(oldParts.compactMap { shown($0, oldDivided)?.percent }) == [ScriptureWave.percent(words: whole)]
                  && oldParts.allSatisfy { reading($0, oldDivided)?.words == whole })
            // An edit to one piece changes the whole verse's count, for every piece.
            var changed = divided
            changed.groups[0].slides[0].elements[0].text = "At once\nEsther 8:9 KJV"
            let fewer = whole - ScriptureWave.wordCount(reading(parts[0], divided)?.body ?? "") + 2
            check("wave.split.recounted", changed.groups[0].slides.allSatisfy { reading($0, changed)?.words == fewer })

            // The whole verse on one slide is long but fits; splitting it at its clauses is the operator's choice.
            let one = kjv.presentation(passages)
            let slide = one.groups[0].slides[0]
            let percent = ScriptureWave.percent(words: whole)
            check("wave.long.fitsWhole", shown(slide, one)?.percent == 72 && ScriptureWaveLayout(shown(slide, one)!).plate.height > ScriptureWaveLayout.baseHeight)
            if let made = ScriptureWave.split(slide, in: one) {
                var after = one
                after.groups[0].slides = made
                let bodies = made.compactMap { reading($0, after)?.body }
                check("wave.clauses.everyWordKept", bodies.joined(separator: " ") == verse.text.split(whereSeparator: \.isWhitespace).joined(separator: " "))
                check("wave.clauses.eachFitsTheBar", made.count > 1 && bodies.allSatisfy { ScriptureWaveLayout.verseHeight(of: $0, percent: percent) <= ScriptureWaveLayout.verseLimit + 0.5 })
                check("wave.clauses.oneSize", made.allSatisfy { shown($0, after)?.percent == percent } && made.first?.id == slide.id
                      && made.allSatisfy { $0.elements[0].text.hasSuffix("\nEsther 8:9 KJV") })
                check("wave.clauses.cutAtClauses", bodies.dropLast().allSatisfy { ",;:.!?—".contains($0.last ?? " ") })
            } else {
                check("wave.clauses.everyWordKept", false)
            }
        } else {
            check("wave.split.bible", false)
        }
        // A verse that fits the bar is never split.
        let short = Slide.text(words(12) + "\nJohn 11:35 KJV", label: "John 11:35")
        check("wave.clauses.shortLeftWhole", ScriptureWave.split(short, in: scripture([short])) == nil
              && ScriptureWave.clauseSplits("He sent his word, and healed them.", percent: 100).count == 1)

        // MARK: Too long for the bar

        let huge = Slide.text((1...40).map { _ in words(11) + "," }.joined(separator: " ") + "\nPsalm 119:1 KJV", label: "Psalm 119:1")
        let hugeP = scripture([huge], name: "Wave check, long")
        var tooLong = false
        if case .fault(let why) = ScriptureWave.state(of: huge, in: hugeP) { tooLong = why.contains("too long") }
        let found = ScriptureWave.check([hugeP, scripture([short])])
        check("wave.overflow.notShown", tooLong && shown(huge, hugeP) == nil)
        check("wave.overflow.reported", found.total == 2 && found.findings.count == 1 && found.findings.first?.kind == .tooLong && found.findings.first?.mustFix == true)
        check("wave.overflow.splitsOffered", (ScriptureWave.split(huge, in: hugeP)?.count ?? 0) > 2)

        // MARK: Where the bar sits

        let base = ScriptureWaveLayout(ScriptureWave.Content(reading: .init(book: "Psalm", passage: "107:20", translation: "KJV", body: "He sent his word, and healed them.", words: 7), percent: 100, opacity: 0.75))
        check("wave.layout.base", base.plate == CGRect(x: 112, y: 1080 - 72 - 191, width: 1696, height: 191) && base.lines.count == 1 && base.fits)
        check("wave.layout.verseWidth", ScriptureWaveLayout.verseWidth == 1077)
        let tall = ScriptureWaveLayout(ScriptureWave.Content(reading: .init(book: "Psalm", passage: "107:20", translation: "KJV", body: words(58), words: 58), percent: 90, opacity: 0.75))
        check("wave.layout.growsUpward", tall.lines.count > 3 && tall.plate.maxY == base.plate.maxY && tall.plate.height == 191 + tall.verseHeight - 156
              && abs(tall.lineHeight - 44.1 * 1.2) < 0.001)
        check("wave.layout.lineBreaksKept", ScriptureWaveLayout.breakLines("one\ntwo", size: 49).count == 2)
        check("wave.fonts", ScriptureWaveFonts.loaded && (CTFontCopyFamilyName(ScriptureWaveLayout.verseFont(49)) as String) == "Manrope")

        // MARK: Kept with the library

        var tagged = Slide.text("x", label: "John 3:16")
        tagged.scripture = ScriptureSource(reference: "John 3:16", translation: "KJV", words: 25, numbers: [16], split: UUID(), part: 1, parts: 2)
        let slideBack = (try? JSONEncoder().encode(tagged)).flatMap { try? JSONDecoder().decode(Slide.self, from: $0) }
        check("wave.saved.slide", slideBack?.scripture == tagged.scripture)
        let olderSlide = try? JSONDecoder().decode(Slide.self, from: Data(#"{"label":"John 3:16","elements":[]}"#.utf8))
        check("wave.saved.olderSlide", olderSlide != nil && olderSlide?.scripture == nil)
        var sc = ScreenConfig(name: "Check")
        sc.content = .scriptureWave; sc.plateOpacity = 0.25
        let screenBack = (try? JSONEncoder().encode(sc)).flatMap { try? JSONDecoder().decode(ScreenConfig.self, from: $0) }
        check("wave.saved.screen", screenBack?.content == .scriptureWave && screenBack?.plateOpacity == 0.25)
        var plainScreen: ScreenConfig?
        if let data = try? JSONEncoder().encode(ScreenConfig(name: "Older")), var obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            obj["content"] = nil; obj["plateOpacity"] = nil
            plainScreen = (try? JSONSerialization.data(withJSONObject: obj)).flatMap { try? JSONDecoder().decode(ScreenConfig.self, from: $0) }
        }
        check("wave.saved.olderScreen", plainScreen != nil && plainScreen?.content == nil && ScriptureWave.opacity(of: plainScreen) == 0.75)
        check("wave.opacity.bothNumbers", ScriptureWave.opacityTitle(0.75) == "75% solid (25% see-through)" && ScriptureWave.opacityTitle(0.25) == "25% solid (75% see-through)"
              && ScriptureWave.opacityChoices.contains(0.75) && ScriptureWave.opacityChoices.contains(0.25))

        // MARK: The screen, and what reaches its feed

        // Outputs off for as long as the screen exists here, so nothing goes to the network.
        let wasShowing = live.showScreens
        let showBefore = store.show
        live.showScreens = false
        OutputWindows.shared.sync()
        live.perform(.clearAll, source: "test")
        let others = store.show.screens.filter { $0.role == .audience }
        let id = ScriptureWave.setUp()
        let again = ScriptureWave.setUp()
        let made = store.show.screens.first { $0.id == id }
        check("wave.setup.once", id == again && store.show.screens.filter { $0.content == .scriptureWave }.count == 1
              && store.show.screens.count == showBefore.screens.count + 1)
        check("wave.setup.ndiWithAlpha", made?.output == .ndi(name: "Scripture Wave", alpha: true) && made?.name == "Scripture Wave" && made?.role == .audience)
        check("wave.setup.outputsOffSendsNothing", NDIOutputs.shared.running[id] == nil)
        // Turned off by the operator, and renamed: setting up again leaves it as they left it.
        store.editShow { s in if let i = s.screens.firstIndex(where: { $0.id == id }) { s.screens[i].enabled = false; s.screens[i].name = "OBS words" } }
        check("wave.setup.staysOff", ScriptureWave.setUp() == id && store.show.screens.first { $0.id == id }?.enabled == false
              && store.show.screens.filter { $0.content == .scriptureWave }.count == 1)
        store.editShow { s in if let i = s.screens.firstIndex(where: { $0.id == id }) { s.screens[i].enabled = true; s.screens[i].name = ScriptureWave.screenName } }

        let reading1 = (try? kjv.passages("John 3:16")).map { kjv.presentation($0, name: "Wave check, John") }
        let reading2 = (try? kjv.passages("Psalm 107:20")).map { kjv.presentation($0, name: "Wave check, Psalm") }
        let song = Presentation(name: "Wave check, song", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [
            Slide.text("Made-up words for a song\nthat is not scripture", label: "Verse 1")])])
        guard let a = reading1, let b = reading2, let screen = store.show.screens.first(where: { $0.id == id }) else {
            check("wave.feed.scripture", false)
            return
        }
        for p in [a, b, song, hugeP] { store.update(p) }
        let comp = FrameCompositor(screenID: id, width: 1920, height: 1080, frameRate: 30, keying: true, straightAlpha: true)
        func frame() -> CVPixelBuffer? { comp.refreshOverlay(); return comp.renderFrame() }
        func state() -> ScriptureWave.State { ScriptureWave.liveState(for: store.show.screens.first { $0.id == id } ?? screen) }

        // Nothing live: clear to the last pixel.
        check("wave.feed.clearAtRest", frame().map(Self.isClear) == true && state().content == nil)
        // Looking through a reading without putting it up never reaches the feed.
        live.focusPresentationID = a.id
        UIState.shared.presentationID = a.id
        check("wave.feed.browsingStaysOff", frame().map(Self.isClear) == true && state().content == nil)

        // A Bible slide goes live: the bar, and only the bar.
        live.perform(.triggerSlide(presentation: a.id, index: 0), source: "test")
        let johnFrame = frame()
        let plate = state().content.map { ScriptureWaveLayout($0).plate } ?? .zero
        let quiet = (x: Int(plate.minX) + 338, y: Int(plate.midY))     // inside the bar, between the rule and the verse
        if let f = johnFrame, plate.height > 0 {
            Self.savePicture(f, "feed-john-3-16", in: pictures)
            check("wave.feed.scripture", state().content?.reading.passage == "3:16" && !Self.isClear(f))
            check("wave.alpha.outsideClear", [(4, 4), (960, 200), (40, 1000), (1900, 540), (960, 1076)].allSatisfy { Self.pixel(f, $0.0, $0.1).a == 0 }
                  && Self.pixel(f, 960, Int(plate.minY) - 60).a == 0)
            let q = Self.pixel(f, quiet.x, quiet.y)
            check("wave.alpha.backgroundThreeQuarters", abs(Int(q.a) - 191) <= 3)
            // The words and the logo are solid.
            check("wave.alpha.wordsSolid", Self.maxAlpha(f, CGRect(x: plate.minX + 360, y: plate.minY + 20, width: 900, height: plate.height - 40)) == 255
                  && Self.maxAlpha(f, CGRect(x: plate.minX + 20, y: plate.minY + 20, width: 280, height: plate.height - 40)) == 255)
            check("wave.alpha.logoSolid", Self.maxAlpha(f, CGRect(x: plate.maxX - 161, y: plate.midY - 50, width: 112, height: 100)) == 255)
            // Straight alpha for NDI: the colour is not dimmed by its alpha. The same pixel from a premultiplied
            // compositor is that colour times alpha.
            let pre = FrameCompositor(screenID: id, width: 1920, height: 1080, frameRate: 30, keying: true)
            pre.refreshOverlay()
            if let pf = pre.renderFrame() {
                let m = Self.pixel(pf, quiet.x, quiet.y)
                let expect = (Double(q.b) * Double(q.a) / 255).rounded()
                check("wave.alpha.straight", q.b > m.b && abs(Double(m.b) - expect) <= 2 && m.a == q.a && q.b >= 30)
            } else {
                check("wave.alpha.straight", false)
            }
        } else {
            check("wave.feed.scripture", false)
        }
        // Screen Setup's rows for it, as the operator sees them, with the services' check open on a long reading.
        if let pictures, let i = store.show.screens.firstIndex(where: { $0.id == id }) {
            let before = store.show.playlists
            store.editShow { s in
                if s.playlists.isEmpty { s.playlists.append(Playlist(name: "Wave check")) }
                s.playlists[0].items += [PlaylistItem(kind: .presentation(a.id)), PlaylistItem(kind: .presentation(hugeP.id))]
            }
            Self.saveView(AnyView(ScreenRow(screen: store.showBinding.screens[i], displays: [], onAssign: { _ in }, onDelete: {})
                .frame(width: 1100).background(Signal.surface).preferredColorScheme(.dark)), "screen-setup-row", in: pictures)
            Self.saveView(AnyView(ScriptureWavePanel(screen: store.showBinding.screens[i], checking: true)
                .padding(16).frame(width: 1100, alignment: .leading).background(Signal.surface).preferredColorScheme(.dark)), "screen-setup-check", in: pictures)
            store.editShow { $0.playlists = before }
        }

        // The other screens show the slide as they always did, and know nothing of the bar.
        check("wave.isolation.otherScreens", others.allSatisfy { o in
            OverlaySnapshot.take(screenID: o.id).slide?.slide.id == a.groups[0].slides[0].id && store.show.screens.first(where: { $0.id == o.id }) == o
        })

        // Changing the layout on the same source must replace every pixel of the old one.
        if let i = store.show.screens.firstIndex(where: { $0.id == id }) {
            let original = store.show.screens[i]
            store.editShow { $0.screens[i].waveLeft = true; $0.screens[i].waveSideLines = 8 }
            check("wave.left.live", state().content?.left == true)
            check("wave.left.frame", frame().map {
                Self.pixel($0, 140, 540).a > 0 && Self.pixel($0, 1400, 940).a == 0 &&
                Self.maxAlpha($0, CGRect(x: 840, y: 0, width: 1080, height: 1080)) == 0
            } == true)
            let data = try? JSONEncoder().encode(store.show.screens[i])
            let saved = data.flatMap { try? JSONDecoder().decode(ScreenConfig.self, from: $0) }
            check("wave.left.saved", saved?.waveLeft == true && saved?.waveSideLines == 8)
            store.editShow { $0.screens[i] = original }
            check("wave.left.restore", frame().map {
                Self.pixel($0, 140, 540).a == 0 && Self.pixel($0, 1400, 940).a > 0
            } == true)
        }

        // The quarter solid choice.
        store.editShow { s in if let i = s.screens.firstIndex(where: { $0.id == id }) { s.screens[i].plateOpacity = 0.25 } }
        if let f = frame() {
            Self.savePicture(f, "feed-john-3-16-quarter", in: pictures)
            check("wave.alpha.backgroundQuarter", abs(Int(Self.pixel(f, quiet.x, quiet.y).a) - 64) <= 3
                  && Self.maxAlpha(f, CGRect(x: plate.minX + 360, y: plate.minY + 20, width: 900, height: plate.height - 40)) == 255)
        } else {
            check("wave.alpha.backgroundQuarter", false)
        }
        store.editShow { s in if let i = s.screens.firstIndex(where: { $0.id == id }) { s.screens[i].plateOpacity = nil } }

        // The next reading replaces it outright: the frame is the second reading's alone.
        live.perform(.triggerSlide(presentation: b.id, index: 0), source: "test")
        let psalmFrame = frame()
        if let f = psalmFrame { Self.savePicture(f, "feed-psalm-107-20", in: pictures) }
        let psalmSum = psalmFrame.map(Self.sum)
        check("wave.feed.nextReading", state().content?.reading.passage == "107:20" && psalmSum != nil && psalmSum != johnFrame.map(Self.sum))
        // Changes faster than a frame: only the last one counts.
        live.perform(.triggerSlide(presentation: a.id, index: 0), source: "test")
        live.perform(.triggerSlide(presentation: b.id, index: 0), source: "test")
        check("wave.feed.rapidLastWins", frame().map(Self.sum) == psalmSum)
        live.perform(.triggerSlide(presentation: a.id, index: 0), source: "test")
        live.perform(.clear(.slide), source: "test")
        check("wave.feed.rapidClearWins", frame().map(Self.isClear) == true)

        // An edit to the live slide's words reaches the feed.
        live.perform(.triggerSlide(presentation: b.id, index: 0), source: "test")
        var b2 = b
        b2.groups[0].slides[0].elements[0].text = "He sent his word\nPsalm 107:20 KJV"
        store.update(b2)
        check("wave.feed.liveEdit", state().content?.reading.body == "He sent his word" && frame().map(Self.sum) != psalmSum)
        store.update(b)

        // Cleared, and every reused buffer is clear: no words left from the frames before.
        var held: [CVPixelBuffer] = []
        for _ in 0..<4 { if let f = comp.renderFrame() { held.append(f) } }
        held = []
        live.perform(.clear(.slide), source: "test")
        comp.refreshOverlay()
        var allClear = true
        for _ in 0..<6 { if let f = comp.renderFrame() { allClear = allClear && Self.isClear(f); held.append(f) } else { allClear = false } }
        held = []
        check("wave.feed.clearedEveryBuffer", allClear)

        // A song, media, an overlay and a message: none of it reaches the feed.
        live.perform(.triggerSlide(presentation: song.id, index: 0), source: "test")
        live.perform(.playMedia(MediaRef(path: "#C02020", kind: .color)), source: "test", joining: true)
        if let prop = store.show.props.first { live.props = [prop.id] }
        if let msg = store.show.messages.first { live.message = Live.LiveMessage(id: msg.id, text: "Car park") }
        TestPatterns.shared.set(id, .grid)
        check("wave.feed.onlyScripture", frame().map(Self.isClear) == true && state() == .clear("The live slide isn't scripture."))
        TestPatterns.shared.clear()
        // Scripture again, with all of that still up: the frame is the reading's alone, as before.
        live.perform(.triggerSlide(presentation: b.id, index: 0), source: "test")
        check("wave.feed.nothingLeaksIn", frame().map(Self.sum) == psalmSum)

        // A look that leaves slides off this screen keeps the feed clear.
        let lookID = store.currentLook.id
        store.editShow { s in
            if let i = s.looks.firstIndex(where: { $0.id == lookID }) { s.looks[i].screens[id] = ScreenLook(layers: [.media, .props]) }
        }
        check("wave.feed.lookHidesIt", frame().map(Self.isClear) == true)
        store.editShow { s in if let i = s.looks.firstIndex(where: { $0.id == lookID }) { s.looks[i].screens[id] = nil } }

        // Too long for the bar: nothing is sent, and nothing is cut short.
        live.perform(.triggerSlide(presentation: hugeP.id, index: 0), source: "test")
        var liveFault = false
        if case .fault = state() { liveFault = true }
        check("wave.feed.tooLongSendsNothing", liveFault && frame().map(Self.isClear) == true)

        // Splitting where it is: refused while that reading is on screen, done when it isn't, and one Undo back.
        check("wave.splitInPlace.refusedOnScreen", ScriptureWave.splitInPlace(slide: huge.id, in: hugeP.id) == false)
        live.perform(.clearAll, source: "test")
        let did = ScriptureWave.splitInPlace(slide: huge.id, in: hugeP.id)
        let now = store.presentation(hugeP.id)?.groups[0].slides ?? []
        check("wave.splitInPlace.done", did && now.count > 2 && ScriptureWave.check([store.presentation(hugeP.id) ?? hugeP]).findings.filter(\.mustFix).isEmpty)

        // Closing an output sends clear frames last, so a receiver isn't left holding words.
        final class Caught: FrameSink { var frames: [CVPixelBuffer] = []; func deliver(_ b: CVPixelBuffer) { frames.append(b) } }
        let sink = Caught()
        live.perform(.triggerSlide(presentation: a.id, index: 0), source: "test")
        comp.refreshOverlay()
        comp.add(sink)
        comp.flushClear()
        check("wave.close.clearFramesLast", sink.frames.count == 2 && sink.frames.allSatisfy(Self.isClear))
        comp.remove(sink)

        // The NDI feed sends its still bar once a second, and at once for a receiver that has just joined. Each
        // frame is stamped at least five seconds after the last, so OBS shows it as it arrives.
        check("wave.feed.cadence", NDISink.cadence(receivers: 0, before: 0, idle: 1) == 1 && NDISink.cadence(receivers: 1, before: 0, idle: 1) == 0
              && NDISink.cadence(receivers: 1, before: 1, idle: 1) == 1 && NDISink.cadence(receivers: 0, before: 1, idle: 1) == 1
              && NDISink.cadence(receivers: -1, before: 0, idle: 1) == 1)
        let t0 = ndi_now()
        check("wave.feed.cutTimecodes", t0 > 17_000_000_000_000_000 && NDISink.cutTimecode(now: t0, last: 0) == t0
              && NDISink.cutTimecode(now: t0 + 10_000_000, last: t0) == t0 + NDISink.cutStep
              && NDISink.cutTimecode(now: t0 + 90_000_000, last: t0) == t0 + 90_000_000 && NDISink.cutStep > 20_000_000)

        // Pictures to lay beside the design, when asked for.
        if let pictures { Self.drawFixtures(in: pictures) }

        // Put the library back as it was.
        live.perform(.clearAll, source: "test")
        live.message = nil; live.props = []
        for p in [a, b, song, hugeP] { store.delete(p.id) }
        store.editShow { $0.screens.removeAll { $0.id == id } }
        check("wave.cleanup", store.show.screens.map(\.id) == showBefore.screens.map(\.id))
        live.showScreens = wasShowing
        OutputWindows.shared.sync()
    }

    // MARK: Reading frames

    private static func pixel(_ pb: CVPixelBuffer, _ x: Int, _ y: Int) -> (b: UInt8, g: UInt8, r: UInt8, a: UInt8) {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb), x >= 0, y >= 0, x < CVPixelBufferGetWidth(pb), y < CVPixelBufferGetHeight(pb) else { return (0, 0, 0, 0) }
        let p = base.assumingMemoryBound(to: UInt8.self) + y * CVPixelBufferGetBytesPerRow(pb) + x * 4
        return (p[0], p[1], p[2], p[3])
    }

    /// True when every byte of the frame is zero: no colour and no alpha anywhere.
    private static func isClear(_ pb: CVPixelBuffer) -> Bool {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return false }
        let row = CVPixelBufferGetBytesPerRow(pb), w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        for y in 0..<h {
            let words = (base + y * row).assumingMemoryBound(to: UInt32.self)
            for x in 0..<w where words[x] != 0 { return false }
        }
        return true
    }

    private static func maxAlpha(_ pb: CVPixelBuffer, _ r: CGRect) -> UInt8 {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return 0 }
        let row = CVPixelBufferGetBytesPerRow(pb), w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        var most: UInt8 = 0
        for y in max(0, Int(r.minY))..<min(h, Int(r.maxY)) {
            let p = (base + y * row).assumingMemoryBound(to: UInt8.self)
            for x in max(0, Int(r.minX))..<min(w, Int(r.maxX)) { most = max(most, p[x * 4 + 3]) }
        }
        return most
    }

    /// A number that differs when the pictures differ.
    private static func sum(_ pb: CVPixelBuffer) -> UInt64 {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return 0 }
        let row = CVPixelBufferGetBytesPerRow(pb), w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        var total: UInt64 = 1469598103934665603
        for y in 0..<h {
            let words = (base + y * row).assumingMemoryBound(to: UInt32.self)
            for x in 0..<w where words[x] != 0 { total = (total ^ UInt64(words[x]) ^ UInt64(y * w + x)) &* 1099511628211 }
        }
        return total
    }

    // MARK: Pictures

    /// A straight-alpha frame as a PNG that keeps its transparency.
    private static func savePicture(_ pb: CVPixelBuffer, _ name: String, in dir: URL?) {
        guard let dir else { return }
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb), row = CVPixelBufferGetBytesPerRow(pb)
        let data = Data(bytes: base, count: row * h)
        guard let provider = CGDataProvider(data: data as CFData),
              let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: row, space: FrameCompositor.sRGB,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.first.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return }
        write(cg, to: dir.appendingPathComponent(name + ".png"))
    }

    /// A view as a window draws it (so its menus and fields show), saved as a PNG.
    private static func saveView(_ view: AnyView, _ name: String, in dir: URL) {
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false            // closing must not free it too
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name + ".png"))
        window.close()
    }

    private static func write(_ cg: CGImage, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, cg, nil)
        CGImageDestinationFinalize(dest)
    }

    private static func drawFixtures(in dir: URL) {
        struct Fixture: Decodable { var name: String; var book: String; var passage: String; var translation: String?; var body: String; var words: Int?; var opacity: Double? }
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("fixtures.json")),
              let list = try? JSONDecoder().decode([Fixture].self, from: data) else { return }
        for f in list {
            let count = f.words ?? ScriptureWave.wordCount(f.body)
            let content = ScriptureWave.Content(reading: .init(book: f.book, passage: f.passage, translation: f.translation ?? "", body: f.body, words: count),
                                                percent: ScriptureWave.percent(words: count), opacity: f.opacity ?? ScriptureWave.defaultOpacity)
            if let cg = ScriptureWaveRenderer.image(content, scale: 1) { write(cg, to: dir.appendingPathComponent(f.name + ".png")) }
        }
    }
}
#endif
