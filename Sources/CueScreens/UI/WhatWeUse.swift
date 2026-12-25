import SwiftUI

/// Something a church may or may not use. One that is off goes from every window, menu, key and settings page; what
/// was made with it stays in the library, so it comes straight back.
enum Feature: String, CaseIterable, Identifiable {
    case verses, notes, follow, claude, timed, messages, stage, chords, control, streaming, services
    case macros, timers, looks, tracks, music, walls

    var id: String { rawValue }

    var title: String {
        switch self {
        case .verses: "Verses on the stream"
        case .notes: "Notes on the stream"
        case .follow: "Follow the speaker"
        case .claude: "Claude"
        case .timed: "Slides that change by themselves"
        case .messages: "Messages and overlays"
        case .stage: "Stage screen"
        case .chords: "Chords and song order"
        case .control: "MIDI and other controllers"
        case .streaming: "Streaming from this Mac"
        case .services: "Planning Center, PraiseCharts, Cues"
        case .macros: "Macros"
        case .timers: "Timers"
        case .looks: "Looks"
        case .tracks: "Backing tracks"
        case .music: "Music playlists"
        case .walls: "Video walls and capture cards"
        }
    }

    var line: String {
        switch self {
        case .verses: "The Scripture Wave bar for OBS"
        case .notes: "The notes panel beside the camera"
        case .follow: "Shot, zoom and speed"
        case .claude: "Sets up the service when you ask"
        case .timed: "Timed slides and the By the clock bar"
        case .messages: "Parent calls, corner logos"
        case .stage: "Words and notes for the band"
        case .chords: "Chord charts and arrangements"
        case .control: "Foot pedals and lighting desks"
        case .streaming: "OBS does this for you"
        case .services: "Outside services and apps"
        case .macros: "Buttons that do several things, and the 1 to 9 keys"
        case .timers: "Countdowns and stopwatches"
        case .looks: "Different layouts for different screens"
        case .tracks: "Slides that follow a click track"
        case .music: "Background music"
        case .walls: "Blackmagic and LED walls"
        }
    }

    /// What a service here runs on: the "Just what we use" button, and always on the first time.
    static let everyWeek: Set<Feature> = [.verses, .notes, .follow, .claude, .macros]
}

/// Which features show on this Mac. Turning one off only hides it: nothing is deleted, nothing that is running stops,
/// and the library is never changed. One that is at work shows until it stops, so it can always be stopped.
@MainActor
@Observable
final class WhatWeUse {
    static let shared = WhatWeUse()
    nonisolated static let key = "whatWeUse"
    /// The library the choice was made for.
    nonisolated static let libraryKey = "whatWeUseLibrary"

    /// The ones chosen. `timed` isn't kept here: it is the By the clock switch (`UIState.clockBar`) under another name.
    private var chosen: Set<Feature>

    private init() {
        let store = Store.shared, d = UserDefaults.standard, here = store.root.standardizedFileURL.path
        // A library opened for a test, or defaults standing in for one that couldn't be read, decides nothing for later.
        let keeps = ProcessInfo.processInfo.environment["CUESCREENS_LIBRARY"] == nil && !store.showFileLocked
        if let saved = d.stringArray(forKey: Self.key) {
            chosen = Set(saved.compactMap(Feature.init))
            // Another library than the choice was made for: what it uses is added, and nothing is taken away.
            if let was = d.string(forKey: Self.libraryKey), was != here {
                chosen = Self.adding(Self.inUse(store.show, store.presentations, on: Self.thisMac()), to: chosen)
                if keeps { save() }
            }
        } else {
            // The first time: what every service runs on, and whatever this library already uses, so an update takes
            // nothing away from anyone.
            let first = Self.inUse(store.show, store.presentations, on: Self.thisMac())
            chosen = first.subtracting([.timed])
            if keeps { save() }
            if first.contains(.timed), !UIState.shared.clockBar { UIState.shared.clockBar = true }
        }
        if keeps { d.set(here, forKey: Self.libraryKey) }
    }

