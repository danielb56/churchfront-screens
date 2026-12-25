// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit

/// Checks the Notes feed (`StreamNotes`) and Claude's make_notes tool. All words here are made up for the test.
/// Part of the main regression suite (`BugfixSelfTest`).
extension BugfixSelfTest {
    static func streamNotes(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared, ui = UIState.shared
        let keepPlaylists = store.show.playlists, keepScreens = store.show.screens, keepOpen = ui.presentationID
        typealias Point = StreamNotes.Point

        // Reading a line, and a heading.
        check("notes.point", StreamNotes.point("• Late start. Waiting for a better day.") == Point(bullet: true, key: "Late start.", words: "Waiting for a better day.")
              && StreamNotes.point("- plain words here") == Point(bullet: true, key: "", words: "plain words here")
              && StreamNotes.point("verbum: a word") == Point(bullet: false, key: "verbum:", words: "a word")
              && StreamNotes.point("One whole sentence.") == Point(bullet: false, key: "", words: "One whole sentence.")
              && StreamNotes.point("-5 is a number") == Point(bullet: false, key: "", words: "-5 is a number"))
        check("notes.heading", StreamNotes.parts("A Series\n\n2. Second Part\n\nWords here.").heading == ["A Series", "2. Second Part"]
              && StreamNotes.parts("A Title\nWords here.").heading == ["A Title"]
              && StreamNotes.parts("• one\n• two").heading.isEmpty && StreamNotes.parts("Only a title").heading.isEmpty
              && StreamNotes.parts("A sentence first.\nThen more.").heading.isEmpty)
        let list = StreamNotes.parts("Three truths\n1. God is good\n2. God is near")
        check("notes.numberedList", list.heading == ["Three truths"] && list.lines == ["1. God is good", "2. God is near"]
              && StreamNotes.parts("1. God is good\n2. God is near").heading.isEmpty)
        check("notes.questionHeading", StreamNotes.parts("Who is Jesus?\n\n• one\n\n• two").heading == ["Who is Jesus?"])

        // Splitting keeps every word, keeps the heading, and leaves each slide readable.
        let points = (1...11).map { "• Point \($0). " + Array(repeating: "test words", count: 9).joined(separator: " ") + " end\($0)." }
        let long = "A Long One\n\n" + points.joined(separator: "\n\n"), pieces = StreamNotes.split(long)
        func body(_ s: String) -> [String] { StreamNotes.parts(s).lines }
        check("notes.split", pieces.count > 1 && pieces.allSatisfy { StreamNotes.parts($0).heading == ["A Long One"] } && pieces.flatMap(body) == points)
        let one = "• Single. " + (1...260).map { "word\($0)" + ($0 % 12 == 0 ? "," : "") }.joined(separator: " "), cut = StreamNotes.split(one)
        check("notes.splitPoint", cut.count > 1 && cut.allSatisfy { $0.hasPrefix("• ") } && cut.map { $0.dropFirst(2) }.joined(separator: " ") == one.dropFirst(2))
        check("notes.splitShort", StreamNotes.split("A Title\n\n• one\n\n• two") == ["A Title\n\n• one\n\n• two"])
        var cued = Slide.text(long); cued.audio = MediaRef(path: "/none.mp3", kind: .audio)
        let cuedP = Presentation(name: "Notes Test Cue", kind: .message, groups: [SlideGroup(name: "Notes", color: .white, slides: [cued])])
        let cuedMade = StreamNotes.splitting(slide: cued.id, in: cuedP)?.groups[0].slides ?? []
        check("notes.splitSoundOnce", cuedMade.count > 1 && cuedMade[0].audio != nil && cuedMade.dropFirst().allSatisfy { $0.audio == nil })

        var p = Presentation(name: "Notes Test", kind: .message, groups: [SlideGroup(name: "Notes", color: .white, slides: [.text("A Title\n\n• First. It is short."), .text(long), .text("")])])
        func shown(_ s: Slide) -> (StreamNotes.Page, Int)? { if case .show(let page, let size) = StreamNotes.state(of: s, in: p) { return (page, size) }; return nil }
        let short = shown(p.groups[0].slides[0])
        check("notes.page", short?.0 == StreamNotes.Page(heading: "A Title", points: [Point(bullet: true, key: "First.", words: "It is short.")]) && short?.1 == StreamNotes.largest)
        var ticked = Slide.text("one thing\nanother thing"); ticked.elements[0].style = TextStyle(); ticked.elements[0].style?.list = .bullet
        check("notes.listStyle", StreamNotes.page(of: ticked, in: p).page?.points.map(\.bullet) == [true, true])
        check("notes.noWords", shown(p.groups[0].slides[2]) == nil)
        let found = StreamNotes.check([p])
        check("notes.check", found.total == 2 && found.findings.map(\.id) == [p.groups[0].slides[1].id] && found.findings.first?.splits == true)
        store.update(p)
        StreamNotes.splitInPlace(slide: p.groups[0].slides[1].id, in: p.id)
        p = store.presentation(p.id) ?? p
        let after = StreamNotes.check([p])
        check("notes.splitInPlace", after.findings.isEmpty && after.total == 1 + pieces.count && Set(p.groups[0].slides.map(\.id)).count == p.groups[0].slides.count)
        check("notes.count", shown(p.groups[0].slides[1])?.0.heading == "A Long One (1 of \(pieces.count))")

        // Songs and announcements stay off it; a verse shows with its reference; notes stay off the scripture bar.
        let song = Presentation(name: "Notes Test Song", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("la la\nla la")])])
        if case .clear = StreamNotes.state(of: song.groups[0].slides[0], in: song) { check("notes.noSongs", true) } else { check("notes.noSongs", false) }
        let bible = Presentation(name: "Notes Test Verse", kind: .scripture, groups: [SlideGroup(name: "Psalm 1:1", color: .white, slides: [.text("Made up words for a test.\nPsalm 1:1", label: "Psalm 1:1")])])
        if case .show(let page, _) = StreamNotes.state(of: bible.groups[0].slides[0], in: bible) {
            check("notes.verse", page.heading == "Psalm 1:1" && page.points.map(\.words) == ["Made up words for a test."])
        } else { check("notes.verse", false) }
        check("notes.notOnBar", ScriptureWave.reading(of: p.groups[0].slides[0], in: p) == .notScripture)

        // The panel is sent with or without words, stops at its edge, and is clear beside it for the camera.
        func pixels(_ s: StreamNotes.State) -> (panel: UInt8, beside: UInt8, ink: Int)? {
            guard let cg = StreamNotesRenderer.image(s, scale: 0.25), let d = cg.dataProvider?.data as Data? else { return nil }
            func alpha(_ x: Int, _ y: Int) -> UInt8 { d[y * cg.bytesPerRow + x * 4 + 3] }
            var ink = 0
            for y in 42..<256 { for x in 16..<278 where d[y * cg.bytesPerRow + x * 4] > 180 && d[y * cg.bytesPerRow + x * 4 + 1] > 180 { ink += 1 } }
            return (alpha(290, 135), alpha(300, 135), ink)
        }
        let words = pixels(StreamNotes.state(of: p.groups[0].slides[0], in: p)), blank = pixels(.clear(""))
        check("notes.picture", words?.panel == 255 && words?.beside == 0 && (words?.ink ?? 0) > 50 && blank?.panel == 255 && blank?.beside == 0 && blank?.ink == 0)

        // A line or two is drawn large, in the middle of the panel; a full page starts at the top.
        func top(_ s: StreamNotes.State) -> Int? {
            guard let cg = StreamNotesRenderer.image(s, scale: 0.25), let d = cg.dataProvider?.data as Data? else { return nil }
            return (40..<260).first { y in (16..<278).contains { x in d[y * cg.bytesPerRow + x * 4] > 180 && d[y * cg.bytesPerRow + x * 4 + 2] > 180 } }
        }
        let full = StreamNotes.state(of: p.groups[0].slides[1], in: p), brief = StreamNotes.state(of: p.groups[0].slides[0], in: p)
        check("notes.middle", (top(full) ?? 0) < 55 && (120..<165).contains(top(brief) ?? 0))

        // Setting up adds one screen, once.
        store.editShow { $0.screens.removeAll { $0.content == .notes } }
        let screens = store.show.screens.count
        store.editShow { $0.screens.append({ var s = ScreenConfig(name: "Notes"); s.content = .notes; return s }()) }
        let again = StreamNotes.setUp()
        check("notes.setUpOnce", store.show.screens.count == screens + 1 && store.show.screens.last?.id == again)
        if let sc = store.show.screens.last {
            live.perform(.triggerSlide(presentation: p.id, index: 0), source: "test")
            if case .show(let page, _) = StreamNotes.liveState(for: sc) { check("notes.live", page.heading == "A Title") } else { check("notes.live", false) }
            let kept = (try? JSONDecoder().decode(ScreenConfig.self, from: JSONEncoder().encode(sc)))?.content
            check("notes.saved", kept == .notes)
        }
        live.perform(.clearAll, source: "test")

        // What makes room for the panel: notes, not a verse, a song or a title of a few words.
        check("notes.calls", StreamNotes.callsForPanel(.text(pieces[0]), in: p) && !StreamNotes.callsForPanel(.text("A Title\nBy someone"), in: p)
              && !StreamNotes.callsForPanel(bible.groups[0].slides[0], in: bible) && !StreamNotes.callsForPanel(song.groups[0].slides[0], in: song)
              && !StreamNotes.callsForPanel(.text(""), in: p))
        // The follower beside OBS hears at once that notes are up, isn't told they are down between two of them, and
        // hears when they are. A test's cue never has the real one's name.
        var heard: [(up: Bool, at: Date)] = []
        let ear = DistributedNotificationCenter.default().addObserver(forName: .init(NotesCue.name), object: nil, queue: .main) { n in
            heard.append((n.userInfo?["up"] as? String == "1", Date()))
        }
        func wait(_ s: Double, until done: () -> Bool = { false }) async { let end = Date().addingTimeInterval(s); while !done(), Date() < end { try? await Task.sleep(nanoseconds: 4_000_000) } }
        if let sc = store.show.screens.last, ProcessInfo.processInfo.environment["CUESCREENS_LIBRARY"] != nil {
            let comp = FrameCompositor(screenID: sc.id, width: 1920, height: 1080, frameRate: 30, keying: true, straightAlpha: true)
            comp.start(); NotesCue.shared.start(); await wait(1, until: { !heard.isEmpty }); await wait(0.2); heard = []
            let went = Date()
            live.perform(.triggerSlide(presentation: p.id, index: 1), source: "test")
            await wait(2, until: { !heard.isEmpty })
            let took = heard.first.map { $0.at.timeIntervalSince(went) } ?? 9
            print("notes cue heard after \(Int(took * 1000)) ms")
            check("notes.cueUp", heard.map(\.up) == [true] && took < 0.5)
            live.perform(.triggerSlide(presentation: p.id, index: 2), source: "test"); await wait(0.3)
            check("notes.cueStays", heard.count == 1 && NotesCue.shared.up)
            live.perform(.clearAll, source: "test"); await wait(2, until: { heard.count > 1 })
            check("notes.cueDown", heard.map(\.up) == [true, false])
            heard = []
            DistributedNotificationCenter.default().postNotificationName(.init(NotesCue.name + ".ask"), object: nil, userInfo: nil, deliverImmediately: true)
            await wait(2, until: { !heard.isEmpty })
            check("notes.cueAnswers", heard.map(\.up) == [false])
            await followTab(check, wait: { s, d in await wait(s, until: d) })
            NotesCue.shared.stop(); comp.stop()
            check("notes.cueTestName", NotesCue.name.contains(".test."))
        }
        DistributedNotificationCenter.default().removeObserver(ear)

        // Claude's tool: one format whatever it is given, in the service where asked, and nothing made when it can't be right.
        let head = PlaylistItem(kind: .header("Message")), end = PlaylistItem(kind: .header("End"))
        let pl = Playlist(name: "Notes Test Service", items: [head, end])
        store.editShow { $0.playlists.append(pl) }
        let made = try? NotesTools.make(["name": "Made Notes", "playlist": "notes test service", "after": "message", "slides": [
            ["heading": "Word (T100)", "points": ["- verbum: a word", "•  Second. More about it."]],
            ["heading": "Long", "points": points],
            ["heading": "Quote", "points": ["A line someone said"], "plain": true],
        ] as [[String: Any]]])
        let set = store.show.playlists.first { $0.id == pl.id }?.items.dropFirst().first.flatMap { i -> Presentation? in
            if case .presentation(let id) = i.kind { return store.presentation(id) }
            return nil
        }
        check("notes.tool", made?.isError == false && set?.name == "Made Notes" && set?.kind == .message && set?.groups.map(\.name) == ["Word (T100)", "Long", "Quote"]
              && set?.groups[0].slides.first?.plainText == "Word (T100)\n\n• verbum: a word\n\n• Second. More about it." && set?.groups[1].slides.count == pieces.count
              && set?.groups[2].slides.first?.plainText == "Quote\n\nA line someone said")
        check("notes.toolReadable", set.map { StreamNotes.check([$0]).findings.isEmpty } == true)
        let count = store.presentations.count
        let bad = [["name": "x", "slides": [["heading": "", "points": ["a"]] as [String: Any]]], ["name": "x", "playlist": "No Such Service", "slides": [["heading": "A", "points": ["a"]] as [String: Any]]],
                   ["name": "x", "slides": [[String: Any]]()]] as [[String: Any]]
        check("notes.toolRefuses", bad.allSatisfy { (try? NotesTools.make($0)) == nil } && store.presentations.count == count)
        if let set {
            _ = try? NotesTools.make(["name": "Made Again", "presentation": set.id.uuidString, "slides": [["heading": "A", "points": ["b"]] as [String: Any]]])
            check("notes.toolRedo", store.presentation(set.id)?.name == "Made Again" && store.presentation(set.id)?.groups.count == 1 && store.presentations.count == count)
            // Not over words the operator hasn't saved.
            if var typed = store.presentation(set.id), let id = typed.groups.first?.slides.first?.id {
                typed.groups[0].slides[0].notes = "typed"
                store.edit(typed, slide: id)
                let held = store.heldSlides
                let blocked = (try? NotesTools.make(["name": "x", "presentation": set.id.uuidString, "slides": [["heading": "A", "points": ["b"]] as [String: Any]]])) == nil
                check("notes.toolKeepsDraft", held != nil && blocked && store.heldSlides == held)
                store.dropHeldSlides()
            }
            // Made again for a service it is already in: still there once.
            store.editShow { $0.playlists.append(Playlist(name: "Notes Redo Service", items: [PlaylistItem(kind: .presentation(set.id))])) }
            _ = try? NotesTools.make(["name": "Made Again", "presentation": set.id.uuidString, "playlist": "Notes Redo Service", "slides": [["heading": "A", "points": ["b"]] as [String: Any]]])
            check("notes.toolRedoOnce", store.show.playlists.first { $0.name == "Notes Redo Service" }?.items.count == 1)
            store.editShow { $0.playlists.removeAll { $0.name == "Notes Redo Service" } }
            store.delete(set.id)
        }
        check("notes.toolListed", NotesTools.names.allSatisfy { n in AssistantTools.listed.contains { $0["name"] as? String == n } })
        // Claude finds notes too long to read, and splits them when asked.
        let point = Array(repeating: "word", count: 28).joined(separator: " ")
        let wordy = Presentation(name: "Long Notes Test", kind: .message, groups: [SlideGroup(name: "A", color: .white, slides: [.text("Heading\n\n" + Array(repeating: "• " + point, count: 7).joined(separator: "\n\n"))])])
        store.update(wordy)
        store.editShow { $0.playlists = [Playlist(name: "Long Notes Service", items: [PlaylistItem(kind: .presentation(wordy.id))])] }
        func checked(_ i: [String: Any]) async -> [String: Any]? {
            guard let o = try? await NotesTools.run("check_notes", i) else { return nil }
            return (try? JSONSerialization.jsonObject(with: Data(o.text.utf8))) as? [String: Any]
        }
        let before = await checked([:]), untouched = store.presentation(wordy.id)?.groups[0].slides.count
        let wrong = await checked(["split": UUID().uuidString]), fixed = await checked(["split": "all"])
        let listed = (before?["too_long"] as? [Any])?.count, left = (fixed?["too_long"] as? [Any])?.count, split = fixed?["split"] as? [String]
        let slides = store.presentation(wordy.id)?.groups[0].slides.count ?? 0
        check("notes.checkTool", listed == 1 && untouched == 1 && wrong == nil && split == ["Heading"] && left == 0 && slides > 1)
        store.delete(wordy.id)

        store.delete(p.id)
        store.editShow { $0.playlists = keepPlaylists; $0.screens = keepScreens }
        ui.presentationID = keepOpen
    }

    /// The Follow tab: what it sets reaches the follower and is kept, its limits hold, and it says how the follower is going.
    @MainActor private static func followTab(_ check: (String, Bool) -> Void, wait: (Double, @escaping () -> Bool) async -> Void) async {
        let follow = SpeakerFollow.shared, store = Store.shared, key = NotesCue.name + ".follow", keep = UserDefaults.standard.dictionary(forKey: key)
        let shot = follow.shot, zoom = follow.zoom, speed = follow.speed
        var told: [[String: String]] = []
        let ear = DistributedNotificationCenter.default().addObserver(forName: .init(NotesCue.name), object: nil, queue: .main) { n in
            told.append((n.userInfo ?? [:]).reduce(into: [:]) { if let k = $1.key as? String, let v = $1.value as? String { $0[k] = v } })
        }
        nonisolated func reply(_ state: String, _ enlarged: String) {
            DistributedNotificationCenter.default().postNotificationName(.init(NotesCue.name + ".follower"), object: nil, userInfo: ["state": state, "enlarged": enlarged], deliverImmediately: true)
        }
        follow.reset(); await wait(1) { told.last?["shot"] == "wide" }
        check("follow.standard", follow.isStandard && told.last?["zoom"] == "1.000" && told.last?["speed"] == "0.500")
        told = []
        follow.set(shot: .torso); follow.set(zoom: 1.4); follow.set(speed: 0.9)
        await wait(1) { !told.isEmpty }; await wait(0.2) { false }
        // Set together, it is told once, with where everything ended up, and still says the notes are down.
        check("follow.told", told.count == 1 && told[0]["shot"] == "torso" && told[0]["zoom"] == "1.400" && told[0]["speed"] == "0.900" && told[0]["up"] == "0")
        let kept = UserDefaults.standard.dictionary(forKey: key)
        check("follow.kept", kept?["shot"] as? String == "torso" && kept?["zoom"] as? Double == 1.4 && kept?["speed"] as? Double == 0.9)
        follow.set(shot: .face); check("follow.newShot", follow.zoom == 1 && follow.speed == 0.9)
        follow.set(zoom: 9); let most = follow.zoom; follow.set(zoom: 0); let least = follow.zoom; follow.set(zoom: .nan); let odd = follow.zoom
        follow.set(shot: .wide); follow.set(zoom: 0.2); follow.set(speed: 7)
        check("follow.limits", most == 1.8 && least == 0.6 && odd == 1 && follow.zoom == 1 && follow.speed == 1)
        reply("following", "2.40"); await wait(1) { follow.state == .following }
        check("follow.state", follow.state == .following && follow.enlarged == 2.4)
        reply("ready", "not a number"); await wait(1) { follow.state == .ready }
        check("follow.stateOdd", follow.state == .ready && follow.enlarged == 0)
        // Claude's tool sets the same things, refuses what can't be, changes nothing then, and says how the follower is going.
        let answering = DistributedNotificationCenter.default().addObserver(forName: .init(NotesCue.name), object: nil, queue: .main) { _ in reply("following", "2.00") }
        func ask(_ i: [String: Any]) async -> [String: Any]? {
            guard let o = try? await NotesTools.run("follow_speaker", i) else { return nil }
            return (try? JSONSerialization.jsonObject(with: Data(o.text.utf8))) as? [String: Any]
        }
        let set = await ask(["shot": "full", "zoom": 1.2, "speed": 0.75])
        check("follow.tool", set?["shot"] as? String == "full" && set?["zoom"] as? Double == 1.2 && follow.speed == 0.75
              && (set?["follower"] as? String)?.hasPrefix("following") == true && set?["note"] != nil)
        let refused = [await ask(["shot": "feet"]), await ask(["shot": "wide", "zoom": 0.7]), await ask(["speed": 2])]
        check("follow.toolRefuses", refused.allSatisfy { $0 == nil } && follow.shot == .full && follow.zoom == 1.2 && follow.speed == 0.75)
        let plain = await ask(["shot": "standard"]), shownNow = ConnectorTools.now()["follow"] as? [String: Any]
        check("follow.toolStandard", plain != nil && follow.isStandard && shownNow?["shot"] as? String == "wide")
        // Stop is told at once and isn't kept; Follow again undoes it. The tool does the same.
        told = []; follow.set(engaged: false); await wait(1) { told.last?["engaged"] == "0" }
        check("follow.stop", told.last?["engaged"] == "0" && told.last?["shot"] == "wide" && follow.isStandard && UserDefaults.standard.dictionary(forKey: key)?["engaged"] == nil && FollowSwitch.title(false) == "Follow again")
        reply("stopped", "1.00"); await wait(1) { follow.state == .stopped }
        check("follow.stopped", follow.state == .stopped)
        follow.set(engaged: true); await wait(1) { told.last?["engaged"] == "1" }
        check("follow.again", told.last?["engaged"] == "1")
        let off = await ask(["following": false]), stopped = follow.engaged, on = await ask(["following": true, "who": "automatic"])
        check("follow.toolStop", off?["following"] as? Bool == false && !stopped && on?["following"] as? Bool == true && on?["who"] as? String == "automatic" && follow.engaged)
        let nobody = await ask(["who": "the tall one"]); check("follow.toolWho", nobody == nil)
        // Choosing: the follower is asked who is in view, its still and boxes are shown, and a click is told as a place in
        // the picture, once and only for a moment, after which nothing more is asked for or kept.
        DistributedNotificationCenter.default().removeObserver(answering)
        func seen(_ people: String, _ him: String, _ chosen: String = "0") {
            DistributedNotificationCenter.default().postNotificationName(.init(NotesCue.name + ".follower"), object: nil, userInfo: ["state": "following", "enlarged": "1.00", "chosen": chosen, "people": people, "him": him], deliverImmediately: true)
        }
        let dot = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 16, pixelsHigh: 9, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)?.representation(using: .jpeg, properties: [:])
        try? dot?.write(to: SpeakerFollow.stillFile)
        seen("0.1000 0.2000 0.1000 0.3000", "0"); await wait(0.3) { false }
        check("follow.notAsked", follow.still == nil && follow.people.isEmpty && told.last?["choose"] == nil)
        told = []; follow.set(choosing: true); await wait(1) { told.last?["choose"] == "1" }
        check("follow.asks", told.last?["choose"] == "1")
        seen("0.1000 0.2000 0.1000 0.3000;0.6000 0.2000 0.1000 0.3000;nonsense", "1"); await wait(1) { follow.people.count == 2 }
        check("follow.whoIsThere", follow.people.count == 2 && follow.him == 1 && follow.still != nil && abs(follow.people[0].midX - 0.15) < 0.001)
        check("follow.nearest", SpeakerFollow.nearest(CGPoint(x: 0.15, y: 0.4), of: follow.people) == 0 && SpeakerFollow.nearest(CGPoint(x: 0.73, y: 0.5), of: follow.people) == 1
              && SpeakerFollow.nearest(CGPoint(x: 0.4, y: 0.4), of: follow.people) == nil && SpeakerFollow.nearest(.zero, of: []) == nil)
        told = []; follow.set(engaged: false); follow.choose(at: CGPoint(x: 0.15, y: 0.4)); await wait(1) { told.last?["pick"] != nil }
        let picked = told.last?["pick"]?.split(separator: " ").compactMap { Double($0) } ?? []
        check("follow.pick", picked.count == 3 && abs(picked[0] - Date().timeIntervalSince1970) < 5 && picked[1] == 0.15 && picked[2] == 0.4 && told.last?["choose"] == nil
              && told.last?["engaged"] == "1" && follow.chosen && !follow.choosing && follow.still == nil && follow.people.isEmpty)
        // An answer already on its way doesn't undo the pick; one a little later that says it has let go does.
        seen("", "", "0"); await wait(0.2) { false }; let held = follow.chosen
        await wait(1) { false }; seen("", "", "0"); await wait(1) { !follow.chosen }
        check("follow.pickHeld", held && !follow.chosen)
        await wait(1.2) { follow.info["pick"] == nil }
        check("follow.pickOnce", follow.info["pick"] == nil)
        follow.chooseAutomatically(); check("follow.automatic", follow.info["pick"]?.hasSuffix(" auto") == true && !follow.chosen)
        try? FileManager.default.removeItem(at: SpeakerFollow.stillFile)
        // Nobody answers here, so while the tab is open it soon says the follower isn't running.
        let looking = Task { await follow.check() }
        await wait(2) { follow.state == .missing }; looking.cancel()
        check("follow.missing", follow.state == .missing)
        // The tab is only there with a Notes screen to follow for.
        let screens = store.show.screens, shown = UIState.Tool.visible.contains(.follow)
        store.editShow { $0.screens.removeAll { $0.content == .notes } }
        check("follow.tabShown", shown && !UIState.Tool.visible.contains(.follow))
        store.editShow { $0.screens = screens }
        follow.set(shot: shot); follow.set(zoom: zoom); follow.set(speed: speed); await wait(0.1) { false }
        if let keep { UserDefaults.standard.set(keep, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        DistributedNotificationCenter.default().removeObserver(ear)
    }
}
#endif
