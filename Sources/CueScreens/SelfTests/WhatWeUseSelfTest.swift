// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import Foundation

/// Checks Setup: the features a church uses and where they show (`WhatWeUse`), the six pages and where every older page
/// went (`SetupPlace`), and what the Screens page says. All words here are made up for the test.
/// Part of the main regression suite (`BugfixSelfTest`).
extension BugfixSelfTest {
    /// The rest of the suite looks at every part of the app, so every feature is on for it, all but the By the clock bar,
    /// which each check sets for itself. What was chosen on this Mac comes back when the returned step is run.
    static func everyFeatureOn() -> () -> Void {
        let use = WhatWeUse.shared, keep = Feature.allCases.filter(use.isChosen)
        for f in Feature.allCases where f != .timed { use.set(f, true) }
        return { for f in Feature.allCases { use.set(f, keep.contains(f)) } }
    }

    static func whatWeUse(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared, ui = UIState.shared, use = WhatWeUse.shared
        let keepShow = store.show, keepMode = ui.mode, keepEditing = ui.allEditingTools, keepPlace = ui.setupPlace, keepCues = ui.cueStackPanel
        let keepOn = Feature.allCases.filter(use.isChosen), keepBottom = ui.bottom, keepTool = ui.tool, keepMacros = ui.macrosOpen
        live.perform(.clearAll, source: "test"); live.perform(.hideStageMessage, source: "test")

        // MARK: The first time
        let samples = Defaults.show(), slides = Defaults.presentations(themes: samples.themes), nothing = WhatWeUse.Mac()
        /// What is added to the usual five when a library, its slides or this Mac are changed in one way.
        func extra(_ mac: WhatWeUse.Mac = nothing, _ change: (inout ShowConfig, inout [Presentation]) -> Void = { _, _ in }) -> Set<Feature> {
            var s = samples, p = slides; change(&s, &p)
            let on = WhatWeUse.inUse(s, p, on: mac)
            return on.isSuperset(of: Feature.everyWeek) ? on.subtracting(Feature.everyWeek) : [.verses]
        }
        func song(_ change: (inout Slide) -> Void) -> Presentation {
            var s = Slide.text("Made up words"); change(&s)
            return Presentation(name: "Setup Test Song", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [s])])
        }
        check("use.everyWeek", Feature.everyWeek == [.verses, .notes, .follow, .claude, .macros])
        check("use.firstTimeNew", extra() == [] && extra { _, p in p.append(song { _ in }) } == [])
        check("use.firstTimeSamplesKept", extra { s, _ in s.timers[0].duration += 60 } == [.timers])
        check("use.firstTimeStage", extra { s, _ in if let i = s.screens.firstIndex(where: { $0.role == .stage }) { s.screens[i].enabled = true; s.screens[i].output = .display("9|Test") } } == [.stage]
              && extra { s, _ in if let i = s.screens.firstIndex(where: { $0.role == .stage }) { s.screens[i].enabled = false; s.screens[i].output = .display("9|Test") } } == [])
        check("use.firstTimeTimers", extra { s, _ in s.timers.append(TimerDef(name: "Setup Test Timer")) } == [.timers]
              && extra { s, _ in s.serviceTimes = [ServiceTime()] } == [.timers])
        check("use.firstTimeMusic", extra { s, _ in s.audioPlaylists = [AudioPlaylist(name: "Test", tracks: [])] } == []
              && extra { s, _ in s.audioPlaylists = [AudioPlaylist(name: "Test", tracks: [MediaRef(path: "/nowhere/test.wav", kind: .audio)])] } == [.music])
        check("use.firstTimeControl", extra { s, _ in s.control.oscEnabled = true } == [.control] && extra { s, _ in s.control.httpEnabled = true } == [.control]
              && extra { s, _ in s.control.midiEnabled = true; s.control.midiMap.enabled = true } == [.control])
        check("use.firstTimeRemote", extra { s, _ in s.control.allowRemoteControl = true } == [.control])
        check("use.firstTimeTracks", extra { s, _ in s.control.guideEnabled = true } == [.tracks])
        check("use.firstTimeThisMac", extra(.init(streaming: true)) == [.streaming] && extra(.init(services: true)) == [.services] && extra(.init(cues: true)) == [.services])
        check("use.firstTimeChords", extra { _, p in p.append(song { $0.chords = "[G]Made up words" }) } == [.chords]
              && extra { _, p in var s = song { _ in }; s.arrangements = [Arrangement(name: "Short", groupIDs: s.groups.map(\.id))]; p.append(s) } == [.chords])
        // Slides with a time don't turn it on. Only someone having asked for it does.
        check("use.firstTimeTimed", extra { _, p in p.append(song { $0.autoAdvance = 5 }) } == []
              && extra(.init(clockBar: false)) == [] && extra(.init(clockBar: true)) == [.timed])
        check("use.firstTimeMessages", extra { s, _ in s.messages.append(MessageDef(name: "Setup Test", template: "Made up")) } == [.messages]
              && extra { s, _ in s.props.append(Prop(name: "Setup Test")) } == [.messages])
        check("use.firstTimeLooks", extra { s, _ in s.looks.append(Look(name: "Setup Test")) } == [.looks])
        check("use.firstTimeWalls", extra { s, _ in s.canvases = [MediaCanvas(name: "Wall")] } == [.walls]
              && extra { s, _ in s.screens[0].output = .decklink(device: 0, mode: "1080p30", keyer: false) } == [.walls])
        // What a macro or a slide does needs its feature too.
        check("use.firstTimeActions", extra { s, _ in s.macros.append(Macro(name: "Setup Test", actions: [.startTimer(UUID())])) } == [.timers]
              && extra { _, p in p.append(song { $0.actions = [.setLook(UUID())] }) } == [.looks])
        check("use.otherLibraryAdds", WhatWeUse.adding([.verses, .timers, .timed], to: [.claude, .looks]) == [.claude, .looks, .timers])

        // MARK: Off hides it everywhere, on brings it back
        store.withoutUndo { store.editShow { s in
            s.macros = [Macro(name: "Setup Test", actions: [.triggerSlide(presentation: UUID(), index: 0)])]
            s.stageLayouts = [StageLayout(name: "Setup Test")]
            s.media.removeAll { $0.kind == .audio }
            for i in s.screens.indices { s.screens[i].output = .none }
            s.control.midiMap.enabled = false; s.control.midiSectionsEnabled = false; s.control.guideEnabled = false; s.control.vocalEnabled = false; s.control.allowRemoteControl = false
        } }
        use.everything(); use.set(.timed, false)
        ui.allEditingTools = true; ui.mode = .program
        func written() -> Data? { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; return try? e.encode(store.show) }
        let before = written()
        /// True when a thing is there with the feature on, gone with it off, and there again after.
        func follows(_ f: Feature, _ there: () -> Bool) -> Bool {
            use.set(f, true); let first = there()
            use.set(f, false); let gone = !there()
            use.set(f, true)
            return first && gone && there()
        }
        check("use.timersGo", follows(.timers) { UIState.Tool.visible.contains(.timers) })
        check("use.messagesGo", follows(.messages) { UIState.Tool.visible.contains(.messages) && UIState.Tool.visible.contains(.props) })
        check("use.stageGo", follows(.stage) { UIState.Tool.visible.contains(.stage) && !WhatWeUse.offered(store.show).stageLayouts.isEmpty })
        check("use.tracksGo", follows(.tracks) { UIState.Tool.visible.contains(.sync) })
        check("use.chordsGo", follows(.chords) { SimpleEditorTools.Panel.visible.contains(.chords) })
        // Follow is only for a library with a notes screen, which is off here, so nothing is sent.
        var notes = ScreenConfig(name: "Setup Test Notes", role: .audience); notes.content = .notes; notes.output = .none
        store.withoutUndo { store.editShow { $0.screens.append(notes) } }
        check("use.followGo", follows(.follow) { UIState.Tool.visible.contains(.follow) })
        store.withoutUndo { store.editShow { $0.screens.removeAll { $0.id == notes.id } } }
        check("use.streamingGo", Broadcast.shared.enabled || follows(.streaming) { UIState.Tool.visible.contains(.record) })
        check("use.looksGo", follows(.looks) { UIState.SidebarMode.visible.contains(.looks) && !WhatWeUse.offered(store.show).looks.isEmpty })
        check("use.wallsGo", follows(.walls) { UIState.SidebarMode.visible.contains(.canvases) })
        check("use.musicGo", follows(.music) { UIState.Bottom.visible.contains(.audio) })
        store.withoutUndo { store.editShow { $0.media.append(MediaRef(path: "/nowhere/test.wav", kind: .audio)) } }
        use.set(.music, false)
        check("use.soundsStayFound", UIState.Bottom.visible.contains(.audio))
        store.withoutUndo { store.editShow { $0.media.removeAll { $0.path == "/nowhere/test.wav" } } }
        use.set(.music, true)
        check("use.timedGo", follows(.timed) { UIState.Bottom.visible.contains(.clock) && ui.clockBar })
        ui.cueStackPanel = true
        check("use.cuesGo", follows(.services) { ui.cuesShown })
        ui.cueStackPanel = keepCues
        use.set(.macros, true)
        check("use.macrosGo", follows(.macros) { UIState.Bottom.visible.contains(.macros) && UIState.InspectorFocus.visible.contains(.macro) && UIState.EditTab.visible.contains(.macros) })
        ui.mode = .operate; ui.macrosOpen = true
        check("use.macroKeysGo", ui.showMode && follows(.macros) { KeyControl.macro(for: "1") != nil })
        ui.mode = .program
        // Every full settings page goes with its feature, and Setup steps back to What we use.
        let placed = SetupPlace.allCases.filter { $0.feature != nil }
        check("use.settingsGo", placed.count >= 11 && placed.allSatisfy { p in follows(p.feature!) { p.fitting == p } })
        ui.setupPlace = .macros; ui.bottom = .macros
        use.set(.macros, false)
        check("use.stepsOffWhatWent", ui.setupPlace == .use && ui.bottom != .macros)
        use.set(.macros, true)
        // Hiding never changes the library, and media and slides are never hidden.
        use.justWhatWeUse()
        check("use.libraryUntouched", before != nil && written() == before)
        check("use.neverHidden", UIState.Bottom.visible.contains(.media) && UIState.EditTab.visible.contains(.slides) && UIState.SidebarMode.visible.contains(.playlists))

        // MARK: Both buttons
        let usual = Set(Feature.allCases.filter(use.isChosen)), saysUsual = use.isJustWhatWeUse && !use.isEverything
        use.everything()
        check("use.buttons", usual == Feature.everyWeek && saysUsual && use.isEverything && !use.isJustWhatWeUse && ui.clockBar)
        use.set(.timed, false)
        check("use.kept", Set(UserDefaults.standard.stringArray(forKey: WhatWeUse.key) ?? []) == Set(Feature.allCases.filter { $0 != .timed }.map(\.rawValue)))

        // MARK: At work
        // Turned off while a timer runs, it stays, says why, keeps the timer going, and goes when the timer stops.
        let timer = TimerDef(name: "Setup Test Timer")
        store.withoutUndo { store.editShow { $0.timers.append(timer) } }
        live.perform(.startTimer(timer.id), source: "test")
        use.set(.timers, false)
        check("use.runningStays", use.isOn(.timers) && !use.isChosen(.timers) && live.timers[timer.id]?.running == true
              && UIState.Tool.visible.contains(.timers) && use.working(.timers)?.contains("Setup Test Timer") == true)
        live.perform(.stopTimer(timer.id), source: "test")
        check("use.goesWhenStopped", !use.isOn(.timers) && !UIState.Tool.visible.contains(.timers) && store.show.timers.contains(timer))
        let message = MessageDef(name: "Setup Test", template: "Made up")
        store.withoutUndo { store.editShow { $0.messages.append(message) } }
        live.perform(.showMessage(message.id, [:]), source: "test")
        use.set(.messages, false)
        let up = use.isOn(.messages) && live.message != nil && use.working(.messages) != nil
        live.perform(.clear(.messages), source: "test")
        check("use.messageStays", up && !use.isOn(.messages))
        // A screen in use keeps its feature, without anything being sent: the check reads the show alone.
        let keepAsking = Connector.actsWithoutAsking
        Connector.actsWithoutAsking = true; use.set(.claude, false)
        let claudeStays = use.isOn(.claude) && SetupPlace.claude.fitting == .claude
        Connector.actsWithoutAsking = false
        check("use.claudeStaysWhileUnasked", claudeStays && !use.isOn(.claude))
        Connector.actsWithoutAsking = keepAsking
        check("use.quietWhenIdle", use.working(.verses) == nil && use.working(.walls) == nil && use.working(.music) == nil && use.working(.claude) == nil)
        use.everything(); use.set(.timed, false)

        // MARK: Claude
        let control = store.show.control
        let off = await AssistantTools.run("app", ["action": "preferences", "set": ["what_we_use": ["timers": false, "control": false]]]) { _ in true }
        check("use.byTool", !off.isError && !use.isChosen(.timers) && !use.isChosen(.control) && use.isChosen(.looks) && off.text.contains("what_we_use"))
        let on = await AssistantTools.run("app", ["action": "preferences", "set": ["what_we_use": ["timers": true, "control": true]]]) { _ in true }
        check("use.byToolBack", !on.isError && use.isChosen(.timers) && use.isChosen(.control) && store.show.control == control)
        let wrong = await AssistantTools.run("app", ["action": "preferences", "set": ["what_we_use": ["looks": false, "nothing like it": true]]]) { _ in true }
        check("use.byToolWrongName", wrong.isError && use.isChosen(.looks))

        // MARK: Six pages, and a home for every page there was
        let six = SetupPlace.pages
        check("setup.six", six.map(\.title) == ["Screens", "Words and backgrounds", "Sound", "Library and backups", "Claude", "What we use"] && six.allSatisfy { $0.home == $0 })
        let older: [(String, SetupPlace)] = [
            // Settings
            ("video", .screens), ("audio", .sound), ("automation", .midi), ("connections", .claude), ("library", .library), ("general", .words),
            ("looks", .words), ("macros", .macros),
            // Setup mode
            ("Video out", .screens), ("Video in", .inputs), ("MIDI", .midi), ("Network", .network), ("Sync and timecode", .tracks),
        ]
        check("setup.olderPages", older.allSatisfy { SetupPlace.named($0.0) == $0.1 && six.contains($0.1.home) })
        let keepItems = ui.itemsTab
        ui.itemsTab = 0; let timers = SetupPlace.named("items"); ui.itemsTab = 2; let overlays = SetupPlace.named("items")
        ui.itemsTab = keepItems
        check("setup.olderItems", timers == .timers && overlays == .messages)
        // Each full settings page can be pressed for: under a page's More, beside one that is, or on a feature's row.
        let rows = Feature.allCases.compactMap(WhatWeUsePage.place), listed = six.flatMap { $0.inside.map(\.0) } + rows
        let lost = SetupPlace.allCases.filter { p in !six.contains(p) && !listed.contains(p) && !listed.contains { $0.beside.contains(p) } }
        check("setup.nothingLost", lost.isEmpty && SetupPlace.allCases.allSatisfy { p in p.beside.allSatisfy { $0.home == p.home } })
        check("setup.typed", SetupPlace.starting("midi") == .midi && SetupPlace.starting("video i") == .inputs && SetupPlace.starting("what") == .use && SetupPlace.starting("nowhere") == nil)
        // One page for the screens. What only video walls need is a page of its own, there when they are used.
        let wallsWere = use.isChosen(.walls), placeWas = ui.setupPlace
        use.set(.walls, false)
        ui.showSettings(.everyScreen)
        let without = ui.setupPlace == .screens && SetupPlace.outputs.fitting == .screens && SetupPlace.inputs.fitting == .inputs
        use.set(.walls, true)
        ui.showSettings(.everyScreen)
        check("setup.oneScreensPage", without && ui.setupPlace == .everyScreen)
        use.set(.walls, wallsWere); ui.setupPlace = placeWas
        let bad = await AssistantTools.run("app", ["action": "open_window", "window": "settings", "page": "nowhere"]) { _ in true }
        check("setup.toolWrongPage", bad.isError)

        // MARK: The words are going to the wrong place
        func display(_ id: String, _ name: String) -> DisplayInfo {
            DisplayInfo(id: id, name: name, frame: .zero, pixels: CGSize(width: 1920, height: 1080), isMain: false, number: 1)
        }
        func room(_ output: OutputTarget) -> ScreenConfig { var s = ScreenConfig(name: "Setup Test Room", role: .audience); s.output = output; return s }
        let mine = display("1", "Studio Display"), pad = display("2", "Test iPad"), beam = display("3", "Test Projector"), tv = display("4", "Test TV")
        func stray(_ s: [ScreenConfig], _ d: [DisplayInfo]) -> StrayWords? {
            StrayWords.find(s, displays: d, mine: mine.id, connected: { stored in d.contains { DisplayInfo.savedID(stored) == $0.id } })
        }
        let onPad = room(pad.target)
        let one = stray([onPad], [mine, pad, beam])
        check("setup.tabletMove", one?.move == beam && one?.screen == onPad.id && one?.says == "The words are going to the iPad, not the projector.")
        check("setup.tabletChoose", stray([onPad], [mine, pad, beam, tv]).map { $0.move == nil } == true && stray([onPad], [mine, pad]).map { $0.move == nil } == true)
        // A display another screen has isn't free, and never the one this window is on.
        var stage = ScreenConfig(name: "Setup Test Stage", role: .stage); stage.output = beam.target
        check("setup.tabletTaken", stray([onPad, stage], [mine, pad, beam]).map { $0.move == nil } == true && stray([onPad, stage], [mine, pad, beam, tv])?.move == tv)
        // The same when that display is only known by its name now, as its saved id has changed.
        var renewed = ScreenConfig(name: "Setup Test Stage", role: .stage); renewed.output = .display("9|Test Projector")
        check("setup.tabletTakenByName", StrayWords.find([onPad, renewed], displays: [mine, pad, beam], mine: mine.id, connected: { _ in true }).map { $0.move == nil } == true)
        let gone = stray([room(beam.target)], [mine, tv])
        check("setup.notConnected", gone?.says == "The words are set to Test Projector, which isn't connected." && gone?.move == tv)
        var asleep = onPad; asleep.enabled = false
        check("setup.wordsRight", stray([room(beam.target)], [mine, beam, tv]) == nil && stray([onPad, room(beam.target)], [mine, pad, beam]) == nil
              && stray([asleep], [mine, pad, beam]) == nil && stray([room(.ndi(name: "T", alpha: false))], [mine, beam]) == nil)

        // MARK: What a card says
        func says(_ s: ScreenConfig, on: Bool = true, there: Bool = true, feed: ReadyCheck.Feed = .received) -> ScreenState {
            .of(s, outputsOn: on, connected: { _ in there }, feed: { _ in feed })
        }
        var verses = ScreenConfig(name: "Setup Test Verses", role: .audience); verses.output = .ndi(name: "T", alpha: true); verses.content = .scriptureWave
        check("setup.cardDisplay", says(room(beam.target)) == .init(ok: true, says: "Test Projector is connected") && says(room(beam.target), there: false) == .init(ok: false, says: "Test Projector isn't connected")
              && !says(onPad).ok && !says(room(beam.target), on: false).ok)
        check("setup.cardFeed", says(verses) == .init(ok: true, says: "OBS is receiving it") && says(verses, feed: .waiting) == .init(ok: true, says: "OBS is open")
              && !says(verses, feed: .noOBS).ok && !says(verses, feed: .notSent("")).ok)
        check("setup.outputsOff", says(room(beam.target), on: false).says == "Outputs are off")
        verses.output = .none
        check("setup.usedOrNot", !ScreensPage.used(verses) && ScreensPage.used(onPad) && !ScreensPage.used(asleep))
        check("setup.testPictureRoomOnly", ScreensPage.takesTestPicture(room(beam.target)) && !ScreensPage.takesTestPicture(room(.ndi(name: "T", alpha: false)))
              && !ScreensPage.takesTestPicture(verses))
        let blank = Macro(name: "Setup Test", actions: [.sendMIDI(port: "", kind: .noteOn, channel: 3, number: 60, value: 127)])
        check("setup.midiEveryPort", MIDIPage.outs([blank]) == [MIDIPage.Out(port: "", channel: 3, count: 1)])

        // A command that opens a page leaves one shut whose feature is off.
        use.set(.looks, true)
        use.set(.looks, false); ui.sidebar = .playlists
        _ = CommandParser.parse("edit looks"); try? await Task.sleep(for: .milliseconds(100))
        check("use.commandStaysOff", ui.sidebar != .looks)
        use.set(.looks, true)

        live.perform(.clearAll, source: "test")
        store.withoutUndo { store.editShow { $0 = keepShow } }
        for f in Feature.allCases { use.set(f, keepOn.contains(f)) }
        ui.allEditingTools = keepEditing; ui.mode = keepMode; ui.setupPlace = keepPlace; ui.cueStackPanel = keepCues
        ui.bottom = keepBottom; ui.tool = keepTool; ui.macrosOpen = keepMacros
    }
}
#endif