    /// A choice with what another library uses added. The usual five stay as they were chosen.
    static func adding(_ used: Set<Feature>, to chosen: Set<Feature>) -> Set<Feature> {
        chosen.union(used.subtracting(Feature.everyWeek).subtracting([.timed]))
    }

    private func save() { UserDefaults.standard.set(Feature.allCases.filter(chosen.contains).map(\.rawValue), forKey: Self.key) }

    /// Whether a feature shows.
    static func on(_ f: Feature) -> Bool { shared.isOn(f) }

    func isOn(_ f: Feature) -> Bool { isChosen(f) || working(f) != nil }

    /// Whether it is wanted. One that isn't still shows while it is at work.
    func isChosen(_ f: Feature) -> Bool { f == .timed ? UIState.shared.clockBar : chosen.contains(f) }

    /// The ones that show, in the order they are listed.
    var on: [Feature] { Feature.allCases.filter(isOn) }

    /// Shows or hides a feature. One that is at work stays until it stops, and goes then.
    func set(_ f: Feature, _ on: Bool) {
        guard isChosen(f) != on else { return }
        if f == .timed { UIState.shared.clockBar = on } else {
            if on { chosen.insert(f) } else { chosen.remove(f) }
            save()
        }
        if !on { UIState.shared.fitToWhatWeUse() }
    }

    /// Only what a service here runs on.
    func justWhatWeUse() { for f in Feature.allCases { set(f, Feature.everyWeek.contains(f)) } }
    func everything() { for f in Feature.allCases { set(f, true) } }

    var isJustWhatWeUse: Bool { Feature.allCases.allSatisfy { isChosen($0) == Feature.everyWeek.contains($0) } }
    var isEverything: Bool { Feature.allCases.allSatisfy(isChosen) }

    /// The show as the menus offer it: without what belongs to a feature that is off. For drawing only, never saved.
    static func offered(_ show: ShowConfig) -> ShowConfig {
        var s = show
        if !on(.looks) { s.looks = [] }
        if !on(.stage) { s.stageLayouts = [] }
        if !on(.timers) { s.timers = [] }
        if !on(.messages) { s.messages = []; s.props = [] }
        if !on(.macros) { s.macros = [] }
        if !on(.music) { s.audioPlaylists = [] }
        if !on(.walls) { s.canvases = [] }
        return s
    }

    // MARK: At work

