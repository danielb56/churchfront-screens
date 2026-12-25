// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit

/// Checks the Ready list (`ReadyCheck`), starting a service's next week (`NextWeek`), whether the room sees what is live
/// (`ScreenUse.unseen`, `liveSplit`), and the words beside a video that is playing (`PlayheadStrip.ending`). Part of the
/// main regression suite (`BugfixSelfTest`). Nothing is sent anywhere: screens have no output, or one that isn't there.
extension BugfixSelfTest {
    static func ready(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared, ui = UIState.shared
        let keepShow = store.show, keepUI = (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex), keepMode = ui.mode
        let keepClosed = UserDefaults.standard.string(forKey: "playlistFoldersClosed")
        let had = Set(store.presentations.map(\.id))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ready-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        live.perform(.clearAll, source: "test")
        defer {
            live.perform(.clearAll, source: "test")
            for p in store.presentations where !had.contains(p.id) { store.delete(p.id) }
            store.editShow { $0 = keepShow }
            UserDefaults.standard.set(keepClosed, forKey: "playlistFoldersClosed")
            ui.mode = keepMode
            (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex) = keepUI
            try? FileManager.default.removeItem(at: folder)
        }
        func find(_ id: String, _ items: [ReadyItem]) -> ReadyItem? { items.first { $0.id == id } }

        // The room's screens.
        var room = ScreenConfig(name: "Test Room"); room.output = .display("Test Projector")
        var stage = ScreenConfig(name: "Test Stage", role: .stage); stage.output = .display("Test Monitor")
        // The feeds never have an output: the open window would send them out as soon as the library held them.
        var wave = ScreenConfig(name: "Test Wave"); wave.content = .scriptureWave
        var notesFeed = ScreenConfig(name: "Test Notes"); notesFeed.content = .notes
        func look(_ s: [ScreenConfig], there: Bool = true) -> [ReadyItem] { ReadyCheck.screens(s) { _ in there } }
        check("ready.screensThere", look([room, stage]).map(\.ok) == [true, true] && look([room]).first?.title == "Test Room is connected")
        let gone = look([room], there: false)
        check("ready.displayGone", gone.count == 1 && !gone[0].ok && gone[0].title == "Test Room isn't connected" && gone[0].detail.contains("Test Projector") && gone[0].fix == .screens)
        let kept = ReadyCheck.screens([room], connected: { _ in true }, heldBack: { _ in true })
        check("ready.heldBack", kept.map(\.ok) == [false] && kept.first?.title == "Test Room isn't showing" && kept.first?.fix == .screens)
        check("ready.noRoom", look([stage]).first?.id == "room" && look([]).map(\.id) == ["room"] && look([wave, notesFeed]).map(\.id) == ["room"])
        var off = room; off.enabled = false; var nowhere = room; nowhere.output = .none
        check("ready.roomOff", look([off]).map(\.id) == ["room"] && look([nowhere]).map(\.id) == ["room"])
        check("ready.roomOffSaysSo", look([off]).first?.title == "Test Room is turned off" && look([nowhere]).first?.title == "No screen is set up for the room")
        var tablet = room; tablet.output = .display("Sam's iPad")
        var stageTablet = stage; stageTablet.output = .display("Sam's iPad")
        let onTablet = look([tablet]), stageOnTablet = look([room, stageTablet])
        check("ready.tablet", onTablet.first?.ok == false && onTablet.first?.title == "Test Room is on Sam's iPad" && stageOnTablet.allSatisfy(\.ok)
              && !ReadyCheck.isTablet("EPSON PJ") && ReadyCheck.isTablet("Sidecar Display"))
        var windowed = room; windowed.output = .window
        check("ready.window", look([windowed]).map(\.ok) == [false] && look([windowed]).first?.fix == .screens)

        // Which service is open. 23 December 2026 is a Wednesday.
        let cal = Calendar.current
        func on(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h)) ?? Date() }
        let wednesday = on(2026, 12, 23, 18), thursday = on(2026, 12, 24, 9)
        func service(_ name: String, _ d: Date?, _ items: [PlaylistItem] = []) -> Playlist { var p = Playlist(name: name, items: items); p.date = d; return p }
        func day(_ pl: Playlist, _ others: [Playlist], past: Set<UUID> = [], _ today: Date) -> ReadyItem? { ReadyCheck.day(pl, others: others + [pl], past: past, today: today) }
        let wed = service("Midweek", on(2026, 12, 23)), wedOld = service("Midweek", on(2026, 12, 16)), wedNext = service("Midweek", on(2026, 12, 30))
        let sun = service("Sunday", on(2026, 12, 20)), plain = service("Camp", nil)
        check("ready.today", day(wed, [sun], wednesday)?.title == "Today's service is open")
        let wrong = day(sun, [wed], wednesday), wrongOld = day(sun, [wedOld], wednesday), undated = day(plain, [wedOld], wednesday)
        check("ready.otherOpen", wrong?.fix == .open(wed.id) && wrongOld?.fix == .open(wedOld.id) && undated?.fix == .open(wedOld.id) && wrong?.detail == "Today's is Midweek.")
        let old = day(wedOld, [sun], wednesday)
        check("ready.lastTimes", old?.ok == false && old?.fix == .nextWeek(wedOld.id) && old?.title == "Midweek is still last time's")
        // Moved on already: it is next week's, so it isn't called today's, and nothing is wrong with having it open.
        check("ready.movedOn", day(sun, [wedNext], wednesday)?.ok == true && day(wedNext, [sun], wednesday)?.ok == true)
        check("ready.oldOneOff", day(sun, [service("One night", on(2026, 9, 2)), wedNext], wednesday)?.ok == true)
        check("ready.noServiceToday", day(wedOld, [sun], thursday)?.ok == true && day(sun, [wed], thursday)?.ok == true && day(plain, [sun], thursday)?.detail == "")
        // One already held, in Past services, is neither today's nor started again.
        let held = day(wedOld, [wed], past: [wedOld.id], wednesday), heldOnly = day(wedOld, [wedNext], past: [wedOld.id], wednesday)
        check("ready.pastOpen", held?.fix == .open(wed.id) && heldOnly?.fix == nil && day(sun, [wedOld], past: [wedOld.id], wednesday)?.ok == true)
        let older = service("Midweek youth", on(2026, 12, 9))
        check("ready.newestOfTheDay", day(sun, [older, wedOld], wednesday)?.fix == .open(wedOld.id) && day(older, [wedOld], past: [older.id], wednesday)?.fix == .open(wedOld.id))

        // What is in it: empty slots, a song that is gone, files, and a graphic from another day.
        let song = Presentation(name: "Ready Test Song", groups: [SlideGroup(name: "Verse 1", color: .white, slides: [.text("la la la")])])
        store.update(song)
        let blank = Presentation(name: "Ready Test Blank", kind: .other, groups: [])
        store.update(blank)
        let here = folder.appendingPathComponent("here.png"); try? Data([1]).write(to: here)
        let lost = folder.appendingPathComponent("lost picture.png").path
        let slot = PlaylistItem(kind: .placeholder("Song 3")), missing = PlaylistItem(kind: .presentation(UUID()))
        let graphic = PlaylistItem(kind: .media(MediaRef(path: "/none/261216.jpg", kind: .image)))
        let full = service("Test Full", on(2026, 12, 23), [PlaylistItem(kind: .header("One")), PlaylistItem(kind: .presentation(song.id)), slot, missing,
                                                           PlaylistItem(kind: .presentation(blank.id)), graphic, PlaylistItem(kind: .media(MediaRef(path: here.path, kind: .image)))])
        let inIt = ReadyCheck.contents(full), slots = find("slots", inIt), files = find("files", inIt), picture = find("graphic", inIt)
        check("ready.slots", slots?.title == "3 empty slots in the service" && slots?.detail == "Song 3, A song that was deleted, Ready Test Blank"
              && slots?.fix == .items([slot.id, missing.id, full.items[4].id], in: full.id))
        check("ready.graphic", picture?.title == "The graphic 261216 is from another day" && picture?.fix == .items([graphic.id], in: full.id))
        check("ready.fileGone", files?.ok == false && files?.title == "1 file can't be found" && files?.detail == "261216" && files?.fix == .files)
        // A file still only in a cloud folder is named with a way to bring it down, says so while it is on its way, and
        // says why when it couldn't be. One that can't be found in such a folder says to check the service it is kept in.
        let cloud = folder.appendingPathComponent("Library/CloudStorage/GoogleDrive-test/Shared"), away = cloud.appendingPathComponent("away.png")
        try? FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true); try? Data([1]).write(to: away)
        let inCloud = service("Test Cloud", nil, [PlaylistItem(kind: .media(MediaRef(path: away.path, kind: .image)))])
        func onlineItem() -> ReadyItem? { find("online", ReadyCheck.contents(inCloud) { $0 == away.path }) }
        let waiting = onlineItem()
        check("ready.online", waiting?.ok == false && waiting?.title == "1 file still only in Google Drive" && waiting?.fix == .download([away.path]) && waiting?.button == "Download"
              && find("online", ReadyCheck.contents(inCloud)) == nil && find("files", ReadyCheck.contents(inCloud))?.ok == true)
        let arrive = DispatchSemaphore(value: 0)
        OnlineFiles.shared.fetch([away.path, here.path], onlineOnly: { $0 == away.path }, read: { _ in arrive.wait() })
        let onWay = onlineItem(), oneOnly = OnlineFiles.shared.fetching == [away.path]
        arrive.signal()
        for _ in 0..<100 where !OnlineFiles.shared.fetching.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        let notHere = onlineItem()
        check("ready.onlineComing", oneOnly && onWay?.title == "1 file downloading from Google Drive" && onWay?.fix == nil
              && notHere?.button == "Try again" && notHere?.detail.contains("couldn't be downloaded") == true)
        let lostInCloud = service("Test Cloud Gone", nil, [PlaylistItem(kind: .media(MediaRef(path: cloud.appendingPathComponent("gone.png").path, kind: .image)))])
        check("ready.cloudGone", find("files", ReadyCheck.contents(lostInCloud))?.detail == "gone. Check that Google Drive is open and signed in on this Mac.")
        check("ready.keeper", OnlineFiles.keeper(of: "/Users/a/Library/CloudStorage/OneDrive-b/c.png") == "OneDrive" && OnlineFiles.keeper(of: "/Users/a/Movies/c.png") == nil
              && !OnlineFiles.isOnlineOnly(here.path) && !OnlineFiles.isOnlineOnly("/none/c.png"))
        var both = full; both.items.append(PlaylistItem(kind: .media(MediaRef(path: "/none/261223.jpg", kind: .image))))
        var noDate = full; noDate.date = nil
        check("ready.graphicFine", ReadyCheck.oldGraphic(in: both) == nil && ReadyCheck.oldGraphic(in: noDate) == nil && ReadyCheck.dayNamed("261340") == nil && ReadyCheck.dayNamed("sermon") == nil)
        check("ready.nothingWrong", ReadyCheck.contents(service("Test Plain", nil, [PlaylistItem(kind: .presentation(song.id))])).isEmpty)
        check("ready.emptyService", ReadyCheck.contents(service("Test Empty", nil)).map(\.ok) == [false]
              && ReadyCheck.contents(service("Test Headings", nil, [PlaylistItem(kind: .header("One"))])).first?.id == "empty")

        // The files a service needs, however deep: a slide's own, an action's, its sound, and nothing from a song it doesn't use.
        var deep = song; deep.id = UUID(); deep.name = "Ready Test Deep"
        deep.groups[0].slides[0].media = MediaRef(path: here.path, kind: .image)
        deep.groups[0].slides[0].audio = MediaRef(path: "/none/quiet.wav", kind: .audio)
        deep.groups[0].slides[0].actions = [.playMedia(MediaRef(path: lost, kind: .image)), .playMedia(MediaRef(path: "#000000", kind: .color))]
        store.update(deep)
        let needs = MediaCheck.files(in: service("Test Deep", nil, [PlaylistItem(kind: .presentation(deep.id)), PlaylistItem(kind: .presentation(deep.id))]))
        check("ready.filesDeep", needs.isSuperset(of: [here.path, "/none/quiet.wav", lost]) && !needs.contains("#000000") && !needs.contains("/none/261216.jpg"))
        var odd = song; odd.id = UUID(); odd.name = "Ready Test Odd"
        var hidden = Slide.text("hidden"); hidden.enabled = false; hidden.media = MediaRef(path: "/none/hidden.png", kind: .image)
        odd.groups[0].slides.append(hidden)
        odd.groups[0].slides[0].elements[0].source = .media(MediaRef(path: "/none/fill.png", kind: .image))
        store.update(odd)
        check("ready.filesShown", MediaCheck.files(in: service("Test Odd", nil, [PlaylistItem(kind: .presentation(odd.id))])).filter { $0.hasPrefix("/none/") } == ["/none/fill.png"])

        // Too long for the stream: notes and a verse, and Split puts both right without losing a word.
        let points = (1...9).map { "Point \($0) says that we keep going when the road is long and the night is cold, because the morning comes to everyone who waits for it." }
        let notes = Presentation(name: "Ready Test Notes", kind: .message, groups: [SlideGroup(name: "Notes", color: .white, slides: [.text("Keep going\n" + points.map { "• " + $0 }.joined(separator: "\n"))])])
        var boxes = notes; boxes.id = UUID(); boxes.name = "Ready Test Boxes"; boxes.groups[0].id = UUID(); boxes.groups[0].slides[0].id = UUID()
        var second = boxes.groups[0].slides[0].elements[0]; second.id = UUID(); boxes.groups[0].slides[0].elements.append(second)
        store.update(notes); store.update(boxes)
        // The longest verse there is fits the bar by itself, so several are put on one slide.
        let esther = (try? Bible.kjv.passages("Esther 8:9-14")) ?? []
        let verse = esther.isEmpty ? nil : Bible.kjv.presentation(esther, name: "Ready Test Esther", maxChars: 2000)
        if let verse { store.update(verse) }
        let taught = service("Test Notes Service", on(2026, 12, 23), [PlaylistItem(kind: .presentation(notes.id))] + (verse.map { [PlaylistItem(kind: .presentation($0.id))] } ?? []))
        store.editShow { $0.playlists.append(taught); $0.screens += [wave, notesFeed] }
        let feeds = [wave, notesFeed]
        func stream(_ pl: Playlist?, _ state: ReadyCheck.Feed = .received, _ follower: SpeakerFollow.State? = nil, _ s: [ScreenConfig]? = nil) -> [ReadyItem] {
            ReadyCheck.stream(s ?? feeds, in: pl, feeds: { _ in state }, follower: follower)
        }
        let fits = find("fits", stream(taught)), long = ReadyCheck.tooLong(taught, screens: feeds)
        check("ready.tooLong", verse != nil && fits?.ok == false && fits?.title == "2 slides too long for the stream" && fits?.button == "Split them" && long.slides.count == 2)
        func words(_ id: UUID?) -> [String] { id.flatMap(store.presentation).map { $0.groups.flatMap(\.slides).map(\.plainText).joined(separator: " ").split(whereSeparator: \.isWhitespace).map(String.init).sorted() } ?? [] }
        let before = words(notes.id)
        let made = ReadyCheck.split(long.slides, in: taught), after = find("fits", stream(taught))
        let cut = verse.flatMap { store.presentation($0.id) }?.groups.flatMap(\.slides) ?? []
        // Each piece of the verse still says which verse it is, which is what the bar shows it by.
        check("ready.split", made == 2 && after?.ok == true && after?.title == "Every note and verse fits the stream"
              && Set(before).isSubset(of: Set(words(notes.id))) && (store.presentation(notes.id)?.groups.flatMap(\.slides).count ?? 0) > 1)
        check("ready.splitVerse", cut.count > 1 && cut.allSatisfy { $0.scripture?.reference == esther.first?.reference && $0.scripture?.parts == cut.count } && Set(cut.map(\.id)).count == cut.count)
        var gold = notes; gold.id = UUID(); gold.groups[0].id = UUID(); gold.groups[0].slides[0].id = UUID()
        let goldText = gold.groups[0].slides[0].elements[0].text, goldWord = (goldText as NSString).range(of: "Point 9")
        gold.groups[0].slides[0].elements[0].spans = RichText.apply(nil, text: goldText, range: goldWord) { $0.bold = true }
        let goldCut = StreamNotes.splitting(slide: gold.groups[0].slides[0].id, in: gold)?.groups.flatMap(\.slides) ?? []
        check("split.keepsLooks", goldCut.count > 1 && goldCut.flatMap { $0.elements[0].spans ?? [] }.filter { $0.bold == true }.map(\.text) == ["Point 9"])
        var cued = notes; cued.groups[0].slides[0].audio = MediaRef(path: "/none/quiet.wav", kind: .audio); cued.groups[0].slides[0].media = MediaRef(path: "#000000", kind: .color)
        let cuedCut = StreamNotes.splitting(slide: cued.groups[0].slides[0].id, in: cued)?.groups.flatMap(\.slides) ?? []
        check("split.soundOnce", cuedCut.count > 1 && cuedCut.filter { $0.audio != nil }.count == 1 && cuedCut.allSatisfy { $0.media != nil })
        if var pictured = verse {
            pictured.groups[0].slides[0].media = MediaRef(path: "#000000", kind: .color)
            let made = ScriptureWave.splitting(slide: pictured.groups[0].slides[0].id, in: pictured)?.groups[0].slides ?? []
            check("split.keepsPicture", made.count > 1 && made.allSatisfy { $0.media != nil })
        }
        store.update(notes)
        live.perform(.triggerSlide(presentation: notes.id, index: 0), source: "test")
        let onNow = find("fits", stream(taught)), held2 = ReadyCheck.split(ReadyCheck.tooLong(taught, screens: feeds).slides, in: taught)
        check("ready.splitWaits", onNow?.ok == false && onNow?.button == nil && held2 == 0 && store.presentation(notes.id)?.groups.flatMap(\.slides).count == 1)
        live.perform(.clearAll, source: "test")
        // One that can't be cut by itself is still too long, and is gone to instead.
        let stuckIn = service("Test Stuck", nil, [PlaylistItem(kind: .presentation(song.id)), PlaylistItem(kind: .presentation(boxes.id))])
        let stuck = find("stuck", stream(stuckIn))
        check("ready.cantSplit", stuck?.ok == false && stuck?.title == "1 slide won't show well on the stream" && stuck?.detail == "Ready Test Boxes: This slide is too long, and can't be split by itself." && find("fits", stream(stuckIn)) == nil && stuck?.fix == .items([stuckIn.items[1].id], in: stuckIn.id))
        store.editShow { s in s.playlists.append(stuckIn) }

        // How the feeds and the follower are doing.
        let sent = find("obs", stream(nil)), open = find("obs", stream(nil, .waiting)), shut = find("obs", stream(nil, .noOBS))
        check("ready.obs", sent?.title == "OBS is receiving the verse bar and notes" && open?.ok == true && open?.title == "OBS is open" && shut?.ok == false && shut?.title == "OBS isn't open")
        let one = stream(nil, .notSent("Why."), nil, [notesFeed]), bar = stream(nil, .notSent("Why."), nil, [wave])
        check("ready.notSent", one.map(\.title) == ["The notes aren't being sent to OBS"] && one.first?.detail == "Why." && bar.map(\.title) == ["The verse bar isn't being sent to OBS"] && one.first?.fix == .screens)
        check("ready.obsWords", find("obs", stream(nil, .noOBS, nil, [wave]))?.detail == "The verse bar goes to the stream through it."
              && find("obs", stream(nil, .noOBS))?.detail == "The verse bar and notes go to the stream through it."
              && find("obs", stream(nil, .waiting, nil, [wave]))?.detail == "It takes the verse bar when a scene with it is up.")
        let mixed = ReadyCheck.stream(feeds, in: nil, feeds: { $0.id == wave.id ? .received : .notSent("Why.") }, follower: nil)
        check("ready.oneFeedDown", mixed.map(\.ok) == [false, true] && mixed.last?.title == "OBS is receiving the verse bar")
        // A feed sent to a display, or with no output, has nothing to do with OBS.
        var shown = notesFeed; shown.output = .window
        check("ready.feedElsewhere", ReadyCheck.feed(shown) == .elsewhere && ReadyCheck.stream([shown], in: nil, feeds: ReadyCheck.feed, follower: nil).isEmpty)
        if case .notSent = ReadyCheck.feed(notesFeed) { check("ready.feedNowhere", true) } else { check("ready.feedNowhere", false) }
        let states: [(SpeakerFollow.State, Bool)] = [(.missing, false), (.nocamera, false), (.off, true), (.stopped, false), (.ready, true), (.looking, true), (.following, true)]
        check("ready.follower", states.allSatisfy { s, ok in find("follow", stream(nil, .received, s))?.ok == ok } && find("follow", stream(nil, .received, .missing, [wave])) == nil && find("follow", stream(nil)) == nil)
        SpeakerFollow.shared.set(engaged: false)
        if let fix = find("follow", stream(nil, .received, .stopped))?.fix { ReadyCheck.apply(fix) }
        check("ready.followAgain", SpeakerFollow.shared.engaged)
        check("ready.obsShutOnce", stream(nil, .noOBS, .missing).filter { !$0.ok }.count == 1)

        // The whole list: outputs off is one thing to fix, not one for every feed as well.
        store.editShow { $0.screens = [room, stage, wave, notesFeed] }
        func all(_ pl: Playlist?, outputs: Bool = true, there: Bool = true, _ f: ReadyCheck.Feed = .received) -> [ReadyItem] {
            ReadyCheck.items(for: pl, today: wednesday, outputsOn: outputs, connected: { _ in there }, feeds: { _ in f }, follower: .ready)
        }
        let good = service("Test Good", on(2026, 12, 23), [PlaylistItem(kind: .presentation(song.id))])
        check("ready.allGood", all(good).allSatisfy { $0.ok || $0.id == "sound" } && all(good).last?.id == "sound")
        let dark = all(good, outputs: false, .notSent("Turn it on in Screens."))
        check("ready.outputsOff", dark.first?.id == "outputs" && dark.first?.fix == .outputs && dark.filter { !$0.ok && $0.id != "sound" }.count == 1)
        let darkFollower = ReadyCheck.items(for: good, today: wednesday, outputsOn: false, connected: { _ in true }, follower: .missing)
        check("ready.outputsOffOnce", !darkFollower.contains { $0.id == "follow" } && stream(nil, .notSent("Why."), .missing).allSatisfy { $0.id != "follow" })
        check("ready.noService", find("service", all(nil))?.ok == false)
        check("ready.once", Set(all(taught).map(\.id)).count == all(taught).count)

        // Whether the room can see what is live.
        check("unseen.room", !ScreenUse.unseen([room], outputsOn: true) { _ in true } && ScreenUse.unseen([room], outputsOn: true) { _ in false } && ScreenUse.unseen([room], outputsOn: false) { _ in true })
        check("unseen.oneOfTwo", !ScreenUse.unseen([room, { var r = room; r.id = UUID(); r.output = .display("Second"); return r }()], outputsOn: true) { $0 == "Second" })
        check("unseen.notSetUp", !ScreenUse.unseen([stage, wave, nowhere], outputsOn: false) { _ in false })
        // Set up and then turned off: what goes live doesn't reach the room.
        check("unseen.turnedOff", ScreenUse.unseen([off, wave], outputsOn: true) { _ in true } && !ScreenUse.unseen([off, room], outputsOn: true) { _ in true })
        store.update(notes)
        live.perform(.triggerSlide(presentation: notes.id, index: 0), source: "test")
        let offered = ScreenUse.liveSplit(for: notesFeed), notForBar = ScreenUse.liveSplit(for: wave), notForRoom = ScreenUse.liveSplit(for: room)
        if let offered { store.update(offered) }
        check("live.split", (offered?.groups.flatMap(\.slides).count ?? 0) > 1 && notForBar == nil && notForRoom == nil && live.slide?.index == 0
              && live.currentSlide?.slide.id == notes.groups[0].slides[0].id && ScreenUse.liveSplit(for: notesFeed) == nil)
        if offered != nil {
            var longer = notes; longer.groups[0].slides.append(.text("What follows"))
            store.update(longer)
            if let cut = StreamNotes.splitting(slide: longer.groups[0].slides[0].id, in: longer) {
                store.update(cut)
                live.perform(.triggerSlide(presentation: notes.id, index: 1), source: "test")
                store.update(longer)
                check("live.unsplit", live.currentSlide?.slide.id == longer.groups[0].slides[0].id)
            }
        }
        live.perform(.clearAll, source: "test")

        nextWeek(check, song: song, notes: notes)
        await endings(check, song: song)
        await serviceTools(check, song: song, notes: notes)
        await readyTime(check)
    }

    /// Starting next week: its date, what is kept, and one Undo.
    @MainActor private static func nextWeek(_ check: (String, Bool) -> Void, song: Presentation, notes: Presentation) {
        let store = Store.shared, live = Live.shared, cal = Calendar.current
        func on(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h)) ?? Date() }
        func dated(_ d: Date?, _ name: String = "Week Test") -> Playlist { var p = Playlist(name: name, items: []); p.date = d; return p }
        func next(_ own: Date?, _ today: Date) -> DateComponents { cal.dateComponents([.year, .month, .day, .hour], from: NextWeek.date(after: dated(own), today: today)) }
        func ymd(_ y: Int, _ m: Int, _ d: Int) -> DateComponents { DateComponents(year: y, month: m, day: d, hour: 0) }
        check("week.next", next(on(2026, 12, 23), on(2026, 12, 24, 10)) == ymd(2026, 12, 30) && next(on(2026, 12, 23, 18), on(2026, 12, 23, 21)) == ymd(2026, 12, 30))
        check("week.yearEnd", next(on(2026, 12, 30), on(2026, 12, 31)) == ymd(2027, 1, 6) && next(on(2026, 12, 27), on(2027, 1, 1)) == ymd(2027, 1, 3))
        // Clocks change on 4 April and 4 October 2027 in Melbourne, and on 14 March in New York.
        check("week.clocksChange", next(on(2027, 3, 28), on(2027, 3, 29)) == ymd(2027, 4, 4) && next(on(2027, 4, 4), on(2027, 4, 5)) == ymd(2027, 4, 11)
              && next(on(2027, 9, 26), on(2027, 9, 27)) == ymd(2027, 10, 3) && next(on(2027, 10, 3), on(2027, 10, 4)) == ymd(2027, 10, 10) && next(on(2027, 3, 7), on(2027, 3, 8)) == ymd(2027, 3, 14))
        // Started on the day itself, from last week's: it is for today. From long ago, for the next of its day.
        check("week.today", next(on(2026, 12, 16), on(2026, 12, 23, 9)) == ymd(2026, 12, 23) && next(on(2026, 10, 7), on(2026, 12, 21)) == ymd(2026, 12, 23))
        check("week.undated", next(nil, on(2026, 12, 23, 9)) == ymd(2026, 12, 30))
        check("week.headings", NextWeek.tidy("W O R S H I P") == "Worship" && NextWeek.tidy("B I B L E - V E R S E S") == "Bible Verses" && NextWeek.tidy("Closing") == "Closing" && NextWeek.tidy("") == "")

        // The service itself goes on, under its own id, name and number; last time's is a copy beside it.
        let film = MediaRef(path: "#101010", kind: .color)
        var week = Playlist(name: "Week Test", items: [PlaylistItem(kind: .header("W O R S H I P")), PlaylistItem(kind: .presentation(song.id)), PlaylistItem(kind: .media(film)),
                                                       PlaylistItem(kind: .presentation(notes.id)), PlaylistItem(kind: .placeholder("Song 2"))])
        week.date = on(2026, 12, 23); let setlist = UUID(); week.directorSetlistID = setlist
        let other = Playlist(name: "Week Test Other", items: [])
        store.editShow { s in s.playlistFolders.removeAll { $0.name == NextWeek.folder }; s.playlists += [other, week] }
        func numbers() -> [UUID: Int] { Dictionary(uniqueKeysWithValues: store.numberedPlaylists.enumerated().map { ($1.id, $0) }) }
        let was = store.show, order = store.show.playlists.map(\.id), count = numbers()
        store.undoManager.removeAllActions()
        var copy: UUID?
        Store.withTestActing { copy = NextWeek.start(week.id, on: on(2026, 12, 30, 15), keep: NextWeek.usual) }
        let now = store.playlist(week.id), kept = copy.flatMap { store.playlist($0) }, folders = store.show.playlistFolders.filter { $0.name == NextWeek.folder }
        check("week.service", now?.name == "Week Test" && now?.date == on(2026, 12, 30) && now?.directorSetlistID == setlist && now?.items.map(\.id) == [week.items[0].id, week.items[2].id, week.items[4].id])
        // Its day is written the way this Mac writes dates: 23 Dec, or Dec 23.
        check("week.copy", kept?.name.hasPrefix("Week Test ") == true && kept?.name.contains("23") == true && kept?.date == week.date && kept?.directorSetlistID == nil && kept?.items.map(\.kind) == week.items.map(\.kind)
              && Set(kept?.items.map(\.id) ?? []).isDisjoint(with: week.items.map(\.id)))
        check("week.order", store.show.playlists.map(\.id).filter { $0 != copy } == order && order.allSatisfy { numbers()[$0] == count[$0] })
        let closed = (UserDefaults.standard.string(forKey: "playlistFoldersClosed") ?? "").split(separator: ",").map(String.init)
        check("week.folder", folders.count == 1 && folders[0].items == [copy].compactMap { $0 } && closed.contains(folders[0].id.uuidString))
        check("week.library", store.presentation(song.id) != nil && store.presentation(notes.id) != nil)
        store.undoManager.undo()
        check("week.undo", store.show.playlists == was.playlists && store.show.playlistFolders == was.playlistFolders)

        // A second time: the one folder, the newest first, and a name of its own when the date is the same.
        let first = NextWeek.start(week.id, on: on(2026, 12, 23), keep: NextWeek.usual), again = NextWeek.start(week.id, on: on(2026, 12, 30), keep: [])
        let folder = store.show.playlistFolders.filter { $0.name == NextWeek.folder }
        let names = [first, again].compactMap { $0.flatMap { store.playlist($0)?.name } }
        check("week.again", folder.count == 1 && folder[0].items == [again, first].compactMap { $0 } && Set(names).count == 2 && names.last == (names.first ?? "") + " 2" && store.playlist(week.id)?.items.isEmpty == true)

        // Named by its date: it takes its new date for a name, and last time's keeps the old one. Never a name in use.
        func long(_ d: Date) -> String { let f = DateFormatter(); f.dateStyle = .long; return f.string(from: d) }
        let byDate = dated(on(2026, 12, 20), long(on(2026, 12, 20))), planned = dated(on(2026, 12, 27), long(on(2026, 12, 27))), twin = dated(nil, long(on(2026, 12, 20)))
        store.editShow { $0.playlists += [byDate] }
        let c1 = NextWeek.start(byDate.id, on: on(2026, 12, 27), keep: [])
        let plain = store.playlist(byDate.id)?.name == long(on(2026, 12, 27)) && c1.flatMap { store.playlist($0) }?.name == long(on(2026, 12, 20))
        store.editShow { s in s.playlists.removeAll { [byDate.id, c1].contains($0.id) }; s.playlists += [byDate, planned, twin] }
        let c2 = NextWeek.start(byDate.id, on: on(2026, 12, 27), keep: [])
        let taken = [byDate.id, c2, planned.id, twin.id].compactMap { $0.flatMap { store.playlist($0)?.name } }
        check("week.namedByDate", plain && taken.count == 4 && Set(taken).count == 4)
        // Undated: the copy is dated today, and the service gets its date.
        let loose = dated(nil, "Week Test Loose"); store.editShow { $0.playlists.append(loose) }
        let c3 = NextWeek.start(loose.id, on: on(2026, 12, 30), keep: []).flatMap { store.playlist($0) }
        check("week.undatedCopy", c3?.date == cal.startOfDay(for: Date()) && store.playlist(loose.id)?.date == on(2026, 12, 30) && c3?.name != "Week Test Loose")

        // Refused while something from it is on the screens, also behind a verse; and once it is off, Back and Next don't
        // return to what has left the service.
        store.editShow { s in if let i = s.playlists.firstIndex(where: { $0.id == week.id }) { s.playlists[i].items = week.items } }
        let size = store.show.playlists.count
        live.perform(.triggerPlaylistItem(playlist: week.id, item: 1, slide: 0), source: "test")
        let refused = NextWeek.start(week.id, on: on(2027, 1, 6), keep: [])
        live.show(aside: notes.id, source: "test")
        let behind = NextWeek.start(week.id, on: on(2027, 1, 6), keep: [])
        live.perform(.clearAll, source: "test"); live.perform(.triggerPlaylistItem(playlist: week.id, item: 2, slide: 0), source: "test")
        let picture = NextWeek.start(week.id, on: on(2027, 1, 6), keep: [])
        check("week.refused", refused == nil && behind == nil && picture == nil && store.show.playlists.count == size && store.playlist(week.id)?.items == week.items)
        live.perform(.clearAll, source: "test"); UIState.shared.presentationID = nil
        let went = NextWeek.start(week.id, on: on(2027, 1, 6), keep: [.headings])
        check("week.forgets", went != nil && live.backTo == nil && live.nextPress == nil)
        // The same after a picture from the bin took a song's place and was cleared by itself.
        let pair = Presentation(name: "Week Test Pair", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("la one"), .text("la two")])])
        store.update(pair)
        var under = dated(on(2026, 12, 23), "Week Test Under"); under.items = [PlaylistItem(kind: .presentation(pair.id))]
        store.editShow { $0.playlists.append(under) }
        live.perform(.triggerPlaylistItem(playlist: under.id, item: 0, slide: 0), source: "test")
        live.perform(.playMedia(MediaRef(path: "#404040", kind: .color)), source: "test")
        live.perform(.clear(.media), source: "test"); UIState.shared.presentationID = nil
        let hadNext = live.nextPress != nil
        let movedOn = NextWeek.start(under.id, on: on(2026, 12, 30), keep: [])
        check("week.forgetsUnderMedia", hadNext && movedOn != nil && live.nextPress == nil)
        store.delete(pair.id)
        // Even on its own day, the copy just kept is not the service in use.
        let keepShow = store.show, today = dated(cal.startOfDay(for: Date()), "Week Test Today")
        store.editShow { $0.playlists = [today]; $0.playlistFolders = [] }
        let held = NextWeek.start(today.id, on: NextWeek.date(after: today), keep: [])
        check("week.currentIsTheNewOne", held != nil && store.currentPlaylist?.id == today.id)
        store.editShow { $0 = keepShow }
        // Called Sunday, it goes on to a Sunday, whichever day it was made.
        let sundays = dated(on(2026, 12, 17), Calendar.current.weekdaySymbols[0])
        check("week.namedDay", NextWeek.date(after: sundays, today: on(2026, 12, 20)) == on(2026, 12, 27))
    }

    /// What Claude has for the same things: ready_check, start_next_week, live back to last, a verse beside the service, and get_now.
    @MainActor private static func serviceTools(_ check: (String, Bool) -> Void, song: Presentation, notes: Presentation) async {
        let store = Store.shared, live = Live.shared, ui = UIState.shared, cal = Calendar.current
        var asked = false
        func call(_ tool: String, _ input: [String: Any]) async -> (AssistantTools.Outcome, [String: Any]) {
            let o = await AssistantTools.run(tool, input) { _ in asked = true; return false }
            return (o, (try? JSONSerialization.jsonObject(with: Data(o.text.utf8))) as? [String: Any] ?? [:])
        }
        check("tools.listed", ServiceTools.names.allSatisfy { n in AssistantTools.listed.contains { $0["name"] as? String == n } } && Connector.instructions.contains("ready_check") && Connector.instructions.contains("back to last"))
        // Four slides of notes, a reading further on, and a song after it.
        let words = Presentation(name: "Tool Test Notes", kind: .message, groups: [SlideGroup(name: "Notes", color: .white, slides: ["one", "two", "three", "four"].map { .text("point \($0)") })])
        store.update(words)
        guard let reading = (try? Bible.current.passages("John 3:16-17")).map({ BibleTools.save(Bible.current.presentation($0), addToService: false) }) else { check("tools.reading", false); return }
        var pl = Playlist(name: "Tool Test Service", items: [PlaylistItem(kind: .header("One")), PlaylistItem(kind: .presentation(words.id)), PlaylistItem(kind: .placeholder("Song 2")),
                                                            PlaylistItem(kind: .presentation(reading.id)), PlaylistItem(kind: .presentation(song.id))])
        pl.date = cal.date(from: DateComponents(year: 2026, month: 12, day: 23))
        store.editShow { $0.playlists.append(pl) }
        ui.playlistID = pl.id; ui.itemIndex = nil; ui.presentationID = nil

        // Reading changes nothing, and makes no undo step.
        func library() -> Data? { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return try? e.encode(store.show) }
        let was = library(), had = store.presentations, undo = store.nextUndoName
        let (looked, list) = await call("ready_check", ["playlist": "Tool Test Service"])
        let fix = list["to_fix"] as? [[String: Any]] ?? []
        let slot = fix.first { $0["what"] as? String == "1 empty slot in the service" }
        check("tools.ready", !looked.isError && list["service"] as? String == pl.name && list["ready"] as? Bool == false && slot?["detail"] as? String == "Song 2" && slot?["how"] is String && list["fine"] is [[String: Any]])
        check("tools.readyChangesNothing", library() == was && store.presentations == had && store.nextUndoName == undo && live.onNow == nil)
        let nowhere = await call("ready_check", ["playlist": "No Such Service"]).0
        check("tools.readyWhich", nowhere.isError)

        // A verse from Claude, though the service has it further on, and back.
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: 1, slide: 1), source: "test")
        let none = await call("live", ["command": "back to last"])
        let shown = await call("live", ["command": "bible jn 3 16-17"]).0
        let aside = live.slide?.presentationID == reading.id && live.slide?.playlistID == nil
        let now = await call("get_now", [:]).1, button = now["next_button"] as? [String: Any]
        check("tools.now", button?["presentation"] as? String == reading.name && button?["n"] as? Int == 2 && now["back_to_last"] as? String == words.name && now["room_sees_it"] as? Bool == false)
        _ = await call("live", ["command": "next"]); _ = await call("live", ["command": "next"])
        check("tools.liveBible", !shown.isError && aside && live.slide == Live.Cue(presentationID: words.id, index: 2, playlistID: pl.id, itemIndex: 1))
        let back = await call("live", ["command": "back to last"]).0
        check("tools.back", none.0.isError && !back.isError && back.summary == "Live: Back to \(reading.name)" && live.slide?.presentationID == reading.id && live.slide?.index == 1)
        _ = await call("live", ["command": "back to last"]); _ = await call("live", ["command": "back"])
        check("tools.backIsPrevious", live.slide == Live.Cue(presentationID: words.id, index: 1, playlistID: pl.id, itemIndex: 1))
        _ = await call("bible", ["action": "slides", "reference": "John 3:16-17", "show": true])
        check("tools.bibleShow", live.slide == Live.Cue(presentationID: reading.id, index: 0) && live.nextPress != nil && live.kept != nil)
        let bad = await call("live", ["command": "bible nowhere 3 16"]).0
        check("tools.badReference", bad.isError && live.slide?.presentationID == reading.id)

        // Next week: refused while it is on, then done in one step that undo takes back, asking nothing.
        let before = store.show.playlists
        let on = await call("start_next_week", ["playlist": pl.name]).0
        live.perform(.clearAll, source: "test")
        let badDate = await call("start_next_week", ["playlist": pl.name, "date": "soon"]).0, early = await call("start_next_week", ["playlist": pl.name, "date": "2026-12-23"]).0
        let badKeep = await call("start_next_week", ["playlist": pl.name, "keep": ["everything"]]).0
        check("tools.weekRefuses", [on, badDate, early, badKeep].allSatisfy(\.isError) && store.show.playlists == before)
        asked = false
        let (done, week) = await call("start_next_week", ["playlist": pl.name, "date": "2026-12-30", "keep": ["headings", "songs"]])
        let last = week["last_time"] as? [String: Any], lastID = (last?["id"] as? String).flatMap(UUID.init)
        let again = await call("start_next_week", ["playlist": lastID?.uuidString ?? ""]).0
        check("tools.week", !done.isError && !asked && store.playlist(pl.id)?.items.count == 2 && store.playlist(pl.id)?.date == cal.date(from: DateComponents(year: 2026, month: 12, day: 30))
              && lastID.flatMap { store.playlist($0) }?.items.count == 5 && last?["folder"] as? String == NextWeek.folder && (week["kept"] as? [String]) == ["Headings", "Songs"] && (week["left_out"] as? [String]) == ["Bible readings", "Sermon notes", "Empty slots"])
        check("tools.weekPast", again.isError)
        // A call that changes nothing leaves nothing to undo.
        let steps = store.connectorUndo.map(\.at)
        for _ in 0..<20 { _ = await call("start_next_week", ["playlist": lastID?.uuidString ?? ""]) }
        check("tools.noEmptyUndo", store.connectorUndo.map(\.at) == steps)
        _ = await call("undo", [:])
        check("tools.weekUndo", store.playlist(pl.id)?.items == pl.items && lastID.map { store.playlist($0) == nil } == true)
        var shows = Playlist(name: "Tool Test Pictures", items: [PlaylistItem(kind: .media(MediaRef(path: "#101010", kind: .color))), PlaylistItem(kind: .header("End"))])
        shows.date = pl.date
        store.editShow { $0.playlists.append(shows) }
        live.perform(.triggerPlaylistItem(playlist: shows.id, item: 0, slide: 0), source: "test")
        let nextTo = await call("edit_playlist", ["playlist": shows.name, "insert": ["header": "After"], "after": "live"]).0
        let takeOut = await call("edit_playlist", ["playlist": shows.name, "remove": "1"]).0
        check("tools.livePicture", !nextTo.isError && takeOut.isError && store.playlist(shows.id)?.items.count == 3)
        live.perform(.clearAll, source: "test")
    }

    /// The words for what a video's end does.
    @MainActor private static func endings(_ check: (String, Bool) -> Void, song: Presentation) async {
        let store = Store.shared, live = Live.shared
        var film = MediaRef(path: "/none/film.mp4", kind: .video); film.adjust = MediaAdjust(); film.adjust?.end = .next
        let pl = Playlist(name: "Ending Test", items: [PlaylistItem(kind: .media(film)), PlaylistItem(kind: .header("Then")), PlaylistItem(kind: .presentation(song.id)), PlaylistItem(kind: .media(film))])
        store.editShow { $0.playlists.append(pl) }
        func ends(_ b: MediaAdjust.End) -> String { var m = film; m.adjust?.end = b; return PlayheadStrip.ending(m, live) }
        check("ending.words", ends(.loop) == "Then it starts again" && ends(.hold) == "Then it stops on the last picture" && ends(.clear) == "Then the screens go black")
        live.perform(.triggerSlide(presentation: song.id, index: 0), source: "test")
        check("ending.behindWords", ends(.clear) == "Then it goes black behind the words")
        let notice = Presentation(name: "Ending Notice", kind: .announcement, groups: [SlideGroup(name: "Part", color: .white, slides: [.text("news")])])
        store.update(notice)
        live.perform(.triggerSlide(presentation: notice.id, index: 0), source: "test")
        check("ending.behindNotice", ends(.clear) == "Then it goes black behind the words")
        live.perform(.clearAll, source: "test"); store.delete(notice.id)
        live.perform(.clearAll, source: "test")
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: 0, slide: 0), source: "test")
        let goes = ends(.next)
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: 3, slide: 0), source: "test")
        check("ending.nextWords", goes == "Then it goes on to Ready Test Song" && ends(.next) == "Then the screens go black")
        live.perform(.clearAll, source: "test"); live.forget(service: pl.id)
    }

    /// One look at the largest service here, on the main thread. A practice library is timed by running this suite on a copy of it.
    @MainActor private static func readyTime(_ check: (String, Bool) -> Void) async {
        let store = Store.shared
        guard let pl = store.show.playlists.max(by: { $0.items.count < $1.items.count }) else { check("ready.quick", false); return }
        // The first look lays every slide out: the longest it holds the window up.
        let feeds = store.show.screens.filter { $0.enabled && $0.content != nil }
        var longest = 0.0, last = Date()
        let beat = Task { @MainActor in while !Task.isCancelled { longest = max(longest, Date().timeIntervalSince(last) * 1000); last = Date(); await Task.yield() } }
        await Task.yield(); last = Date(); longest = 0
        await ReadyCheck.prepare(pl, screens: feeds)
        beat.cancel()
        var took: [Double] = []
        for _ in 0..<8 { let t = Date(); _ = ReadyCheck.items(for: pl, outputsOn: true, follower: .ready); took.append(Date().timeIntervalSince(t) * 1000); await Task.yield() }
        print("ready: laid out, never held up for more than \(String(format: "%.1f", longest)) ms")
        print("ready: \(pl.items.count) items, \(store.presentations.count) presentations: first \(String(format: "%.1f", took[0])) ms, then \(String(format: "%.1f", took.dropFirst().max() ?? 0)) ms at most")
        check("ready.quick", (took.max() ?? 99) < 20 && longest < 30)
        // Stopped part way, a look ends there: the slides left aren't laid out on the main thread for an answer nobody takes.
        let stopped = Task { @MainActor in await ReadyCheck.look(at: pl) }
        stopped.cancel()
        let left = await stopped.value
        check("ready.cancelledLookStops", left.isEmpty)
        // Kept answers are only for the presentation as it is: an edit, or a change to the feed, is seen at once.
        guard var p = store.presentations.first(where: { $0.name == "Ready Test Notes" }) else { check("ready.keptAnswers", false); return }
        let service = Playlist(name: "Fresh", items: [PlaylistItem(kind: .presentation(p.id))])
        var notes = ScreenConfig(name: "Test Notes"); notes.content = .notes
        let id = p.groups[0].slides[0].id, long = p.groups[0].slides[0].elements[0].text + String(repeating: "\nand on we go through the night until the morning comes to us again", count: 20)
        p.groups[0].slides = [.text("Short. A few words only.")]; store.update(p)
        let short = ReadyCheck.tooLong(service, screens: [notes])
        p.groups[0].slides[0].elements[0].text = long; store.update(p)
        let grown = ReadyCheck.tooLong(service, screens: [notes]), unasked = ReadyCheck.tooLong(service, screens: [])
        check("ready.keptAnswers", short.slides.isEmpty && short.total == 1 && grown.slides[p.id]?.count == 1 && unasked.slides.isEmpty && unasked.total == 0 && id != p.groups[0].slides[0].id)
    }
}
#endif
