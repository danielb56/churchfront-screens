// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit

/// Checks what NEXT, Space, Back and a verse typed in the middle of a service put on the screens (`Live.nextPress`,
/// `Live.goBack`, `Live.show(aside:)`, `VerseEntry`), and the references people type in a hurry (`Bible.loosened`).
/// Part of the main regression suite (`BugfixSelfTest`). Songs and notes are made up; the verses are the King James Version.
extension BugfixSelfTest {
    static func showNext(_ check: (String, Bool) -> Void) async {
        typedReferences(check)
        let store = Store.shared, live = Live.shared, ui = UIState.shared
        let keepShow = store.show, keepMode = ui.mode, keepTranslation = VerseEntry.shared.translation
        let keepUI = (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex)
        let had = Set(store.presentations.map(\.id))
        // The bin's silence is a real file, so it plays, and nothing is heard.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("show-next-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let quiet = folder.appendingPathComponent("quiet.wav")
        var wav = SoundTest.chime(); wav.replaceSubrange(44..., with: Data(count: wav.count - 44)); try? wav.write(to: quiet)
        ui.mode = .operate
        VerseEntry.shared.choose("KJV")
        defer {
            live.perform(.clearAll, source: "test")
            for p in store.presentations where !had.contains(p.id) { store.delete(p.id) }
            store.editShow { $0 = keepShow }
            VerseEntry.shared.choose(keepTranslation)
            ui.mode = keepMode
            (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex) = keepUI
            try? FileManager.default.removeItem(at: folder)
        }

        func made(_ name: String, _ kind: PresentationKind, _ words: [String]) -> Presentation {
            let p = Presentation(name: "Next Test " + name, kind: kind, groups: [SlideGroup(name: "Part", color: .white, slides: words.map { .text($0) })])
            store.update(p); return p
        }
        func item(_ p: Presentation) -> PlaylistItem { PlaylistItem(kind: .presentation(p.id)) }
        func item(_ m: MediaRef) -> PlaylistItem { PlaylistItem(kind: .media(m)) }
        let a = made("A", .song, ["la one", "la two", "la three"]), b = made("B", .song, ["lo one", "lo two"]), c = made("C", .song, ["li one", "li two"])
        let notes = made("Notes", .message, ["point one", "point two", "point three", "point four"]), last = made("Last", .song, ["end one", "end two"])
        let notice = made("Notice", .announcement, ["news one", "news two"])
        let film = MediaRef(path: "#101010", kind: .color), picture = MediaRef(path: "#202020", kind: .color), loop = MediaRef(path: "#303030", kind: .color)
        let sound = MediaRef(path: quiet.path, kind: .audio, loop: false)
        // 0 header, 1 A, 2 film, 3 B, 4 notes, 5 C, 6 notice, 7 A again, 8 last
        let items = [PlaylistItem(kind: .header("Start")), item(a), item(film), item(b), item(notes), item(c), item(notice), item(a), item(last)]
        let pl = Playlist(name: "Next Test Service", items: items)
        store.editShow { $0.playlists.append(pl) }

        func service(_ change: ([PlaylistItem]) -> [PlaylistItem]) {
            store.editShow { s in if let i = s.playlists.firstIndex(where: { $0.id == pl.id }) { s.playlists[i].items = change(s.playlists[i].items) } }
        }
        /// Everything off, the service as it was made, and nothing open from the test before.
        func fresh() {
            live.perform(.clearAll, source: "test"); live.forget(service: pl.id)
            for p in [a, b, c, notes, last, notice] where store.presentation(p.id) != p { store.update(p) }
            service { _ in items }
            ui.playlistID = pl.id; ui.itemIndex = nil; ui.presentationID = nil
        }
        /// Clicks an item in the list, as `Sidebar.select` does.
        func open(_ i: Int) {
            guard case .presentation(let id)? = store.playlist(pl.id)?.items[safe: i]?.kind else { return }
            ui.presentationID = id; ui.playlistID = pl.id; ui.itemIndex = i
        }
        func put(_ i: Int, _ slide: Int = 0) { live.perform(.triggerPlaylistItem(playlist: pl.id, item: i, slide: slide), source: "test") }
        func type(_ reference: String) { VerseEntry.shared.start(); VerseEntry.shared.typed = reference; VerseEntry.shared.putUp() }
        func press() { live.pressNext(source: "test") }
        /// Where the service is: its item and slide, both from 0. A picture or sound has no slide; nil for anything else.
        func at(_ i: Int, _ slide: Int? = nil) -> Bool {
            guard let s = slide else { return live.slide == nil && live.announcement == nil && live.place == Live.Place(playlist: pl.id, index: i) }
            let cue = live.slide ?? live.announcement
            return cue?.playlistID == pl.id && cue?.itemIndex == i && cue?.index == s
        }
        func verse(_ name: String, _ slide: Int = 0) -> Bool { live.presentation(for: live.slide)?.name == name && live.slide?.index == slide && live.slide?.playlistID == nil }

        // Song to video to song: Back goes to what was on, where it was up to, and back again.
        fresh()
        check("back.nothingYet", live.onNow == nil)
        put(1, 1); put(2); put(3)
        let name = live.backTo.map(live.name)
        live.goBack(); let film1 = at(2)
        live.goBack(); let b1 = at(3, 0)
        check("back.toggles", name == film.shortName && film1 && b1 && live.backTo.map(live.name) == film.shortName)
        fresh(); put(1, 1); put(3); live.perform(.next, source: "test"); live.goBack()
        let a2 = at(1, 1); live.goBack()
        check("back.whereItWasUpTo", a2 && at(3, 1))
        put(3, 0)
        check("back.sameItemIsNotBefore", live.backTo.map(live.name) == a.name)

        // Everything cleared: Back brings it up again, and what was on before that isn't offered as if it were.
        fresh(); put(1); put(3, 1); live.perform(.clearAll, source: "test")
        let cleared = live.backTo.map(live.name); live.goBack()
        check("back.afterClear", cleared == b.name && at(3, 1) && live.backTo == nil)
        fresh(); put(1, 2); put(2); live.perform(.clear(.media), source: "test"); let gone = live.media == nil; live.goBack()
        check("back.afterClearMedia", gone && at(2))
        // The picture behind a song's words cleared: the words stay, and so does the way back to what was before them.
        var backed = b; backed.groups[0].slides[0].media = loop; store.update(backed)
        fresh(); store.update(backed); put(2); put(3)
        let behind = live.media?.path == loop.path
        live.perform(.clear(.media), source: "test"); live.perform(.clear(.announcements), source: "test")
        check("back.backgroundCleared", behind && live.media == nil && at(3, 0) && live.backTo.map(live.name) == film.shortName)

        // Several things put on by one macro count as one, whichever order they come in.
        fresh(); put(4, 1)
        live.run([.playMedia(loop), .triggerSlide(presentation: a.id, index: 0)])
        try? await Task.sleep(nanoseconds: 80_000_000)
        let both = live.slide?.presentationID == a.id && live.media?.path == loop.path && live.backTo.map(live.name) == notes.name
        live.goBack()
        check("back.macro", both && at(4, 1) && live.media == nil && live.backTo.map(live.name) == a.name)

        // A slide's own background isn't something that was on by itself, and it comes back with the words it was behind.
        fresh(); store.update(backed); put(3); live.perform(.next, source: "test")
        let under = live.media?.path == loop.path
        put(2); live.goBack()
        check("back.background", under && at(3, 1) && live.media?.path == loop.path)
        fresh(); store.update(backed); put(3); live.perform(.next, source: "test"); live.perform(.clear(.media), source: "test"); put(2); live.goBack()
        check("back.backgroundStaysOff", at(3, 1) && live.media == nil)
        fresh(); store.update(backed); put(3); type("jn 3 16"); let words = live.media == nil; press()
        check("kept.background", words && at(3, 1) && live.media?.path == loop.path)
        var sung = b; sung.groups[0].slides[0].audio = sound
        fresh(); store.update(sung); put(1); put(3); let own = live.audio != nil && live.backTo.map(live.name) == a.name; put(2); live.goBack()
        check("back.ownSound", own && at(3, 0) && live.media == nil && live.audio != nil)
        fresh(); put(3); live.perform(.playMedia(sound), source: "test")
        let playing = live.slide == nil && live.audio != nil && live.onNow == .media(sound, nil); live.goBack()
        check("back.fromSound", playing && at(3, 0) && live.audio == nil && live.backTo.map(live.name) == sound.shortName)

        // Announcements are gone back to, and from.
        fresh(); put(6, 1); put(8); live.goBack()
        let news = live.announcement?.index == 1 && live.slide == nil; live.goBack()
        check("back.announcement", news && at(8, 0) && live.announcement == nil)

        // What was on before is deleted, moved, or changed, and the service reordered, while something else is on.
        fresh(); put(3, 1); put(1); store.delete(b.id)
        check("back.deleted", live.backTo == nil)
        fresh(); put(3, 1); put(1)
        service { $0.filter { $0.id != items[3].id } }
        live.goBack()
        check("back.takenOut", live.slide?.presentationID == b.id && live.slide?.index == 1 && live.place == nil)
        fresh(); put(3, 1); put(1)
        service { var i = $0; i.append(i.remove(at: 3)); return i }
        live.goBack()
        check("back.moved", at(8, 1) && live.slide?.presentationID == b.id)
        fresh(); put(3, 1); put(1)
        var longer = b; longer.groups[0].slides.insert(.text("new first"), at: 0); store.update(longer); live.goBack()
        check("back.slidesChanged", at(3, 2) && live.currentSlide?.slide.plainText == "lo two")
        // The same song twice in a service: each place is its own.
        fresh(); put(1, 2); put(7, 0); live.goBack(); let first = at(1, 2); press(); let after = at(2)
        put(7, 0); put(1, 1); live.goBack()
        check("back.sameSongTwice", first && after && at(7, 0))



        // A verse typed during the notes: Next goes through its slides and on to the next note, Previous returns to this one.
        let two = "John 3:16–17 (KJV)", one = "John 3:16 (KJV)", other = "Psalms 1:1 (KJV)".replacingOccurrences(of: "Psalms", with: "Psalm")
        fresh(); put(4, 1); type("jn 3 16 17")
        let up = verse(two), kept = live.backTo.map(live.name) == notes.name, closed = !VerseEntry.shared.open && VerseEntry.shared.typed.isEmpty
        press(); let second = verse(two, 1); let coming = live.nextPress == .slide(Live.Cue(presentationID: notes.id, index: 2, playlistID: pl.id, itemIndex: 4))
        press()
        check("kept.verse", up && kept && closed && second && coming && at(4, 2) && ui.presentationID == notes.id && ui.itemIndex == 4)
        press()
        check("kept.goesOn", at(4, 3))
        fresh(); put(4, 1); type("jn 3 16 17"); live.perform(.previous, source: "test")
        check("kept.previous", at(4, 1))
        fresh(); put(4, 1); type("jn 3 16"); type("ps 1 1")
        let next2 = verse(other), backToOne = live.backTo.map(live.name) == one
        press()
        check("kept.secondVerse", next2 && backToOne && at(4, 2))
        fresh(); put(4, 1); type("jn 3 16"); type("ps 1 1"); live.goBack(); let again = verse(one); press()
        check("kept.backAmongVerses", again && at(4, 2))
        fresh(); put(4, 1); type("jn 3 16"); live.goBack(); press()
        check("kept.backThenNext", at(4, 2))
        fresh(); put(4, 1); type("jn 3 16"); live.goBack(); live.goBack(); press()
        check("kept.backTwice", at(4, 2))

        // The verse is in the service further on as well: it is still put up beside it, and stays beside it when one
        // of its other slides is clicked.
        fresh(); type("jn 3 16 17")
        let id = live.slide?.presentationID ?? UUID()
        fresh(); service { $0 + [PlaylistItem(kind: .presentation(id))] }
        put(4, 1); type("jn 3 16 17"); let beside = verse(two) && live.place == nil
        live.perform(.triggerSlide(presentation: id, index: 1), source: "test"); let still = verse(two, 1); press()
        check("kept.alsoInService", beside && still && at(4, 2))
        fresh(); service { $0 + [PlaylistItem(kind: .presentation(id))] }; put(4, 1); type("jn 3 16 17"); put(9, 1)
        check("kept.itsOwnItem", at(9, 1) && live.kept == nil)

        // The verse cleared: the service goes on from its place, and the window goes with it, whatever was open before.
        fresh(); open(4); put(4, 1); type("jn 3 16"); live.perform(.clearAll, source: "test"); let dark = live.onNow == nil; press()
        check("kept.verseCleared", dark && at(4, 2) && ui.presentationID == notes.id)
        press()
        check("kept.verseClearedGoesOn", at(4, 3))
        fresh(); open(4); put(4, 1); type("jn 3 16"); live.perform(.clear(.slide), source: "test"); live.perform(.nextItem, source: "test")
        check("kept.clearedNextItem", at(5, 0))
        fresh(); open(4); put(4, 1); type("jn 3 16"); live.perform(.clearAll, source: "test"); live.goBack()
        check("kept.clearedBack", verse(one))
        fresh(); open(4); put(4, 1); type("jn 3 16"); live.perform(.clearAll, source: "test"); open(8); press()
        check("kept.clearedThenOpened", at(8, 0))
        fresh(); open(4); put(4, 1); type("jn 3 16"); open(8); let picked = live.nextPress; live.perform(.clearAll, source: "test")
        check("kept.openedThenCleared", live.nextPress == picked && picked == .slide(Live.Cue(presentationID: last.id, index: 0, playlistID: pl.id, itemIndex: 8)))
        // The item after it, from the verse: the one after the notes, not the service's first.
        fresh(); open(4); put(4, 1); type("jn 3 16"); live.perform(.nextItem, source: "test")
        check("kept.nextItem", at(5, 0))
        fresh(); open(4); put(4, 1); type("jn 3 16")
        check("kept.mark", live.itemAfterLive(in: store.playlist(pl.id)!) == 4)

        // A picture from the media bin, before the verse and after it.
        fresh(); put(4, 1); live.perform(.playMedia(picture), source: "test"); type("jn 3 16"); let p1 = live.backTo.map(live.name) == picture.shortName; press()
        check("kept.pictureBefore", p1 && at(4, 2))
        fresh(); put(4, 1); type("jn 3 16"); live.perform(.playMedia(picture), source: "test"); press()
        check("kept.pictureAfter", at(4, 2))
        fresh(); put(4, 1); type("jn 3 16 17"); live.perform(.playMedia(picture), source: "test"); press(); let rest = verse(two, 1); press()
        check("kept.pictureAmongVerses", rest && at(4, 2))
        fresh(); put(4, 1); live.perform(.playMedia(picture), source: "test"); live.perform(.clearAll, source: "test"); type("jn 3 16"); press()
        check("kept.pictureCleared", at(4, 2))

        // From a service's own picture or sound: the item after it. Also when it has ended or been cleared by itself.
        fresh(); put(1); put(2); type("jn 3 16"); press()
        check("kept.fromPicture", at(3, 0))
        fresh(); put(1); put(2); live.takeOff { live.stopMedia() }; let over = live.backTo.map(live.name) == film.shortName; type("jn 3 16"); press()
        check("kept.fromEndedVideo", over && at(3, 0))
        fresh(); put(6, 0); type("jn 3 16"); press()
        check("kept.fromAnnouncement", at(6, 1))

        // The end of the service, and a verse with nothing on before it: nothing comes up by surprise.
        fresh(); put(8, 1); type("jn 3 16"); let end = live.nextPress == nil; press()
        check("kept.endOfService", end && verse(one))
        fresh(); type("jn 3 16"); let none = live.nextPress; press()
        check("kept.nothingBefore", none == nil && verse(one) && live.kept == nil)
        open(1); press()
        check("kept.nothingBeforeThenOpened", at(1, 0))

        // The kept item is deleted, taken out or moved while the verse is up: the service goes on to what comes after it.
        fresh(); put(4, 1); type("jn 3 16"); store.delete(notes.id); press()
        check("kept.deleted", live.slide?.presentationID == c.id && live.slide?.itemIndex == 4)
        fresh(); put(4, 1); type("jn 3 16"); service { $0.filter { $0.id != items[4].id } }; press()
        check("kept.takenOut", live.slide?.presentationID == c.id && live.slide?.itemIndex == 4)
        fresh(); put(8, 0); type("jn 3 16"); service { $0.filter { $0.id != items[8].id } }
        check("kept.lastTakenOut", live.nextPress == nil)
        fresh(); put(4, 1); type("jn 3 16"); service { var i = $0; let n = i.remove(at: 4); i.insert(n, at: 1); return i }; press()
        check("kept.moved", at(1, 2) && live.slide?.presentationID == notes.id)
        fresh(); put(4, 1); type("jn 3 16"); var more = notes; more.groups[0].slides.insert(.text("new"), at: 0); store.update(more); press()
        check("kept.slidesChanged", at(4, 3) && live.currentSlide?.slide.plainText == "point three")
        fresh(); put(4, 1); type("jn 3 16"); store.editShow { $0.playlists.removeAll { $0.id == pl.id } }; _ = live.nextPress; live.perform(.next, source: "test")
        check("kept.serviceDeleted", live.slide != nil)
        store.editShow { $0.playlists.append(pl) }

        // A presentation opened after the live one went up is what NEXT starts. One left open from before isn't, and nor
        // is one a remote, a macro or a tool leaves behind by putting something else up.
        fresh(); put(1); open(3)
        let start = live.nextPress; press()
        check("next.opened", start == .slide(Live.Cue(presentationID: b.id, index: 0, playlistID: pl.id, itemIndex: 3)) && at(3, 0))
        fresh(); open(1); put(3); let left = ui.presentationID == a.id; press()
        check("next.leftOpen", left && at(3, 1))
        fresh(); put(8); open(1); put(3); press()
        check("next.leftOpenWhileOn", at(3, 1))
        fresh(); open(1); live.run([.triggerPlaylistItem(playlist: pl.id, item: 3, slide: 0)]); try? await Task.sleep(nanoseconds: 60_000_000); press()
        check("next.leftOpenByMacro", at(3, 1))
        fresh(); open(1); live.perform(.triggerSlide(presentation: b.id, index: 0), source: "assistant"); press()
        check("next.leftOpenByTool", at(3, 1))
        fresh(); open(1); put(6); press()
        check("next.leftOpenUnderNotice", at(6, 1))
        // Opened, and then a remote moves the live song on: the operator's choice still stands. A remote's own Next isn't changed by it.
        fresh(); put(1); open(3); live.perform(.next, source: "remote"); let on = at(1, 1), waits = live.nextPress; press()
        check("next.openedThenRemote", on && waits == .slide(Live.Cue(presentationID: b.id, index: 0, playlistID: pl.id, itemIndex: 3)) && at(3, 0))
        fresh(); put(1); open(3); open(1); press()
        check("next.openedAndReturned", at(1, 1))
        fresh(); put(1); open(3); check("next.openedMark", live.itemAfterLive(in: store.playlist(pl.id)!) == 3)
        // Another picked in Edit is looked at, not lined up: back in Show, NEXT goes on from what is on.
        fresh(); put(1); ui.mode = .program; open(3); ui.mode = .operate; press()
        check("next.pickedInEdit", at(1, 1))
        fresh(); put(2); ui.mode = .program; open(4); ui.mode = .operate; press()
        check("next.pickedInEditUnderPicture", at(3, 0))
        fresh(); ui.playlistScroll = nil; put(1, 2); press()
        check("next.pictureLeavesNoScroll", at(2) && ui.playlistScroll == nil)

        // Slides left out of the running, and builds that take a press each.
        var hidden = b; hidden.groups[0].slides[0].enabled = false; store.update(hidden)
        fresh(); store.update(hidden); put(1); open(3); let skips = live.nextPress; press()
        check("next.hiddenFirst", skips == .slide(Live.Cue(presentationID: b.id, index: 1, playlistID: pl.id, itemIndex: 3)) && at(3, 1))
        hidden.groups[0].slides[1].enabled = false; store.update(hidden)
        fresh(); store.update(hidden); put(1); open(3); let instead = live.nextPress; press()
        check("next.allHidden", instead == .slide(Live.Cue(presentationID: a.id, index: 1, playlistID: pl.id, itemIndex: 1)) && at(1, 1))
        var built = b
        var each = TextAnimation(unit: .line, effect: .rise, duration: 0.1, stagger: 0); each.start = .onClick
        built.build = .own(each); built.groups[0].slides[0] = .text("one line\nanother line"); store.update(built)
        fresh(); store.update(built); put(3); let steps = live.currentSlide.map { Live.clickSteps($0.slide, theme: store.theme(for: built)) } ?? 0
        let picture1 = live.nextPress; for _ in 0..<steps { press() }; let stays = at(3, 0) && live.nextPress == picture1; press()
        check("next.builds", steps > 0 && stays && at(3, 1))
        fresh(); store.update(built); put(3); open(8); press()
        check("next.buildsThenOpened", at(8, 0))
        fresh(); put(8, 1); let beyond = live.nextPress; press()
        check("next.endOfService", beyond == nil && at(8, 1))
        fresh(); let empty = live.nextPress; press(); let nothing = live.onNow == nil; open(3); let ready = live.nextPress; press()
        check("next.nothingLive", empty == nil && nothing && ready == .slide(Live.Cue(presentationID: b.id, index: 0, playlistID: pl.id, itemIndex: 3)) && at(3, 0))

        // A macro whose first step does nothing puts its video on behind the old song's words
        fresh(); put(3); live.run([.triggerSlide(presentation: UUID(), index: 0), .playMedia(picture)]); try? await Task.sleep(nanoseconds: 80_000_000)
        check("macro.missingSong", live.slide == nil && live.media?.path == picture.path)
        // The item that is on is taken out of the service: Next skips the one after it, or stops working
        fresh(); put(2); service { $0.filter { $0.id != items[2].id } }; press()
        check("next.pictureTakenOut", live.slide?.presentationID == b.id && live.slide?.itemIndex == 2)
        fresh(); put(4, 3); service { $0.filter { $0.id != items[4].id } }; let stayed = live.slide?.presentationID == notes.id && live.place == nil; press()
        check("next.liveTakenOut", stayed && live.slide?.presentationID == c.id && live.slide?.itemIndex == 4)
        fresh(); put(4, 0); service { $0.filter { $0.id != items[4].id } }; live.perform(.previous, source: "test")
        check("previous.liveTakenOut", live.slide?.presentationID == b.id && live.slide?.index == 1)
        fresh(); put(4, 1); store.delete(notes.id); press()
        check("next.liveDeleted", live.slide?.presentationID == c.id)
        // A library song started with NEXT under a video, or after a clear, ends with Next doing nothing
        let guest = made("Guest", .song, ["ta one", "ta two"])
        fresh(); put(1); put(2); ui.presentationID = guest.id; press(); let started = live.slide == Live.Cue(presentationID: guest.id, index: 0); press(); press()
        check("next.afterLibrarySong", started && at(3, 0))
        // Clear all in the middle of the service, then Next: back to a first slide, or to the song before
        fresh(); put(1, 2); put(2); live.perform(.clearAll, source: "test"); press()
        check("next.afterClearPicture", at(3, 0))
        fresh(); put(4, 1); live.perform(.clearAll, source: "test"); press()
        check("next.afterClearNotes", at(4, 2))
        fresh(); put(4, 1); live.perform(.clearAll, source: "test"); open(8); press()
        check("next.afterClearOpened", at(8, 0))
        // Slides added or removed while a picture from the bin is up: Next repeats or skips one
        fresh(); put(4, 1); live.perform(.playMedia(picture), source: "test"); var grown = notes; grown.groups[0].slides.insert(.text("new"), at: 0); store.update(grown); press()
        check("next.editedUnderPicture", at(4, 3) && live.currentSlide?.slide.plainText == "point three")
        // Next after a picture from the bin brings the song back without its background
        var lone = made("Lone", .song, ["da one", "da two", "da three"]); lone.groups[0].slides[0].media = loop; store.update(lone)
        fresh(); live.show(aside: lone.id, source: "test"); live.perform(.next, source: "test"); live.perform(.playMedia(picture), source: "test"); live.perform(.next, source: "test")
        check("next.backgroundAfterPicture", live.slide?.presentationID == lone.id && live.slide?.index == 2 && live.media?.path == loop.path)
        // Next puts up a hidden slide when every slide of the next item is hidden
        var out = b; for i in out.groups[0].slides.indices { out.groups[0].slides[i].enabled = false }
        fresh(); store.update(out); put(2); press()
        check("next.passesHidden", at(4, 0))
        live.perform(.previous, source: "test")
        check("previous.passesHidden", at(2))
        // Back to an announcement comes back without its background
        var framed = notice; framed.groups[0].slides[0].media = loop; store.update(framed)
        fresh(); store.update(framed); put(6); live.perform(.next, source: "test"); put(8); live.goBack()
        check("back.noticeBackground", at(6, 1) && live.media?.path == loop.path)
        // The NEXT picture shows a different slide from the one NEXT puts up, for an item with its own arrangement
        var two2 = b; two2.groups.append(SlideGroup(name: "Other", color: .white, slides: [.text("lo other")]))
        let turned = Arrangement(name: "Turned", groupIDs: [two2.groups[1].id, two2.groups[0].id]); two2.arrangements = [turned]; store.update(two2)
        fresh(); store.update(two2); service { var i = $0; i[3].arrangementID = turned.id; return i }; put(1); open(3)
        var drawn = ""; if case .slide(let n)? = live.nextPress { drawn = live.comingSlide(n)?.slide.plainText ?? "" }; press()
        check("next.pictureArrangement", drawn == "lo other" && live.currentSlide?.slide.plainText == drawn)
        // Back to a music playlist plays one track, then silence, and may name the wrong track
        let walkIn = AudioPlaylist(name: "Next Test Music", tracks: [sound, MediaRef(path: quiet.path, kind: .audio, loop: false)])
        store.editShow { $0.audioPlaylists.append(walkIn) }
        fresh(); live.perform(.playAudioPlaylist(walkIn.id), source: "test"); put(1); let called = live.backTo.map(live.name); live.goBack()
        check("back.musicList", called == walkIn.name && AudioDeck.shared.playlistID == walkIn.id)
        // After a macro puts on a video and then a service item, a clear leaves Next at the old place
        fresh(); put(4, 1); live.run([.playMedia(loop), .triggerPlaylistItem(playlist: pl.id, item: 1, slide: 0)]); try? await Task.sleep(nanoseconds: 80_000_000)
        check("kept.macroMovesOn", at(1, 0) && live.kept == nil)
        // Back brings up a background the song no longer has
        fresh(); store.update(backed); put(3); live.perform(.next, source: "test"); put(2); var swapped = backed; swapped.groups[0].slides[0].media = picture; store.update(swapped); live.goBack()
        check("back.backgroundSwapped", at(3, 1) && live.media?.path == picture.path)
        // "song <name>" and "item <n>" from a remote put up a hidden first slide
        var first0 = b; first0.groups[0].slides[0].enabled = false; store.update(first0)
        check("command.hiddenFirst", CommandParser.parse("song \(b.name)") == [.triggerSlide(presentation: b.id, index: 1)] && CommandParser.parse("song \(b.name) 1") == [.triggerSlide(presentation: b.id, index: 0)])
        store.update(b)

        if let found = try? Bible.kjv.passages("Psalm 117:1") {
            var mine = BibleTools.save(Bible.kjv.presentation(found), addToService: false)
            mine.groups[0].slides[0] = .text("our own words"); store.update(mine)
            let made = BibleTools.save(Bible.kjv.presentation(found), addToService: false), again = BibleTools.save(Bible.kjv.presentation(found), addToService: false)
            check("bible.save.keepsChanges", store.presentation(mine.id)?.groups[0].slides[0].plainText == "our own words" && made.id != mine.id && again.id == made.id)
        }
        if let found = try? Bible.kjv.passages("Psalm 117:2") {
            let plain = VerseEntry.words(found, in: .kjv) == found[0].verses.map(\.text)
            var mine = Bible.kjv.presentation(found); mine.groups[0].slides[0] = .text("said our way"); store.update(mine)
            fresh(); type("ps 117 2")
            check("verse.cardIsRight", plain && VerseEntry.words(found, in: .kjv) == ["said our way"] && live.currentSlide?.slide.plainText == "said our way")
        }

        // A version typed after the verse is used for that verse, and the one that is picked stays as it was
        do {
            let entry = VerseEntry.shared, usual = Bible.chosen
            fresh(); entry.start(); entry.typed = "john 5:6 web"
            let read = entry.showing == "WEB" && entry.found.passages.map(\.reference) == ["John 5:6"] && entry.putUp()
            check("verse.version", read && live.presentation(for: live.slide)?.name == "John 5:6 (WEB)" && Bible.chosen == usual)
            entry.start()
            check("verse.versionOnce", entry.showing == usual && entry.typed.isEmpty)
            entry.typed = "john 5:6 web"; entry.choose("BSB")
            check("verse.versionPicked", entry.typed == "john 5:6" && entry.showing == "BSB" && entry.found.passages.count == 1)
            entry.typed = "john 5:6 tpt"; let refused = !entry.found.passages.isEmpty
            check("verse.versionMissing", !refused && entry.reading.hint?.contains("no tpt") == true)
            entry.close(); Bible.choose(usual); fresh()
            let made = CommandParser.parse("bible john 5:6 web")
            check("verse.versionCommand", { if case .triggerSlide(let id, _)? = made.first { return store.presentation(id)?.name == "John 5:6 (WEB)" }; return false }())
        }

        await wander(check, pl, fresh: fresh, open: open, put: put, type: type, picture: picture, sound: sound, bin: loop)
        fresh()
    }