    /// What a feature is doing this minute, which keeps it showing, in words for its row. Nil when it isn't doing anything.
    func working(_ f: Feature) -> String? {
        let store = Store.shared, live = Live.shared, show = store.show
        func screen(_ match: (ScreenConfig) -> Bool) -> String? {
            show.screens.first { $0.enabled && $0.output != .none && match($0) }.map { "Stays on while the screen \($0.name) is in use." }
        }
        switch f {
        case .verses: return screen { $0.content == .scriptureWave }
        case .notes: return screen { $0.content == .notes }
        case .stage: return screen { $0.role == .stage } ?? (live.stageMessage == nil ? nil : "Stays on while a stage message is up.")
        case .walls: return screen { $0.canvasID != nil || Self.isCard($0.output) }
        case .follow: return SpeakerFollow.shared.state == .following ? "Stays on while OBS is following the speaker." : nil
        case .timed: return Self.changesByItself ? "Stays on while something that changes by itself is up." : nil
        case .messages:
            return live.message != nil ? "Stays on while a message is up." : live.props.isEmpty ? nil : "Stays on while an overlay is up."
        case .control:
            let status = ControlServices.shared.status
            if ControlServices.serviceNames.contains(where: { $0 != "MIDI" && (status[$0] ?? "").hasPrefix("Listening") }) { return "Stays on while other apps can control this one." }
            // Churchfront Sync isn't one of those services, and lets other computers in by the same switch.
            if show.control.allowRemoteControl, show.control.syncEnabled { return "Stays on while other computers can control this one." }
            return Self.answersMIDI(show) && (status["MIDI"] ?? "").hasPrefix("Listening") ? "Stays on while it is listening to a controller." : nil
        case .streaming:
            let b = Broadcast.shared
            return b.streaming ? "Stays on while you are streaming." : b.recording ? "Stays on while you are recording."
                : b.enabled ? "Stays on while this Mac is set to send the stream." : nil
        case .timers: return show.timers.first { live.timers[$0.id]?.running == true }.map { "Stays on while \($0.name) is running." }
        case .looks:
            // Another look than the usual one has to be changed back, so its menu stays.
            guard let usual = show.looks.first, let now = show.look(show.lookID), now.id != usual.id else { return nil }
            return "Stays on until the look is \(usual.name) again."
        case .tracks:
            if let app = (PlaybackSync.shared.peers + PlaybackSync.shared.directors).first { return "Stays on while the slides follow \(app)." }
            return Self.follows(show.control) ? "Stays on while the slides follow the band." : nil
        case .music:
            guard AudioDeck.shared.playing != nil, let id = AudioDeck.shared.playlistID, let p = show.audioPlaylists.first(where: { $0.id == id }) else { return nil }
            return "Stays on while \(p.name) is playing."
        // Hiding the page would hide the switch that takes this back.
        case .claude: return Connector.actsWithoutAsking ? "Stays on while Claude may act without asking." : nil
        case .chords, .services, .macros: return nil
        }
    }

    // MARK: What a library uses

    /// What the first choice reads from this Mac rather than from the library.
    struct Mac { var streaming = false, services = false, cues = false, clockBar: Bool? = nil }

    static func thisMac() -> Mac {
        let d = UserDefaults.standard
        return Mac(streaming: d.bool(forKey: "broadcastEnabled") || !(d.string(forKey: "broadcastCustomServer") ?? "").isEmpty
                       || !(d.string(forKey: "broadcastInput") ?? "").isEmpty,
                   services: Keychain.has(PlanningCenter.secretKey) || Keychain.has(PraiseCharts.tokenKey),
                   cues: d.bool(forKey: "cueStackPanel"),
                   clockBar: d.object(forKey: "clockBar") as? Bool)
    }

