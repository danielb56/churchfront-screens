// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit

/// Checks what Show mode puts in front of the operator: the buttons that stay, the screens that are really working
/// (`ScreenUse`), and the macros. All words here are made up for the test.
/// Part of the main regression suite (`BugfixSelfTest`).
extension BugfixSelfTest {
    static func showWindow(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared, ui = UIState.shared
        let keepShow = store.show, keepMode = ui.mode, keepExtras = ui.showExtras, keepOpen = ui.macrosOpen
        let keepUI = (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex)
        live.perform(.clearAll, source: "test")

        // Only what runs a service, in Show mode only, and all of it back with one choice.
        ui.mode = .operate; ui.showExtras = false
        let plain = ui.plainShow
        ui.mode = .program
        let editing = ui.plainShow
        ui.mode = .operate; ui.showExtras = true
        check("show.plain", plain && !editing && !ui.plainShow)
        ui.showExtras = false
        let set = await AssistantTools.run("app", ["action": "preferences", "set": ["show_extras": true]]) { _ in true }
        // Setting the app up is in Settings, and only there: it isn't a mode, by its button or by its older names.
        check("show.setupIsSettings", UIState.Mode.allCases.map(\.rawValue) == ["Show", "Edit", "Stream"] && UIState.Mode.named("setup") == nil)
        check("show.plainByTool", !set.isError && ui.showExtras && set.text.contains("show_extras"))
        ui.showExtras = false

        // Overlays and Messages can be taken down whenever one is up, and are out of the way otherwise.
        func button(_ t: String, _ a: Action, on: Bool = false) -> ClearBar.Item { ClearBar.Item(title: t, icon: "", key: nil, action: a, on: on) }
        func left(_ overlay: Bool, _ message: Bool, extras: Bool = false) -> [String] {
            ClearBar.shown([button("Overlays", .clear(.props), on: overlay), button("Messages", .clear(.messages), on: message), button("To logo", .clearToLogo)], extras: extras).map(\.title)
        }
        check("show.clears", left(false, false) == ["To logo"] && left(true, false) == ["Overlays", "To logo"] && left(false, true) == ["Messages", "To logo"]
              && left(false, false, extras: true).count == 3)

        // The screens. These are never put in the show, so nothing here opens a window or a feed.
        func screen(_ name: String, _ output: OutputTarget, _ content: ScreenContent? = nil) -> ScreenConfig {
            var s = ScreenConfig(name: name, role: .audience); s.output = output; s.content = content; return s
        }
        let projector = screen("Test Projector", .display("1|Test Projector")), wave = screen("Test Wave", .ndi(name: "T", alpha: true), .scriptureWave)
        let notes = screen("Test Notes", .ndi(name: "T", alpha: true), .notes), feed = screen("Test Feed", .ndi(name: "T", alpha: false)), off = screen("Test Off", .none)
        let song = Presentation(name: "Show Test Song", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("la la\nla la")])])
        let bible = Presentation(name: "Show Test Verse", kind: .scripture, groups: [SlideGroup(name: "Psalm 1:1", color: .white, slides: [.text("Made up words for a test.\nPsalm 1:1", label: "Psalm 1:1")])])
        let talk = Presentation(name: "Show Test Notes", kind: .message, groups: [SlideGroup(name: "Notes", color: .white,
            slides: [.text("A Title\n\n• First. " + Array(repeating: "made up words", count: 6).joined(separator: " ") + ".")])])
        for p in [song, bible, talk] { store.update(p) }
        func pictures(_ p: Presentation?, every: Bool = false) -> [String] {
            live.perform(.clearAll, source: "test")
            if let p { live.perform(.triggerSlide(presentation: p.id, index: 0), source: "test") }
            return ScreenUse.pictures([wave, notes, feed, off, projector].map { ($0, ScreenUse.of($0, outputsOn: true) { _ in true }) }, everyScreen: every).map(\.0.name)
        }
        let nothing = pictures(nil), sung = pictures(song), read = pictures(bible), taught = pictures(talk), every = pictures(nil, every: true)
        check("show.screens.nothing", nothing == ["Test Projector"])
        check("show.screens.song", sung == ["Test Projector", "Test Feed"])
        check("show.screens.scripture", read == ["Test Projector", "Test Wave", "Test Feed"])
        check("show.screens.notes", taught == ["Test Projector", "Test Notes", "Test Feed"])
        check("show.screens.every", every.count == 5)

        // Two pictures are drawn small enough to be seen whole; one alone has the full width; too many scroll.
        let two = ScreenUse.pictureWidth(column: 480, height: 600, ratios: [0.7, 0.5625], taken: 96)
        check("show.screens.fit", two < 480 && two * (0.7 + 0.5625) + 96 <= 600.5 && ScreenUse.pictureWidth(column: 480, height: 600, ratios: [0.5625], taken: 60) == 480
              && ScreenUse.pictureWidth(column: 480, height: 200, ratios: [0.7, 0.5625], taken: 96) == 240 && ScreenUse.pictureWidth(column: 480, height: 600, ratios: [], taken: 24) == 480)

        // A projector that is unplugged is said in words, and is never called live. Outputs off is off for all.
        live.perform(.triggerSlide(presentation: song.id, index: 0), source: "test")
        let gone = ScreenUse.of(projector, outputsOn: true) { _ in false }, there = ScreenUse.of(projector, outputsOn: true) { _ in true }
        check("show.unplugged", gone.problem == "Test Projector isn't connected. Check its power and its cable. Your slides come back by themselves." && !gone.shows && !ScreenUse.onAir(projector, gone))
        check("show.pluggedIn", there == .working && ScreenUse.onAir(projector, there))
        let dark = ScreenUse.of(projector, outputsOn: false) { _ in true }
        check("show.outputsOff", dark == .off && !ScreenUse.onAir(projector, dark) && ScreenUse.of(wave, outputsOn: false) { _ in true } == .off)
        live.perform(.clearAll, source: "test")
        check("show.blackIsNotLive", !ScreenUse.onAir(projector, .working))

        // The live cell is on show only when all of it is, and asking for it brings it there.
        let keepAnchor = (LiveFollow.anchor, LiveFollow.anchorFor)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 200)), long = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 4000))
        let cell = NSView(frame: NSRect(x: 20, y: 2500, width: 100, height: 60))
        long.addSubview(cell); scroll.documentView = long; window.contentView = scroll
        LiveFollow.anchor = cell; LiveFollow.anchorFor = "cell"
        scroll.contentView.scroll(to: .zero)
        let away = LiveFollow.isShown("cell")
        _ = LiveFollow.bringIntoView(cell)
        check("show.followsToTheRealPlace", !away && LiveFollow.isShown("cell") && !LiveFollow.isShown("another"))
        (LiveFollow.anchor, LiveFollow.anchorFor) = keepAnchor

        // Number keys: only with the drawer open, only in Show mode, and never on a macro that blanks the screens.
        let hello = Macro(name: "Hello", actions: [.triggerSlide(presentation: song.id, index: 0)]), blank = Macro(name: "Black", actions: [.wait(1), .clearAll])
        let logo = Macro(name: "Logo", actions: [.clearToLogo]), verse = Macro(name: "Verse", actions: [.triggerSlide(presentation: bible.id, index: 0)])
        let nested = Macro(name: "Runs Black", actions: [.macro(blank.id)])
        store.editShow { $0.macros = [hello, blank, logo, nested, verse]; $0.macroCollections = [] }
        ui.macrosOpen = false
        let closed = KeyControl.macro(for: "1")
        ui.macrosOpen = true
        check("macros.keysNeedDrawer", closed == nil && KeyControl.macro(for: "1")?.id == hello.id)
        check("macros.keysNeverBlank", KeyControl.macro(for: "2")?.id == verse.id && KeyControl.macro(for: "3") == nil && KeyControl.macro(for: "x") == nil)
        ui.mode = .program
        check("macros.keysShowOnly", KeyControl.macro(for: "1") == nil)
        ui.mode = .operate
        store.editShow { $0.macros.removeAll { $0.id == nested.id } }

        // Moving one moves its key; deleting one closes the gap, and leaves no group pointing at it.
        OperatorPanel.move(verse.id, by: 1)       // already last
        let stayed = store.show.macros.map(\.name)
        OperatorPanel.move(verse.id, by: -1); OperatorPanel.move(verse.id, by: -1); OperatorPanel.move(verse.id, by: -1)
        check("macros.move", stayed == ["Hello", "Black", "Logo", "Verse"] && store.show.macros.first?.id == verse.id && KeyControl.macro(for: "1")?.id == verse.id)
        store.editShow { $0.macroCollections = [ItemCollection(name: "Test Group", items: [hello.id, logo.id])] }
        OperatorPanel.move(logo.id, by: -1)
        check("macros.moveInGroup", store.show.macroCollections.first?.items == [logo.id, hello.id])
        OperatorPanel.delete(logo.id)
        check("macros.delete", !store.show.macros.contains { $0.id == logo.id } && store.show.macroCollections.first?.items == [hello.id])

        // In words, and made from what is on now.
        check("macros.words", Macro(name: "").inWords == "Does nothing yet" && blank.inWords == "Wait 1 s, everything off"
              && Macro(name: "", actions: [.clear(.slide), .clearToLogo]).inWords == "Words off, logo up")
        let idle = NewMacroSheet.onNow()
        live.perform(.triggerSlide(presentation: song.id, index: 0), source: "test")
        let now = NewMacroSheet.onNow()
        check("macros.onNow", idle == nil && now?.title == "Show Test Song" && now?.actions == [.triggerSlide(presentation: song.id, index: 0)])
        let clip = MediaRef(path: "/tmp/Test Loop.mp4", kind: .video)
        let service = Playlist(name: "Show Test Service", items: [PlaylistItem(kind: .header("One")), PlaylistItem(kind: .presentation(song.id)),
                                                                 PlaylistItem(kind: .media(clip)), PlaylistItem(kind: .presentation(song.id))])
        check("macros.fromService", NewMacroSheet.inService(service).map(\.title) == ["Show Test Song", "Test Loop"])
        live.perform(.clearAll, source: "test")
        if let now { let id = OperatorPanel.make("Song again", now.actions); live.perform(.macro(id), source: "test") }
        let end = Date().addingTimeInterval(2)
        while live.slide == nil, Date() < end { try? await Task.sleep(nanoseconds: 10_000_000) }     // a macro's steps run just after it is pressed
        check("macros.makeAndRun", store.show.macros.last?.name == "Song again" && live.slide?.presentationID == song.id)

        live.perform(.clearAll, source: "test")
        ui.showExtras = keepExtras; ui.macrosOpen = keepOpen; ui.mode = keepMode
        store.editShow { $0 = keepShow }
        for p in [song, bible, talk] { store.delete(p.id) }
        (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex) = keepUI
    }
}
#endif