    /// Presses things in no order at all, thousands of times, and checks after each that NEXT put up what its picture
    /// showed, that Back returned to what it named, and that a verse never lost the service's place.
    @MainActor private static func wander(_ check: (String, Bool) -> Void, _ pl: Playlist, fresh: () -> Void, open: (Int) -> Void, put: (Int, Int) -> Void,
                                          type: (String) -> Void, picture: MediaRef, sound: MediaRef, bin: MediaRef) async {
        let live = Live.shared, store = Store.shared
        var seed: UInt64 = 20_261_225
        func roll(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(n)) }
        func shows(_ stop: Live.Stop) -> Bool {
            switch stop {
            case .slide(let c): return (live.slide ?? live.announcement) == c
            case .media(let m, let at): return live.slide == nil && live.announcement == nil && live.media?.path == m.path && live.place == at
            }
        }
        var nextWrong = 0, backWrong = 0, placeWrong = 0, turnWrong = 0, story: [String] = [], first = ""
        func wrong(_ what: String, _ n: inout Int) { n += 1; if first.isEmpty { first = "\(what) after " + story.suffix(12).joined(separator: ", ") } }
        fresh()
        for turn in 0..<4000 {
            if turn % 400 == 0 { fresh(); story = [] }
            switch roll(12) {
            case 0, 1, 2, 3:
                let next = live.nextPress, was = live.onNow
                live.pressNext(source: "test"); story.append("next")
                if let next { if !shows(next) { wrong("next", &nextWrong) } } else if live.onNow != was { wrong("next from nowhere", &nextWrong) }
            case 4:
                let next = live.upNext, was = live.onNow
                live.perform(.next, source: "remote"); story.append("remote next")
                if let next { if !shows(next) { wrong("remote next", &nextWrong) } } else if live.onNow != was { wrong("remote next from nowhere", &nextWrong) }
            case 5:
                let to = live.backTo, was = live.onNow
                live.goBack(source: "test"); story.append("back")
                if live.onNow != to ?? was { wrong("back to \(String(describing: to)) gave \(String(describing: live.onNow))", &backWrong) }
                if let to, let was, live.backTo.map({ $0.isSame(as: was) }) != true { wrong("back doesn't turn from \(live.name(of: to))", &turnWrong) }
            case 6: live.perform(.previous, source: "test"); story.append("previous")
            case 7: let i = roll(pl.items.count); open(i); story.append("open \(i)")
            case 8: let i = roll(pl.items.count); put(i, roll(2)); story.append("put \(i)")
            case 9:
                // A verse, all the way through, comes out at the slide after the one it was typed over.
                let cue = live.slide ?? live.announcement, from = cue?.playlistID == nil ? nil : cue
                let after = from.flatMap { _ in live.upNext }
                type(["jn 3 16", "jn 3 16 17", "ps 1 1"][roll(3)]); story.append("verse")
                guard from != nil, roll(2) == 0 else { break }
                while live.slide?.playlistID == nil, let n = live.nextPress, case .slide(let c) = n, c.playlistID == nil { live.pressNext(source: "test") }
                if live.nextPress != after { wrong("place", &placeWrong) }
            case 10: live.perform(.playMedia([picture, bin, sound][roll(3)]), source: "test"); story.append("bin")
            default: live.perform([.clearAll, .clear(.slide), .clear(.media), .clear(.announcements)][roll(4)], source: "test"); story.append("clear")
            }
            if turn % 200 == 0 { await Task.yield() }
        }
        if !first.isEmpty { print("wander: \(first)") }
        check("next.pictureIsRight", nextWrong == 0)
        check("back.nameIsRight", backWrong == 0)
        check("back.alwaysTurns", turnWrong == 0)
        check("kept.always", placeWrong == 0)
        _ = store
    }

    /// What people type in a hurry, and that everything taken before still means what it did.
    private static func typedReferences(_ check: (String, Bool) -> Void) {
        let bible = Bible.kjv
        func read(_ s: String) -> String { (try? bible.passages(s)).map { $0.map(\.reference).joined(separator: "; ") } ?? "-" }
        let hurried = ["jn 3 16": "John 3:16",
                       "jn 3, 16": "John 3:16", "jn 3:16, 18": "John 3:16; John 3:18", "jn 3 16, 18-20": "John 3:16; John 3:18–20", "1 cor 13:4,7": "1 Corinthians 13:4; 1 Corinthians 13:7", "jn 3:16,": "John 3:16",
                       "jn 3 18-16": "-", "1 cor 13 7 4": "-", "John 4-3": "-", "jn 3:16-2:5": "-", "jn 3:35-4:2": "John 3:35–4:2",
                       "jn 3 16.": "John 3:16", "ps 23.": "Psalm 23", "jn 3: 16": "John 3:16", "1 cor 13:4-7.": "1 Corinthians 13:4–7",
                       "1 cor 13 4 7": "1 Corinthians 13:4–7", "1jn 4 8": "1 John 4:8", "ps 23": "Psalm 23", "john 3:16-18": "John 3:16–18",
                       "jn 3 16 to 18": "John 3:16–18", "jn 3 16-18": "John 3:16–18", "Psalm 119 105": "Psalm 119:105", "song 1 1": "Song of Solomon 1:1", "jude 3": "Jude 1:3",
                       "John 3:16; 4:1": "John 3:16; John 4:1", "John 3 16; 4:1": "John 3:16; John 4:1", "jn 3 16; ps 1 1": "John 3:16; Psalm 1:1", "jn 3.16": "John 3:16", "  jn  3  16 ": "John 3:16",
                       "2 tim 3 16 17": "2 Timothy 3:16–17", "JN 3 16": "John 3:16", "jn. 3 16": "John 3:16", "jn 3 16 – 18": "John 3:16–18",
                       "jn 99 1": "-", "xyz": "-", "jn": "-", "1": "-", "": "-", "jn 3 99": "-", "xyz 3 16": "-", "jn 3 16 4 2": "-"]
        let misread = hurried.filter { read($0.key) != $0.value }
        if !misread.isEmpty { print("references: \(misread.map { "\($0.key) gave \(read($0.key))" })") }
        check("verse.hurried", misread.isEmpty)

        // The reading a reference had before spaces could stand for its marks: whatever it took is passed on untouched.
        let taken = try! NSRegularExpression(pattern: #"^\s*((?:[1-3]\s*)?[A-Za-z][A-Za-z .]*?)?\s*(\d+)(?::(\d+))?(?:\s*-\s*(\d+)(?::(\d+))?)?\s*(?:[,]\s*(.*))?$"#)
        let bits = ["", " ", "1", "3", "16", "23", ":", "-", ",", ".", "jn", "1 cor", "Song of Solomon", " - ", "to"]
        var changed: [String] = [], looked = 0
        func grow(_ s: String, _ left: Int) {
            if taken.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil { looked += 1; if Bible.loosened(s) != s { changed.append(s) } }
            guard left > 0 else { return }
            for b in bits.dropFirst() { grow(s + b, left - 1) }
        }
        grow("", 4)
        for book in ["John", "1 John", "Ps.", "Song of Solomon"] { grow(book + " 3", 4) }
        if !changed.isEmpty { print("references changed: \(changed.prefix(8))") }
        check("verse.asBefore", looked > 1000 && changed.isEmpty)

        // Half typed, the box says what comes next.
        func hint(_ s: String) -> String { if case .more(let h) = VerseEntry.find(s, in: bible) { return h }; return "" }
        var nothing = false
        if case .nothing = VerseEntry.find("  ", in: bible) { nothing = true }
        check("verse.hints", nothing && hint("jn").hasPrefix("John: now") && hint("1 cor").hasPrefix("1 Corinthians: now") && hint("xyz").hasPrefix("Type a book")
              && hint("1").hasPrefix("Type a book") && hint("jn 99 1") == "John has 21 chapters." && VerseEntry.find("jn 3 16", in: bible).passages.count == 1)
    }
}
#endif