    /// What every service runs on, and everything a library has more of than the samples it came with.
    static func inUse(_ show: ShowConfig, _ presentations: [Presentation], on mac: Mac) -> Set<Feature> {
        var out = Feature.everyWeek
        let samples = Defaults.show(), c = show.control
        func use(_ f: Feature, when yes: Bool) { if yes { out.insert(f) } }

        use(.stage, when: show.screens.contains { $0.role == .stage && $0.enabled && $0.output != .none } || show.stageLayouts.count > 1)
        use(.timers, when: show.timers.contains { t in !samples.timers.contains { $0.name == t.name && $0.kind == t.kind && $0.duration == t.duration && $0.cues == t.cues } } || !show.serviceTimes.isEmpty)
        use(.messages, when: show.messages.contains { m in !samples.messages.contains { $0.name == m.name && $0.template == m.template } }
            || show.props.contains { p in !samples.props.contains { $0.name == p.name && $0.elements.map(\.text) == p.elements.map(\.text) } })
        use(.looks, when: show.looks.count > samples.looks.count || show.looks.contains { l in !samples.looks.contains { $0.name == l.name } })
        use(.music, when: show.audioPlaylists.contains { !$0.tracks.isEmpty })
        use(.walls, when: !show.canvases.isEmpty || show.screens.contains { isCard($0.output) })
        use(.control, when: answersMIDI(show) || !c.midiSources.isEmpty || c.rossTalkEnabled || c.tcpEnabled || c.udpEnabled || c.oscEnabled
            || c.httpEnabled || c.proPresenterAPIEnabled || c.allowRemoteControl)
        use(.tracks, when: follows(c) || !c.directorAddress.isEmpty || !show.directorLinks.isEmpty)
        use(.streaming, when: mac.streaming)
        use(.services, when: mac.services || mac.cues)

        let sampleSlides = Defaults.presentations(themes: samples.themes).map(Marks.init)
        let own = presentations.filter { !sampleSlides.contains(Marks($0)) }
        use(.chords, when: own.contains { !$0.arrangements.isEmpty || $0.groups.contains { $0.slides.contains { $0.chords != nil } } })
        use(.tracks, when: own.contains { !$0.timeline.isEmpty })
        // Off unless it was asked for, whatever the slides hold: a time already on a slide still counts, and shows on it.
        use(.timed, when: mac.clockBar ?? false)

        // What the library's own macros, slides and triggers do: a slide that starts a timer needs the timers.
        let macros = show.macros.filter { m in !samples.macros.contains { $0.name == m.name && $0.actions.map(\.category) == m.actions.map(\.category) } }
        let actions = macros.flatMap(\.actions) + show.mappings.map(\.action) + own.flatMap { $0.groups.flatMap { $0.slides.flatMap(\.actions) } }
        for a in actions {
            switch a {
            case .setLook: out.insert(.looks)
            case .setStageLayout, .stageMessage, .hideStageMessage: out.insert(.stage)
            case .toggleProp, .showMessage, .hideMessage: out.insert(.messages)
            case .startTimer, .stopTimer, .resetTimer: out.insert(.timers)
            case .playAudioPlaylist, .nextTrack: out.insert(.music)
            case .canvasMedia, .spanCanvas: out.insert(.walls)
            case .sendMIDI, .sendTCP, .sendUDP, .sendOSC, .sendRossTalk, .http: out.insert(.control)
            default: break
            }
        }
        return out
    }

    /// What tells a song the library came with, left as it was, from one the church has worked on.
    private struct Marks: Equatable {
        var name: String, arrangements: [String], chords: [String?], times: [Double?], actions: [[Action]]
        init(_ p: Presentation) {
            let slides = p.groups.flatMap(\.slides)
            name = p.name; arrangements = p.arrangements.map(\.name); chords = slides.map(\.chords)
            times = slides.map(\.autoAdvance); actions = slides.map(\.actions)
        }
    }

    /// The slide or the announcement that is on has a time of its own.
    private static var changesByItself: Bool {
        let live = Live.shared
        return [live.slide, live.announcement].contains { cue in cue.flatMap { live.playSlide($0) }?.slide.autoAdvance != nil }
    }

    /// Something is set to happen when a note comes in. Listening alone isn't it: every new library listens.
    private static func answersMIDI(_ s: ShowConfig) -> Bool {
        s.control.midiEnabled && (s.control.midiMap.enabled || !s.mappings.isEmpty || s.control.midiSectionsEnabled)
    }

    private static func follows(_ c: ControlSettings) -> Bool { c.guideEnabled || c.vocalEnabled || c.midiSectionsEnabled || c.proPresenterFollow }

    private static func isCard(_ t: OutputTarget) -> Bool {
        switch t { case .decklink, .decklinkFillKey, .decklinkGroup: true; default: false }
    }
}

/// Menu items and buttons that go when their feature is off. A view of its own, so a menu follows the switch.
struct IfUsed<Content: View>: View {
    var feature: Feature
    @ViewBuilder var content: Content
    init(_ feature: Feature, @ViewBuilder content: () -> Content) { self.feature = feature; self.content = content() }
    var body: some View { if WhatWeUse.on(feature) { content } }
}

/// Moves the window off a tab or tool as its feature goes, a moment later than the press when it was still at work.
struct FeatureWatch: View {
    var body: some View {
        // As the window opens too: what it opens on may belong to a feature that is off.
        Color.clear.onChange(of: WhatWeUse.shared.on, initial: true) { UIState.shared.fitToWhatWeUse() }
    }
}
