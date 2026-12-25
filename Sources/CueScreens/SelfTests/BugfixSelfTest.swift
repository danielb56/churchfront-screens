// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import Foundation
import SwiftUI
import AppKit
import CoreImage
import AVFoundation
import Network

/// Regression checks: CUESCREENS_BUGFIXTEST=<report.json> (or 1, which
/// writes bugfix-report.json in the library) on a throwaway library (CUESCREENS_LIBRARY). Writes every
/// check as true or false plus "failed" (the names of the false ones), then quits.
@MainActor
enum BugfixSelfTest {
    static func runIfAsked() {
        guard let arg = ProcessInfo.processInfo.environment["CUESCREENS_BUGFIXTEST"] else { return }
        let out = arg == "1" ? Store.shared.root.appendingPathComponent("bugfix-report.json").path : arg
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            var r: [String: Any] = [:]
            // A name used twice passes only when both do.
            func check(_ name: String, _ ok: Bool) { r[name] = ok && (r[name] as? Bool ?? true) }
            let featuresBack = everyFeatureOn()
            check("tests.noLiveServices", ControlServices.shared.status.isEmpty)
            await cuesFollowEdits(check)
            await playlistReorder(check)
            await clearStopsRuns(check)
            httpQuery(check)
            clearMediaKeepsAudio(check)
            lenientDecoding(check)
            sameNamedStageScreens(check)
            bundledFonts(check)
            replaceByName(check)
            presentationLookups(check)
            storeFailures(check)
            await usageTest1018(check)
            slideMoves(check)
            check("timerFormat.huge", !Live.format(seconds: 1e20).isEmpty && !Live.format(seconds: -1e20).isEmpty)
            check("timerFormat.notANumber", Live.format(seconds: .nan) == "0:00" && Live.format(seconds: .infinity) == "0:00")
            check("timerFormat.usual", Live.format(seconds: 3725) == "1:02:05" && Live.format(seconds: -65) == "-1:05")
            namedFiles(check)
            backupsAndMedia(check)
            libraryLocation(check)
            songsWordsOnly(check)
            canvasHold(check)
            vocalFollower(check)
            audioMeterNotifications(check)
            renameInPlace(check)
            await softLoops(check)
            playheads(check)
            await stillFrames(check)
            editModeChanges(check)
            await securityGuards(check)
            await compatibility(check)
            bibleTranslations(check)
            await slideDecks(check)
            serviceItems(check)
            await agentSight(check)
            await appTool(check)
            await importLinesPerSlide(check)
            await appToolMore(check)
            biblePicking(check)
            await versions(check)
            folderSync(check)
            editingTools(check)
            simpleEditor(check)
            librarySearch(check)
            draftNavigation(check)
            await verseList(check)
            await dragsStayInApp(check)
            await sizingBox(check)
            await screensKeepUp(check)
            await videoVolume(check)
            DraftExit.testChoice = .discard
            slideSaving(check)
            DraftExit.testChoice = nil
            videoGoesOn(check)
            itemPanel(check)
            keptLists(check)
            songCredits(check)
            plainWords(check)
            operatorDisplaySpared(check)
            scriptureReference(check)
            scriptureWave(check)
            await scriptureOverMedia(check)
            serviceSections(check)
            await showWindow(check)
            await showNext(check)
            await ready(check)
            await whatWeUse(check)
            await editWindow(check)
            await screenOff(check)
            await streamNotes(check)
            await outputLifecycle(check)
            await renderingFixes(check)
            await serviceReady(check)
            await mediaPreviews(check)
            await quitting(check)
            editingFixes(check)
            featuresBack()
            r["failed"] = r.filter { ($0.value as? Bool) == false }.map(\.key).sorted()
            Store.shared.saveNow()
            if let d = try? JSONSerialization.data(withJSONObject: r, options: [.prettyPrinted, .sortedKeys]) {
                try? d.write(to: URL(fileURLWithPath: out))
            }
            NSApp.terminate(nil)
        }
    }

    private static func slide(_ s: String) -> Slide { .text(s) }

    // Bug 1: the live cue stays on its slide when the presentation changes.
    private static func cuesFollowEdits(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared
        let s1 = slide("one"), s2 = slide("two"), s3 = slide("three"), s4 = slide("four")
        let a = SlideGroup(name: "Verse", color: .white, slides: [s1, s2])
        let b = SlideGroup(name: "Chorus", color: .white, slides: [s3])
        let c = SlideGroup(name: "Bridge", color: .white, slides: [s4])
        var p = Presentation(name: "Bugfix Song", kind: .song, groups: [a, b, c])
        store.update(p)
        live.perform(.triggerSlide(presentation: p.id, index: 3), source: "test")
        check("1.liveOnFour", live.currentSlide?.slide.id == s4.id)

        // A slide pasted before it moves it one later: the screens stay on "four".
        p.groups[0].slides.insert(slide("zero"), at: 0)
        store.update(p)
        check("1.pasteBefore.index", live.slide?.index == 4)
        check("1.pasteBefore.sameSlide", live.currentSlide?.slide.id == s4.id)

        // An arrangement putting the bridge first.
        let arr = Arrangement(name: "Bridge first", groupIDs: [c.id, a.id, b.id])
        p.arrangements = [arr]; p.arrangementID = arr.id
        store.update(p)
        check("1.arrangement.sameSlide", live.currentSlide?.slide.id == s4.id && live.slide?.index == 0)

        // A repeated group: the second Verse stays the second one when a slide is added to the chorus.
        let rep = Arrangement(name: "Repeat", groupIDs: [a.id, b.id, a.id])
        p.arrangements = [rep]; p.arrangementID = rep.id
        store.update(p)
        // Order: zero one two three zero one two; trigger the second "one" (index 5).
        live.perform(.triggerSlide(presentation: p.id, index: 5), source: "test")
        p.groups[1].slides.append(slide("three b"))
        store.update(p)
        let occ = store.presentation(p.id)?.occurrence(at: live.slide?.index ?? -1)
        check("1.repeat.secondOccurrence", live.currentSlide?.slide.id == s1.id && occ?.1 == 1 && live.slide?.index == 6)

        // The live slide deleted: the screens stay up (clamped), never blank.
        p.arrangementID = nil; p.arrangements = []
        store.update(p)
        live.perform(.triggerSlide(presentation: p.id, index: 5), source: "test")   // "four", the last
        p.groups[2].slides.removeAll()
        store.update(p)
        check("1.deleted.stillShowing", live.currentSlide != nil)
        live.perform(.clear(.slide), source: "test")
    }

    // Bug 2: playlist item indexes follow their item when the playlist is reordered.
    private static func playlistReorder(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared, ui = UIState.shared
        let songs = (0..<3).map { i in Presentation(name: "Reorder \(i)", kind: .song, groups: [SlideGroup(name: "V", color: .white, slides: [slide("r\(i)")])]) }
        songs.forEach { store.update($0) }
        let pl = Playlist(name: "Bugfix Reorder", items: songs.map { PlaylistItem(kind: .presentation($0.id)) })
        store.editShow { $0.playlists.append(pl) }
        ui.playlistID = pl.id; ui.itemIndex = 2
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: 2, slide: 0), source: "test")
        check("2.liveOnItem2", live.slide?.itemIndex == 2)
        store.editShow { s in
            if let i = s.playlists.firstIndex(where: { $0.id == pl.id }) { s.playlists[i].items.move(fromOffsets: IndexSet(integer: 2), toOffset: 0) }
        }
        check("2.live.followsItem", live.slide?.itemIndex == 0 && live.slide?.presentationID == songs[2].id)
        check("2.ui.followsItem", ui.itemIndex == 0)
        check("2.focus.followsItem", live.focusItemIndex == 0)
        // Next goes on from the item's new place: item 1 (song 0).
        live.perform(.next, source: "test")
        check("2.next.fromNewPlace", live.slide?.itemIndex == 1 && live.slide?.presentationID == songs[0].id)
        live.perform(.clear(.slide), source: "test")
    }

    // Bug 3: Clear all stops a macro still waiting.
    private static func clearStopsRuns(_ check: (String, Bool) -> Void) async {
        let live = Live.shared
        live.perform(.hideStageMessage, source: "test")
        live.run([.wait(0.4), .stageMessage("late")])
        live.perform(.clearAll, source: "test")
        try? await Task.sleep(nanoseconds: 900_000_000)
        check("3.clearAll.stopsWaitingMacro", live.stageMessage == nil)

        live.run([.wait(0.3), .stageMessage("late logo")])
        live.perform(.clearToLogo, source: "test")
        try? await Task.sleep(nanoseconds: 700_000_000)
        check("3.clearToLogo.stopsWaitingMacro", live.stageMessage == nil)

        // A macro that clears goes on with its own next steps.
        live.run([.clearAll, .wait(0.2), .stageMessage("after")])
        try? await Task.sleep(nanoseconds: 600_000_000)
        check("3.selfClearingMacro.continues", live.stageMessage == "after")

        // An ordinary macro still runs to the end.
        live.run([.wait(0.2), .stageMessage("done")])
        try? await Task.sleep(nanoseconds: 600_000_000)
        check("3.ordinaryMacro.runs", live.stageMessage == "done")
        live.perform(.hideStageMessage, source: "test")
    }

    // Bug 5: "?=" and other empty pairs in a query.
    private static func httpQuery(_ check: (String, Bool) -> Void) {
        for (name, target) in [("5.equalsOnly", "/api/x?="), ("5.mixed", "/api/x?=&a=1&=b&c&&d=%20e"), ("5.ampOnly", "/v1/status?&")] {
            let raw = Data("GET \(target) HTTP/1.1\r\nHost: x\r\n\r\n".utf8)
            if case .complete(let req) = HTTPServer.parse(raw) {
                if name == "5.mixed" { check(name, req.query["a"] == "1" && req.query["c"] == "" && req.query["d"] == " e" && req.query[""] == nil) }
                else { check(name, req.query.isEmpty) }
            } else { check(name, false) }
        }
        check("5.forbiddenStatusLine", String(decoding: HTTPResponse.error(403, "x").encoded, as: UTF8.self).hasPrefix("HTTP/1.1 403 Forbidden\r\n"))
    }

    // Bug 10: clearing media leaves the music; "clear audio" is Stop music only.
    private static func clearMediaKeepsAudio(_ check: (String, Bool) -> Void) {
        let live = Live.shared
        check("10.parse.clearAudio", CommandParser.parse("clear audio") == [.stopAudio])
        check("10.parse.clearMusic", CommandParser.parse("clear music") == [.stopAudio])
        check("10.parse.clearMedia", CommandParser.parse("clear media") == [.clear(.media)])
        live.audio = MediaRef(path: "/tmp/cs-bugfix-none.mp3", kind: .audio, loop: false)   // a stand-in: nothing plays
        live.perform(.clear(.media), source: "test")
        check("10.clearMedia.keepsAudio", live.audio != nil)
        live.perform(.stopAudio, source: "test")
        check("10.stopAudio.stops", live.audio == nil)
    }

    // Two stage screens with the same name (both left as "New screen") must not stop the live summary.
    private static func sameNamedStageScreens(_ check: (String, Bool) -> Void) {
        let store = Store.shared
        let keep = store.show.screens
        guard let layout = store.show.stageLayouts.first?.id else { check("stageNames.layout", false); return }
        let twin = { ScreenConfig(name: "Stage Twin", role: .stage, stageLayoutID: layout) }
        store.editShow { $0.screens += [twin(), twin()] }
        let stages = AssistantTools.liveState()["stage_layouts"] as? [String: String]
        check("stageNames.summaryKept", stages?["Stage Twin"] != nil)
        store.editShow { $0.screens = keep }
    }

    /// Figtree ships with the app: every face the UI, themes and graphics ask for resolves, on a Mac without it installed.
    private static func bundledFonts(_ check: (String, Bool) -> Void) {
        for face in ["Regular", "Medium", "SemiBold", "Bold", "ExtraBold", "Black"] {
            check("fonts.figtree\(face)", NSFont(name: "Figtree-\(face)", size: 12)?.familyName == "Figtree")
        }
        // Themes and the UI ask by family, as Font.custom("Figtree") does.
        check("fonts.figtreeFamily", NSFontManager.shared.font(withFamily: "Figtree", traits: [], weight: 5, size: 12) != nil)
    }

    // Bug 14: lenient decoders, and lists that skip only the bad entry.
    private static func lenientDecoding(_ check: (String, Bool) -> Void) {
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let pid = UUID().uuidString, gid = UUID().uuidString
        let show = """
        {
          "playlists": [
            {"name": "Good", "items": [
              {"kind": {"presentation": {"_0": "\(pid)"}}},
              {"kind": {"hologram": {"_0": "x"}}},
              {"id": "\(UUID().uuidString)", "kind": {"header": {"_0": "Worship"}}, "color": {"r": 1, "g": 0, "b": 0}}
            ]},
            {"items": "not a list"},
            42
          ],
          "macros": [
            {"name": "Mixed", "actions": [{"clearAll": {}}, {"teleport": {}}, {"stageMessage": {"_0": "hi"}}]},
            {"actions": []}
          ],
          "screens": [{"name": "Front", "output": {"hologram": {}}}, {"name": "Side", "role": "stage"}],
          "looks": [{"name": "Stream", "screens": []}, {}],
          "timers": [{"name": "Walk in", "duration": 600}],
          "messages": [{"name": "Kids", "template": "{Name}"}],
          "mappings": [{"trigger": {"osc": {"_0": "/go"}}, "action": {"next": {}}}, {"trigger": {"osc": {"_0": "/x"}}}],
          "macroCollections": [{"name": "A", "items": ["\(UUID().uuidString)", "not a uuid"]}],
          "canvases": [{"name": "Wide"}]
        }
        """
        do {
            let s = try dec.decode(ShowConfig.self, from: Data(show.utf8))
            check("14.playlists.badOneSkipped", s.playlists.count == 2)
            check("14.playlistItems.badItemSkipped", s.playlists.first?.items.count == 2)
            check("14.playlist.defaultName", s.playlists.count > 1 && s.playlists[1].name == "Playlist" && s.playlists[1].items.isEmpty)
            check("14.rgba.alphaDefault", s.playlists.first?.items.last?.color?.a == 1)
            check("14.macro.unknownActionSkipped", s.macros.first?.actions.count == 2)
            check("14.macro.defaults", s.macros.count == 2 && s.macros[1].name == "Macro" && s.macros[0].color == .refresh)
            check("14.screen.unknownOutputIsNone", s.screens.first?.output == OutputTarget.none && s.screens.first?.width == 1920)
            check("14.screen.role", s.screens.count == 2 && s.screens[1].role == .stage)
            check("14.looks", s.looks.count == 2 && s.looks[1].name == "Look")
            check("14.timer.defaults", s.timers.first?.kind == .countdown && s.timers.first?.duration == 600 && s.timers.first?.allowsOverrun == true)
            check("14.message.defaults", s.messages.first?.box == MessageDef(name: "", template: "").box)
            check("14.mapping.missingActionSkipped", s.mappings.count == 1)
            check("14.collection.badIDSkipped", s.macroCollections.first?.items.count == 1)
        } catch {
            check("14.show.decodes", false)
        }
        let pres = """
        {"name": "Lenient", "groups": [
            {"id": "\(gid)", "name": "Chorus", "slides": [{"elements": [{"text": "hi"}]}, 7]},
            {"slides": "nope"},
            "garbage"
          ],
          "arrangements": [{"groupIDs": ["\(gid)", "bad"]}],
          "timeline": [{"slideID": "\(UUID().uuidString)", "time": 2.5}, {"time": 3}],
          "ccli": {"author": "Someone"},
          "otherTimings": {"x": {"cues": []}}
        }
        """
        do {
            let p = try dec.decode(Presentation.self, from: Data(pres.utf8))
            check("14.groups.badOneSkipped", p.groups.count == 2)
            check("14.group.colorDefault", p.groups.first?.color == SlideGroup.defaultColor(for: "Chorus"))
            check("14.slides.badOneSkipped", p.groups.first?.slides.count == 1)
            check("14.arrangement.lossyIDs", p.arrangements.first?.groupIDs.count == 1 && p.arrangements.first?.name == "Arrangement")
            check("14.timeline.occurrenceDefault", p.timeline.count == 1 && p.timeline.first?.occurrence == 0)
            check("14.ccli.partial", p.ccli.author == "Someone" && p.ccli.songNumber == "")
            check("14.storedTiming.fromMapDefault", p.otherTimings["x"]?.fromMap == false)
        } catch {
            check("14.presentation.decodes", false)
        }
        // Round trip: encoders unchanged, so what is written reads back the same.
        let m = MediaRef(path: "/tmp/a.mov", kind: .video, loop: false, muted: true)
        let back = (try? JSONEncoder().encode(m)).flatMap { try? JSONDecoder().decode(MediaRef.self, from: $0) }
        check("14.mediaRef.roundTrip", back == m)
        check("14.mediaRef.kindRequired", (try? JSONDecoder().decode(MediaRef.self, from: Data(#"{"path": "/x"}"#.utf8))) == nil)
        check("14.box.partial", (try? JSONDecoder().decode(Box.self, from: Data(#"{"x": 5}"#.utf8)))?.w == canvasSize.width)
        check("14.canvasPart.partial", (try? JSONDecoder().decode(CanvasPart.self, from: Data(#"{"w": 0.5}"#.utf8))) == CanvasPart(x: 0, y: 0, w: 0.5, h: 1))
        check("14.screenLook.lossyLayers", (try? JSONDecoder().decode(ScreenLook.self, from: Data(#"{"layers": ["slide", "holograms"]}"#.utf8)))?.layers == [.slide])
    }

    // Bug 18: saving a macro, message or timer again by name keeps its id.
    private static func replaceByName(_ check: (String, Bool) -> Void) {
        var list = [Macro(name: "A"), Macro(name: "B", actions: [.next])]
        let id = list[1].id
        AssistantTools.replaceByName(&list, Macro(name: "B", actions: [.previous]))
        check("18.macro.idKept", list.count == 2 && list[1].id == id && list[1].actions == [.previous])
        AssistantTools.replaceByName(&list, Macro(name: "C"))
        check("18.macro.newAppended", list.count == 3 && list[2].name == "C")
    }

    private static func presentationLookups(_ check: (String, Bool) -> Void) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Store(root: root)
        let a = Presentation(name: "First"), b = Presentation(name: "Second"), c = Presentation(name: "Third")
        store.presentations = [a, b]
        check("presentationIndex.replace", store.presentation(a.id) == a && store.presentation(b.id) == b)
        store.presentations.append(c)
        check("presentationIndex.add", store.presentation(c.id) == c)
        store.presentations.remove(at: 0)
        check("presentationIndex.remove", store.presentation(a.id) == nil && store.presentation(b.id) == b && store.presentation(c.id) == c)
        store.presentations.swapAt(0, 1)
        check("presentationIndex.reorder", store.presentation(b.id) == b && store.presentation(c.id) == c)
        store.presentations[0].name = "Edited"
        check("presentationIndex.edit", store.presentation(c.id)?.name == "Edited")
        // Changing the key in place proves the index was rebuilt, even though the position stayed the same.
        let newID = UUID()
        store.presentations[0].id = newID
        check("presentationIndex.editID", store.presentation(c.id) == nil && store.presentation(newID) == store.presentations[0])
        check("presentationIndex.unknown", store.presentation(UUID()) == nil && store.presentation(nil) == nil)
    }

    // Bugs 13 and 16: an unreadable show.json is never saved over; a failed save stays dirty and is reported.
    private static func storeFailures(_ check: (String, Bool) -> Void) {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cs-bugfix-store-\(UUID().uuidString)")
        try? fm.createDirectory(at: root.appendingPathComponent("Presentations"), withIntermediateDirectories: true)
        let showFile = root.appendingPathComponent("show.json")
        let original = Data("{\"precious\": true}".utf8)
        try? original.write(to: showFile)
        try? fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: showFile.path)
        // A song with a theme of its own keeps it: the themes standing in for the unread ones decide nothing.
        var themed = Presentation(name: "Unread Theme Test", groups: [SlideGroup(name: "V", color: .white, slides: [.text("la")])])
        themed.themeID = Defaults.lyricsThemeID
        let writer = JSONEncoder(); writer.dateEncodingStrategy = .iso8601
        try? writer.encode(themed).write(to: root.appendingPathComponent("Presentations/\(themed.id.uuidString).json"))
        let s = Store(root: root)
        s.editShow { $0.playlists.append(Playlist(name: "Should not be saved")) }
        s.saveNow()
        try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: showFile.path)
        check("13.unreadable.locked", s.showFileLocked)
        check("13.unreadable.notOverwritten", (try? Data(contentsOf: showFile)) == original)
        check("13.unreadable.noStarterLibrary", s.presentations.map(\.id) == [themed.id])
        check("13.unreadable.themesKept", s.presentation(themed.id)?.themeID == Defaults.lyricsThemeID)

        // A presentation that can't be written (the folder read only) stays dirty and saves once it can.
        let dir = root.appendingPathComponent("Presentations")
        try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
        let p = Presentation(name: "Unsaved", groups: [SlideGroup(name: "V", color: .white, slides: [.text("x")])])
        let before = s.problems.count
        s.update(p)
        s.saveNow()
        let file = dir.appendingPathComponent("Unsaved.json")   // named as in the app
        check("16.failedSave.reported", s.problems.count > before && !fm.fileExists(atPath: file.path))
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        s.saveNow()
        check("16.failedSave.retried", fm.fileExists(atPath: file.path))
        try? fm.removeItem(at: root)

        // What Quit says when something couldn't be saved.
        let open = fm.temporaryDirectory.appendingPathComponent("cs-bugfix-store-\(UUID().uuidString)")
        let fresh = Store(root: open)
        fresh.saveNow()
        let songs = open.appendingPathComponent("Presentations")
        try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: songs.path)
        fresh.update(Presentation(name: "Unsaved", groups: [SlideGroup(name: "V", color: .white, slides: [.text("x")])]))
        fresh.saveNow()
        check("16.failedSave.saysSo", fresh.unsavedWords != nil)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: songs.path)
        fresh.saveNow()
        check("16.failedSave.saysSaved", fresh.unsavedWords == nil)
        try? fm.removeItem(at: open)

        // The same presentation in two files: the newest is used, whichever is listed first, and the other is left alone.
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        for names in [("A.json", "A 2.json"), ("A 2.json", "A.json")] {
            let twice = fm.temporaryDirectory.appendingPathComponent("cs-bugfix-store-\(UUID().uuidString)"), dir = twice.appendingPathComponent("Presentations")
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            var newer = Presentation(name: "A", groups: [SlideGroup(name: "V", color: .white, slides: [.text("newer")])]), older = newer
            newer.modified = Date(); older.modified = Date(timeIntervalSinceNow: -3600)
            older.groups[0].slides[0] = .text("older")
            let old = try? enc.encode(older)
            try? enc.encode(newer).write(to: dir.appendingPathComponent(names.0)); try? old?.write(to: dir.appendingPathComponent(names.1))
            let both = Store(root: twice)
            check("library.twoCopies.newest", both.presentations.filter { $0.id == newer.id }.count == 1 && both.presentation(newer.id)?.groups == newer.groups)
            both.saveNow()
            check("library.twoCopies.otherKept", old != nil && (try? Data(contentsOf: dir.appendingPathComponent(names.1))) == old)
            try? fm.removeItem(at: twice)
        }
        try? fm.removeItem(at: root)
    }

    // Usage test: the connector keeps the operator's work on slides it did not change, connector
    // announcement loops step, a slide takes the screens from the announcements, Reopen Output Windows brings back
    // a closed window, and a stage box off the canvas is pulled back on.
    private static func usageTest1018(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared
        // update_presentation keeps spans, style and the element on an unchanged slide.
        var point1 = Slide.text("Roots grow in the dark")
        point1.elements[0].spans = [{ var t = TextSpan(text: "Roots"); t.bold = true; return t }(), TextSpan(text: " grow in the dark")]
        point1.elements[0].style = store.defaultTheme.text
        point1.notes = "kept notes"
        let elementID = point1.elements[0].id
        var point3 = Slide.text("Old words here")
        point3.elements[0].spans = [{ var t = TextSpan(text: "Old"); t.italic = true; return t }(), TextSpan(text: " words here")]
        let msg = Presentation(name: "Usage 1018 Message", kind: .message, groups: [
            SlideGroup(name: "Point 1", color: .white, slides: [point1]),
            SlideGroup(name: "Point 3", color: .white, slides: [point3])])
        store.update(msg)
        _ = await AssistantTools.run("update_presentation", ["presentation": msg.id.uuidString, "groups": [
            ["name": "Point 1", "slides": [["text": "Roots grow in the dark"]]],
            ["name": "Point 3", "slides": [["text": "Old words changed here"]]]]], confirm: { _ in true })
        let after = store.presentation(msg.id)
        let e1 = after?.groups.first?.slides.first?.elements.first
        check("15.update.unchanged.sameElement", e1?.id == elementID)
        check("15.update.unchanged.keepsSpans", e1?.spans?.first?.bold == true && e1?.spans?.first?.text == "Roots")
        check("15.update.unchanged.keepsStyle", e1?.style != nil)
        check("15.update.unchanged.keepsNotes", after?.groups.first?.slides.first?.notes == "kept notes")
        let e3 = after?.groups.last?.slides.first?.elements.first
        check("15.update.changed.newText", e3?.text == "Old words changed here")
        check("15.update.changed.spansFollow", e3?.spans?.first?.italic == true && e3?.spans?.first?.text == "Old"
              && e3?.spans.map { $0.map(\.text).joined() } == "Old words changed here")

        // create_presentation: a slide only has a time if one was given. Where a service partly runs by itself, an
        // announcement with no times steps every 8 seconds.
        let keepClock = UIState.shared.clockBar
        UIState.shared.clockBar = false
        let still = await AssistantTools.run("create_presentation", ["name": "Usage 1018 Still", "kind": "announcement",
            "groups": [["name": "Cards", "slides": [["text": ""], ["text": "", "auto_advance_seconds": 12.0]]]]], confirm: { _ in true })
        let byHand = store.presentations.first { $0.name == "Usage 1018 Still" }
        check("15.create.byHand", !still.isError && byHand?.loops == false && byHand?.groups.first?.slides.map(\.autoAdvance) == [nil, 12])
        if let byHand { store.delete(byHand.id) }
        UIState.shared.clockBar = true
        defer { UIState.shared.clockBar = keepClock }
        let made = await AssistantTools.run("create_presentation", ["name": "Usage 1018 Announcements", "kind": "announcement",
            "groups": [["name": "Cards", "slides": [["text": ""], ["text": ""], ["text": "", "auto_advance_seconds": 12.0]]]]],
            confirm: { _ in true })
        let ann = store.presentations.first { $0.name == "Usage 1018 Announcements" }
        let times = ann?.groups.first?.slides.map(\.autoAdvance) ?? []
        check("15.create.announcementLoops", ann?.loops == true && !made.isError)
        check("15.create.announcementTimed", times == [8, 8, 12])

        // A slide of another kind clears the announcements and the card it put on the media layer.
        if var a = ann {
            let card = MediaRef(path: "#203040", kind: .color)
            a.groups[0].slides[0].media = card
            store.update(a)
            live.perform(.clearAll, source: "test")
            live.perform(.triggerSlide(presentation: a.id, index: 0), source: "test")
            check("15.announcement.up", live.announcement != nil && live.media != nil)
            live.perform(.triggerSlide(presentation: a.id, index: 1), source: "test")
            check("15.announcement.nextKeepsLayer", live.announcement?.index == 1)
            live.perform(.triggerSlide(presentation: msg.id, index: 0), source: "test")
            check("15.slide.clearsAnnouncement", live.announcement == nil && live.slide?.presentationID == msg.id)
            check("15.slide.clearsAnnouncementCard", live.media == nil)
            live.perform(.clearAll, source: "test")
        } else {
            check("15.announcement.up", false)
        }

        // Reopen Output Windows brings back a window closed with its close button.
        if let i = store.show.screens.firstIndex(where: { $0.role == .audience }) {
            let sid = store.show.screens[i].id, name = store.show.screens[i].name, before = store.show.screens[i].output
            store.editShow { $0.screens[i].output = .window; $0.screens[i].enabled = true }
            live.showScreens = true
            OutputWindows.shared.sync()
            let w = NSApp.windows.first { $0.title == name && $0.frameAutosaveName == "Output-\(sid.uuidString)" }
            check("15.window.opened", w?.isVisible == true)
            w?.close()
            check("15.window.closed", w?.isVisible == false)
            OutputWindows.shared.sync(force: true)
            check("15.window.reopened", w?.isVisible == true)
            let c = w.map { $0.contentRect(forFrameRect: $0.frame) }
            check("15.window.screenShape", c.map { abs($0.width / $0.height - 16.0 / 9.0) < 0.02 } ?? false)
            store.editShow { $0.screens[i].output = before }
            OutputWindows.shared.sync()
        }

        // A stage box that runs off the canvas is pulled back on when the show loads.
        var show = store.show
        if !show.stageLayouts.isEmpty, !show.stageLayouts[0].items.isEmpty {
            show.stageLayouts[0].items[0].box = Box(x: 40, y: 40, w: 1920, h: 640)
            Defaults.repair(&show)
            let b = show.stageLayouts[0].items[0].box
            check("15.stage.boxOnCanvas", b.x + b.w <= 1920 && b.w == 1880)
        }
    }

    // Slides moved by hand. Songs move whole sections; everything else moves one slide.
    private static func slideMoves(_ check: (String, Bool) -> Void) {
        func names(_ p: Presentation, _ a: UUID? = nil) -> [String] { p.playOrder(a).map { $0.slide.label.isEmpty ? $0.group.name : $0.slide.label } }
        func words(_ p: Presentation, _ a: UUID? = nil) -> [String] { p.playOrder(a).map { $0.slide.elements.first?.text ?? "" } }
        let v = SlideGroup(name: "Verse", color: .white, slides: [slide("v1"), slide("v2")])
        let c = SlideGroup(name: "Chorus", color: .white, slides: [slide("c1"), slide("c2")])
        let b = SlideGroup(name: "Bridge", color: .white, slides: [slide("b1")])
        var song = Presentation(name: "Move Song", kind: .song, groups: [v, c, b])
        // Dragging v2 onto b1 (later): Verse lands after Bridge, both its slides together.
        check("209.song.later", song.moveSlides(from: 1, to: 4, arrangement: nil) && words(song) == ["c1", "c2", "b1", "v1", "v2"])
        // Dragging b1 onto c2 (earlier): Bridge lands before Chorus.
        check("209.song.earlier", song.moveSlides(from: 2, to: 1, arrangement: nil) && words(song) == ["b1", "c1", "c2", "v1", "v2"])
        check("209.song.sameSection", !song.moveSlides(from: 1, to: 2, arrangement: nil))
        // In an arrangement only that place moves; the groups as written stay put.
        let arr = Arrangement(name: "A", groupIDs: [v.id, c.id, v.id, c.id, b.id])
        song.arrangements = [arr]; song.arrangementID = arr.id
        let written = song.groups.map(\.id)
        check("209.song.arrangement", song.moveSlides(from: 8, to: 0, arrangement: arr.id)
              && words(song, arr.id) == ["b1", "v1", "v2", "c1", "c2", "v1", "v2", "c1", "c2"] && song.groups.map(\.id) == written)

        // A sermon in one group: a slide moves on its own.
        var sermon = Presentation(name: "Move Sermon", kind: .message, groups: [SlideGroup(name: "Sermon", color: .white, slides: (1...5).map { slide("s\($0)") })])
        check("209.message.later", sermon.moveSlides(from: 0, to: 3, arrangement: nil) && words(sermon) == ["s2", "s3", "s4", "s1", "s5"])
        check("209.message.earlier", sermon.moveSlides(from: 4, to: 0, arrangement: nil) && words(sermon) == ["s5", "s2", "s3", "s4", "s1"])
        // One-slide groups move whole and keep their names.
        var tmpl = Presentation(name: "Move Template", kind: .message, groups: ["Title", "Scripture", "Point 1"].map { SlideGroup(name: $0, color: .white, slides: [slide($0)]) })
        check("209.message.loneGroups", tmpl.moveSlides(from: 2, to: 0, arrangement: nil) && names(tmpl) == ["Point 1", "Title", "Scripture"] && tmpl.groups.count == 3)
        // A lone slide into a bigger group keeps its group's name as its label; the empty group goes.
        tmpl.groups[1].slides.append(slide("Title 2"))
        check("209.message.intoGroup", tmpl.moveSlides(from: 0, to: 2, arrangement: nil) && words(tmpl) == ["Title", "Title 2", "Point 1", "Scripture"]
              && names(tmpl)[2] == "Point 1" && tmpl.groups.count == 2)
        // Announcements move single slides too.
        var ann = Presentation(name: "Move Loop", kind: .announcement, groups: [SlideGroup(name: "Announcements", color: .white, slides: (1...3).map { slide("a\($0)") })])
        check("209.announcement", ann.moveSlides(from: 2, to: 0, arrangement: nil) && words(ann) == ["a3", "a1", "a2"])
    }


    // Presentation files are named as in the app, follow renames, number duplicates, and old id names are renamed.
    private static func namedFiles(_ check: (String, Bool) -> Void) {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cs-bugfix-names-\(UUID().uuidString)")
        let dir = root.appendingPathComponent("Presentations")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? Data("{}".utf8).write(to: root.appendingPathComponent("show.json"))
        func files() -> Set<String> { Set(((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".json") }) }
        // An old library: a file named by id.
        let old = Presentation(name: "Way Maker", groups: [SlideGroup(name: "V", color: .white, slides: [.text("x")])])
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try? enc.encode(old).write(to: dir.appendingPathComponent("\(old.id.uuidString).json"))
        let s = Store(root: root)
        check("212.migrated", files() == ["Way Maker.json"] && s.presentation(old.id) != nil)
        // Same name twice, and names Finder can't take.
        let twin = Presentation(name: "Way Maker", groups: [])
        let odd = Presentation(name: "AM/PM: Welcome", groups: [])
        s.update(twin); s.update(odd); s.saveNow()
        check("212.duplicateNumbered", files() == ["Way Maker.json", "Way Maker 2.json", "AM-PM- Welcome.json"])
        // A rename moves the file; a change of capitals only keeps one file.
        var r = s.presentation(old.id)!; r.name = "Way Maker (Live)"; s.update(r); s.saveNow()
        check("212.renamed", files() == ["Way Maker (Live).json", "Way Maker 2.json", "AM-PM- Welcome.json"])
        r.name = "way maker (live)"; s.update(r); s.saveNow()
        check("212.caseOnly", files().count == 3 && files().contains("way maker (live).json"))
        // Reopened: same names, nothing renamed, everything there.
        let again = Store(root: root)
        check("212.stable", files().count == 3 && again.presentations.count == 3 && again.presentation(twin.id) != nil)
        try? fm.removeItem(at: root)
    }


    // Data-only backups that restore (and undo), and missing media found, relinked and moved.
    private static func backupsAndMedia(_ check: (String, Bool) -> Void) {
        let store = Store.shared, fm = FileManager.default
        let keep = Presentation(name: "Backup Keeper", groups: [SlideGroup(name: "V", color: .white, slides: [.text("k")])])
        store.update(keep)
        guard let dest = Backups.shared.backUp(note: "test") else { check("213.backup.made", false); return }
        check("213.backup.made", fm.fileExists(atPath: dest.appendingPathComponent("show.json").path)
              && fm.fileExists(atPath: dest.appendingPathComponent("Presentations/Backup Keeper.json").path))
        check("213.backup.noMedia", !fm.fileExists(atPath: dest.appendingPathComponent("Media").path))
        // Something added after the backup goes when it is restored, and comes back with undo.
        let later = Presentation(name: "Made After Backup", groups: [SlideGroup(name: "V", color: .white, slides: [.text("x")])])
        store.update(later)
        if let e = Backups.shared.entries.first(where: { $0.folder.lastPathComponent == dest.lastPathComponent }) {
            try? Backups.shared.restore(e)
        }
        check("213.restore", store.presentation(later.id) == nil && store.presentation(keep.id) != nil)
        store.undo()
        check("213.restore.undo", store.presentation(later.id) != nil)
        // One of a backup's presentations can't be read: it is restored without it, and says so.
        try? Data("x".utf8).write(to: dest.appendingPathComponent("Presentations/Damaged.json"))
        Backups.shared.refresh()
        let damaged = Backups.shared.entries.first { $0.folder.lastPathComponent == dest.lastPathComponent }
        // A copy with no Presentations folder is only part of a backup, so it can't take the library's place.
        let part = dest.deletingLastPathComponent().appendingPathComponent("part-\(UUID().uuidString)")
        try? fm.createDirectory(at: part, withIntermediateDirectories: true)
        try? fm.copyItem(at: dest.appendingPathComponent("show.json"), to: part.appendingPathComponent("show.json"))
        check("213.restore.incomplete", (try? Backups.read(.init(folder: part, date: Date(), presentations: 0, note: ""))) == nil)
        try? fm.removeItem(at: part)
        check("213.restore.saysLost", damaged.flatMap { try? Backups.shared.restore($0) } == 1)
        store.undo()
        check("213.backups.kept", fm.fileExists(atPath: dest.appendingPathComponent("show.json").path) && Backups.shared.entries.count >= 2)

        // Missing media: a slide's file deleted, found missing, relinked; a file moved in from a temporary place.
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cs-media-\(UUID().uuidString)")
        let other = tmp.appendingPathComponent("Media Folder")
        try? fm.createDirectory(at: other, withIntermediateDirectories: true)
        let a = tmp.appendingPathComponent("bg.png"), b = other.appendingPathComponent("bg found.png")
        try? Data([1]).write(to: a); try? Data([2]).write(to: b)
        var slide = Slide.text("m"); slide.media = MediaRef(path: a.path, kind: .image)
        let p = Presentation(name: "Media Check", groups: [SlideGroup(name: "V", color: .white, slides: [slide])])
        store.update(p)
        try? fm.removeItem(at: a)
        let miss = MediaCheck.missing()
        check("213.missing.found", miss.contains { $0.path == a.path && $0.usedBy.contains("Media Check") })
        MediaCheck.relink(a.path, to: b.path)
        check("213.relinked", store.presentation(p.id)?.groups.first?.slides.first?.media?.path == b.path
              && !MediaCheck.missing().contains { $0.path == a.path })
        let moved = try? MediaCheck.move(b.path, into: tmp)
        check("213.moved", moved.map { fm.fileExists(atPath: $0) && store.presentation(p.id)?.groups.first?.slides.first?.media?.path == $0 } ?? false
              && !fm.fileExists(atPath: b.path))
        try? fm.removeItem(at: tmp)
    }


    // Moving a library copies its own files; a move lands in the folder or a CueScreens folder in it;
    // the lock tells another Mac (recent) from a stale one or a copy here that has quit.
    private static func libraryLocation(_ check: (String, Bool) -> Void) {
        let fm = FileManager.default
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("cs-libloc-\(UUID().uuidString)")
        let src = tmp.appendingPathComponent("src"), empty = tmp.appendingPathComponent("empty"), busy = tmp.appendingPathComponent("busy")
        for d in [src.appendingPathComponent("Presentations"), src.appendingPathComponent("Media"), empty, busy] { try? fm.createDirectory(at: d, withIntermediateDirectories: true) }
        try? Data("{}".utf8).write(to: src.appendingPathComponent("show.json"))
        try? Data("{}".utf8).write(to: src.appendingPathComponent("Presentations/Song.json"))
        try? Data([1]).write(to: busy.appendingPathComponent("other file.txt"))
        try? fm.createDirectory(at: src.appendingPathComponent("Bibles"), withIntermediateDirectories: true)
        try? Data("{}".utf8).write(to: src.appendingPathComponent("Bibles/TEST.json"))
        check("214.isLibrary", LibraryLocation.isLibrary(src) && !LibraryLocation.isLibrary(empty))
        check("214.target.empty", LibraryLocation.moveTarget(in: empty) == empty)
        check("214.target.busy", LibraryLocation.moveTarget(in: busy) == busy.appendingPathComponent(LibraryLocation.folderName))
        let dest = LibraryLocation.moveTarget(in: busy)
        try? LibraryLocation.copyLibrary(from: src, to: dest)
        check("214.copiedBibles", fm.fileExists(atPath: dest.appendingPathComponent("Bibles/TEST.json").path))
        check("214.copied", LibraryLocation.isLibrary(dest) && fm.fileExists(atPath: dest.appendingPathComponent("Presentations/Song.json").path)
              && fm.fileExists(atPath: src.appendingPathComponent("show.json").path))
        func hold(_ host: String, _ pid: Int32, _ ago: Double) {
            let o: [String: Any] = ["host": host, "pid": Int(pid), "at": Date().timeIntervalSince1970 - ago]
            try? JSONSerialization.data(withJSONObject: o).write(to: src.appendingPathComponent(LibraryLock.name))
        }
        hold("Another Mac", 123, 30)
        check("214.lock.otherMac", LibraryLock.otherHolder(src)?.host == "Another Mac")
        hold("Another Mac", 123, 600)
        check("214.lock.stale", LibraryLock.otherHolder(src) == nil)
        // After a crash the old number can belong to another program: that isn't a copy of this app.
        let sleeper = Process(); sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep"); sleeper.arguments = ["20"]
        if (try? sleeper.run()) != nil {
            hold(LibraryLock.host, sleeper.processIdentifier, 0)
            check("214.lock.otherProgram", LibraryLock.otherHolder(src) == nil)
            sleeper.terminate()
        }
        hold(LibraryLock.host, 999_999, 5)
        check("214.lock.quitHere", LibraryLock.otherHolder(src) == nil)
        hold(LibraryLock.host, getpid(), 5)
        check("214.lock.mine", LibraryLock.otherHolder(src) == nil)
        try? fm.removeItem(at: tmp)
    }


    // A screen set to words only for songs leaves out the media layer while a song is live, not otherwise.
    private static func songsWordsOnly(_ check: (String, Bool) -> Void) {
        let store = Store.shared, live = Live.shared
        guard let screen = store.show.screens.first, let li = store.show.looks.firstIndex(where: { $0.id == store.currentLook.id }) else {
            check("218.setup", false); return
        }
        let before = store.show.looks[li]
        store.editShow { $0.looks[li].screens[screen.id] = ScreenLook(layers: [.media, .slide], songsWordsOnly: true) }
        let song = Presentation(name: "Key Song", kind: .song, groups: [SlideGroup(name: "V", color: .white, slides: [.text("la")])])
        let other = Presentation(name: "Key Graphic", kind: .other, groups: [SlideGroup(name: "G", color: .white, slides: [.text("")])])
        store.update(song); store.update(other)
        live.perform(.triggerSlide(presentation: other.id, index: 0), source: "test")
        check("218.other.media", store.liveLook(for: screen.id).layers.contains(.media))
        live.perform(.triggerSlide(presentation: song.id, index: 0), source: "test")
        let l = store.liveLook(for: screen.id)
        check("218.song.wordsOnly", !l.layers.contains(.media) && l.layers.contains(.slide))
        store.editShow { $0.looks[li].screens[screen.id] = ScreenLook(layers: [.media, .slide]) }
        check("218.off.media", store.liveLook(for: screen.id).layers.contains(.media))
        live.perform(.clear(.slide), source: "test")
        store.editShow { $0.looks[li] = before }
    }


    // A canvas video with no frame yet holds its change back (no dissolve over black), for at most 2.5 s.
    private static func canvasHold(_ check: (String, Bool) -> Void) {
        var t = FrameCompositor.LayerTrack()
        let canvas = MediaCanvas(name: "Test LED")
        let red = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: CGRect(x: 0, y: 0, width: 16, height: 16))
        t.set(key: "old", picture: .still(red), transition: .cut, now: 0)
        t.set(key: "new", picture: .canvas(.loop("/nonexistent/never-ready-\(UUID().uuidString).mp4"), canvas, CanvasPart()),
              transition: Transition(kind: .dissolve, duration: 1), now: 10)
        t.holdUntilReady(10.6)
        check("219.held", t.entries.count == 2 && t.entries[1].start == 10.6 && t.progress(t.entries[1], 10.6) == 0)
        t.holdUntilReady(13)
        check("219.gaveUp", t.entries[1].start == 10.6)
        var s = FrameCompositor.LayerTrack()
        s.set(key: "a", picture: .still(red), transition: .cut, now: 0)
        s.set(key: "b", picture: .still(red), transition: Transition(kind: .dissolve, duration: 1), now: 10)
        s.holdUntilReady(10.5)
        check("219.stillNotHeld", s.entries[1].start == 10)
    }


    // The vocal follower's rules, with heard words and no audio.
    // Soft loops. Off, a file plays as it is; a made copy is FADE shorter, the source's size, and its last
    // frame leads into its first (Beach Waves 3, 1080p, where this Mac has it).
    private static func softLoops(_ check: (String, Bool) -> Void) async {
        // A clip named through a linked folder is the same clip.
        do {
            let fm = FileManager.default, base = fm.temporaryDirectory.appendingPathComponent("softloop-link-\(UUID().uuidString.prefix(6))")
            let real = base.appendingPathComponent("Real"), link = base.appendingPathComponent("Link")
            try? fm.createDirectory(at: real, withIntermediateDirectories: true)
            fm.createFile(atPath: real.appendingPathComponent("clip.mov").path, contents: Data([0]))
            try? fm.createSymbolicLink(at: link, withDestinationURL: real)
            check("237.linkedFolder", SoftLoop.canonical(link.appendingPathComponent("clip.mov").path) == SoftLoop.canonical(real.appendingPathComponent("clip.mov").path))
            try? fm.removeItem(at: base)
        }
        // A looping background clip to test with: CUESCREENS_SOFTLOOP_CLIP=<path to a .mov or .mp4>; skipped without one.
        let src = NSString(string: ProcessInfo.processInfo.environment["CUESCREENS_SOFTLOOP_CLIP"] ?? "~/Movies/softloop-test.mov").expandingTildeInPath
        check("232.offPlaysOriginal", SoftLoop.shared.playablePath(src) == src)
        guard FileManager.default.fileExists(atPath: src) else { check("232.skippedNoClip", true); return }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("softloop-test-\(UUID().uuidString).mp4")
        let ok = await SoftLoop.makeSoftLoop(src: URL(fileURLWithPath: src), out: out, fade: SoftLoop.fade)
        check("232.made", ok)
        guard ok else { return }
        let a = AVURLAsset(url: URL(fileURLWithPath: src)), b = AVURLAsset(url: out)
        let da = (try? await a.load(.duration).seconds) ?? 0, db = (try? await b.load(.duration).seconds) ?? 0
        check("232.fadeShorter", abs((da - db) - SoftLoop.fade) < 0.15)
        let sa = try? await a.loadTracks(withMediaType: .video).first?.load(.naturalSize)
        let sb = try? await b.loadTracks(withMediaType: .video).first?.load(.naturalSize)
        check("232.sameSize", sa != nil && sa == sb)
        // The seam: the copy's last frame against its first, and against a frame 2 s before the end.
        let gen = AVAssetImageGenerator(asset: b); gen.requestedTimeToleranceBefore = .zero; gen.requestedTimeToleranceAfter = .zero
        func frame(_ t: Double) async -> [UInt8]? {
            guard let (img, _) = try? await gen.image(at: CMTime(seconds: t, preferredTimescale: 600)) else { return nil }
            let w = 64, h = 36
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let d = ctx.data else { return nil }
            return Array(UnsafeBufferPointer(start: d.assumingMemoryBound(to: UInt8.self), count: w * h * 4))
        }
        func diff(_ x: [UInt8]?, _ y: [UInt8]?) -> Double {
            guard let x, let y, x.count == y.count else { return 999 }
            return Double(zip(x, y).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }) / Double(x.count)
        }
        let first = await frame(0), last = await frame(db - 0.06), earlier = await frame(db - SoftLoop.fade - 0.06)
        check("232.seamless", diff(last, first) < diff(earlier, first) && diff(last, first) < 6)
        try? FileManager.default.removeItem(at: out)
    }

    // The playheads' times, and nothing shown when nothing timed is on the outputs.
    private static func playheads(_ check: (String, Bool) -> Void) {
        check("233.clock", PlayheadStrip.clock(0) == "0:00" && PlayheadStrip.clock(65.9) == "1:05" && PlayheadStrip.clock(3725) == "1:02:05")
        Live.shared.perform(.clearAll, source: "test")
        check("233.nothingTimed", PlayheadStrip.heads(live: Live.shared, deck: AudioDeck.shared, store: Store.shared).filter { $0.id != "music" }.isEmpty)
    }

    // A still screen isn't rendered or sent again for a sink that only needs a still now and then; others get every
    // frame. CueLights isn't shared to when it isn't open.
    private final class CountingSink: FrameSink, @unchecked Sendable {
        let every: Double?; private let lock = NSLock(); private var n = 0
        init(every: Double?) { self.every = every }
        var repeatStillEvery: Double? { every }
        var count: Int { lock.lock(); defer { lock.unlock() }; return n }
        func deliver(_ buffer: CVPixelBuffer) { lock.lock(); n += 1; lock.unlock() }
    }
    @MainActor private static func stillFrames(_ check: (String, Bool) -> Void) async {
        Live.shared.perform(.clearAll, source: "test")
        check("236.pictures", FrameCompositor.isStill(.still(CIImage.empty())) && FrameCompositor.isStill(.overlay(CIImage.empty(), videos: []))
              && !FrameCompositor.isStill(.camera) && !FrameCompositor.isStill(.ndi))
        let id = UUID()
        let a = FrameCompositor(screenID: id, width: 320, height: 180, frameRate: 30, keying: false)
        let b = FrameCompositor(screenID: id, width: 320, height: 180, frameRate: 30, keying: false)
        let still = CountingSink(every: 1), every = CountingSink(every: nil)
        a.add(still); b.add(every); a.start(); b.start()
        try? await Task.sleep(nanoseconds: 1_600_000_000)
        a.stop(); b.stop()
        check("236.stillSkipped", still.count >= 1 && still.count <= 4)
        check("236.everyFrame", every.count >= 30)
        check("236.noCueLightsNoShare", LightsShareOutputs.cueLightsRunning || LightsShareOutputs.shared.running.isEmpty)
    }

    // Renaming a presentation by its name (double-click in the library or the slide grid's title).
    /// Who set up a slide's cues and a macro's steps, the Changes list, and taking back one older change.
    private static func editModeChanges(_ check: (String, Bool) -> Void) {
        let store = Store.shared
        let p = Presentation(name: "Edit Mode Test", kind: .song, groups: [SlideGroup(name: "V", color: .white, slides: [.text("one"), .text("two")])])
        Store.withTestActing { store.update(p) }
        let sid = p.groups[0].slides[0].id
        // Claude adds a cue through the connector.
        let before = store.snapshot()
        Store.connectorActing = true
        store.editSlide(sid, in: p.id) { $0.actions = [.clearAll] }
        Store.connectorActing = false
        store.registerConnectorUndo(before, name: "Claude: a cue on Edit Mode Test")
        let cue = store.presentation(p.id)?.groups[0].slides[0]
        check("239.aiStamped", cue?.cuesBy == "ai" && cue?.actions == [.clearAll])
        let aiEntry = store.changes.last
        check("239.aiLogged", aiEntry?.who == .ai && aiEntry?.name == "Claude: a cue on Edit Mode Test")
        // Then someone at the Mac adds a macro.
        let m = Macro(name: "Edit Mode Test Macro", actions: [.stopAudio])
        Store.withTestActing { store.editShow { $0.macros.append(m) } }
        check("239.youStamped", store.show.macros.first { $0.id == m.id }?.stepsBy == "you")
        check("239.youLogged", store.changes.last?.who == .you && store.changes.last?.name == "Added the Edit Mode Test Macro macro")
        // Taking back Claude's older change leaves the newer macro alone.
        if let e = aiEntry {
            check("239.noLaterOverlap", store.laterChanges(over: e).isEmpty)
            store.revert(e)
            check("239.revertedOne", store.presentation(p.id)?.groups[0].slides[0].actions.isEmpty == true)
            check("239.keptLater", store.show.macros.contains { $0.id == m.id })
            check("239.markedUndone", store.changes.first { $0.id == e.id }?.undone == true && store.changes.last?.name.hasPrefix("Took back") == true)
        }
        if let look = store.show.looks.first {
            check("239.sentence", Action.setLook(look.id).sentence == "Every screen to the \(look.name) look" && Action.setLook(look.id).stepTag == "Look")
        }
        store.editShow { $0.macros.removeAll { $0.id == m.id } }
        store.delete(p.id)
    }

    private static func renameInPlace(_ check: (String, Bool) -> Void) {
        let store = Store.shared
        let p = Presentation(name: "Rename Me", kind: .song, groups: [SlideGroup(name: "V", color: .white, slides: [.text("x")])])
        store.update(p); store.saveNow()
        let dir = store.root.appendingPathComponent("Presentations")
        func has(_ f: String) -> Bool { FileManager.default.fileExists(atPath: dir.appendingPathComponent(f).path) }
        check("231.renamed", RenamableName.rename(p.id, to: "  Renamed Song  ") && store.presentation(p.id)?.name == "Renamed Song")
        store.saveNow()
        check("231.fileFollows", has("Renamed Song.json") && !has("Rename Me.json"))
        check("231.emptyKeeps", !RenamableName.rename(p.id, to: "   ") && store.presentation(p.id)?.name == "Renamed Song")
        check("231.sameIsNoChange", !RenamableName.rename(p.id, to: "Renamed Song"))
    }

    /// Security: what Claude sets up never sends off this Mac without the operator's yes, and the
    /// network rules for other computers.
    private static func securityGuards(_ check: (String, Bool) -> Void) async {
        let store = Store.shared
        let macro: [String: Any] = ["name": "Guard Test", "actions": [["http": ["method": "POST", "url": "https://guard-test.invalid/x", "body": "hi"]]]]
        var asked = ""
        let no = await AssistantTools.run("set_object", ["kind": "macro", "object": macro]) { q in asked = q; return false }
        check("sec.outboundAsked", asked.contains("guard-test.invalid"))
        check("sec.outboundRefusedUndone", no.isError && !store.show.macros.contains { $0.name == "Guard Test" })
        let yes = await AssistantTools.run("set_object", ["kind": "macro", "object": macro]) { _ in true }
        check("sec.outboundAllowedKept", !yes.isError && store.show.macros.contains { $0.name == "Guard Test" })
        var askedAgain = false
        _ = await AssistantTools.run("set_object", ["kind": "macro", "id": "Guard Test", "object": ["name": "Guard Test"]]) { _ in askedAgain = true; return true }
        check("sec.knownDestinationNotAskedAgain", !askedAgain)
        _ = await AssistantTools.run("delete_object", ["kind": "macro", "id": "Guard Test"]) { _ in true }
        // A new object may come with its own id in lower case: it is added under that id, and the same id
        // given again (any case) is refused as taken.
        let fresh = UUID()
        let added = await AssistantTools.run("set_object", ["kind": "macro", "object": ["id": fresh.uuidString.lowercased(), "name": "Id Case Test"]]) { _ in true }
        check("objects.lowercaseIdAdded", !added.isError && store.show.macros.contains { $0.id == fresh && $0.name == "Id Case Test" })
        let twin = await AssistantTools.run("set_object", ["kind": "macro", "object": ["id": fresh.uuidString.lowercased(), "name": "Id Case Twin"]]) { _ in true }
        check("objects.takenIdRefused", twin.isError && twin.text.contains("exists") && store.show.macros.filter { $0.id == fresh }.count == 1)
        _ = await AssistantTools.run("delete_object", ["kind": "macro", "id": fresh.uuidString]) { _ in true }
        var streamAsked = false
        let stream = await AssistantTools.run("broadcast", ["action": "status", "server": "rtmp://guard-test.invalid/live"]) { _ in streamAsked = true; return false }
        check("sec.streamServerAsked", streamAsked && Broadcast.shared.customServer != "rtmp://guard-test.invalid/live" && !stream.isError)
        check("sec.streamAddressRules", Broadcast.isStreamAddress("rtmp://a.example/live") && !Broadcast.isStreamAddress("file:/tmp/x")
              && !Broadcast.isStreamAddress("rtmp://a.example/live|file:/tmp/x") && !Broadcast.isStreamAddress("rtmp://a.example/[f=flv]x"))
        var readAsked = false
        _ = await AssistantTools.run("read_document", ["path": "~/.ssh/notes.txt"]) { _ in readAsked = true; return false }
        check("sec.hiddenFileAsked", readAsked)
        check("sec.documentsFree", DocumentText.isUsualPlace("~/Documents/Sermon.docx") && !DocumentText.isUsualPlace("~/Library/Keychains/x.txt"))
        // The connector's packaged tool list matches the app's. CUESCREENS_WRITE_CATALOG=1 rewrites it.
        let catalogFile = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../Connector/catalog.json").standardizedFileURL
        let catalog: [String: Any] = ["tools": MCPBridge.mcpTools(), "instructions": Connector.instructions]
        if ProcessInfo.processInfo.environment["CUESCREENS_WRITE_CATALOG"] != nil,
           let d = try? JSONSerialization.data(withJSONObject: catalog, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
            try? d.write(to: catalogFile, options: .atomic)
        }
        let packaged = (try? Data(contentsOf: catalogFile)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? NSDictionary }
        check("connector.catalogCurrent", packaged?.isEqual(to: catalog) == true)
        let keep = store.show.control
        store.editShow { $0.control.allowRemoteControl = false; $0.control.allowedHosts = [] }
        // The real call (a setting named control), with a harmless port change alongside, so the check proves the
        // call reached the control settings and only the network keys were held back.
        let aiTry = await AssistantTools.run("set_object", ["kind": "setting", "id": "control", "object": ["value": [
            "allowRemoteControl": true, "allowedHosts": ["1.2.3.4"], "tcpPort": 57999]]]) { _ in true }
        check("sec.aiControlCallApplied", !aiTry.isError && store.show.control.tcpPort == 57999)
        check("sec.aiCantOpenNetwork", !store.show.control.allowRemoteControl && store.show.control.allowedHosts.isEmpty)
        NetAccess.update(store.show.control)
        check("sec.loopbackAlways", NetAccess.allows(host: "127.0.0.1") && NetAccess.allows(host: "::1"))
        check("sec.remoteOffRefused", !NetAccess.allows(host: "192.168.1.20"))
        var on = store.show.control; on.allowRemoteControl = true; on.allowedHosts = ["192.168.1.20"]
        NetAccess.update(on)
        check("sec.allowListed", NetAccess.allows(host: "::ffff:192.168.1.20") && !NetAccess.allows(host: "192.168.1.21"))
        check("sec.networkNoWindow", !TextCommand.run("window Finder", source: "TCP") && !TextCommand.run("camera", source: "HTTP"))
        // UDP sync can't act on the screens; its sender's address can be faked.
        let beforeUDP = Live.shared.stageMessage
        let udpCommand = try! JSONSerialization.data(withJSONObject: ["type": "command", "text": "stage UDP test"])
        PlaybackSync.shared.receive(udpCommand, from: nil, overUDP: true)
        check("sec.udpNoCommand", Live.shared.stageMessage == beforeUDP)
        PlaybackSync.shared.receive(udpCommand, from: nil)          // the same message from this app itself does act
        check("sec.syncCommandStillWorks", Live.shared.stageMessage == "UDP test")
        Live.shared.perform(.hideStageMessage, source: "Test")
        check("sec.udpConnectionOnly", PlaybackSync.connectionOnly == ["cue", "command"])
        check("sec.webRequestSeen", NetAccess.isWebRequest(Data("POST / HTTP/1.1\r".utf8)) && NetAccess.isWebRequest(Data("GET /next HTTP/1.0".utf8))
              && !NetAccess.isWebRequest(Data("clear all".utf8)) && !NetAccess.isWebRequest(Data("{\"type\":\"command\"}".utf8)))
        // The web remote: five wrong passwords from one address lock that address out, and nobody else.
        PasswordGuard.reset()
        for _ in 0..<PasswordGuard.limit { PasswordGuard.failed("192.168.1.30") }
        check("sec.guessLockout", PasswordGuard.isLockedOut("::ffff:192.168.1.30") && !PasswordGuard.isLockedOut("192.168.1.31"))
        check("sec.guessLockoutEnds", !PasswordGuard.isLockedOut("192.168.1.30", now: Date().addingTimeInterval(PasswordGuard.lockout + 1)))
        PasswordGuard.reset()
        for _ in 0..<(PasswordGuard.limit - 1) { PasswordGuard.failed("192.168.1.32") }
        PasswordGuard.succeeded("192.168.1.32"); PasswordGuard.failed("192.168.1.32")
        check("sec.guessResetOnSuccess", !PasswordGuard.isLockedOut("192.168.1.32"))
        PasswordGuard.reset()
        check("sec.remoteNoLocalStorage", !RemotePage.html.contains("localStorage.setItem"))
        check("names.ndiPrefix", NDIOutputs.prefix == "Churchfront Screens ")
        await releaseReviewGuards(check)
        store.editShow { $0.control = keep }
        NetAccess.update(store.show.control)
    }

    /// The pre-release review's findings: every way around a guard gets the same answer as the direct way.
    private static func releaseReviewGuards(_ check: (String, Bool) -> Void) async {
        let store = Store.shared
        store.editShow { $0.control.allowRemoteControl = false; $0.control.allowedHosts = [] }
        NetAccess.update(store.show.control)

        // Sync: a Bonjour service name proves nothing about who answers, so it is never trusted by name.
        let service = NWConnection(to: .service(name: "Guard Test", type: "_cfplayback._tcp", domain: "local.", interface: nil), using: .tcp)
        check("sec.serviceNameNotTrusted", !NetAccess.allows(service))
        // This Mac's own network address counts as this Mac (Bonjour resolves an app here to it); others don't.
        let mine = NetAccess.localAddresses().first { !NetAccess.isLoopback($0) && !$0.hasPrefix("fe80") }
        check("sec.thisMacAddressLocal", mine.map { NetAccess.isThisMac($0) && NetAccess.allows(host: $0) } ?? true)
        check("sec.otherAddressRefused", !NetAccess.isThisMac("203.0.113.5") && !NetAccess.allows(host: "203.0.113.5"))

        // Network commands: a window or camera is refused however the command is worded.
        let win = WindowFeed.ref(bundleID: "", app: "guard-test-app", title: "")
        store.editShow { $0.media.append(win) }
        let wrapped = "go to media \(win.id.uuidString)"
        let parsed = CommandParser.parse(wrapped)
        check("sec.wrapperParsesToWindow", parsed.contains(where: TextCommand.capturesThisMac))
        check("sec.wrapperRefusedFromNetwork", !TextCommand.run(wrapped, source: "TCP") && !TextCommand.run("media\t\(win.id.uuidString)", source: "OSC"))
        check("sec.otherCommandsStillWork", !CommandParser.parse("go to slide 1").contains(where: TextCommand.capturesThisMac))
        store.editShow { $0.media.removeAll { $0.id == win.id } }

        // Files: importing (or attaching a chart) from a hidden folder asks first, like reading does.
        let hidden = FileManager.default.temporaryDirectory.appendingPathComponent(".guard-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: hidden, withIntermediateDirectories: true)
        let note = hidden.appendingPathComponent("Guard Test Notes.txt")
        try? "Line one of a harmless test file".write(to: note, atomically: true, encoding: .utf8)
        let count = store.presentations.count
        var importAsked = false
        let imp = await AssistantTools.run("import_library", ["path": note.path]) { _ in importAsked = true; return false }
        check("sec.importAsksOutsideUsualPlaces", importAsked && imp.isError && store.presentations.count == count)
        var chartAsked = false
        _ = await AssistantTools.run("attach_chord_chart", ["presentation": "anything", "path": note.path]) { _ in chartAsked = true; return false }
        check("sec.chartAsksOutsideUsualPlaces", chartAsked)
        try? FileManager.default.removeItem(at: hidden)

        // Outbound: RossTalk is a destination like the rest, and a refused one leaves nothing behind.
        check("sec.rossTalkIsDestination", Action.sendRossTalk(host: "10.0.0.9", port: 7788, command: "GPI 1").destination == "RossTalk 10.0.0.9:7788")
        let ross: [String: Any] = ["name": "Ross Guard Test", "actions": [["sendRossTalk": ["host": "guard-test.invalid", "port": 7788, "command": "GPI 1"]]]]
        var rossAsked = ""
        let rossNo = await AssistantTools.run("set_object", ["kind": "macro", "object": ross]) { q in rossAsked = q; return false }
        check("sec.rossTalkAsked", rossAsked.contains("RossTalk guard-test.invalid:7788"))
        check("sec.rossTalkRefusedUndone", rossNo.isError && !store.show.macros.contains { $0.name == "Ross Guard Test" })

        // The Director address is the operator's to set, or Claude's with a yes.
        let dir = store.show.control.directorAddress
        _ = await AssistantTools.run("set_object", ["kind": "setting", "id": "control", "object": ["value": ["directorAddress": "198.51.100.7"]]]) { _ in true }
        check("sec.directorAddressOperatorOnly", store.show.control.directorAddress == dir)
        let followed = (store.show.control.proPresenterFollow, store.show.control.proPresenterFollowAddress)
        _ = await AssistantTools.run("set_object", ["kind": "setting", "id": "control", "object": ["value": [
            "proPresenterFollow": !followed.0, "proPresenterFollowAddress": "198.51.100.7:5000"]]]) { _ in true }
        check("sec.followOperatorOnly", (store.show.control.proPresenterFollow, store.show.control.proPresenterFollowAddress) == followed)
        var dirAsked = false
        let dirNo = await AssistantTools.run("playback", ["action": "follow", "on": true, "director_address": "198.51.100.7"]) { _ in dirAsked = true; return false }
        check("sec.directorAddressAsked", dirAsked && dirNo.isError && store.show.control.directorAddress == dir)

        // Release tidy-up: no company folder baked in.
        check("names.noCompanyChartFolder", !(ChordCharts.defaultFolder?.path.contains("Dropbox-Churchfront") ?? false))
    }

    private static func vocalFollower(_ check: (String, Bool) -> Void) {
        let n = VocalFollower.normalise
        let song: [[String]] = [[],                                                          // 0 intro
            n("Spirit is my calm reflection\nThe Lamp on which I stand"),                    // 1 (10 words)
            n("When everything around me is moving\nI've never been more sure"),            // 2 (11 words)
            n("She can't She can't"),                                                           // 3 (4 words), then a blank
            [],                                                                               // 4 interlude
            n("Snow came and heat blew")]                                                     // 5
        func feed(_ f: inout VocalFollower, _ text: String, from t: Double = 0) -> [VocalFollower.Move] {
            n(text).enumerated().map { f.heard($0.element, at: t + Double($0.offset) * 0.4) }
        }
        // Out of the intro on the first sung words, then the flip at the second to last word, not before.
        var f = VocalFollower(slides: song, index: 0)
        let a = feed(&f, "spirit is")
        check("222.fromBlank", a.last == .go(1) && f.locked)
        let b = feed(&f, "my calm reflection the lamp on which", from: 1)
        check("222.notEarly", !b.contains { $0 != .none } && f.index == 1)
        check("222.flipSecondToLast", f.heard("i", at: 5) == .go(2))
        // Third to last as the setting.
        var g = VocalFollower(slides: song, index: 2, flipWords: 3)
        let c = feed(&g, "when everything around me is moving ive never been")
        check("222.flipThirdToLast", c.last == .go(3) && c.dropLast().allSatisfy { $0 == .none })
        // Before a blank: no flip on words; the blank after the singing stops (quiet 1.5 s), not while singing.
        var h = VocalFollower(slides: song, index: 3)
        let d = feed(&h, "she cant she cant", from: 10)
        check("222.holdBeforeBlank", d.allSatisfy { $0 == .none } && h.index == 3)
        check("222.holdWhileLoud", h.tick(now: 12.5, quiet: false) == .none)
        check("222.holdShortQuiet", h.tick(now: 12.2, quiet: true) == .none)
        check("222.blankAfterQuiet", h.tick(now: 13.0, quiet: true) == .go(4))
        var h2 = VocalFollower(slides: song, index: 3)
        _ = feed(&h2, "she cant she cant", from: 10)
        check("222.blankAfterLongHold", h2.tick(now: 17.5, quiet: false) == .go(4))
        // Out of the interlude on the next line's first words.
        let e = feed(&h, "snow came", from: 20)
        check("222.outOfInterlude", e.last == .go(5))
        // The singer is a slide ahead: re-lock forward; never back.
        var r = VocalFollower(slides: song, index: 1)
        _ = feed(&r, "spirit is my")
        let fwd = feed(&r, "when everything around", from: 2)
        check("222.relockForward", fwd.contains(.go(2)) && r.index == 2)
        let back = feed(&r, "spirit is my calm", from: 4)
        check("222.neverBack", back.allSatisfy { $0 == .none } && r.index == 2)
        // A recogniser's near miss still counts; a different word doesn't.
        check("222.nearMiss", VocalFollower.same("reflections", "reflection") && VocalFollower.same("everythin", "everything") && !VocalFollower.same("lamp", "ramp"))
        // Words missed in a line, then the next line heard half right ("we through inspiration").
        let ff: [[String]] = [n("That I put my hope in morning\nWhen it's always been my guide"),
                              n("We're grateful through inspiration\nSo why would we stop now"), n("We won't we won't")]
        var s = VocalFollower(slides: ff, index: 0)
        _ = feed(&s, "that i put my hope in morning")
        let skip = feed(&s, "my guide", from: 4)
        let on = feed(&s, "we through inspiration", from: 6)
        check("222.missedWordsStillFlip", skip.contains(.go(1)) || on.contains(.go(1)))
        check("222.relockLongWords", s.index >= 1)
        var s2 = VocalFollower(slides: ff, index: 0)
        _ = feed(&s2, "that i put my hope")
        check("222.distinctiveSkip", s2.heard("always", at: 3) == .none && s2.progress == 10)
        // Locked with the pace known, it flips by where the singer must be, without hearing the flip word.
        // Slide 1 has 11 words (flip at the 10th), sung at 0.6 s a word; at most two words guessed.
        var pr = VocalFollower(slides: song, index: 1); pr.pace = 0.6
        _ = n("spirit is my").enumerated().map { pr.heard($0.element, at: Double($0.offset) * 0.6) }
        check("228.capped", pr.tick(now: 2.0, quiet: false) == .none && pr.index == 1)
        _ = n("calm reflection the lamp on").enumerated().map { pr.heard($0.element, at: 1.8 + Double($0.offset) * 0.6) }
        check("228.predictedEarly", pr.tick(now: 4.5, quiet: false) == .none)
        check("228.predictedFlip", pr.tick(now: 5.4, quiet: false) == .go(2))
        check("228.newSlideWaits", pr.tick(now: 9.0, quiet: false) == .none && pr.index == 2)
        // A pause (nothing placed for longer than four words take): it waits for words.
        var pp = VocalFollower(slides: song, index: 1); pp.pace = 0.6
        _ = n("spirit is my calm reflection").enumerated().map { pp.heard($0.element, at: Double($0.offset) * 0.6) }
        check("228.pauseWaits", pp.tick(now: 2.4 + 3.2, quiet: true) == .none)
        // The last words are placed together. A guess sent again, or revised, doesn't move it twice; one
        // word that is in a slide further on doesn't jump there (slide 7 to 13 on "she").
        var g2 = VocalFollower(slides: song, index: 1)
        _ = g2.place(n("spirit is my"), at: 0)
        _ = g2.place(n("spirit is my"), at: 0.5)
        _ = g2.place(n("spirit is"), at: 0.6)
        check("229.revisionNoDouble", g2.progress == 3 && g2.index == 1)
        _ = g2.place(n("spirit is my calm"), at: 1.2)
        check("229.nextWord", g2.progress == 4)
        check("229.oneWordNoJump", g2.place(n("spirit is my calm she"), at: 1.8) == .none && g2.index == 1)
        // The refrain of Calm Reflection as a recogniser heard it (slides 11 to 17), placed as the app does, the
        // last eight words each time. Late settled words ("should she stop now") don't move it on; "can" is "can't";
        // a cut-off "f" is dropped; it never goes back and never races through the short slides.
        check("230.contraction", VocalFollower.same("can", "cant") && !VocalFollower.same("lamp", "ramp") && n("she can t f") == ["she", "can", "t"].filter { $0.count > 1 })
        let ffr: [[String]] = ["Since I placed my hope in Jesus\nShe's always been my guide", "She's thankful in every season\nSo why would She stop now",
            "She can't She can't\nShe can't stop", "She can't stop", "She can't She can't\nShe can't stop", "She can't stop",
            "Spirit is my calm reflection\nThe Lamp on which I stand"].map(n)
        func sing(_ f: inout VocalFollower, _ hist: inout [String], _ text: String, _ t: inout Double) -> [Int] {
            var moves: [Int] = []
            for w in n(text) {
                hist.append(w); t += 0.45
                if case .go(let j) = f.place(Array(hist.suffix(8)), at: t) { moves.append(j) }
                if case .go(let j) = f.tick(now: t, quiet: false) { moves.append(j) }
            }
            return moves
        }
        var rf = VocalFollower(slides: ffr, index: 1); rf.pace = 0.36
        var hist: [String] = [], tt = 0.0
        _ = sing(&rf, &hist, "shes thankful in every season so why would she", &tt)
        let late = sing(&rf, &hist, "should she stop now", &tt)
        check("230.lateWordsStay", late.count <= 1 && rf.index <= 2)
        let rest = sing(&rf, &hist, "she can she can she can f she can f she can she can she can stop she can stop spirit is my", &tt)
        check("230.inOrder", rest == rest.sorted() && Set(rest).count == rest.count && rf.index == 6)
        var cf = VocalFollower(slides: ffr, index: 1); cf.pace = 0.36
        var ch: [String] = [], ct = 0.0
        let clean = sing(&cf, &ch, "shes thankful in every season so why would she stop now she cant she cant she cant stop she cant stop she cant she cant she cant stop she cant stop spirit is my", &ct)
        check("230.cleanEverySlide", clean == [2, 3, 4, 5, 6])
        // The operator moves it: it follows from there.
        var o = VocalFollower(slides: song, index: 1)
        _ = feed(&o, "spirit is my")
        o.moved(to: 5)
        check("222.operatorWins", o.index == 5 && o.progress == 0)
    }


    /// The MIDI note map, the presentation API compatibility port and ProPresenter follow's parsing (
    /// Brought to the public app), with their safety: all off in a new library, the API port answers
    /// only its own paths and refuses web pages, and Claude can't switch the port on.
    /// Outputs that would cover every connected display leave the operator theirs (a laptop opened
    /// without its other displays, with Stage saved for its own screen); asking for it covers it.
    private static func operatorDisplaySpared(_ check: (String, Bool) -> Void) {
        let spare = OutputWindows.spareDisplay
        check("operator.laptopAloneKept", spare(["laptop"], ["laptop"], "laptop", false) == "laptop")
        check("operator.allCoveredKeepsTheirs", spare(["laptop", "tv"], ["laptop", "tv"], "tv", false) == "tv")
        check("operator.freeDisplayLeftAlone", spare(["laptop"], ["laptop", "tv"], "tv", false) == nil)
        check("operator.askedToCover", spare(["laptop"], ["laptop"], "laptop", true) == nil)
        check("operator.noOutputs", spare([], ["laptop"], "laptop", false) == nil)
    }

    private static func compatibility(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared
        let fresh = ControlSettings()
        check("compat.offByDefault", !fresh.midiMap.enabled && !fresh.proPresenterAPIEnabled && !fresh.proPresenterFollow)
        if let d = "{}".data(using: .utf8), let c = try? JSONDecoder().decode(ControlSettings.self, from: d) {
            check("compat.offWhenMissing", !c.midiMap.enabled && !c.proPresenterAPIEnabled && !c.proPresenterFollow)
        } else { check("compat.offWhenMissing", false) }
        let keep = store.show.control
        let keepMacros = store.show.macros, keepCollections = store.show.macroCollections, keepPlaylists = store.show.playlists

        // MIDI map
        let song = Presentation(name: "Compat Test Song", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("one"), .text("two"), .text("three")])])
        store.update(song)
        let pl = Playlist(name: "Compat Test", items: [PlaylistItem(kind: .header("Worship")), PlaylistItem(kind: .presentation(song.id))])
        let m1 = Macro(name: "Compat A", actions: [.stageMessage("A ran")])
        let m2 = Macro(name: "Compat B", actions: [.stageMessage("B ran")])
        store.editShow { s in
            s.playlists.append(pl); s.macros += [m1, m2]
            s.macroCollections = [ItemCollection(name: "Reversed", items: [m2.id, m1.id])]
            s.control.midiMap = MIDIMap()
        }
        func note(_ n: Int, _ v: Int, ch: Int = 2) -> Bool {
            MIDIMapRunner.handle(MIDIService.Message(kind: .noteOn, channel: ch, number: n, value: v), source: "test")
        }
        check("compat.midiOffIgnored", !note(100, 127))
        store.editShow { $0.control.midiMap.enabled = true }
        check("compat.midiWrongChannel", !note(100, 127, ch: 1))
        check("compat.midiNoteOffIgnored", !note(100, 0))
        _ = note(117, store.playlistNumber(pl.id) ?? 0); _ = note(118, 2); _ = note(119, 3)
        try? await Task.sleep(nanoseconds: 200_000_000)
        check("compat.midiTriggersSlide", live.slide?.presentationID == song.id && live.slide?.index == 2)
        _ = note(101, 127)
        check("compat.midiClearSlide", live.slide == nil)
        _ = note(126, 1); _ = note(127, 1)
        try? await Task.sleep(nanoseconds: 200_000_000)
        check("compat.midiMacroByCollection", live.stageMessage == "B ran")
        check("compat.midiMissingHandled", note(127, 50))
        store.editShow { $0.control.midiMap.channel = 5; $0.control.midiMap.notes["clearAll"] = 60 }
        check("compat.midiRemapped", note(60, 127, ch: 5) && !note(100, 127, ch: 5))

        // Presentation API port
        func req(_ path: String, method: String = "GET", headers: [String: String] = [:]) -> HTTPResponse {
            PresentationAPI.serve(HTTPRequest(method: method, path: path, query: [:], headers: headers, body: Data()))
        }
        check("compat.apiVersion", req("/version").status == 200)
        check("compat.apiNoRemoteAPI", req("/api/status").status == 404 && req("/remote").status == 404)
        check("compat.apiRefusesWebPages", req("/v1/trigger/next", headers: ["origin": "https://evil.example", "host": "127.0.0.1:50001"]).status == 403
              && req("/v1/trigger/next", headers: ["host": "evil.example"]).status == 403
              && req("/v1/trigger/next", headers: ["sec-fetch-site": "cross-site"]).status == 403)
        check("compat.apiTriggersSlide", req("/v1/presentation/\(song.id.uuidString)/1/trigger").status == 204 && live.slide?.index == 1)
        check("compat.apiStatusSlide", String(decoding: req("/v1/status/slide").body, as: UTF8.self).contains("two"))
        check("compat.apiGroup", req("/v1/presentation/Compat Test Song/group/verse/trigger").status == 204 && live.slide?.index == 0)
        check("compat.apiMacro", req("/v1/macro/Compat A/trigger").status == 204)
        live.perform(.clearAll, source: "test")
        store.editShow { $0.control.proPresenterAPIEnabled = false }
        _ = await AssistantTools.run("set_object", ["kind": "control", "object": ["proPresenterAPIEnabled": true, "proPresenterAPIPort": 1234]]) { _ in true }
        check("compat.aiCantOpenAPI", !store.show.control.proPresenterAPIEnabled && store.show.control.proPresenterAPIPort != 1234)

        // ProPresenter follow: reading the published API's answers
        let version = Data(#"{"name":"ProPresenter","host_description":"ProPresenter 21.4","api_version":"v1"}"#.utf8)
        check("compat.followReadsVersion", ProPresenterMirror.version(version)?.contains("ProPresenter") == true)
        check("compat.followNothingLive", ProPresenterMirror.live(Data(#"{"presentation_index":null}"#.utf8)) == nil)

        store.delete(song.id)
        store.editShow { s in s.control = keep; s.macros = keepMacros; s.macroCollections = keepCollections; s.playlists = keepPlaylists }
    }

    // Translations: the built in ones load, a verse a translation leaves out is passed over, and the church's own
    // file in the library's Bibles folder is found by its short name.
    private static func bibleTranslations(_ check: (String, Bool) -> Void) {
        let onHand = Bible.available().map { $0.uppercased() }
        check("bible.builtIn", ["KJV", "BSB", "WEB"].allSatisfy { onHand.contains($0) })
        for short in ["KJV", "BSB", "WEB"] {
            let b = Bible.named(short)
            check("bible.\(short).books", b?.books.count == 66)
            let john = try? b?.passages("John 3:16")
            check("bible.\(short).lookup", john?.first?.verses.count == 1 && john?.first?.reference == "John 3:16")
        }
        // Acts 8:37 is in the King James Version and left out of the Berean Standard Bible.
        let bsb = Bible.named("BSB")
        let alone = try? bsb?.passages("Acts 8:37")
        check("bible.leftOut.alone", bsb != nil && alone == nil)
        let around = try? bsb?.passages("Acts 8:36-38")
        check("bible.leftOut.passedOver", around?.first?.verses.map(\.verse) == [36, 38])
        let psalm = try? bsb?.passages("Psalm 23")
        check("bible.wholeChapter", psalm?.first?.reference == "Psalm 23")

        // The church's own file, holding only its books.
        let fm = FileManager.default
        let folder = Bible.libraryFolder
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("TST.json")
        let text = #"{"books":[{"name":"Genesis","chapters":[["In the beginning.","","And there was light."],["Thus the heavens."]]}]}"#
        try? Data(text.utf8).write(to: file)
        check("bible.library.listed", Bible.available().contains("TST"))
        let own = Bible.named("tst")
        check("bible.library.loads", own?.abbreviation == "TST" && own?.books.count == 1)
        let genesis = try? own?.passages("Genesis 1:1-3")
        check("bible.library.lookup", genesis?.first?.verses.map(\.verse) == [1, 3])

        // The choice is used while its translation is on hand, and falls back to the King James Version after.
        let keep = UserDefaults.standard.string(forKey: Bible.choiceKey)
        Bible.choose("TST")
        check("bible.choice", Bible.chosen == "TST" && Bible.current.abbreviation == "TST")
        try? fm.removeItem(at: file)
        check("bible.choice.gone", Bible.chosen.uppercased() == "KJV" && Bible.current.abbreviation == "KJV")
        if let keep { Bible.choose(keep) } else { UserDefaults.standard.removeObject(forKey: Bible.choiceKey) }
    }

    // PowerPoint and Google Slides: a .pptx's words come in slide by slide in show order, with titles first,
    // speaker notes kept, and hidden slides, slide numbers and the copy kept for older apps left out.
    private static func slideDecks(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("deck-test-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        let package = work.appendingPathComponent("package")
        func put(_ path: String, _ text: String) {
            let file = package.appendingPathComponent(path)
            try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(text.utf8).write(to: file)
        }
        let names = #"xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006""#
        let links = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        func shape(_ placeholder: String?, _ paragraphs: String) -> String {
            let ph = placeholder.map { #"<p:nvPr><p:ph type="\#($0)"/></p:nvPr>"# } ?? "<p:nvPr/>"
            return "<p:sp><p:nvSpPr>\(ph)</p:nvSpPr><p:txBody>\(paragraphs)</p:txBody></p:sp>"
        }
        func part(_ shapes: String, show: Bool = true) -> String {
            let hide = show ? "" : #" show="0""#
            return "<p:sld \(names)\(hide)><p:cSld><p:spTree>\(shapes)</p:spTree></p:cSld></p:sld>"
        }
        func para(_ runs: String) -> String { "<a:p>\(runs)</a:p>" }
        func words(_ text: String) -> String { "<a:r><a:t>\(text)</a:t></a:r>" }

        put("_rels/.rels", #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="\#(links)/officeDocument" Target="ppt/presentation.xml"/></Relationships>"#)
        // The show order is slide2, slide1, slide3: not the order of the file names.
        put("ppt/presentation.xml", #"<p:presentation \#(names)><p:sldIdLst><p:sldId id="257" r:id="rId3"/><p:sldId id="256" r:id="rId2"/><p:sldId id="258" r:id="rId4"/></p:sldIdLst></p:presentation>"#)
        put("ppt/_rels/presentation.xml.rels", #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId2" Type="\#(links)/slide" Target="slides/slide1.xml"/><Relationship Id="rId3" Type="\#(links)/slide" Target="slides/slide2.xml"/><Relationship Id="rId4" Type="\#(links)/slide" Target="/ppt/slides/slide3.xml"/><Relationship Id="rId9" Type="\#(links)/hyperlink" Target="https://example.com" TargetMode="External"/></Relationships>"#)
        let body = [para([words("Line one"), "<a:br/>", words("Line "), words("two")].joined()), para(words("Next paragraph"))].joined()
        let choice = ["<mc:AlternateContent><mc:Choice>", shape(nil, para(words("Chosen"))), "</mc:Choice><mc:Fallback>",
                      shape(nil, para(words("Older copy"))), "</mc:Fallback></mc:AlternateContent>"].joined()
        put("ppt/slides/slide2.xml", part([shape("body", body), shape("ctrTitle", para(words("Welcome"))), shape("sldNum", para(words("7"))), choice].joined()))
        put("ppt/slides/_rels/slide2.xml.rels", #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="\#(links)/notesSlide" Target="../notesSlides/notesSlide1.xml"/></Relationships>"#)
        put("ppt/notesSlides/notesSlide1.xml", ["<p:notes \(names)><p:cSld><p:spTree>", shape("sldNum", para(words("1"))),
                                                 shape("body", para(words("Remember the offering"))), "</p:spTree></p:cSld></p:notes>"].joined())
        let table = ["<p:graphicFrame><a:graphic><a:graphicData><a:tbl><a:tr><a:tc><a:txBody>", para(words("Left")), "</a:txBody></a:tc><a:tc><a:txBody>",
                     para(words("Right")), "</a:txBody></a:tc></a:tr></a:tbl></a:graphicData></a:graphic></p:graphicFrame>"].joined()
        put("ppt/slides/slide1.xml", part(shape(nil, para(words("Second slide"))) + table))
        put("ppt/slides/slide3.xml", part(shape("title", para(words("Not shown"))), show: false))

        let deck = work.appendingPathComponent("Sunday Deck.pptx")
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        zip.arguments = ["-c", "-k", "--norsrc", package.path, deck.path]
        zip.standardOutput = FileHandle.nullDevice; zip.standardError = FileHandle.nullDevice
        try? zip.run(); zip.waitUntilExit()

        let slides = (try? SlideDeckImport.slides(inPowerPoint: deck)) ?? []
        check("deck.showOrder", slides.count == 2 && slides.first?.title == "Welcome")
        check("deck.titleFirst", slides.first?.text == "Welcome\n\nLine one\nLine two\nNext paragraph\n\nChosen")
        check("deck.notes", slides.first?.notes == "Remember the offering" && slides.last?.notes == "")
        check("deck.table", slides.last?.text == "Second slide\n\nLeft | Right")
        check("deck.label", slides.first?.label == "Welcome" && slides.last?.label == "Second slide")

        // Through the importer as text: one presentation of text slides, numbered when brought in again.
        let first = await Importer.run([deck], decks: .text)
        let made = store.presentation(first.addedIDs.first)
        let madeSlides = made?.groups.flatMap { $0.slides } ?? []
        check("deck.import", first.addedIDs.count == 1 && made?.name == "Sunday Deck" && made?.kind == .message && madeSlides.count == 2)
        check("deck.import.words", madeSlides.first?.plainText == "Welcome\n\nLine one\nLine two\nNext paragraph\n\nChosen"
              && madeSlides.first?.notes == "Remember the offering" && madeSlides.first?.label == "Welcome")
        let second = await Importer.run([deck], decks: .text)
        check("deck.import.numbered", store.presentation(second.addedIDs.first)?.name == "Sunday Deck 2")

        // A deck of pictures takes the titles and notes of the slides it was drawn from, when they line up.
        var drawn = ImageImport.deck("Drawn", [work.appendingPathComponent("Page 001.png"), work.appendingPathComponent("Page 002.png")])
        SlideDeckImport.annotate(&drawn, with: slides)
        check("deck.pictures.annotated", drawn.groups.first?.slides.map(\.label) == ["Welcome", "Second slide"]
              && drawn.groups.first?.slides.first?.notes == "Remember the offering")
        var uneven = ImageImport.deck("Uneven", [work.appendingPathComponent("Page 001.png")])
        SlideDeckImport.annotate(&uneven, with: slides)
        check("deck.pictures.unevenLeftAlone", uneven.groups.first?.slides.first?.label == "Page 001")

        // What can't come in says why: the older format, a file that isn't a deck, a deck with no words.
        let older = work.appendingPathComponent("Old.ppt"), broken = work.appendingPathComponent("Broken.pptx")
        try? Data("not a deck".utf8).write(to: older)
        try? Data("not a deck".utf8).write(to: broken)
        let count = store.presentations.count
        let bad = await Importer.run([older, broken], decks: .text)
        check("deck.refused", bad.added.isEmpty && bad.failed.count == 2 && store.presentations.count == count
              && bad.failed.contains { $0.contains("older PowerPoint format") })
        let wordless = try? SlideDeckImport.presentation(named: "Wordless", slides: [SlideDeckImport.DeckSlide()])
        check("deck.wordless", wordless == nil)

        // Google Slides: a link gives the deck's export addresses; a link to something else is refused
        // before anything is fetched.
        let id = "1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789-_AbCd"
        let ref = GoogleDocs.refs(in: "https://docs.google.com/presentation/d/\(id)/edit#slide=id.p").first
        check("deck.google.link", SlideDeckImport.webURL(in: "see https://docs.google.com/presentation/d/\(id)/edit")?.absoluteString
              == "https://docs.google.com/presentation/d/\(id)")
        check("deck.google.export", ref.flatMap { SlideDeckImport.exportURL($0, as: "pdf") }?.absoluteString
              == "https://docs.google.com/presentation/d/\(id)/export/pdf")
        check("deck.google.oddID", SlideDeckImport.exportURL(GoogleDocs.Ref(kind: .presentation, id: "a/b?c"), as: "pdf") == nil)
        if let doc = SlideDeckImport.webURL(in: "https://docs.google.com/document/d/\(id)/edit") {
            let r = await Importer.run([doc], decks: .text)
            check("deck.google.notSlides", r.added.isEmpty && r.failed.first?.contains("not a Google Slides deck") == true)
        } else { check("deck.google.notSlides", false) }

        // The operator's choice: pictures until changed.
        let keep = UserDefaults.standard.string(forKey: SlideDeckImport.modeKey)
        UserDefaults.standard.removeObject(forKey: SlideDeckImport.modeKey)
        check("deck.mode.default", SlideDeckImport.mode == .pictures)
        SlideDeckImport.mode = .text
        check("deck.mode.kept", SlideDeckImport.mode == .text)
        if let keep { UserDefaults.standard.set(keep, forKey: SlideDeckImport.modeKey) } else { UserDefaults.standard.removeObject(forKey: SlideDeckImport.modeKey) }
    }

    // The Service tab's + and Duplicate: a new item goes under the one given or at the end, a presentation isn't
    // put in twice by the +, and a duplicated presentation is the same one again, placed under the original.
    private static func serviceItems(_ check: (String, Bool) -> Void) {
        let store = Store.shared
        let keep = store.show.playlists
        let song = Presentation(name: "Service Item Song", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("one")])])
        store.update(song)
        let a = PlaylistItem(kind: .header("Start")), b = PlaylistItem(kind: .presentation(song.id)), c = PlaylistItem(kind: .placeholder("Later"))
        let pl = Playlist(name: "Service Item Test", items: [a, b, c])
        store.editShow { $0.playlists.append(pl) }
        func items() -> [PlaylistItem] { store.playlist(pl.id)?.items ?? [] }

        let middle = PlaylistItem(kind: .header("Middle"))
        ServiceItems.insert([middle], into: pl.id, after: a.id)
        check("service.insertUnder", items().map(\.id) == [a.id, middle.id, b.id, c.id])
        let last = PlaylistItem(kind: .placeholder("End"))
        ServiceItems.insert([last], into: pl.id, after: nil)
        check("service.insertAtEnd", items().last?.id == last.id)
        let again = ServiceItems.insert([PlaylistItem(kind: .presentation(song.id))], into: pl.id, after: nil)
        check("service.notTwice", again.isEmpty && items().count == 5)

        let count = store.presentations.count
        let copyID = ServiceItems.duplicate(b.id, in: pl.id)
        let now = items()
        let under = (now.firstIndex { $0.id == b.id } ?? now.count) + 1
        var copied: Presentation?
        if now.indices.contains(under), case .presentation(let id) = now[under].kind { copied = store.presentation(id) }
        check("service.duplicate.under", copyID != nil && now.indices.contains(under) && now[under].id == copyID)
        check("service.duplicate.sameOne", store.presentations.count == count && copied?.id == song.id
              && now.indices.contains(under) && now[under].forksOnEdit == true)
        let headerCopy = ServiceItems.duplicate(a.id, in: pl.id)
        let startHeaders = items().prefix(2)
        check("service.duplicate.header", headerCopy != nil && startHeaders.map(\.kind) == [.header("Start"), .header("Start")]
              && startHeaders.last?.id == headerCopy && startHeaders.last?.forksOnEdit == nil && store.presentations.count == count)
        check("service.duplicate.gone", ServiceItems.duplicate(UUID(), in: pl.id) == nil)

        // The picker: a song already in the service can go in again, the library is narrowed by name or by the
        // words on its slides, slides are everything but songs (scripture made before included, though a new
        // one is not made from there), and headers are offered by use.
        let before = items().count
        let repeated = ServiceItems.insert([PlaylistItem(kind: .presentation(song.id))], into: pl.id, after: nil, skipExisting: false)
        check("service.picker.again", repeated.count == 1 && items().count == before + 1 && items().last?.id == repeated.first)
        let library = [
            Presentation(name: "Zion Hymn", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("glorious things")])]),
            Presentation(name: "Abide", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("fast falls the eventide")])]),
            Presentation(name: "Notices", kind: .announcement, groups: [SlideGroup(name: "Loop", color: .white, slides: [.text("picnic")])]),
            Presentation(name: "Sermon", kind: .message, groups: []),
            Presentation(name: "Reading", kind: .scripture, groups: []),
        ]
        check("service.picker.songs", ServiceAddPicker.matches(library, kinds: ServiceAdd.song.kinds, query: "").map(\.name) == ["Abide", "Zion Hymn"])
        check("service.picker.byWords", ServiceAddPicker.matches(library, kinds: ServiceAdd.song.kinds, query: " EVENTIDE ").map(\.name) == ["Abide"])
        check("service.picker.slides", ServiceAddPicker.matches(library, kinds: ServiceAdd.slides.kinds, query: "").map(\.name) == ["Notices", "Reading", "Sermon"])
        check("service.picker.newKinds", ServiceAdd.slides.newKinds == [.message, .announcement, .other] && ServiceAdd.song.newKinds == [.song])
        check("service.picker.noMatch", ServiceAddPicker.matches(library, kinds: ServiceAdd.slides.kinds, query: "abide").isEmpty)
        let services = [
            Playlist(name: "One", items: [PlaylistItem(kind: .header("Worship")), PlaylistItem(kind: .header("Message")), PlaylistItem(kind: .header("Header"))]),
            Playlist(name: "Two", items: [PlaylistItem(kind: .header("Message")), PlaylistItem(kind: .placeholder("Later"))]),
        ]
        check("service.headers.byUse", ServiceItems.headerNames(in: services) == ["Message", "Worship"])
        // Media: the bin's pictures and videos by name, sounds left out; one goes in as an item of its own.
        let bin = [MediaRef(path: "/tmp/Welcome Loop.mp4", kind: .video), MediaRef(path: "/tmp/Baptism.jpg", kind: .image),
                   MediaRef(path: "/tmp/Walk In.mp3", kind: .audio)]
        check("service.media.all", ServiceMediaPicker.matches(bin, query: "").map(\.kind) == [.image, .video])
        check("service.media.search", ServiceMediaPicker.matches(bin, query: "welcome").count == 1
              && ServiceMediaPicker.matches(bin, query: "walk").isEmpty)
        let picture = PlaylistItem(kind: .media(bin[1]))
        ServiceItems.insert([picture], into: pl.id, after: a.id)
        check("service.media.item", items().first(where: { $0.id == picture.id })?.kind == .media(bin[1]))
        check("service.headers.usual", ServiceItems.headerNames(in: []) == ["Pre-service", "Worship", "Message", "Response"])
        store.editShow { $0.playlists = keep }
    }

    // The connector's sight and its unattended switch: get_picture answers with a picture of a slide and of a
    // screen, a batch passes pictures on, and with the switch on a question is answered yes without the operator.
    private static func agentSight(_ check: (String, Bool) -> Void) async {
        let store = Store.shared
        func isJPEG(_ d: Data?) -> Bool { (d?.count ?? 0) > 500 && d?.starts(with: [0xFF, 0xD8]) == true }
        let song = Presentation(name: "Sight Test Song", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("one"), .text("two")])])
        store.update(song)

        let listed = AssistantTools.listed.contains { $0["name"] as? String == "get_picture" }
        check("sight.listed", listed)
        let second = await AssistantTools.run("get_picture", ["what": "slide", "presentation": song.name, "slide": 2]) { _ in false }
        check("sight.slide", !second.isError && second.images.count == 1 && isJPEG(second.images.first) && second.text.contains("\"text\":\"two\""))
        let past = await AssistantTools.run("get_picture", ["what": "slide", "presentation": song.name, "slide": 9]) { _ in false }
        check("sight.slide.pastTheEnd", past.isError && past.images.isEmpty)
        let nothing = await AssistantTools.run("get_picture", ["what": "everything"]) { _ in false }
        check("sight.unknownKind", nothing.isError)
        if let screen = store.show.screens.first {
            let shown = await AssistantTools.run("get_picture", ["what": "screen", "screen": screen.name]) { _ in false }
            check("sight.screen", !shown.isError && isJPEG(shown.images.first))
        }
        let missing = await AssistantTools.run("get_picture", ["what": "screen", "screen": "No Such Screen \(UUID().uuidString)"]) { _ in false }
        check("sight.screen.missing", missing.isError)
        let both = await AssistantTools.run("batch", ["calls": [
            ["tool": "get_picture", "input": ["what": "slide", "presentation": song.name, "slide": 1] as [String: Any]] as [String: Any],
            ["tool": "get_picture", "input": ["what": "slide", "presentation": song.name, "slide": 2] as [String: Any]] as [String: Any],
        ]]) { _ in false }
        check("sight.batch", !both.isError && both.images.count == 2)
        // Looking changes nothing: no undo step, nothing live.
        check("sight.readOnly", store.presentation(song.id)?.groups == song.groups)

        // The switch is off until a person turns it on, and on, a question is answered at once.
        let keep = UserDefaults.standard.object(forKey: Connector.actsWithoutAskingKey)
        UserDefaults.standard.removeObject(forKey: Connector.actsWithoutAskingKey)
        check("unattended.offByDefault", !Connector.actsWithoutAsking)
        Connector.actsWithoutAsking = true
        let allowed = await Connector.shared.confirm("Self-test question")
        check("unattended.answersYes", allowed && Connector.shared.confirmation == nil)
        check("unattended.noted", Live.shared.activity.last?.contains("Allowed without asking: Self-test question") == true)
        if let keep { UserDefaults.standard.set(keep, forKey: Connector.actsWithoutAskingKey) } else { UserDefaults.standard.removeObject(forKey: Connector.actsWithoutAskingKey) }
        // Its key is not something the tools hand out or take in.
        let show = await AssistantTools.run("get_show", [:]) { _ in false }
        check("unattended.notInTheShow", !show.text.contains(Connector.actsWithoutAskingKey))
    }

    // The app tool: what the menus do that the other tools didn't reach. Backups, export, duplicating, selecting,
    // test patterns and this Mac's preferences; restoring and saving outside the usual places ask first, and so
    // does deleting a presentation whichever tool is used.
    private static func appTool(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, ui = UIState.shared, fm = FileManager.default
        func app(_ input: [String: Any], allow: Bool = true) async -> (out: AssistantTools.Outcome, asked: Bool) {
            var asked = false
            let out = await AssistantTools.run("app", input) { _ in asked = true; return allow }
            return (out, asked)
        }
        let keepUI = (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex, ui.sidebar)
        let keepPlaylists = store.show.playlists
        check("app.listed", AssistantTools.listed.contains { $0["name"] as? String == "app" })
        check("app.undoSteps", AppTools.leavesLibrary("app", ["action": "redo"]) && AppTools.leavesLibrary("app", ["action": "select"])
              && !AppTools.leavesLibrary("app", ["action": "duplicate"]) && !AppTools.leavesLibrary("get_show", [:]))
        let unknown = await app(["action": "format_disk"])
        check("app.unknownAction", unknown.out.isError)
        let saved = await app(["action": "save"])
        check("app.save", !saved.out.isError)

        // A song to work on, in a playlist.
        let song = Presentation(name: "App Tool Song", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("one"), .text("two")])])
        store.update(song)
        let pl = Playlist(name: "App Tool Service", items: [PlaylistItem(kind: .header("Start")), PlaylistItem(kind: .presentation(song.id))])
        store.editShow { $0.playlists.append(pl) }

        let oldCredits = store.show.credits
        let credits = await AssistantTools.run("set_object", ["kind": "setting", "id": "credits", "object": ["shows": "every", "license": "123"]]) { _ in true }
        check("app.credits", !credits.isError && store.show.credits.shows == .every && store.show.credits.license == "123")
        let changeID = store.changes.last?.id.uuidString ?? ""
        let history = await app(["action": "changes"])
        let declined = await app(["action": "revert_change", "id": changeID], allow: false)
        check("app.change.refusal", history.out.text.contains(changeID) && declined.asked && declined.out.isError && store.show.credits.license == "123")
        let invalid = await AssistantTools.run("set_object", ["kind": "setting", "id": "credits", "object": ["size": 500]]) { _ in true }
        check("app.credits.validation", invalid.isError && store.show.credits.license == "123")
        let reverted = await app(["action": "revert_change", "id": changeID])
        check("app.change.reverted", reverted.asked && !reverted.out.isError && store.show.credits == oldCredits)
        store.editShow { $0.credits = oldCredits }
        let first = song.groups[0].slides[0]
        ui.presentationID = song.id
        store.heldSlides = HeldSlides(presentation: song.id, slides: [first.id: first])
        let navigated = await app(["action": "select", "slide": 2])
        check("app.draftNavigate", !navigated.out.isError && ui.selectedSlideID == song.groups[0].slides[1].id && store.heldSlides != nil)
        let under = await AssistantTools.run("update_presentation", ["presentation": song.id.uuidString, "groups": [["name": "Verse", "slides": ["changed under it", "two"]]]]) { _ in true }
        check("app.draftKept", under.isError && store.heldSlides != nil && store.presentation(song.id)?.groups[0].slides[0].plainText == first.plainText)
        let drafts = await app(["action": "drafts"])
        let refusedDrafts = await app(["action": "discard_drafts"], allow: false)
        check("app.drafts", drafts.out.text.contains(song.id.uuidString) && refusedDrafts.asked && refusedDrafts.out.isError && store.heldSlides != nil)
        let refusedToggle = await app(["action": "preferences", "set": ["all_editing_tools": !ui.allEditingTools]])
        check("app.draftGuard", refusedToggle.out.isError && store.heldSlides != nil)
        let savedDrafts = await app(["action": "save"])
        check("app.draftSave", !savedDrafts.out.isError && store.heldSlides == nil)
        let missingChange = await app(["action": "revert_change", "id": UUID().uuidString])
        check("app.unknownChange", missingChange.out.isError && !missingChange.asked)
        let badFolder = await app(["action": "media_files", "folder": "/"])
        check("app.unlinkedFolder", badFolder.out.isError)
        let badRegion = AssistantTools.setScreen(["name": "Invalid region", "shape": ["region": ["x": 0, "y": 0, "w": -1, "h": 100]]])
        check("app.region.validation", badRegion.isError && !store.show.screens.contains { $0.name == "Invalid region" })

        // Backups, where the library can be written to.
        if !Store.readOnly {
            let backedUp = await app(["action": "back_up", "note": "self-test"])
            let listed = await app(["action": "list_backups"])
            check("app.backup", !backedUp.out.isError && !listed.out.isError && listed.out.text.contains("self-test"))
            let newest = Backups.shared.entries.first(where: { $0.note == "self-test" })?.id ?? ""
            let refused = await app(["action": "restore_backup", "backup": newest], allow: false)
            check("app.restore.asks", !newest.isEmpty && refused.asked && refused.out.isError && store.presentation(song.id) != nil)
            let noSuch = await app(["action": "restore_backup", "backup": "no such backup"])
            check("app.restore.unknown", noSuch.out.isError && !noSuch.asked)
        }

        // Export: a file outside the usual places needs a yes, and nothing is written over.
        let folder = fm.temporaryDirectory.appendingPathComponent("app-tool-\(UUID().uuidString)")
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }
        let target = folder.appendingPathComponent("Sunday")
        let written = target.appendingPathExtension(LibraryBundle.fileExtension)
        let kept = await app(["action": "export", "presentations": [song.name], "path": target.path], allow: false)
        check("app.export.asks", kept.asked && kept.out.isError && !fm.fileExists(atPath: written.path))
        let exported = await app(["action": "export", "presentations": [song.name], "playlists": [pl.name], "path": target.path])
        check("app.export", !exported.out.isError && fm.fileExists(atPath: written.path))
        let twice = await app(["action": "export", "presentations": [song.name], "path": target.path])
        check("app.export.notOver", twice.out.isError && !twice.asked)
        let empty = await app(["action": "export", "path": target.path])
        check("app.export.nothing", empty.out.isError)

        // Duplicating.
        let count = store.presentations.count
        let copied = await app(["action": "duplicate", "kind": "presentation", "presentation": song.name])
        check("app.duplicate.presentation", !copied.out.isError && store.presentations.count == count + 1
              && store.presentations.contains { $0.name == "App Tool Song 2" })
        let slideCopied = await app(["action": "duplicate", "kind": "slide", "presentation": song.name, "slide": 2])
        check("app.duplicate.slide", !slideCopied.out.isError && store.presentation(song.id)?.ordered().map(\.slide.plainText) == ["one", "two", "two"])
        let itemCopied = await app(["action": "duplicate", "kind": "playlist_item", "playlist": pl.name, "item": 1])
        check("app.duplicate.item", !itemCopied.out.isError && store.playlist(pl.id)?.items.prefix(2).map(\.kind) == [.header("Start"), .header("Start")])
        let lists = store.show.playlists.count
        let listCopied = await app(["action": "duplicate", "kind": "playlist", "playlist": pl.name])
        check("app.duplicate.playlist", !listCopied.out.isError && store.show.playlists.count == lists + 1)
        let pastEnd = await app(["action": "duplicate", "kind": "slide", "presentation": song.name, "slide": 40])
        check("app.duplicate.pastTheEnd", pastEnd.out.isError)

        // Selecting.
        let picked = await app(["action": "select", "presentation": song.name, "slide": 2])
        check("app.select.slide", !picked.out.isError && ui.presentationID == song.id
              && ui.selectedSlideID == store.presentation(song.id)?.ordered()[1].slide.id)
        let itemPicked = await app(["action": "select", "playlist": pl.name, "item": 3])
        check("app.select.item", !itemPicked.out.isError && ui.playlistID == pl.id && ui.itemIndex == 2 && ui.presentationID == song.id)
        let neither = await app(["action": "select"])
        check("app.select.nothing", neither.out.isError)

        // Test patterns.
        if let screen = store.show.screens.first {
            let on = await app(["action": "test_pattern", "screen": screen.name, "pattern": "grid"])
            check("app.pattern.on", !on.out.isError && TestPatterns.shared.active[screen.id] == .grid)
            let all = await app(["action": "test_pattern", "pattern": "bars"])
            check("app.pattern.all", !all.out.isError && store.show.screens.allSatisfy { TestPatterns.shared.active[$0.id] == .bars })
            let off = await app(["action": "test_pattern", "pattern": "off"])
            check("app.pattern.off", !off.out.isError && TestPatterns.shared.active.isEmpty)
        }
        let odd = await app(["action": "test_pattern", "pattern": "plaid"])
        check("app.pattern.unknown", odd.out.isError)

        // This Mac's preferences: read, changed, and nothing changed when one of them is wrong.
        let keepMode = UserDefaults.standard.string(forKey: SlideDeckImport.modeKey)
        let keepPanel = ui.playlistBinOpen
        SlideDeckImport.mode = .pictures
        let read = await app(["action": "preferences"])
        check("app.preferences.read", !read.out.isError && read.out.text.contains("\"slides_import_as\":\"pictures\"")
              && !read.out.text.contains(Connector.actsWithoutAskingKey))
        let changed = await app(["action": "preferences", "set": ["slides_import_as": "text", "show_playlists": !keepPanel] as [String: Any]])
        check("app.preferences.set", !changed.out.isError && SlideDeckImport.mode == .text && ui.playlistBinOpen == !keepPanel)
        let mixed = await app(["action": "preferences", "set": ["slides_import_as": "pictures", "connectorActsWithoutAsking": true] as [String: Any]])
        check("app.preferences.allOrNothing", mixed.out.isError && SlideDeckImport.mode == .text && !Connector.actsWithoutAsking)
        ui.playlistBinOpen = keepPanel
        if let keepMode { UserDefaults.standard.set(keepMode, forKey: SlideDeckImport.modeKey) } else { UserDefaults.standard.removeObject(forKey: SlideDeckImport.modeKey) }

        // Deleting a presentation asks, by either tool.
        var asked = false
        let viaObject = await AssistantTools.run("delete_object", ["kind": "presentation", "id": song.name]) { _ in asked = true; return false }
        check("app.deleteByObject.asks", asked && viaObject.isError && store.presentation(song.id) != nil)
        var screenAsked = false
        let spare = ScreenConfig(name: "Delete Asks Test")
        store.editShow { $0.screens.append(spare) }
        let spared = await AssistantTools.run("delete_object", ["kind": "screen", "id": spare.name]) { _ in screenAsked = true; return false }
        check("app.deleteScreen.asks", screenAsked && spared.isError && store.show.screens.contains { $0.id == spare.id })
        store.editShow { $0.screens.removeAll { $0.id == spare.id } }
        let misspelt = await AssistantTools.run("create_presentation", ["name": "Odd Order Test", "kind": "song", "groups": [["name": "Verse 1", "slides": ["one"]]], "arrangement": ["Verse 1", "Chorus"]]) { _ in true }
        check("tools.unknownGroupRefused", misspelt.isError && misspelt.text.contains("Chorus") && !store.presentations.contains { $0.name == "Odd Order Test" })
        let lost = await AssistantTools.run("open", ["playlist": "No Such Service"]) { _ in true }
        check("tools.openUnknown", lost.isError)
        check("tools.today", AssistantTools.showSummary()["today"] as? String == AssistantTools.dayName(Date())
              && AssistantTools.day(AssistantTools.dayName(Date())) == Calendar.current.startOfDay(for: Date()))
        do {
        var own = MediaRef(path: "/none/keep.mp4", kind: .video); own.adjust = MediaAdjust(); own.adjust?.end = .hold
        var item = PlaylistItem(kind: .media(own)); item.label = "Welcome video"
        let kept = AssistantTools.keepIDs([PlaylistItem(kind: .header("New")), PlaylistItem(kind: .media(MediaRef(path: own.path, kind: .video)))], from: [item])
        check("tools.reorderKeepsItem", kept.last == item)
        }

        store.editShow { $0.playlists = keepPlaylists }
        (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex, ui.sidebar) = keepUI
        TestPatterns.shared.clear()
    }

    // Lines per slide for imported songs: kept in UserDefaults on this Mac, used by plain text, ChordPro
    // and Planning Center imports, and read as the starting choice in the paste-lyrics sheet.
    private static func importLinesPerSlide(_ check: (String, Bool) -> Void) async {
        let defaults = UserDefaults.standard
        let key = LyricParser.importLinesPerSlideKey
        let keep = defaults.object(forKey: key)
        defer {
            if let keep { defaults.set(keep, forKey: key) } else { defaults.removeObject(forKey: key) }
        }

        // Public-domain hymn stanza.
        let plain = """
        [Verse 1]
        Praise God from whom all blessings flow
        Praise Him all creatures here below
        Praise Him above ye heavenly host
        Praise Father, Son and Holy Ghost
        """
        let chordPro = """
        {title: Doxology}
        {start_of_verse}
        [G]Praise God from [D]whom all blessings flow
        [Em]Praise Him all [C]creatures here below
        [G]Praise Him a[D]bove ye heavenly host
        [C]Praise Father, [D]Son and Holy [G]Ghost
        {end_of_verse}
        """
        func lineCounts(_ p: Presentation?) -> [Int] {
            p?.groups.first?.slides.map { $0.plainText.components(separatedBy: "\n").count } ?? []
        }

        defaults.removeObject(forKey: key)
        check("importLines.defaultAsWritten", LyricParser.importLinesPerSlide == 0 && LyricPasteSheet.defaultLines == 0)
        check("importLines.plain.asWritten", lineCounts(TextImport.plain(plain, title: "Doxology")) == [4])
        check("importLines.chordPro.asWritten", lineCounts(TextImport.chordPro(chordPro, fallbackTitle: "Doxology")) == [4])
        let pcoWritten = PlanningCenter.songPresentation(name: "Import Lines Test Written", song: [:], arrangement: ["lyrics": plain], key: nil).0
        check("importLines.pco.asWritten", lineCounts(pcoWritten) == [4])
        // The same song from another plan keeps its order's id, so the service that has it already still finds it.
        let plan: [String: Any] = ["name": "Default", "lyrics": "Verse 1\nla la one\n\nChorus\nla la two", "sequence": ["Verse 1", "Chorus", "Verse 1"]]
        let firstPlan = PlanningCenter.songPresentation(name: "Import Order Test", song: [:], arrangement: plan, key: nil).0
        if let firstPlan { Store.shared.update(firstPlan) }
        let secondPlan = PlanningCenter.songPresentation(name: "Import Order Test", song: [:], arrangement: plan, key: nil).0
        check("planningCenter.arrangementKept", firstPlan?.arrangementID != nil && firstPlan?.arrangementID == secondPlan?.arrangementID)
        if let firstPlan { Store.shared.delete(firstPlan.id) }

        LyricParser.importLinesPerSlide = 2
        check("importLines.saved", LyricParser.importLinesPerSlide == 2 && defaults.integer(forKey: key) == 2 && LyricPasteSheet.defaultLines == 2)
        check("importLines.plain.two", lineCounts(TextImport.plain(plain, title: "Doxology")) == [2, 2])
        check("importLines.chordPro.two", lineCounts(TextImport.chordPro(chordPro, fallbackTitle: "Doxology")) == [2, 2])
        let pcoTwo = PlanningCenter.songPresentation(name: "Import Lines Test Two", song: [:], arrangement: ["lyrics": plain], key: nil).0
        check("importLines.pco.two", lineCounts(pcoTwo) == [2, 2])

        LyricParser.importLinesPerSlide = 3
        check("importLines.plain.three", lineCounts(TextImport.plain(plain, title: "Doxology")) == [3, 1])

        defaults.set(9, forKey: key)
        let tooHigh = LyricParser.importLinesPerSlide
        defaults.set(-2, forKey: key)
        let tooLow = LyricParser.importLinesPerSlide
        check("importLines.outOfRangeFallsBack", tooHigh == 0 && tooLow == 0)

        // The connector reads and sets it with the app tool's preferences, and a number out of range is refused.
        defaults.removeObject(forKey: key)
        let read = await AssistantTools.run("app", ["action": "preferences"]) { _ in true }
        check("importLines.app.read", !read.isError && read.text.contains("\"import_lines_per_slide\":0"))
        let put = await AssistantTools.run("app", ["action": "preferences", "set": ["import_lines_per_slide": 4]] as [String: Any]) { _ in true }
        check("importLines.app.set", !put.isError && LyricParser.importLinesPerSlide == 4)
        let refused = await AssistantTools.run("app", ["action": "preferences", "set": ["import_lines_per_slide": 9]] as [String: Any]) { _ in true }
        check("importLines.app.refused", refused.isError && LyricParser.importLinesPerSlide == 4)
    }

    // The app tool's later actions: where the sound goes, windows and sheets, media folders and the stream's
    // quality. And two things the connector now does as the app's own buttons do: a delete takes the thing out
    // of its groups, and a presentation made an announcement loops.
    private static func appToolMore(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, ui = UIState.shared, fm = FileManager.default
        func app(_ input: [String: Any]) async -> AssistantTools.Outcome {
            await AssistantTools.run("app", input) { _ in true }
        }
        check("more.undoSteps", AppTools.leavesLibrary("app", ["action": "open_window"]) && AppTools.leavesLibrary("app", ["action": "audio_devices"])
              && !AppTools.leavesLibrary("app", ["action": "set_audio_output"]))

        // Sound.
        let keepDevice = store.show.control.audioOutputDevice, keepName = store.show.control.audioOutputName
        let devices = await app(["action": "audio_devices"])
        check("more.audio.list", !devices.isError && devices.text.contains("\"outputs\"") && devices.text.contains("\"inputs\""))
        store.editShow { $0.control.audioOutputDevice = "gone-device"; $0.control.audioOutputName = "Gone Device" }
        let missing = await app(["action": "audio_devices"])
        check("more.audio.missing", !missing.isError && missing.text.contains("Gone Device isn't connected"))
        let toDefault = await app(["action": "set_audio_output", "device": "default"])
        check("more.audio.default", !toDefault.isError && store.show.control.audioOutputDevice.isEmpty && store.show.control.audioOutputName.isEmpty)
        let noDevice = await app(["action": "set_audio_output", "device": "No Such Output"])
        check("more.audio.unknown", noDevice.isError && store.show.control.audioOutputName.isEmpty)
        store.editShow { $0.control.audioOutputDevice = keepDevice; $0.control.audioOutputName = keepName }

        // Windows, sheets and browsers.
        let keepMode = ui.mode, keepTools = ui.allEditingTools, keepSimple = ui.simpleMediaOpen
        ui.mode = .program
        ui.allEditingTools = false
        let drawer = await app(["action": "open_window", "window": "media_browser"])
        check("app.media.drawerOpen", !drawer.isError && ui.browserVisible)
        let closedDrawer = await app(["action": "close_window", "window": "media_browser"])
        check("app.media.drawerClose", !closedDrawer.isError && !ui.browserVisible)
        ui.mode = keepMode
        ui.allEditingTools = keepTools
        ui.simpleMediaOpen = keepSimple
        let keepOff = ui.browserOff, keepBottom = ui.bottom
        let browser = await app(["action": "open_window", "window": "audio_browser"])
        check("more.window.browser", !browser.isError && ui.bottom == .audio && !ui.browserOff)
        let shut = await app(["action": "close_window", "window": "audio_browser"])
        check("more.window.browserClosed", !shut.isError && ui.browserOff)
        ui.bottom = keepBottom
        ui.browserOff = keepOff
        if ui.allows(.editLibrary) {
            let opened = await app(["action": "open_window", "window": "bible"])
            let closed = await app(["action": "close_window", "window": "bible"])
            check("more.window.sheet", !opened.isError && !closed.isError && closed.text == "Closed." && !ui.showBible)
        }
        let main = await app(["action": "close_window", "window": "main"])
        let odd = await app(["action": "open_window", "window": "cupboard"])
        let page = await app(["action": "open_window", "window": "settings", "page": "nowhere"])
        let part = await app(["action": "open_window", "window": "design", "page": "nowhere"])
        check("more.window.refusals", main.isError && odd.isError && page.isError && part.isError)

        // Media folders.
        let keepFolders = store.show.mediaFolders
        let folder = fm.temporaryDirectory.appendingPathComponent("media-test-\(UUID().uuidString)")
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        store.editShow { $0.mediaFolders = [MediaFolder(path: folder.path, name: "Test Media")] }
        let image = folder.appendingPathComponent("image.jpg")
        try? Data([1]).write(to: image)
        let missingPath = folder.appendingPathComponent("missing.jpg").path
        let keepMedia = store.show.media
        store.editShow { $0.media.append(MediaRef(path: missingPath, kind: .image)) }
        let files = await app(["action": "media_files", "folder": folder.path])
        let health = await app(["action": "media_health"])
        let relinked = await app(["action": "relink_media", "path": missingPath, "replacement": image.path])
        check("app.media.list", !files.isError && files.text.contains("image.jpg") && health.text.contains("missing.jpg"))
        check("app.media.relink", !relinked.isError && store.show.media.last?.path == image.path)
        store.editShow { $0.media = keepMedia }
        let escape = folder.appendingPathComponent("outside")
        try? fm.createSymbolicLink(at: escape, withDestinationURL: folder.deletingLastPathComponent())
        let escaped = await app(["action": "media_files", "folder": escape.path])
        check("app.media.symlink", escaped.isError)
        let reloaded = await app(["action": "reload_media", "folder": "test media"])
        let everyFolder = await app(["action": "reload_media"])
        let noFolder = await app(["action": "reload_media", "folder": "Elsewhere"])
        check("more.media.reload", !reloaded.isError && !everyFolder.isError && noFolder.isError)
        store.editShow { $0.mediaFolders = keepFolders }
        try? fm.removeItem(at: folder)

        // The stream's quality.
        let b = Broadcast.shared
        let keepPreset = b.preset, keepRate = b.bitrateKbps
        b.preset = .hd1080
        let quality = await app(["action": "stream_settings", "quality": "720p30"])
        check("more.stream.quality", !quality.isError && b.preset == .hd720 && b.bitrateKbps == 3000)
        let rate = await app(["action": "stream_settings", "bitrate_kbps": 4500])
        check("more.stream.bitrate", !rate.isError && b.bitrateKbps == 4500 && b.preset == .hd720)
        let tooFast = await app(["action": "stream_settings", "quality": "1080p60", "bitrate_kbps": 90000])
        let oddQuality = await app(["action": "stream_settings", "quality": "8K"])
        check("more.stream.refused", tooFast.isError && oddQuality.isError && b.preset == .hd720 && b.bitrateKbps == 4500)
        let read = await app(["action": "stream_settings"])
        check("more.stream.read", !read.isError && read.text.contains("\"bitrate_kbps\":4500"))
        b.preset = keepPreset
        b.bitrateKbps = keepRate

        // A deleted macro leaves the groups it was in.
        let keepMacros = store.show.macros, keepGroups = store.show.macroCollections
        let macro = Macro(name: "Group Test Macro")
        store.editShow { $0.macros.append(macro); $0.macroCollections.append(ItemCollection(name: "Group Test", items: [macro.id])) }
        let gone = await AssistantTools.run("delete_object", ["kind": "macro", "id": macro.name]) { _ in true }
        check("more.delete.leavesGroups", !gone.isError && !store.show.macros.contains { $0.id == macro.id }
              && store.show.macroCollections.contains { $0.name == "Group Test" && $0.items.isEmpty })
        store.editShow { $0.macros = keepMacros; $0.macroCollections = keepGroups }

        // Where a service partly runs by itself, a presentation made an announcement loops, unless told not to.
        let keepClock = UIState.shared.clockBar
        defer { UIState.shared.clockBar = keepClock }
        UIState.shared.clockBar = true
        let notices = Presentation(name: "Loop Test Notices", kind: .other, groups: [SlideGroup(name: "Slides", color: .white, slides: [.text("one")])])
        store.update(notices)
        let made = await AssistantTools.run("update_presentation", ["presentation": notices.name, "kind": "announcement"]) { _ in true }
        check("more.announcement.loops", !made.isError && store.presentation(notices.id)?.kind == .announcement && store.presentation(notices.id)?.loops == true)
        _ = await AssistantTools.run("update_presentation", ["presentation": notices.name, "kind": "other"]) { _ in true }
        let quiet = await AssistantTools.run("update_presentation", ["presentation": notices.name, "kind": "announcement", "loop": false]) { _ in true }
        check("more.announcement.loopOff", !quiet.isError && store.presentation(notices.id)?.loops == false)
        UIState.shared.clockBar = false
        _ = await AssistantTools.run("update_presentation", ["presentation": notices.name, "kind": "other"]) { _ in true }
        let byHand = await AssistantTools.run("update_presentation", ["presentation": notices.name, "kind": "announcement"]) { _ in true }
        check("more.announcement.byHand", !byHand.isError && store.presentation(notices.id)?.kind == .announcement && store.presentation(notices.id)?.loops == false)
        store.delete(notices.id)
    }

    // The Bible window: a passage picked from lists, with the end following the start until it is set by hand;
    // a slide for each verse; and scripture added from the Service tab's + going under the item it was opened
    // on, each reading under the one before.
    private static func biblePicking(_ check: (String, Bool) -> Void) {
        let store = Store.shared, ui = UIState.shared
        let kjv = Bible.kjv
        guard let john = kjv.bookIndex("John"), let psalms = kjv.bookIndex("Psalms") else {
            check("biblePick.books", false)
            return
        }
        var pick = BiblePick()
        pick.fit(to: kjv)
        check("biblePick.start", pick.passage(in: kjv)?.reference == "Genesis 1:1")
        pick.setBook(john, in: kjv)
        pick.setChapter(3, in: kjv)
        pick.setVerse(16, in: kjv)
        check("biblePick.endFollows", pick.toChapter == 3 && pick.toVerse == 16 && pick.passage(in: kjv)?.reference == "John 3:16")
        pick.setToVerse(18, in: kjv)
        let typed = (try? kjv.passages("John 3:16-18"))?.first
        check("biblePick.range", pick.passage(in: kjv)?.verses.count == 3 && pick.passage(in: kjv)?.reference == typed?.reference)
        check("biblePick.sameAsTyped", typed != nil && pick.passage(in: kjv)?.verses == typed?.verses)
        pick.setVerse(17, in: kjv)
        check("biblePick.endKept", pick.toVerse == 18 && !pick.endFollows)
        pick.setVerse(20, in: kjv)
        check("biblePick.endNotBeforeStart", pick.toChapter == 3 && pick.toVerse == 20)
        pick.setToChapter(4, in: kjv)
        let across = pick.passage(in: kjv)
        check("biblePick.acrossChapters", pick.toVerse == 1 && pick.endVerses(in: kjv).lowerBound == 1
              && across?.verses.first?.verse == 20 && across?.verses.last?.chapter == 4 && across?.verses.last?.verse == 1)
        pick.setChapter(5, in: kjv)
        check("biblePick.newChapterResets", pick.verse == 1 && pick.toChapter == 5 && pick.toVerse == 1 && pick.endFollows)
        pick.setBook(psalms, in: kjv)
        pick.setChapter(999, in: kjv)
        pick.setVerse(999, in: kjv)
        check("biblePick.keptInside", pick.chapter == 150 && pick.verse == 6 && pick.endChapters(in: kjv) == 150...150)

        // A slide for each verse, however long; gathered only when a size is asked for.
        if let passage = typed {
            let each = kjv.slides(for: passage)
            check("bible.verseASlide", each.count == 3 && each.map { $0.label } == ["John 3:16", "John 3:17", "John 3:18"]
                  && each.first?.text == passage.verses.first?.text)
            check("bible.verseASlide.numbered", kjv.slides(for: passage, verseNumbers: true).last?.text.hasPrefix("18 ") == true)
            check("bible.gathered", kjv.slides(for: passage, maxChars: 4000).count == 1)
        }
        if let long = (try? kjv.passages("Esther 8:9"))?.first {
            check("bible.longVerse", kjv.slides(for: long).count == 1 && kjv.slides(for: long, maxChars: 220).count > 1)
        }

        // The bible tool makes a slide a verse too, and scripture from the service's + lands under its item.
        let keepUI = (ui.playlistID, ui.itemIndex)
        let made = try? BibleTools.run(["action": "slides", "reference": "Psalm 117", "translation": "KJV", "name": "Bible Pick Test"])
        let saved = store.presentations.first { $0.name == "Bible Pick Test" }
        check("bible.tool.verseASlide", made != nil && saved?.groups.first?.slides.count == 2)
        let pl = Playlist(name: "Bible Pick Service", items: [PlaylistItem(kind: .header("Start")), PlaylistItem(kind: .header("End"))])
        store.editShow { $0.playlists.append(pl) }
        if let saved {
            func holds(_ item: PlaylistItem) -> Bool {
                if case .presentation(let id) = item.kind { return id == saved.id }
                return false
            }
            ServiceItems.scriptureTarget = (pl.id, pl.items[0].id)
            let first = ServiceItems.placeScripture(saved.id)
            let second = ServiceItems.placeScripture(saved.id)
            let items = store.playlist(pl.id)?.items ?? []
            check("bible.service.placed", first == pl.name && second == pl.name && items.count == 4 && holds(items[1]) && holds(items[2])
                  && ServiceItems.scriptureTarget?.after == items[2].id && ui.playlistID == pl.id && ui.itemIndex == 2)
            ServiceItems.scriptureTarget = nil
            check("bible.service.noTarget", ServiceItems.placeScripture(saved.id) == nil && store.playlist(pl.id)?.items.count == 4)
            let slot = PlaylistItem(kind: .placeholder("Reading"))
            ServiceItems.insert([slot], into: pl.id, after: nil)
            ServiceItems.scriptureTarget = (pl.id, nil)
            ServiceItems.scriptureSlot = slot.id
            let filled = ServiceItems.placeScripture(saved.id)
            let afterFill = store.playlist(pl.id)?.items ?? []
            check("bible.service.filledSlot", filled == pl.name && afterFill.count == 5 && afterFill.last?.id == slot.id
                  && afterFill.last.map(holds) == true && ServiceItems.scriptureSlot == nil)
            store.delete(saved.id)
        }
        ServiceItems.scriptureTarget = nil
        store.editShow { $0.playlists.removeAll { $0.id == pl.id } }
        (ui.playlistID, ui.itemIndex) = keepUI
    }

    // Versions: a duplicated service item is the same presentation until it is changed through that item, when
    // it becomes one of its own under a numbered name. Changes from the original item, the library, the
    // connector, or to things that aren't the words (the key) leave it shared. Copies from before are tidied,
    // and the add panel's delete takes a presentation out of the library.
    private static func versions(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, ui = UIState.shared
        let keepUI = (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex, ui.sidebar)
        let keepPlaylists = store.show.playlists
        check("versions.numbered", Versions.numbered("Grace", among: ["Grace"]) == "Grace 2"
              && Versions.numbered("Grace", among: ["grace", "Grace 2"]) == "Grace 3"
              && Versions.numbered("Grace 2", among: ["Grace", "Grace 2"]) == "Grace 3"
              && Versions.numbered("Psalm 23", among: ["Psalm 23"]) == "Psalm 23 2")

        let song = Presentation(name: "Version Test Song", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("one"), .text("two")])])
        store.update(song)
        let first = PlaylistItem(kind: .presentation(song.id))
        let pl = Playlist(name: "Version Test Service", items: [PlaylistItem(kind: .header("Start")), first])
        store.editShow { $0.playlists.append(pl) }
        func items() -> [PlaylistItem] { store.playlist(pl.id)?.items ?? [] }
        func holds(_ item: PlaylistItem?) -> UUID? {
            if let item, case .presentation(let id) = item.kind { return id }
            return nil
        }
        func words(_ id: UUID?, _ slide: Int) -> String? {
            guard let id, let p = store.presentation(id), p.groups.first?.slides.indices.contains(slide) == true else { return nil }
            return p.groups[0].slides[slide].plainText
        }
        func select(_ index: Int) {
            ui.sidebar = .playlists
            ui.playlistID = pl.id
            ui.presentationID = song.id
            ui.itemIndex = index
        }
        func change(_ body: (inout Presentation) -> Void) {
            guard var p = store.presentation(song.id) else { return }
            body(&p)
            store.update(p)
        }
        let count = store.presentations.count
        let dup = ServiceItems.duplicate(first.id, in: pl.id)
        guard dup != nil, items().count == 3 else {
            check("versions.duplicate.sameOne", false)
            store.delete(song.id)
            store.editShow { $0.playlists = keepPlaylists }
            return
        }
        let flagged = items()[2].forksOnEdit == true && items()[1].forksOnEdit == nil
        check("versions.duplicate.sameOne", store.presentations.count == count && items()[2].id == dup && holds(items()[2]) == song.id && flagged)
        let reread = (try? JSONEncoder().encode(items()[2])).flatMap { try? JSONDecoder().decode(PlaylistItem.self, from: $0) }
        check("versions.duplicate.savedAsOne", reread == items()[2])

        // Through the original item the song itself changes, and the duplicate shows it.
        select(1)
        change { $0.groups[0].slides[0] = .text("one, fixed") }
        let fixedWords: String = words(song.id, 0) ?? ""
        check("versions.original.changesBoth", store.presentations.count == count && fixedWords == "one, fixed" && holds(items()[2]) == song.id)

        // Through the duplicate, the key the band plays in is not a change to the song.
        select(2)
        change { $0.playKey = "D" }
        check("versions.duplicate.keyShared", store.presentations.count == count && holds(items()[2]) == song.id && store.presentation(song.id)?.playKey == "D")

        // Before a change through the duplicate, the words box says it will be saved as a version of its own.
        let ownHint: String? = Versions.saveHint(song.id)
        let ownName2: String? = Versions.nameIfChanged(song.id)
        select(1)
        let sharedHint: String? = Versions.saveHint(song.id)
        let sharedName: String? = Versions.nameIfChanged(song.id)
        select(2)
        let saysOwn = ownName2 == "Version Test Song 2" && ownHint == "Saves as Version Test Song 2"
        check("versions.duplicate.saysSo", saysOwn && sharedName == nil && sharedHint == nil)

        // The connector's change is to the song it named, whatever the operator has selected.
        let byTool = await AssistantTools.run("update_presentation", ["presentation": song.id.uuidString, "loop": true]) { _ in true }
        check("versions.connector.shared", !byTool.isError && store.presentations.count == count && store.presentation(song.id)?.loops == true)

        // Through the duplicate, a change to the words makes it its own, numbered; the original is as it was.
        change { $0.groups[0].slides[1] = .text("two, sung softly") }
        let ownID = holds(items()[2])
        let ownName: String = store.presentation(ownID)?.name ?? ""
        let ownWords: String = words(ownID, 1) ?? "", keptWords: String = words(song.id, 1) ?? ""
        let forked = store.presentations.count == count + 1 && ownID != nil && ownID != song.id
        let settled = items()[2].forksOnEdit == nil && ui.presentationID == ownID && ui.itemIndex == 2
        check("versions.duplicate.forks", forked && settled && ownName == "Version Test Song 2" && ownWords == "two, sung softly" && keptWords == "two")
        // An editor still open on the original reads the new version for that moment; anything else reads itself.
        let other = UUID()
        check("versions.split.read", ownID != nil && Versions.current(song.id) == ownID && Versions.current(other) == other)
        if let ownID, var more = store.presentation(ownID) {
            more.groups[0].slides[0] = .text("one, softly too")
            store.update(more)
            let mine: String = words(ownID, 0) ?? "", theirs: String = words(song.id, 0) ?? ""
            check("versions.own.staysOne", store.presentations.count == count + 1 && mine == "one, softly too" && theirs == "one, fixed")
        }

        // Changed while it is on the screens, the duplicate takes the screens with it; the original's item doesn't.
        let liveDup = ServiceItems.duplicate(first.id, in: pl.id)
        select(2)
        Live.shared.trigger(Live.Cue(presentationID: song.id, index: 1, playlistID: pl.id, itemIndex: 2))
        change { $0.groups[0].slides[1] = { var s = $0; s.elements[0].text = "two, corrected"; return s }($0.groups[0].slides[1]) }
        let liveID = holds(items().first { $0.id == liveDup })
        check("versions.live.follows", liveID != song.id && Live.shared.slide?.presentationID == liveID
              && Live.shared.currentSlide?.slide.plainText == "two, corrected")
        Live.shared.perform(.clearAll, source: "test")
        store.editShow { s in if let i = s.playlists.firstIndex(where: { $0.id == pl.id }) { s.playlists[i].items.removeAll { $0.id == liveDup } } }
        if let liveID, liveID != song.id { store.delete(liveID) }

        // A duplicate renamed takes the name it was given, with no number.
        let second = ServiceItems.duplicate(first.id, in: pl.id)
        select(2)
        change { $0.name = "Version Test Song (short)" }
        let shortID = holds(items().first { $0.id == second })
        let shortName: String = store.presentation(shortID)?.name ?? "", songName: String = store.presentation(song.id)?.name ?? ""
        check("versions.duplicate.renamed", shortID != nil && shortID != song.id && shortName == "Version Test Song (short)" && songName == "Version Test Song")

        // Opened from the library, the song itself changes even with a duplicate of it in the service.
        let third = ServiceItems.duplicate(first.id, in: pl.id)
        select(2)
        ui.sidebar = .library
        let beforeLibrary = store.presentations.count
        change { $0.groups[0].slides[0] = .text("one, from the library") }
        let libraryWords: String = words(song.id, 0) ?? ""
        let thirdHolds = holds(items().first { $0.id == third })
        check("versions.library.shared", store.presentations.count == beforeLibrary && libraryWords == "one, from the library" && thirdHolds == song.id)

        // A copy from before that still matches its original is tidied away, and its item uses the original.
        if !Store.readOnly, var stale = store.presentation(song.id) {
            stale.id = UUID()
            stale.name += " copy"
            store.update(stale)
            let staleItem = PlaylistItem(kind: .presentation(stale.id))
            store.editShow { s in
                if let i = s.playlists.firstIndex(where: { $0.id == pl.id }) { s.playlists[i].items.append(staleItem) }
            }
            let hymn = Presentation(name: "Version Test Hymn", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("abide")])])
            var hymnCopy = hymn
            hymnCopy.id = UUID()
            hymnCopy.name += " copy"
            hymnCopy.groups[0].slides[0] = .text("abide with me")
            store.update(hymn)
            store.update(hymnCopy)
            let tidied = Versions.tidyCopies()
            let moved = items().first { $0.id == staleItem.id }
            let trashed = store.presentation(stale.id) == nil, changedKept = store.presentation(hymnCopy.id) != nil
            let repointed = holds(moved) == song.id && moved?.forksOnEdit == true
            check("versions.tidy", tidied >= 1 && trashed && repointed && changedKept)
            store.delete(hymn.id)
            store.delete(hymnCopy.id)
        }

        // The add panel's bin: the services a presentation is in, and its delete.
        check("picker.uses", ServiceAddPicker.uses(of: song, in: store.show.playlists) == ["Version Test Service"])
        if ui.allows(.editLibrary) {
            let doomed = Presentation(name: "Version Test Doomed", kind: .other, groups: [])
            store.update(doomed)
            let free = ServiceAddPicker.cannotDelete(doomed) == nil
            ServiceAddPicker.delete(doomed)
            check("picker.delete", free && store.presentation(doomed.id) == nil)
        }

        for id in [ownID, shortID, song.id].compactMap({ $0 }) { store.delete(id) }
        store.editShow { $0.playlists = keepPlaylists }
        (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex, ui.sidebar) = keepUI
    }

    // A folder's rule that keeps the media bin in step with it: what a reading holds, what waits until it has
    // finished arriving, what goes in the bin and what comes out of it, and what must never empty it.
    private static func folderSync(_ check: (String, Bool) -> Void) {
        let store = Store.shared, fm = FileManager.default
        let keepMedia = store.show.media, keepCollections = store.show.mediaCollections, keepFolders = store.show.mediaFolders
        let root = fm.temporaryDirectory.appendingPathComponent("sync-test-\(UUID().uuidString)")
        let inner = root.appendingPathComponent("Backgrounds")
        try? fm.createDirectory(at: inner, withIntermediateDirectories: true)
        try? fm.createDirectory(at: root.appendingPathComponent(".hidden"), withIntermediateDirectories: true)
        let longAgo = Date(timeIntervalSinceNow: -120)
        func write(_ url: URL, bytes: Int = 64, written: Date? = longAgo) {
            fm.createFile(atPath: url.path, contents: Data(count: bytes))
            if let written { try? fm.setAttributes([.modificationDate: written], ofItemAtPath: url.path) }
        }
        let still = root.appendingPathComponent("welcome.png"), loop = inner.appendingPathComponent("loop.mp4")
        let arriving = root.appendingPathComponent("arriving.mov"), hollow = root.appendingPathComponent("hollow.jpg")
        write(still)
        write(loop)
        write(arriving, written: nil)          // written this moment, as a file still being copied in is
        write(hollow, bytes: 0)
        write(root.appendingPathComponent("notes.txt"))
        write(root.appendingPathComponent(".hidden/secret.png"))
        write(root.appendingPathComponent(".unseen.png"))

        let first = FolderSync.scan(root.path)
        let seen = Set(first.files.keys)
        let wanted: Set<String> = [still.path, loop.path, arriving.path, hollow.path]
        check("sync.scan", first.exists && !first.truncated && seen == wanted)
        let stillQuiet = first.files[still.path]?.quiet == true, arrivingQuiet = first.files[arriving.path]?.quiet == true
        check("sync.scan.quiet", stillQuiet && !arrivingQuiet)
        let nowhere = FolderSync.scan(root.path + "-nowhere")
        let short = FolderSync.scan(root.path, limit: 1)
        check("sync.scan.edges", !nowhere.exists && nowhere.files.isEmpty && short.truncated && short.files.count == 1)
        let ready = Set(FolderSync.settled(first, before: nil)), readyLater = Set(FolderSync.settled(first, before: first))
        let whole: Set<String> = [still.path, loop.path], wholeLater: Set<String> = [still.path, loop.path, arriving.path]
        check("sync.settled", ready == whole && readyLater == wholeLater)

        // The rule on: the whole files go in the bin as the items the browser shows in the folder.
        let stillID = MediaLibrary.stableID(still.path)
        let folder = MediaFolder(path: root.path, name: "Sync Test", syncsToBin: true)
        let group = ItemCollection(name: "Sync Test Group", items: [stillID])
        store.editShow { s in
            s.mediaFolders = [folder]
            s.mediaCollections.append(group)
        }
        func inBin(_ url: URL) -> Bool { store.show.media.contains { $0.path == url.path } }
        let went = FolderSync.shared.take([root.path: first], before: [:])
        check("sync.adds", went.added == 2 && went.removed == 0 && inBin(still) && inBin(loop) && !inBin(arriving) && !inBin(hollow))
        let stillItem = store.show.media.first(where: { $0.path == still.path }), loopItem = store.show.media.first(where: { $0.path == loop.path })
        check("sync.sameItem", stillItem?.id == stillID && stillItem?.kind == .image && loopItem?.kind == .video)
        // The file that was arriving goes in once it has stopped growing, and a reading that changes nothing changes nothing.
        let later = FolderSync.shared.take([root.path: first], before: [root.path: first])
        let count = store.show.media.count
        let again = FolderSync.shared.take([root.path: first], before: [root.path: first])
        check("sync.settles", later.added == 1 && inBin(arriving) && again.added == 0 && again.removed == 0 && store.show.media.count == count)

        // A folder that isn't there, or reads as empty, takes nothing out of the bin.
        let away = FolderSync.shared.take([root.path: FolderSync.Found()], before: [:])
        let bare = FolderSync.shared.take([root.path: FolderSync.Found(exists: true)], before: [:])
        check("sync.keepsWhenAway", away.removed == 0 && bare.removed == 0 && store.show.media.count == count)

        // A file that leaves the folder leaves the bin and its collections; the rest of the bin stays.
        try? fm.removeItem(at: still)
        let after = FolderSync.scan(root.path)
        let left = FolderSync.shared.take([root.path: after], before: [root.path: first])
        let groupNow = store.show.mediaCollections.first(where: { $0.id == group.id })
        let othersKept = keepMedia.allSatisfy { m in store.show.media.contains { $0.id == m.id } }
        check("sync.removes", left.removed == 1 && left.added == 0 && !inBin(still) && inBin(loop) && groupNow?.items.isEmpty == true && othersKept)

        // The rule off: the folder is left alone.
        store.editShow { s in
            if !s.mediaFolders.isEmpty { s.mediaFolders[0].syncsToBin = false }
        }
        let extra = root.appendingPathComponent("extra.png")
        write(extra)
        let off = FolderSync.shared.take([root.path: FolderSync.scan(root.path)], before: [:])
        check("sync.off", off.added == 0 && off.removed == 0 && !inBin(extra))

        // The rule is part of the folder as the library and the connector write it; a folder from before has it off.
        let withRule = try? JSONDecoder().decode(MediaFolder.self, from: Data(#"{"path":"/tmp/Sunday","syncsToBin":true}"#.utf8))
        let before = try? JSONDecoder().decode(MediaFolder.self, from: Data(#"{"path":"/tmp/Sunday"}"#.utf8))
        check("sync.rule.saved", withRule?.syncsToBin == true && withRule?.name == "Sunday" && before?.syncsToBin == false)

        store.editShow { s in
            s.media = keepMedia
            s.mediaCollections = keepCollections
            s.mediaFolders = keepFolders
        }
        try? fm.removeItem(at: root)
    }

    // What is in a slide waits for Save. Until then the library, and so the screens, hold the slide as it was;
    // the editor and the slide panel show it as it stands. Changes wait across slides, and Save keeps them all;
    // leaving the presentation lets them go. Anything else (a name, a slide added) is saved as it is made, and
    // Show mode closes the editor.
    private static func slideSaving(_ check: (String, Bool) -> Void) {
        let store = Store.shared, ui = UIState.shared
        let keepUI = (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex, ui.sidebar)
        let keepEditing = ui.editing, keepMode = ui.mode
        let keepPlaylists = store.show.playlists
        ui.editing = false
        store.heldSlides = nil
        let song = Presentation(name: "Save Test Song", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("one"), .text("two")])])
        store.update(song)
        let a = song.groups[0].slides[0].id, b = song.groups[0].slides[1].id
        func words(_ p: Presentation?, _ i: Int) -> String {
            guard let slides = p?.groups.first?.slides, slides.indices.contains(i) else { return "" }
            return slides[i].plainText
        }
        func saved(_ i: Int) -> String { words(store.presentation(song.id), i) }
        func seen(_ i: Int) -> String { words(store.shown(song.id), i) }
        func put(_ text: String, in slide: inout Slide) {
            if let i = slide.elements.firstIndex(where: { $0.kind == .text }) { slide.elements[i].text = text }
        }
        func write(_ text: String, on slide: UUID) { store.editSlide(slide, in: song.id, held: true) { put(text, in: &$0) } }
        ui.playlistID = nil
        ui.presentationID = song.id
        ui.selectedSlideID = a

        // The slide panel: typing is held, and the library keeps the slide as it was.
        write("one, changed", on: a)
        check("save.held", store.holds(a, in: song.id) && saved(0) == "one" && seen(0) == "one, changed")
        write("one", on: a)
        check("save.typedBack", store.heldSlides == nil && seen(0) == "one")
        // Clicking another slide leaves it waiting, and a change there waits beside it.
        write("one, changed", on: a)
        ui.selectedSlideID = b
        let stillWaiting = store.holds(a, in: song.id) && saved(0) == "one" && seen(0) == "one, changed"
        write("two, changed too", on: b)
        let bothWait = store.holds(a, in: song.id) && store.holds(b, in: song.id) && store.heldCount(in: song.id) == 2
        check("save.clickOff.waits", stillWaiting && bothWait && saved(1) == "two" && seen(1) == "two, changed too")
        check("save.label", HeldSlides.label(1) == "Not saved" && HeldSlides.label(2) == "2 slides not saved")
        // Revert puts them all back; Save keeps them all.
        store.dropHeldSlides()
        let reverted = store.heldSlides == nil && seen(0) == "one" && seen(1) == "two"
        write("one, changed", on: a)
        write("two, changed too", on: b)
        let savedBoth = store.saveHeldSlides()
        check("save.all", reverted && savedBoth && store.heldSlides == nil && saved(0) == "one, changed" && saved(1) == "two, changed too")
        // Opening another presentation lets what waits go.
        write("one, left behind", on: a)
        let leftWaiting = store.holds(a, in: song.id)
        ui.presentationID = nil
        check("save.leaving", leftWaiting && store.heldSlides == nil && saved(0) == "one, changed")
        ui.presentationID = song.id
        // Save keeps it; with nothing held there is nothing to save.
        ui.selectedSlideID = a
        write("one, kept", on: a)
        let kept = store.saveHeldSlides()
        check("save.saved", kept && store.heldSlides == nil && saved(0) == "one, kept" && !store.saveHeldSlides())
        // A change from somewhere that isn't working on the slide is saved as before.
        store.editSlide(b, in: song.id) { put("two, at once", in: &$0) }
        check("save.elsewhere", store.heldSlides == nil && saved(1) == "two, at once")

        // The editor, on its second slide.
        ui.editing = true
        let editor = store.binding(song.id, editing: b)
        var draft = editor.wrappedValue
        put("two, changed", in: &draft.groups[0].slides[1])
        editor.wrappedValue = draft
        check("save.editor.held", store.holds(b, in: song.id) && saved(1) == "two, at once" && words(editor.wrappedValue, 1) == "two, changed")
        // The name is saved as it is changed, and the slide stays held.
        var renamed = editor.wrappedValue
        renamed.name = "Save Test Song (renamed)"
        editor.wrappedValue = renamed
        let nameNow: String = store.presentation(song.id)?.name ?? ""
        check("save.editor.other", nameNow == "Save Test Song (renamed)" && saved(1) == "two, at once" && store.holds(b, in: song.id) && seen(1) == "two, changed")
        // A change to a slide the editor isn't on is saved, and the held one still waits.
        var other = editor.wrappedValue
        put("one, from the strip", in: &other.groups[0].slides[0])
        editor.wrappedValue = other
        check("save.editor.otherSlide", saved(0) == "one, from the strip" && saved(1) == "two, at once" && store.holds(b, in: song.id))
        // A change made from the held slide (it is split in two) takes its words with it.
        var split = editor.wrappedValue
        put("two, first half", in: &split.groups[0].slides[1])
        split.groups[0].slides.append(.text("second half"))
        editor.wrappedValue = split
        let slideCount = store.presentation(song.id)?.groups.first?.slides.count ?? 0
        check("save.editor.madeFromIt", store.heldSlides == nil && slideCount == 3 && saved(1) == "two, first half" && saved(2) == "second half")
        // In the editor, moving to another slide and adding one leave what waits where it is; Save keeps it all.
        let c: UUID = store.presentation(song.id)?.groups.first?.slides.last?.id ?? UUID()
        var onSecond = editor.wrappedValue
        put("two, waiting", in: &onSecond.groups[0].slides[1])
        editor.wrappedValue = onSecond
        let third = store.binding(song.id, editing: c)
        var onThird = third.wrappedValue
        put("third, waiting", in: &onThird.groups[0].slides[2])
        third.wrappedValue = onThird
        var added = third.wrappedValue
        added.groups[0].slides.append(.text("fourth"))
        third.wrappedValue = added
        let acrossWaiting = store.holds(b, in: song.id) && store.holds(c, in: song.id) && store.heldCount(in: song.id) == 3
        let libraryAsWas = saved(1) == "two, first half" && saved(2) == "second half" && saved(3) == "fourth"
        let shownAsTyped = seen(1) == "two, waiting" && seen(2) == "third, waiting"
        store.saveHeldSlides()
        let keptAll = saved(1) == "two, waiting" && saved(2) == "third, waiting" && saved(3) == "fourth" && store.heldSlides == nil
        check("save.editor.across", acrossWaiting && libraryAsWas && shownAsTyped && keptAll)
        // Closing the editor without Save puts the slide back.
        var closing = editor.wrappedValue
        put("two, never saved", in: &closing.groups[0].slides[1])
        editor.wrappedValue = closing
        let wasHeld = store.holds(b, in: song.id)
        ui.editing = false
        check("save.editor.closed", wasHeld && store.heldSlides == nil && saved(1) == "two, waiting")
        // Show mode closes the editor and leaves nothing half changed.
        ui.mode = .program
        ui.editing = true
        var show = editor.wrappedValue
        put("two, mid service", in: &show.groups[0].slides[1])
        editor.wrappedValue = show
        ui.mode = .operate
        check("save.showMode", !ui.editing && store.heldSlides == nil && saved(1) == "two, waiting")
        ui.mode = keepMode

        // A slide added since the last Save counts as not saved: Revert, or leaving, takes it out again.
        ui.editing = true
        let countBefore: Int = store.presentation(song.id)?.groups.first?.slides.count ?? 0
        let fresh: Slide = .text("")
        var plus = editor.wrappedValue
        plus.groups[0].slides.append(fresh)
        editor.wrappedValue = plus
        let countedNew: Bool = store.heldCount(in: song.id) == 1 && store.holds(fresh.id, in: song.id)
        let onNew = store.binding(song.id, editing: fresh.id)
        var typedNew = onNew.wrappedValue
        put("typed on the new one", in: &typedNew.groups[0].slides[countBefore])
        onNew.wrappedValue = typedNew
        let stillOne: Bool = store.heldCount(in: song.id) == 1
        store.dropHeldSlides()
        let countReverted: Int = store.presentation(song.id)?.groups.first?.slides.count ?? 0
        check("save.added.reverts", countedNew && stillOne && countReverted == countBefore && store.heldSlides == nil)
        var plusLeft = editor.wrappedValue
        plusLeft.groups[0].slides.append(.text(""))
        editor.wrappedValue = plusLeft
        ui.editing = false
        let countLeft: Int = store.presentation(song.id)?.groups.first?.slides.count ?? 0
        check("save.added.leaving", countLeft == countBefore && store.heldSlides == nil)
        // Saved, it stays.
        ui.editing = true
        var plusKept = editor.wrappedValue
        plusKept.groups[0].slides.append(.text("kept"))
        editor.wrappedValue = plusKept
        let savedNew: Bool = store.saveHeldSlides()
        ui.editing = false
        let countKept: Int = store.presentation(song.id)?.groups.first?.slides.count ?? 0
        check("save.added.kept", savedNew && countKept == countBefore + 1 && store.heldSlides == nil)

        // A duplicate in a service becomes a presentation of its own when its slide is saved, not while it is typed.
        let first = PlaylistItem(kind: .presentation(song.id))
        let pl = Playlist(name: "Save Test Service", items: [first])
        store.editShow { $0.playlists.append(pl) }
        ServiceItems.duplicate(first.id, in: pl.id)
        ui.sidebar = .playlists
        ui.playlistID = pl.id
        ui.presentationID = song.id
        ui.itemIndex = 1
        ui.selectedSlideID = a
        let count = store.presentations.count
        write("one, for the second time through", on: a)
        let waiting = store.presentations.count == count && store.holds(a, in: song.id)
        store.saveHeldSlides()
        var ownID: UUID?
        if let item = store.playlist(pl.id)?.items.last, case .presentation(let id) = item.kind { ownID = id }
        let ownWords = words(store.presentation(ownID), 0)
        check("save.version", waiting && store.presentations.count == count + 1 && ownID != song.id
              && ownWords == "one, for the second time through" && saved(0) == "one, from the strip")

        store.heldSlides = nil
        if let ownID, ownID != song.id { store.delete(ownID) }
        store.delete(song.id)
        store.editShow { $0.playlists = keepPlaylists }
        (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex, ui.sidebar) = keepUI
        ui.editing = keepEditing
    }

    // A video can go on to the service's next item when it ends: the choice, its switch on a service item,
    // which item is next, and going there.
    private static func videoGoesOn(_ check: (String, Bool) -> Void) {
        let store = Store.shared, live = Live.shared, ui = UIState.shared
        let keepPlaylists = store.show.playlists
        let keepUI = (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex)
        live.perform(.clear(.slide), source: "test")
        let countdown = MediaRef(path: "/tmp/ending-test-countdown.mp4", kind: .video)
        let title = MediaRef(path: "/tmp/ending-test-title.png", kind: .image, loop: false)
        let elsewhere = MediaRef(path: "/tmp/ending-test-elsewhere.mp4", kind: .video)
        let listed = MediaAdjust.End.allCases.contains(.next) && MediaAdjust.End(rawValue: "next") == .next
        check("ending.choice", listed && countdown.endBehavior == .loop)

        var item = PlaylistItem(kind: .media(countdown))
        ServiceItems.goesOn(&item, true)
        var goes = countdown
        if case .media(let m) = item.kind { goes = m }
        var back = item
        ServiceItems.goesOn(&back, false)
        var loops = countdown
        if case .media(let m) = back.kind { loops = m }
        var header = PlaylistItem(kind: .header("Start"))
        ServiceItems.goesOn(&header, true)
        check("ending.switch", goes.endBehavior == .next && !goes.loop && loops.endBehavior == .loop && loops.loop && header.kind == .header("Start"))

        let song = Presentation(name: "Ending Test Song", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("one"), .text("two")])])
        store.update(song)
        let items = [item, PlaylistItem(kind: .header("Worship")), PlaylistItem(kind: .placeholder("Welcome")),
                     PlaylistItem(kind: .presentation(song.id)), PlaylistItem(kind: .media(title))]
        let pl = Playlist(name: "Ending Test Service", items: items)
        store.editShow { $0.playlists.append(pl) }
        ui.playlistID = pl.id
        // Past the header and the placeholder, to the song.
        let next = live.itemAfter(goes)
        check("ending.next", next?.playlist == pl.id && next?.index == 3)
        let went = live.goOn(after: goes)
        let at = live.slide
        check("ending.goes", went && at?.presentationID == song.id && at?.index == 0 && at?.playlistID == pl.id && at?.itemIndex == 3)
        // A video that isn't an item counts from the live item; the last item has nothing after it.
        let fromLive = live.itemAfter(elsewhere)
        check("ending.fromLive", fromLive?.index == 4 && live.itemAfter(title) == nil && !live.goOn(after: title))

        // A service item's pencil opens its slides in the editor as that item, and the + shows in Show mode
        // when Show mode leaves the service open to change.
        let keepEditing = ui.editing
        ui.editing = false
        let opened = ServiceItems.edit(song.id, in: pl.id, at: 3)
        check("service.pencil", opened && ui.editing && ui.presentationID == song.id && ui.playlistID == pl.id && ui.itemIndex == 3
              && !ServiceItems.edit(UUID(), in: pl.id, at: 0))
        ui.editing = keepEditing
        check("service.header.rename", HeaderBand.renamed("  Welcome  ", from: "Start") == "Welcome" && HeaderBand.renamed("   ", from: "Start") == "Start")
        check("service.plus.shows", ServiceItems.addShows(in: .program, gate: .locked) && ServiceItems.addShows(in: .operate, gate: .open)
              && !ServiceItems.addShows(in: .operate, gate: .locked) && !ServiceItems.addShows(in: .operate, gate: .hidden)
              && !ServiceItems.addShows(in: .broadcast, gate: .open))

        live.perform(.clearAll, source: "test")
        store.delete(song.id)
        store.editShow { $0.playlists = keepPlaylists }
        (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex) = keepUI
    }

    /// A service item's pencil opens its panel: swapped for another it keeps its place, a video keeps how the
    /// one before it was set to play, and a reading's verses are read back and changed.
    private static func itemPanel(_ check: (String, Bool) -> Void) {
        let store = Store.shared, live = Live.shared, ui = UIState.shared
        let keepPlaylists = store.show.playlists
        let keepUI = (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex)
        let keepEditing = ui.editing, keepSidebar = ui.sidebar
        let before = Set(store.presentations.map(\.id))
        live.perform(.clearAll, source: "test")
        ui.editing = false
        ui.sidebar = .playlists

        let first = Presentation(name: "Panel Test First", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("one\ntwo")])])
        let second = Presentation(name: "Panel Test Second", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("three")])])
        store.update(first)
        store.update(second)
        var songItem = PlaylistItem(kind: .presentation(first.id))
        songItem.label = "Opening"
        songItem.forksOnEdit = true
        songItem.arrangementID = UUID()
        let loop = MediaRef(path: "/tmp/panel-test-countdown.mp4", kind: .video)
        var mediaItem = PlaylistItem(kind: .media(loop))
        ServiceItems.goesOn(&mediaItem, true)
        let header = PlaylistItem(kind: .header("Worship"))
        let pl = Playlist(name: "Panel Test Service", items: [header, songItem, mediaItem])
        store.editShow { $0.playlists.append(pl) }
        func item(_ id: UUID) -> PlaylistItem? { store.playlist(pl.id)?.items.first(where: { $0.id == id }) }
        func index(_ id: UUID) -> Int? { store.playlist(pl.id)?.items.firstIndex(where: { $0.id == id }) }

        // The pencil: the panel opens on the item, selected as that item, and not on a header.
        let opened = ServiceItems.openPanel(songItem.id, in: pl.id)
        let onItem = ui.itemPanel == songItem.id && ui.presentationID == first.id && ui.playlistID == pl.id && ui.itemIndex == 1
        check("panel.opens", opened && onItem && !ui.editing)
        let noHeader = !ServiceItems.openPanel(header.id, in: pl.id) && !ServiceItems.hasPanel(header)
        check("panel.kinds", noHeader && ServiceItems.hasPanel(songItem) && ServiceItems.hasPanel(mediaItem) && ui.itemPanel == songItem.id)
        check("panel.firstLine", SlidesItemPanel.firstLine(first) == "one" && ItemPanel.meta(first) == "Song · 1 slide")
        // A click on a row of the swap list opens it to show its slides, three across; a click on the open one closes it.
        let rowA = UUID(), rowB = UUID()
        let opens = SlidesItemPanel.toggled(nil, rowA) == rowA && SlidesItemPanel.toggled(rowA, rowB) == rowB
        check("panel.row.opens", opens && SlidesItemPanel.toggled(rowA, rowA) == nil && SlidesItemPanel.previewColumns == 3)

        // Swapped, it keeps its place and its id, and what belonged to the old song goes.
        let swapped = ServiceItems.swap(songItem.id, in: pl.id, to: second.id)
        let now = item(songItem.id)
        let kept = now?.kind == .presentation(second.id) && index(songItem.id) == 1
        let cleared = now?.label == nil && now?.forksOnEdit == nil && now?.arrangementID == nil
        check("panel.swap", swapped && kept && cleared)
        check("panel.swap.follows", ui.presentationID == second.id && ui.itemPanel == songItem.id)
        let again = ServiceItems.swap(songItem.id, in: pl.id, to: second.id), nowhere = ServiceItems.swap(songItem.id, in: pl.id, to: UUID())
        check("panel.swap.nothing", !again && !nowhere && !ServiceItems.swap(header.id, in: pl.id, to: first.id))
        let back = ServiceItems.restore(songItem, in: pl.id)
        check("panel.swap.undo", back && item(songItem.id) == songItem && ui.presentationID == first.id && ui.itemPanel == songItem.id)

        // What is on screen is known, so the panel can ask first.
        live.perform(.triggerSlide(presentation: first.id, index: 0), source: "test")
        let showing = live.slide?.presentationID == first.id
        check("panel.live", showing && ServiceItems.isLive(songItem.id, in: pl.id) && !ServiceItems.isLive(mediaItem.id, in: pl.id))
        live.perform(.clearAll, source: "test")

        // The editor opening, or the window moving to another presentation, closes the panel.
        let edited = ServiceItems.edit(first.id, in: pl.id, at: 1)
        check("panel.closes.editor", edited && ui.editing && ui.itemPanel == nil)
        ui.editing = false
        ServiceItems.openPanel(songItem.id, in: pl.id)
        ui.presentationID = second.id
        check("panel.closes.elsewhere", ui.itemPanel == nil)

        // A video in a video's place plays as that one was set to; a picture comes as it is.
        let other = MediaRef(path: "/tmp/panel-test-other.mp4", kind: .video)
        let still = MediaRef(path: "/tmp/panel-test-title.png", kind: .image, loop: false)
        let mediaOpened = ServiceItems.openPanel(mediaItem.id, in: pl.id)
        let swappedMedia = ServiceItems.swap(mediaItem.id, in: pl.id, toMedia: other)
        var playing = loop
        if let found = item(mediaItem.id), case .media(let m) = found.kind { playing = m }
        let carried = playing.path == other.path && playing.endBehavior == .next && !playing.loop
        check("panel.media", mediaOpened && ui.itemPanel == mediaItem.id && swappedMedia && carried && index(mediaItem.id) == 2)
        let sameAgain = ServiceItems.swap(mediaItem.id, in: pl.id, toMedia: other)
        let picture = ServiceItems.carried(still, from: playing)
        check("panel.media.edges", !sameAgain && picture == still && MediaItemPanel.summary(playing).contains("next item"))
        ui.itemPanel = nil

        // A reading: its verses are read back from it, and changed.
        let kjv = Bible.kjv
        let one = (try? kjv.passages("Nahum 1:7")) ?? [], three = (try? kjv.passages("Nahum 1:7-9")) ?? []
        if let short = ScriptureItem.translation(kjv.abbreviation), let single = one.first, let range = three.first {
            let reading = kjv.presentation(one)
            store.update(reading)
            let readingItem = PlaylistItem(kind: .presentation(reading.id))
            let secondUse = PlaylistItem(kind: .presentation(reading.id))
            store.editShow { s in
                if let a = s.playlists.firstIndex(where: { $0.id == pl.id }) { s.playlists[a].items.append(readingItem) }
            }
            let source = ScriptureItem.source(of: reading)
            check("reading.source", source == ScriptureItem.Source(translation: short, reference: single.reference, verseNumbers: false))
            let numbered = ScriptureItem.source(of: kjv.presentation(three, verseNumbers: true))
            check("reading.source.range", numbered?.reference == range.reference && numbered?.verseNumbers == true && ScriptureItem.source(of: first) == nil)
            let lists = ScriptureItem.pick(for: range)
            let sameVerses = lists.passage(in: kjv)?.verses == range.verses
            check("reading.pick", sameVerses && !lists.endFollows && ScriptureItem.pick(for: single).endFollows)

            // The only item that uses it: made again where it is.
            let inPlace = ScriptureItem.update(readingItem.id, in: pl.id, to: three, bible: kjv, verseNumbers: false)
            let remade = store.presentation(reading.id)
            let threeSlides = remade?.groups.first?.slides.count == 3 && ScriptureItem.source(of: remade ?? reading)?.reference == range.reference
            check("reading.update.inPlace", inPlace == reading.id && threeSlides && item(readingItem.id)?.kind == .presentation(reading.id))

            // Used twice: the item gets a reading of its own, and the other keeps its verses.
            store.editShow { s in
                if let a = s.playlists.firstIndex(where: { $0.id == pl.id }) { s.playlists[a].items.append(secondUse) }
            }
            let own = ScriptureItem.update(readingItem.id, in: pl.id, to: one, bible: kjv, verseNumbers: false)
            let ownReading = store.presentation(own)
            let apart = own != nil && own != reading.id && item(readingItem.id)?.kind == ownReading.map { PlaylistItemKind.presentation($0.id) }
            let untouched = store.presentation(reading.id)?.groups.first?.slides.count == 3
            check("reading.update.own", apart && untouched && ownReading.flatMap { ScriptureItem.source(of: $0) }?.reference == single.reference)
            // The library already has those verses: the other item shows the same reading, and no second one is made.
            let count = store.presentations.count
            let reused = ScriptureItem.update(secondUse.id, in: pl.id, to: one, bible: kjv, verseNumbers: false)
            check("reading.update.reuse", reused == own && store.presentations.count == count)

            var reworded = ownReading ?? reading
            if !reworded.groups.isEmpty, !reworded.groups[0].slides.isEmpty { reworded.groups[0].slides[0] = .text("In the beginning") }
            let plain = ownReading.map { !ScriptureItem.changedByHand($0) } ?? false
            check("reading.byHand", plain && ScriptureItem.changedByHand(reworded) && ScriptureItem.uses(of: reading.id) == 0)
        } else {
            check("reading.setup", false)
        }

        live.perform(.clearAll, source: "test")
        ui.itemPanel = nil
        store.editShow { $0.playlists = keepPlaylists }
        for p in store.presentations where !before.contains(p.id) { store.delete(p.id) }
        ui.sidebar = keepSidebar
        (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex) = keepUI
        ui.editing = keepEditing
    }

    /// The list of cameras is kept between reads: a view that redraws reads it for nothing, and it is asked
    /// for again off the caller's thread when it is old or a device came or went.
    private static func keptLists(_ check: (String, Bool) -> Void) {
        var calls = 0
        var queued: [() -> Void] = []
        let list = KeptList<Int>(every: 5, later: { work in queued.append(work) }) {
            calls += 1
            return [calls]
        }
        let start = Date(timeIntervalSinceNow: -60)
        // The first read asks; the reads after it don't.
        let first = list.get(now: start)
        var same = true
        for i in 1...200 { same = same && list.get(now: start.addingTimeInterval(Double(i) / 100)) == [1] }
        check("kept.asksOnce", first == [1] && same && calls == 1 && queued.isEmpty)
        // Old, it is still returned at once, and asked for again elsewhere, once.
        let stale = list.get(now: start.addingTimeInterval(6)), staleAgain = list.get(now: start.addingTimeInterval(7))
        check("kept.refreshesLater", stale == [1] && staleAgain == [1] && calls == 1 && queued.count == 1)
        if !queued.isEmpty { queued.removeFirst()() }
        let fresh = list.get()
        check("kept.refreshed", fresh == [2] && calls == 2 && list.asks == 2 && queued.isEmpty)
        // Marked out of date: the same again.
        list.expire()
        let afterExpire = list.get()
        check("kept.expires", afterExpire == [2] && queued.count == 1 && calls == 2)
        if !queued.isEmpty { queued.removeFirst()() }
        // A camera plugged in: asked for again at once, elsewhere, without a read; one that arrives while
        // that is under way leaves the answer out of date, so the next read asks once more.
        list.refresh()
        list.refresh()
        let waiting = queued.count == 1 && calls == 3
        if !queued.isEmpty { queued.removeFirst()() }
        let afterRefresh = list.get()
        check("kept.refreshNow", waiting && afterRefresh == [4] && calls == 4 && queued.count == 1)
        // The camera list itself answers, and answers the same when read again straight away.
        let cameras = CameraFeed.devices().map(\.uniqueID)
        check("kept.cameras", CameraFeed.devices().map(\.uniqueID) == cameras)
    }

    /// Song credits: what a song's credit says, which slides carry it, what each screen shows, and that it is
    /// off in a library that never set it.
    private static func songCredits(_ check: (String, Bool) -> Void) {
        let store = Store.shared, live = Live.shared
        // What the credit says.
        var song = Presentation(name: "Credit Song", kind: .song, groups: [
            SlideGroup(name: "Intro", color: .white, slides: [.text("")]),
            SlideGroup(name: "Verse", color: .white, slides: [.text("la la"), .text("la la la")]),
            SlideGroup(name: "Ending", color: .white, slides: [.text("amen"), .text("")])])
        song.ccli = CCLIInfo(songNumber: "CCLI #1234567", author: "Ann Writer", publisher: "© 2020 Some Music", copyrightYear: "2020")
        check("credits.lines", song.creditLines(license: "CCLI License #99") ==
              ["“Credit Song” by Ann Writer", "© 2020 Some Music  ·  CCLI Song #1234567  ·  CCLI License #99"])
        check("credits.noLicense", song.creditLines(license: "")?.last == "© 2020 Some Music  ·  CCLI Song #1234567")
        var hymn = song; hymn.ccli = CCLIInfo(songNumber: "22025", author: "John Newton", publisher: "Public Domain", copyrightYear: "1779")
        check("credits.publicDomain", hymn.creditLines(license: "CCLI License #99") == ["“Credit Song” by John Newton", "Public Domain"])
        var bare = song; bare.ccli = CCLIInfo()
        var talk = song; talk.kind = .message
        check("credits.nothingToCredit", bare.creditLines(license: "CCLI License #99") == nil && talk.creditLines(license: "x") == nil)

        // Which slides carry it: blank slides never do, and don't use up first or last.
        func carried(_ shows: SongCredits.Shows) -> [Int] { (0..<5).filter { song.carriesCredit(at: $0, shows) } }
        check("credits.slides", carried(.off) == [] && carried(.first) == [1] && carried(.firstAndLast) == [1, 3] && carried(.every) == [1, 2, 3])

        // A library that never set them has credits off, and a screen's look takes the church license.
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let old = try? dec.decode(ShowConfig.self, from: Data(#"{"looks": [{"name": "L", "screens": {}}]}"#.utf8))
        let oddShows = try? dec.decode(SongCredits.self, from: Data(#"{"shows": "sometimes", "license": "42"}"#.utf8))
        let oldLook = try? dec.decode(ScreenLook.self, from: Data(#"{"layers": ["slide"]}"#.utf8))
        check("credits.offUntilSet", old?.credits.shows == .off && oddShows?.shows == .off && oddShows?.license == "42" && oldLook?.credits == .license)
        var kept = ShowConfig(); kept.credits = SongCredits(shows: .firstAndLast, license: "7", streamingLicense: "8", position: .topRight, size: 30)
        let back = (try? JSONEncoder().encode(kept)).flatMap { try? dec.decode(ShowConfig.self, from: $0) }
        check("credits.saved", back?.credits == kept.credits)

        // On a screen, with the live slide.
        guard let screen = store.show.screens.first(where: { $0.role == .audience }),
              let li = store.show.looks.firstIndex(where: { $0.id == store.currentLook.id }) else { check("credits.setup", false); return }
        let beforeLook = store.show.looks[li], beforeCredits = store.show.credits
        store.update(song)
        func shown() -> CreditLine? { OverlaySnapshot.take(screenID: screen.id).slide?.credit }
        func set(_ sl: ScreenLook) { store.editShow { $0.looks[li].screens[screen.id] = sl } }
        set(ScreenLook(layers: [.media, .slide]))
        store.editShow { $0.credits = SongCredits(shows: .first, license: "99", streamingLicense: "55") }
        live.perform(.triggerSlide(presentation: song.id, index: 1), source: "test")
        let first = shown()
        check("credits.live.first", first?.lines.last?.hasSuffix("CCLI License #99") == true && first?.position == .bottomLeft)
        live.perform(.triggerSlide(presentation: song.id, index: 2), source: "test")
        check("credits.live.onlyFirst", shown() == nil)
        store.editShow { $0.credits.shows = .every }
        check("credits.live.every", shown() != nil)
        set(ScreenLook(layers: [.media, .slide], credits: .streaming))
        check("credits.live.streaming", shown()?.lines.last?.hasSuffix("CCLI Streaming License #55") == true)
        set(ScreenLook(layers: [.media, .slide], credits: .off))
        check("credits.live.screenOff", shown() == nil)
        // The words low over a camera: a bottom credit goes to the top, in white.
        let lt = LowerThird(name: "Credit LT")
        store.editShow { $0.lowerThirds.append(lt) }
        set(ScreenLook(layers: [.slide], lowerThirdID: lt.id))
        let keyed = shown()
        check("credits.live.lowerThird", keyed?.position == .topLeft && keyed?.color == .white)
        store.editShow { $0.credits.shows = .off }
        check("credits.live.off", shown() == nil)

        // Drawn: ink in the corner it is set to, none elsewhere.
        func ink(_ c: CreditLine) -> (top: Int, bottom: Int) {
            let r = ImageRenderer(content: CreditView(credit: c).frame(width: 1920, height: 1080)); r.scale = 0.25
            guard let cg = r.cgImage, let data = cg.dataProvider?.data, let p = CFDataGetBytePtr(data) else { return (-1, -1) }
            var top = 0, bottom = 0
            let alphaFirst = [CGImageAlphaInfo.premultipliedFirst, .first, .noneSkipFirst].contains(cg.alphaInfo)
            for y in 0..<cg.height { for x in 0..<cg.width where p[y * cg.bytesPerRow + x * 4 + (alphaFirst ? 0 : 3)] > 40 {
                if y < cg.height / 2 { top += 1 } else { bottom += 1 }
            } }
            return (top, bottom)
        }
        if let first {
            var up = first; up.position = .topRight
            let low = ink(first), high = ink(up)
            check("credits.drawn", low.bottom > 50 && low.top == 0 && high.top > 50 && high.bottom == 0)
        } else { check("credits.drawn", false) }

        live.perform(.clear(.slide), source: "test")
        store.editShow { $0.looks[li] = beforeLook; $0.credits = beforeCredits; $0.lowerThirds.removeAll { $0.id == lt.id } }
        store.delete(song.id)
    }

    /// What the app says matches what happened: a picture's panel has no video words, a row is marked for the
    /// item being worked on, and the Changes list names the change that was made.
    private static func plainWords(_ check: (String, Bool) -> Void) {
        let ui = UIState.shared
        // A picture's panel doesn't talk about playing, sound or endings; a video's does.
        let pictureWords: String = MediaItemPanel.editTitle(.image)
        let videoWords: String = MediaItemPanel.editTitle(.video)
        check("panel.picture.words", !pictureWords.contains("plays") && videoWords.contains("plays"))
        // What shows when the pointer rests on something is its name: a few words, not a sentence.
        let modeNames: [String] = UIState.Mode.allCases.map(\.help)
        let tabNames: [String] = UIState.EditTab.allCases.map(\.rawValue)
        let short: Bool = (modeNames + tabNames + [pictureWords, videoWords]).allSatisfy(HoverName.fits)
        let long: String = "Next slide (space). From the end of an item, the next song, message or reading."
        check("hover.names.short", short && HoverName.fits("Next slide (Space)") && !HoverName.fits(long) && !HoverName.fits(""))
        // The note after a swap says the one that left is still in the bin, when it is.
        let inBin = MediaRef(path: "/tmp/plain-words-in-bin.png", kind: .image)
        let fromDisk = MediaRef(path: "/tmp/plain-words-from-disk.png", kind: .image)
        let keptNote: String = MediaItemPanel.swapNote(new: "New", old: inBin, bin: [inBin])
        let goneNote: String = MediaItemPanel.swapNote(new: "New", old: fromDisk, bin: [inBin])
        check("panel.media.note", keptNote.contains("still in the media bin") && goneNote == "New is in its place.")
        // A picture's row has a picture's icon.
        check("row.icon", Sidebar.icon(.image) == "photo" && Sidebar.icon(.video) == "film" && Sidebar.icon(.audio) == "speaker.wave.2")

        // With a panel open on another item, the row the window was on is no longer the marked one.
        let keepUI = (ui.playlistID, ui.itemIndex, ui.itemPanel)
        let list = UUID(), song = UUID(), picture = UUID()
        ui.playlistID = list
        ui.itemIndex = 0
        ui.itemPanel = nil
        let alone = Sidebar.rowSelected(song, at: 0, in: list, ui)
        ui.itemPanel = picture
        let elsewhere = Sidebar.rowSelected(song, at: 0, in: list, ui)
        ui.itemPanel = song
        let own = Sidebar.rowSelected(song, at: 0, in: list, ui)
        let otherRow = Sidebar.rowSelected(song, at: 1, in: list, ui) || Sidebar.rowSelected(song, at: 0, in: UUID(), ui)
        check("row.selected", alone && !elsewhere && own && !otherRow)
        // The list's own selection follows the open panel too, so a picture's row is the highlighted one.
        let title = MediaRef(path: "/tmp/plain-words-title.png", kind: .image)
        let songRow = PlaylistItem(kind: .presentation(UUID()))
        let titleRow = PlaylistItem(kind: .media(title))
        let closing = PlaylistItem(kind: .media(MediaRef(path: "/tmp/plain-words-closing.png", kind: .image)))
        let service = Playlist(name: "Plain Words Order", items: [songRow, titleRow, closing])
        ui.playlistID = service.id
        ui.itemIndex = 0
        ui.itemPanel = nil
        let onSong = Sidebar.selectedItem(in: service, ui) == songRow.id
        ui.itemPanel = titleRow.id
        let onPicture = Sidebar.selectedItem(in: service, ui) == titleRow.id
        ui.itemPanel = UUID()
        let strayPanel = Sidebar.selectedItem(in: service, ui) == songRow.id
        ui.itemPanel = nil
        check("row.selection.panel", onSong && onPicture && strayPanel && Sidebar.selectedItem(in: Playlist(name: "Other"), ui) == nil)

        // A picture on the screens marks its own item as on air, and no other.
        let live = Live.shared
        live.perform(.clearAll, source: "test")
        let quietBefore = live.mediaItemIndex(in: service) == nil && !live.itemOnAir(1, in: service)
        live.perform(.playMedia(title), source: "test")
        let marked = live.mediaItemIndex(in: service) == 1 && live.itemOnAir(1, in: service)
        let others = live.itemOnAir(0, in: service) || live.itemOnAir(2, in: service)
        live.perform(.clearAll, source: "test")
        check("row.media.onAir", quietBefore && marked && !others && live.mediaItemIndex(in: service) == nil)

        ui.itemPanel = nil
        ui.playlistID = keepUI.0
        ui.itemIndex = keepUI.1
        ui.itemPanel = keepUI.2

        // A small window drops the top bar's name first, then its clock, then the words beside icons.
        let fits: [[Bool]] = Toolbar.Fit.allCases.map { [$0.name, $0.clock, $0.words] }
        let tighter: Bool = Toolbar.Fit.tight.gap < Toolbar.Fit.icons.gap && Toolbar.Fit.tight.edge < Toolbar.Fit.icons.edge
        let clearWords: [Bool] = Toolbar.Fit.allCases.map(\.clearWords)
        let steps: Bool = fits == [[true, true, true], [true, true, true], [false, true, true], [false, false, true], [false, false, false], [false, false, false]]
        check("toolbar.fit", tighter && steps && clearWords == [true, false, false, false, false, false])
        // The side columns drag down to 220, and open where they were left when the window has room.
        let roomy = SidebarWidth.widths(saved: (230, 240), total: 1440, divider: 1)
        let cramped = SidebarWidth.widths(saved: (150, 900), total: 1180, divider: 1)
        let columnsOpen: Bool = roomy.left == 230 && roomy.right == 240 && cramped.left == SidebarWidth.minimum && cramped.right == 1180 - 220 - 560 - 2
        check("columns.widths", SidebarWidth.minimum <= 220 && SidebarWidth.inspectorMinimum <= 220 && columnsOpen)
        // Two wide columns from before still leave the middle its minimum.
        let greedy = SidebarWidth.widths(saved: (798, 798), total: 1440, divider: 1)
        check("columns.middleKept", 1440 - greedy.left - greedy.right - 2 >= SidebarWidth.middleMinimum && greedy.right >= SidebarWidth.inspectorMinimum)
        // A short editor: the slide gives way first, then the Layers, Notes and Chords boxes make way, and
        // what is shown always fits the height there is.
        let tallFit = EditorFit(height: 700), shortFit = EditorFit(height: 420), tinyFit = EditorFit(height: 330)
        let fitsShort: Bool = shortFit.panels && shortFit.slide + EditorFit.strip + EditorFit.panelsMin + EditorFit.pad * 3 <= 420
        let fitsTiny: Bool = !tinyFit.panels && tinyFit.slide + EditorFit.strip + EditorFit.pad * 3 <= 330
        check("editor.short.fits", tallFit.panels && tallFit.slide >= 180 && fitsShort && fitsTiny)
        // Lower still, the slide goes on giving way so the row of slides under it stays whole.
        let lowFit = EditorFit(height: 240)
        check("editor.low.stripWhole", !lowFit.panels && lowFit.slide + EditorFit.strip + EditorFit.pad * 3 <= 240)
        // The strip under the slides: each form is narrower than the one before, down to no word and no slider.
        let stripWidths: [CGFloat] = SlideSizeBar.steps.map { SlideSizeBar.extra($0) }
        let narrowing: Bool = stripWidths.indices.dropFirst().allSatisfy { stripWidths[$0] < stripWidths[$0 - 1] }
        check("fades.strip.steps", narrowing && stripWidths.last == 0)
        // A text box's handles sit just outside its outline, off the words, and stay on the slide.
        let half = CGSize(width: 0.5, height: 0.5)
        let handleBox = Box(x: 200, y: 100, w: 400, h: 200), handleSlide = CGSize(width: 960, height: 540)
        let leftHandle: CGPoint = BoxHandle.left.place(in: handleBox, scale: half, area: handleSlide)
        let cornerHandle: CGPoint = BoxHandle.bottomRight.place(in: handleBox, scale: half, area: handleSlide)
        let edgeHandle: CGPoint = BoxHandle.topLeft.place(in: Box(x: 0, y: 0, w: 400, h: 200), scale: half, area: handleSlide)
        // The two-second look at the sound devices is asked off the main thread and taken in on it.
        let heard = AudioOutput.gather()
        AudioOutput.shared.take(heard.devices, heard.defaultName, force: false)
        check("audio.look.takenIn", AudioOutput.shared.devices == heard.devices && AudioOutput.shared.defaultName == heard.defaultName)
        check("service.counter.readable", Sidebar.counterInk(selected: true) != Sidebar.counterInk(selected: false))
        check("handles.outside", leftHandle.x < 100 && leftHandle.y == 100 && cornerHandle.x > 300 && cornerHandle.y > 150 && edgeHandle.x >= 5 && edgeHandle.y >= 5)
        // Bold taken off one word of a bold box shows while typing: that word's font is not the box's bold.
        var unbold = RunLook()
        unbold.bold = false
        let typed = RichTextEditor.attributed("one two", [TextSpan(text: "one "), TextSpan(text: "two", look: unbold)], name: "Figtree",
                                               size: 40, color: .white, centered: false, weight: 700)
        let boxFace: String = (typed.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.fontName ?? ""
        let wordFace: String = (typed.attribute(.font, at: 5, effectiveRange: nil) as? NSFont)?.fontName ?? ""
        check("words.unbold.shows", !boxFace.isEmpty && !wordFace.isEmpty && boxFace != wordFace)
        // Command with the up or down arrow never puts a slide on the screens while words are being typed
        // or a presentation is open for editing.
        let keysHeld: Bool = !ItemKeys.goesLive(typing: true, editing: false) && !ItemKeys.goesLive(typing: false, editing: true)
        check("keys.item.notWhileTyping", keysHeld && ItemKeys.goesLive(typing: false, editing: false))
        // Figtree comes with the app, so its bold is a different drawing from its regular.
        let regular: NSFont? = NSFontManager.shared.font(withFamily: "Figtree", traits: [], weight: 5, size: 40)
        let bold: NSFont? = NSFontManager.shared.font(withFamily: "Figtree", traits: [], weight: 9, size: 40)
        let sample: NSString = "Bold or regular"
        let regularWidth: CGFloat = regular.map { sample.size(withAttributes: [.font: $0]).width } ?? 0
        let boldWidth: CGFloat = bold.map { sample.size(withAttributes: [.font: $0]).width } ?? 0
        check("fonts.figtree.weights", AppFonts.ready && regularWidth > 0 && boldWidth > regularWidth + 1)
        // A picture's panel says nothing under it; a video's says what its sound and ending are set to.
        check("panel.picture.quiet", MediaItemPanel.summary(MediaRef(path: "/tmp/quiet.png", kind: .image)).isEmpty)

        // A new message, announcement or set of slides is one plain group: Slide 1, Slide 2, with no title or
        // point sections. A song's sections and a slide's own label are still named.
        var message = NewItems.blank(.message)
        message.groups[0].slides.append(.text("second"))
        message.groups[0].slides.append(.text("third", label: "Offering"))
        let captions: [String] = message.ordered().map(\.caption)
        let plainStart = message.groups.count == 1 && NewItems.blank(.other).groups.first?.slides.count == 1
        check("new.slides.plain", plainStart && captions == ["Slide 1", "Slide 2", "Offering"])
        let keepClock = UIState.shared.clockBar
        UIState.shared.clockBar = false
        let byHand = NewItems.blank(.announcement)
        check("new.slides.byHand", !byHand.loops && byHand.groups.first?.slides.first?.autoAdvance == nil)
        UIState.shared.clockBar = true
        let notices = NewItems.blank(.announcement)
        UIState.shared.clockBar = keepClock
        let loops = notices.loops && notices.groups.first?.slides.first?.autoAdvance == 8 && notices.ordered().first?.caption == "Slide 1"
        let verse = Presentation(name: "Plain Words Song", kind: .song, groups: [SlideGroup(name: "Verse 1", color: .white, slides: [.text("one")])])
        check("new.slides.named", loops && verse.ordered().first?.caption == "Verse 1" && SlideGroup.isPlain("Slides") && !SlideGroup.isPlain("Title"))

        // The bar over the slide changes only the selected words when some, not all, are selected.
        let line = "Amazing grace"
        let nothingPicked = WordPick.part(NSRange(location: 3, length: 0), of: line) == nil
        let allPicked = WordPick.part(NSRange(location: 0, length: 13), of: line) == nil
        let somePicked = WordPick.part(NSRange(location: 0, length: 7), of: line) == NSRange(location: 0, length: 7)
        let pastEnd = WordPick.part(NSRange(location: 8, length: 9), of: line) == nil
        check("words.part", nothingPicked && allPicked && somePicked && pastEnd)
        var boxed = Slide.text(line)
        let pick = WordPick.shared
        let keepPick = (pick.element, pick.range)
        var onlyThose = false
        if let ei = boxed.elements.firstIndex(where: { $0.kind == .text }) {
            pick.set(boxed.elements[ei].id, NSRange(location: 0, length: 7))
            if let w = pick.words(in: boxed) {
                boxed.elements[w.index].spans = RichText.apply(boxed.elements[w.index].spans, text: line, range: w.range) { $0.font = "Georgia"; $0.scale = 1.5 }
            }
            let spans: [TextSpan] = boxed.elements[ei].spans ?? []
            let first: Bool = spans.first?.text == "Amazing" && spans.first?.font == "Georgia" && spans.first?.scale == 1.5
            let rest: Bool = spans.count == 2 && spans.last?.text == " grace" && spans.last?.look.isPlain == true
            onlyThose = first && rest && boxed.elements[ei].style == nil
            pick.set(boxed.elements[ei].id, NSRange(location: 0, length: 13))
            onlyThose = onlyThose && pick.words(in: boxed) == nil
        }
        pick.set(keepPick.0, keepPick.1)
        check("words.onlySelected", onlyThose)
        let boldRules = RichText.bold(true, boxWeight: 700) == nil && RichText.bold(false, boxWeight: 700) == false && RichText.bold(true, boxWeight: 400) == true
        let sizeRules = RichText.scale(points: 88, boxSize: 88) == nil && RichText.scale(points: 44, boxSize: 88) == 0.5
        check("words.rules", boldRules && sizeRules)

        // The Changes list: nothing changed is no entry; a switch on an item is not a change of order.
        var base = Store.shared.show
        let a = PlaylistItem(kind: .header("One")), b = PlaylistItem(kind: .header("Two"))
        base.playlists = [Playlist(name: "Plain Words Service", items: [a, b])]
        var relabelled = base
        relabelled.playlists[0].items[1].label = "Changed"
        var moved = base
        moved.playlists[0].items = [b, a]
        var renamed = base
        renamed.playlists[0].name = "Plain Words Service, late"
        let nothing: String = ChangeEntry.describe(base, base)
        let itemChange: String = ChangeEntry.describe(base, relabelled)
        let orderChange: String = ChangeEntry.describe(base, moved)
        let serviceChange: String = ChangeEntry.describe(base, renamed)
        check("changes.nothing", nothing.isEmpty)
        check("changes.item", itemChange == "Changed a service item")
        check("changes.order", orderChange == "Changed the service order" && serviceChange == "Changed a service")
    }

}
#endif
