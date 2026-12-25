import Foundation
import AVFoundation
import Observation

/// What is on the screens right now, and every way of changing it.
/// Buttons, slides, macros, MIDI, RossTalk, TCP, UDP, OSC and HTTP all end in `perform`.
@MainActor
@Observable
final class Live {
    /// Stage layouts put up by a slide or a command, by stage screen; a look clears them.
    var stageLayouts: [UUID: UUID] = [:]
    static let shared = Live()

    struct Cue: Hashable, Codable {
        var presentationID: UUID
        var index: Int
        var playlistID: UUID? = nil
        var itemIndex: Int? = nil
    }

    struct LiveMessage: Hashable, Codable {
        var id: UUID
        var text: String
    }

    struct TimerRun: Hashable, Codable {
        var running = false
        var startedAt: Date? = nil
        var banked: Double = 0              // seconds counted before the last start
        var target: Date? = nil             // the service a next-service countdown counts to, picked when it starts
    }

    // Layers
    var slide: Cue? = nil {
        didSet {
            guard slide != oldValue else { return }
            // The slide that left, for the video outputs' build out.
            leftSlide = oldValue; leftSlideShownAt = slideShownAt; slideLeftAt = Date()
            slideShownAt = Date(); slideClicks = []
            if slide != nil { replacedSlide = nil; playedAt = nil }
            // The next slide's pictures are read now, so Next never waits for a file.
            if slide != nil, let next = nextSlide { PicturesAhead.shared.open(presentation(for: step(from: slide, by: 1, crossItems: true)), first: next.slide) }
            if slide?.playlistID != oldValue?.playlistID || slide?.presentationID != oldValue?.presentationID { ServicePictures.shared.changed() }
        }
    }
    /// The service item whose picture, video or sound went on last, with no slide live since. Next goes on from it.
    private(set) var playedAt: Place? = nil
    /// The slide replaced by media that is in no service (played from the media bin). Next goes on from it.
    private(set) var replacedSlide: Cue? = nil
    /// The operator opened a presentation after the media went on: Next starts that one.
    private var openedSince = false
    @ObservationIgnored var leftSlide: Cue? = nil
    @ObservationIgnored var leftSlideShownAt = Date.distantPast
    @ObservationIgnored var slideLeftAt = Date.distantPast
    /// Next presses taken by the live slide's On Each Next builds, each with its time.
    var slideClicks: [Date] = []
    var announcement: Cue? = nil { didSet { if announcement != oldValue { announceShownAt = Date(); ServicePictures.shared.changed() } } }
    /// When each layer's slide went live, for text builds.
    @ObservationIgnored var slideShownAt = Date.distantPast
    @ObservationIgnored var announceShownAt = Date.distantPast
    var media: MediaRef? = nil
    var canvasMedia: [UUID: MediaRef] = [:] { didSet { if canvasMedia != oldValue { releaseUnusedCanvasPlayers() } } }      // each canvas's own media
    var audio: MediaRef? = nil
    var props: Set<UUID> = []
    @ObservationIgnored private var propShownAt: [UUID: Date] = [:]
    var message: LiveMessage? = nil
    var stageMessage: String? = nil
    var logo = false
    var lastMacroID: UUID? = nil          // the macro run last, outlined on its tile
    var momentID: UUID? = nil             // the last moment macro run, lit in Show mode

    /// How the last change on each layer goes in: set just before the
    /// layer changes, read by the screens and outputs as they draw it.
    var slideTransitionNow = Transition(kind: .dissolve, duration: 0.4)
    var mediaTransitionNow = Transition(kind: .dissolve, duration: 0.6)
    var announceTransitionNow = Transition(kind: .dissolve, duration: 0.4)

    // What the operator is looking at, so Next with nothing live starts it.
    var focusPresentationID: UUID? = nil { didSet { if slide == nil, announcement == nil { openedSince = focusPresentationID != nil } } }
    var focusPlaylistID: UUID? = nil
    var focusItemIndex: Int? = nil

    var timers: [UUID: TimerRun] = [:]
    /// Keep quarter-second precision for cues, video and running timers. Clocks that
    /// only show seconds should not invalidate the whole view on every tick.
    private(set) var clockSecond = Date()
    var now = Date() {
        didSet {
            if Self.secondChanged(from: clockSecond, to: now) { clockSecond = now }
        }
    }

    static func secondChanged(from old: Date, to new: Date) -> Bool {
        floor(old.timeIntervalSinceReferenceDate) != floor(new.timeIntervalSinceReferenceDate)
    }
    var showScreens = true
    var activity: [String] = []            // newest last, for the control log

    /// The media layer's front player (the deck alternates two).
    var player: AVPlayer { MediaDeck.shared.current.player }
    @ObservationIgnored let audioPlayer = AVPlayer()
    @ObservationIgnored private var slideAdvance: Timer?
    @ObservationIgnored private var announceAdvance: Timer?
    @ObservationIgnored private var clock: Timer?

    var store: Store { Store.shared }

    /// Each running timer's value at the last tick, to see it pass a cue's time.
    @ObservationIgnored private var lastTimerValues: [UUID: Double] = [:]

    private func runTimerCues() {
        for def in store.show.timers where !def.cues.isEmpty {
            guard timers[def.id]?.running == true else { lastTimerValues[def.id] = nil; continue }
            let v = timerValue(def, at: now)
            defer { lastTimerValues[def.id] = v }
            guard let was = lastTimerValues[def.id] else { continue }
            for cue in def.cues {
                let passed = def.kind == .elapsed ? (was < cue.at && v >= cue.at) : (was > cue.at && v <= cue.at)
                if passed { log("timer: \(def.name) at \(Live.format(seconds: cue.at))"); run(cue.actions) }
            }
        }
    }

    init() {
        // Common modes, so countdowns and the clock keep going while a menu is open.
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.now = Date(); self?.runTimerCues() }
        }
        RunLoop.main.add(t, forMode: .common)
        clock = t
        itemOrder = Self.itemOrder(of: store.show)
    }

    // MARK: Reading the live state

    func presentation(for cue: Cue?) -> Presentation? { store.presentation(cue?.presentationID) }

    func playSlide(_ cue: Cue?) -> PlaySlide? {
        guard let cue, let p = presentation(for: cue) else { return nil }
        let o = p.ordered()
        return o.indices.contains(cue.index) ? o[cue.index] : nil
    }

    var currentSlide: PlaySlide? { playSlide(slide) }

    /// How many Next presses a slide's On Each Next builds take: the most any of its text boxes needs.
    static func clickSteps(_ s: Slide, theme: Theme) -> Int {
        s.elements.filter { $0.kind == .text }.map { e -> Int in
            let st = e.textStyle(theme.text)
            guard let a = st.animation, a.start == .onClick else { return 0 }
            return a.steps(e.text)
        }.max() ?? 0
    }

    /// The slide Next would show, for stage displays. Nil when that is a picture, a video or a sound.
    var nextSlide: PlaySlide? { announcement == nil ? playSlide(nextCue) : nil }

    /// The slide Next would show, while something is on or a service is under way.
    var nextCue: Cue? {
        guard slide != nil || announcement != nil || playedAt != nil || replacedSlide != nil, case .slide(let c)? = upNext else { return nil }
        return c
    }

    /// A place in a service.
    struct Place: Hashable { var playlist: UUID; var index: Int }

    /// What Next and Previous put on: a slide, or a service's picture, video or sound.
    enum Stop: Equatable {
        case slide(Cue), media(MediaRef, Place)
        /// The service item it is in.
        var item: Int? { switch self { case .slide(let c): c.itemIndex; case .media(_, let at): at.index } }
    }

    /// Where the service is: the item that is on, or was on last with nothing live since.
    var place: Place? {
        let cue = slide ?? announcement ?? (playedAt == nil ? replacedSlide : nil)
        guard let cue else { return playedAt }
        guard let pl = cue.playlistID, let i = cue.itemIndex else { return nil }
        return Place(playlist: pl, index: i)
    }

    /// What Next puts on, builds on the live slide aside.
    var upNext: Stop? {
        if let cue = slide ?? announcement { return stop(from: cue, by: 1) }
        if !openedSince {
            if let at = playedAt, store.playlist(at.playlist) != nil { return neighbour(of: at, dir: 1, atEnd: false) }
            // Under media from the bin, Next goes on from the slide it replaced.
            if let was = replacedSlide, playSlide(was) != nil { return stop(from: was, by: 1) }
        }
        // Nothing live: Next starts what the operator has selected.
        guard var c = focusCue() else { return nil }
        c.index = firstEnabled(in: c.presentationID, from: 0, dir: 1) ?? 0
        return .slide(c)
    }

    func timerValue(_ id: UUID?) -> Double {
        guard let id, let def = store.show.timers.first(where: { $0.id == id }) else { return 0 }
        // A stopped duration or stopwatch depends only on the time already banked.
        let needsTime = timers[id]?.running == true || def.kind == .countdownToTime || def.kind == .toNextService
        return timerValue(def, at: needsTime ? now : .distantPast)
    }

    static func format(seconds: Double) -> String {
        let neg = seconds < 0
        // Int() traps past Int.max or on NaN: a typo in a timer's minutes must not take the app down.
        let t = seconds.isFinite ? Int(min(abs(seconds), 1e12).rounded(.down)) : 0
        let h = t / 3600, m = (t % 3600) / 60, s = t % 60
        let body = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
        return neg ? "-" + body : body
    }

    // MARK: Doing things

    /// Where a presentation sits in a playlist: the remembered spot when it
    /// still holds that presentation, else its first appearance. A stale spot
    /// (the operator opened another song from the library or Ask) would
    /// otherwise fire whatever song sits there.
    func itemIndex(of pid: UUID, in playlist: UUID?, near hint: Int?) -> Int? {
        guard let pl = store.playlist(playlist) else { return nil }
        func holds(_ i: Int) -> Bool {
            if pl.items.indices.contains(i), case .presentation(let id) = pl.items[i].kind { return id == pid }
            return false
        }
        if let h = hint, holds(h) { return h }
        return pl.items.indices.first(where: holds)
    }

    /// What the control log calls an action. A service's picture, video or sound goes by its own name.
    private func title(of action: Action) -> String {
        if case .triggerPlaylistItem(let id, let i, _) = action, let pl = store.playlist(id), pl.items.indices.contains(i),
           case .media(let m) = pl.items[i].kind { return Action.playMedia(m).title }
        return action.title
    }

    /// `joining` is an action that puts something on together with what is already up: a slide's own actions, and
    /// everything in a macro after the first thing it puts on. Anything else that goes on replaces what was on.
    func perform(_ action: Action, source: String = "operator", joining: Bool = false) {
        log("\(source): \(title(of: action))")
        self.joining = joining
        defer { self.joining = false }
        // Changes that don't come from a slide use the show's transitions.
        mediaTransitionNow = store.show.mediaTransition
        slideTransitionNow = presentation(for: slide)?.slideTransition ?? store.show.slideTransition
        switch action {
        case .next:
            // A slide with On Each Next builds takes a Next for each step before it moves on.
            if let ps = currentSlide, let p = presentation(for: slide), slideClicks.count < Self.clickSteps(ps.slide, theme: store.theme(for: p)) {
                slideClicks.append(Date())
            } else {
                go(by: 1)
            }
        case .previous: go(by: -1)
        case .nextItem: goItem(by: 1)
        case .previousItem: goItem(by: -1)
        case .triggerSlide(let pid, let i):
            let item = itemIndex(of: pid, in: focusPlaylistID, near: focusItemIndex)
            trigger(Cue(presentationID: pid, index: i, playlistID: item == nil ? nil : focusPlaylistID, itemIndex: item))
        case .triggerPlaylistItem(let plid, let item, let s):
            guard let pl = store.playlist(plid), pl.items.indices.contains(item),
                  case .presentation(let pid) = pl.items[item].kind else {
                if let pl = store.playlist(plid), pl.items.indices.contains(item), case .media(let m) = pl.items[item].kind {
                    play(m, at: Place(playlist: plid, index: item))
                }
                return
            }
            applyArrangement(pl.items[item], to: pid)
            trigger(Cue(presentationID: pid, index: s, playlistID: plid, itemIndex: item))
        case .triggerGroup(let name):
            guard let cue = slide ?? announcement ?? replacedSlide ?? focusCue(), let p = presentation(for: cue) else { return }
            let o = p.ordered()
            let from = (slide ?? announcement ?? replacedSlide)?.index ?? -1
            // Exact name first ("Verse 2"), then the next group that starts
            // with it ("verse" finds the next verse).
            let exact: (PlaySlide) -> Bool = { $0.group.name.caseInsensitiveCompare(name) == .orderedSame }
            let prefix: (PlaySlide) -> Bool = { $0.group.name.lowercased().hasPrefix(name.lowercased()) }
            let firstOfGroup: (PlaySlide) -> Bool = { $0.slideIndex == 0 }
            let hit = o.first { $0.index > from && exact($0) && firstOfGroup($0) }
                ?? o.first { exact($0) && firstOfGroup($0) }
                ?? o.first { $0.index > from && prefix($0) && firstOfGroup($0) }
                ?? o.first { prefix($0) && firstOfGroup($0) }
            if let hit { trigger(Cue(presentationID: p.id, index: hit.index, playlistID: cue.playlistID, itemIndex: cue.itemIndex)) }
        case .clearAll:
            runGeneration += 1                  // macros and slide actions already running stop
            mediaTransitionNow = clearFade
            clearSlide(); clearAnnouncement(); stopMedia(); stopAudio(); playedAt = nil
            props = []; message = nil; logo = false; canvasMedia = [:]
            TestPatterns.shared.clear()
        case .clear(let layer):
            switch layer {
            case .slide: clearSlide()
            case .announcements: clearAnnouncement()
            case .media: mediaTransitionNow = clearFade; stopMedia(); canvasMedia = [:]     // the music keeps playing: Stop music is its own
            case .props: props = []
            case .messages: message = nil
            }
        case .clearToLogo:
            runGeneration += 1
            mediaTransitionNow = clearFade
            clearSlide(); clearAnnouncement(); stopMedia(); stopAudio(); props = []; message = nil; playedAt = nil
            logo = store.show.logo != nil
        case .setLook(let id):
            // A look sets the stage layouts again: a slide's stage layout lasts until the next look.
            if store.look(id) != nil { store.withoutUndo { store.editShow { $0.lookID = id } }; stageLayouts = [:] }
        case .setStageLayout(let screen, let layout):
            guard store.show.stageLayouts.contains(where: { $0.id == layout }) else { break }
            for s in store.show.screens where s.role == .stage && (screen == nil || s.id == screen) { stageLayouts[s.id] = layout }
        case .macro(let id):
            if let m = store.show.macros.first(where: { $0.id == id }) { lastMacroID = id; if m.moment { momentID = id }; run(m.actions, joining: joining) }
        case .toggleProp(let id):
            if props.contains(id) { props.remove(id) } else {
                props.insert(id)
                if let secs = store.show.props.first(where: { $0.id == id })?.autoClear, secs > 0 {
                    let shown = Date()
                    propShownAt[id] = shown
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: UInt64(secs * 1_000_000_000))
                        // Only if it is still the same showing, not one put up again since.
                        if self.propShownAt[id] == shown { self.props.remove(id) }
                    }
                }
            }
        case .showMessage(let id, let values):
            if let def = store.show.messages.first(where: { $0.id == id }) {
                message = LiveMessage(id: id, text: def.render(values))
            }
        case .hideMessage: message = nil
        case .stageMessage(let s): stageMessage = s.isEmpty ? nil : s
        case .hideStageMessage: stageMessage = nil
        case .startTimer(let id):
            var r = timers[id] ?? TimerRun()
            if !r.running { r.running = true; r.startedAt = Date() }
            if r.target == nil { r.target = nextServiceTarget(id) }
            timers[id] = r
        case .stopTimer(let id):
            var r = timers[id] ?? TimerRun()
            if r.running, let s = r.startedAt { r.banked += Date().timeIntervalSince(s) }
            r.running = false; r.startedAt = nil
            timers[id] = r
        case .resetTimer(let id):
            let wasRunning = timers[id]?.running ?? false
            timers[id] = TimerRun(running: wasRunning, startedAt: wasRunning ? Date() : nil, banked: 0, target: wasRunning ? nextServiceTarget(id) : nil)
        case .playMedia(let m): play(m, at: servicePlace(of: m))
        case .canvasMedia(let c, let m): playOnCanvas(c, m)
        case .spanCanvas(let c, let on):
            Store.shared.editShow { s in
                if let i = s.canvases.firstIndex(where: { $0.id == c }) { s.canvases[i].spans = on ?? !s.canvases[i].spans }
            }
            if let cv = Store.shared.canvas(c) { log("\(cv.name): " + (cv.spans ? "media across its screens" : "each screen its own media")) }
        case .pauseMedia: MediaDeck.shared.pause(); AudioDeck.shared.pause()
        case .resumeMedia:
            if media?.kind == .video { MediaDeck.shared.resume() }
            if audio != nil { AudioDeck.shared.resume() }
        case .playAudioPlaylist(let id):
            if let first = store.show.audioPlaylists.first(where: { $0.id == id })?.tracks.first { makeWay(for: first, at: nil) }
            AudioDeck.shared.play(playlist: id)
        case .nextTrack: AudioDeck.shared.next()
        case .stopAudio: stopAudio()
        case .wait: break                       // only meaningful inside `run`
        case .showMode(let on):
            let ui = UIState.shared
            let requested = on ?? !ui.showMode
            ui.showMode = requested
            guard ui.showMode == requested else { return }
            // Changing mode opens the slide grid on what is on air, the highlighted row, not the last one browsed
            // (Edit mode opened Build My Life while King of Kings was live).
            if let c = slide, !ui.editing, ui.presentationID != c.presentationID {
                ui.presentationID = c.presentationID
                if let pl = c.playlistID { ui.playlistID = pl; ui.itemIndex = c.itemIndex }
            }
        case .sendMIDI, .sendTCP, .sendUDP, .sendOSC, .sendRossTalk, .http:
            Outbound.shared.send(action)
        }
    }

    /// Runs actions in order; `.wait` pauses the rest. Clear all and Clear to
    /// logo stop every run already going (a macro still waiting would otherwise
    /// put things back up after the operator cleared the screens).
    ///
    /// What a run puts on after its first goes with it, for as long as that is still on. Once something else has
    /// taken its place, the rest of a macro takes the place of that, and the rest of a slide's own actions
    /// (`joining`) leaves it alone.
    func run(_ actions: [Action], joining: Bool = false) {
        var gen = runGeneration, with = joining ? takeovers : nil
        Task { @MainActor in
            for a in actions {
                guard gen == self.runGeneration else { return }
                if case .wait(let s) = a {
                    try? await Task.sleep(nanoseconds: UInt64(max(0, s) * 1_000_000_000))
                } else {
                    let puts = a.putsSomethingOn
                    if puts, joining, with != self.takeovers { continue }
                    perform(a, source: "macro", joining: with == self.takeovers)
                    if puts { with = self.takeovers }
                    // A run that clears goes on with the rest of its own actions.
                    if a == .clearAll || a == .clearToLogo { gen = self.runGeneration; if !joining { with = nil } }
                }
            }
        }
    }
    @ObservationIgnored private(set) var runGeneration = 0
    @ObservationIgnored private var joining = false
    /// How many times something has taken the place of what was on, so a run can tell whether what it put on still is.
    @ObservationIgnored private var takeovers = 0

    func log(_ s: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        activity.append("\(f.string(from: Date()))  \(s)")
        if activity.count > 300 { activity.removeFirst(activity.count - 300) }
    }

    // MARK: Slides

    /// Puts a slide live. One thing is on at a time: it takes off whatever else was on (`makeWay`). Moving within
    /// one presentation leaves the media and sound that are up, since those came with it.
    func trigger(_ cue: Cue) {
        guard let p = store.presentation(cue.presentationID) else { return }
        let o = p.ordered()
        guard o.indices.contains(cue.index) else { return }
        let ps = o[cue.index]
        let was = slide ?? announcement
        let follows = operatorFollows(was)
        let isNotice = p.kind == .announcement
        let fade = ps.slide.transition ?? p.slideTransition ?? store.show.slideTransition
        mediaTransitionNow = ps.slide.mediaTransition ?? p.mediaTransition ?? store.show.mediaTransition
        logo = false
        if isNotice {
            announceTransitionNow = fade
            if slide != nil { slideTransitionNow = fade; clearSlide() }
        } else {
            slideTransitionNow = fade
            if announcement != nil { clearAnnouncement() }
        }
        if !joining, was?.presentationID != p.id {
            takeovers += 1
            if ps.slide.media == nil, let up = media, !brings(p, up) { mediaTransitionNow = fade; stopMedia() }
            if let a = audio, !brings(p, a) { stopAudio(fade: Self.handOver) }
        }
        // The center follows the live presentation when the operator was
        // watching the live one (Next into the next service item, a remote,
        // a Stream Deck), but never while editing or looking at another.
        let ui = UIState.shared
        if follows, ui.presentationID != cue.presentationID {
            ui.presentationID = cue.presentationID
            if let pl = cue.playlistID { ui.playlistID = pl; ui.itemIndex = cue.itemIndex }
        }
        if isNotice { announcement = cue; playedAt = nil; replacedSlide = nil } else { slide = cue }
        focusPresentationID = cue.presentationID
        if let pl = cue.playlistID { focusPlaylistID = pl; focusItemIndex = cue.itemIndex }
        scheduleAdvance(ps.slide, announcements: isNotice)
        if let m = ps.slide.media { playMedia(m, transition: mediaTransitionNow) }
        if let a = ps.slide.audio, !a.showsSame(as: AudioDeck.shared.playing) { playMedia(a) }
        if !ps.slide.actions.isEmpty { run(ps.slide.actions, joining: true) }
        PlaybackSync.shared.slideWentLive(cue)
    }

    /// The window is on what is live (or on what was, under media), so it moves along with it.
    private func operatorFollows(_ was: Cue?) -> Bool {
        let ui = UIState.shared
        guard !ui.editing, !(ui.simpleEditing && store.heldSlides != nil) else { return false }
        if ui.presentationID == nil || ui.presentationID == was?.presentationID { return true }
        return was == nil && (playedAt != nil || replacedSlide != nil) && !openedSince
    }

    // MARK: One thing at a time

    /// Seconds a sound takes to fade out for whatever goes on after it.
    static let handOver = 0.5

    /// Media or a sound that belongs to this presentation: one of its slides carries it or starts it.
    private func brings(_ p: Presentation, _ m: MediaRef) -> Bool {
        p.groups.contains { $0.slides.contains { s in
            s.media?.showsSame(as: m) == true || s.audio?.showsSame(as: m) == true
                || s.actions.contains { if case .playMedia(let own) = $0 { own.showsSame(as: m) } else { false } }
        } }
    }

    /// Puts a picture, a video or a sound on, in place of whatever was on.
    private func play(_ m: MediaRef, at place: Place?) {
        makeWay(for: m, at: place)
        playMedia(m)
    }

    /// Takes everything else off for media going on: the words with the media's own fade, the picture or video for
    /// a sound, the sound for a picture or video. Overlays, messages and timers sit over whatever is on and stay.
    private func makeWay(for m: MediaRef, at place: Place?) {
        guard !joining else { return }
        takeovers += 1
        let was = slide ?? announcement ?? replacedSlide
        if slide != nil { slideTransitionNow = mediaTransitionNow; clearSlide() }
        if announcement != nil { announceTransitionNow = mediaTransitionNow; clearAnnouncement() }
        if m.kind == .audio { if media != nil { stopMedia() } } else if audio != nil { stopAudio(fade: Self.handOver) }
        logo = false
        playedAt = place
        replacedSlide = place == nil ? was : nil
        openedSince = false
    }

    /// The item of the service in use that holds this file: from where the service is on, when it is in there twice.
    private func servicePlace(of m: MediaRef) -> Place? {
        guard let id = place?.playlist ?? focusPlaylistID, let pl = store.playlist(id) else { return nil }
        return itemIndex(of: m, in: pl).map { Place(playlist: id, index: $0) }
    }

    private func itemIndex(of m: MediaRef, in pl: Playlist) -> Int? {
        func isIt(_ i: Int) -> Bool {
            if case .media(let x) = pl.items[i].kind { return x.id == m.id || x.path == m.path }
            return false
        }
        let near = place.flatMap { $0.playlist == pl.id ? $0.index : nil } ?? 0
        return pl.items.indices.first(where: { $0 >= near && isIt($0) }) ?? pl.items.indices.first(where: isIt)
    }

    private func focusCue() -> Cue? {
        guard let pid = focusPresentationID else { return nil }
        return Cue(presentationID: pid, index: 0, playlistID: focusPlaylistID, itemIndex: focusItemIndex)
    }

    private func go(by delta: Int) {
        if delta > 0 { if let next = upNext { put(next) }; return }
        if let cue = slide ?? announcement { if let back = stop(from: cue, by: delta) { put(back) }; return }
        if let at = playedAt { if let back = neighbour(of: at, dir: -1, atEnd: true) { put(back) }; return }
        // Previous brings back the slide that media from the bin replaced.
        if let was = replacedSlide, playSlide(was) != nil { trigger(was) }
    }

    private func put(_ stop: Stop) {
        switch stop {
        case .slide(let c): trigger(c)
        case .media(let m, let at):
            log("on to \(m.name)")
            let ui = UIState.shared
            if ui.playlistID == at.playlist, !ui.editing, let pl = store.playlist(at.playlist), pl.items.indices.contains(at.index) {
                ui.playlistScroll = pl.items[at.index].id
            }
            play(m, at: at)
        }
    }

    /// The cue `delta` slides away, skipping disabled slides, looping or
    /// moving into the next playlist item at the ends. Nil when that is a picture, a video or a sound.
    func step(from cue: Cue?, by delta: Int, crossItems: Bool) -> Cue? {
        guard let cue, case .slide(let c)? = stop(from: cue, by: delta, crossItems: crossItems) else { return nil }
        return c
    }

    private func stop(from cue: Cue, by delta: Int, crossItems: Bool = true) -> Stop? {
        guard let p = store.presentation(cue.presentationID) else { return nil }
        let o = p.ordered()
        var i = cue.index + delta
        while o.indices.contains(i) && !o[i].slide.enabled { i += delta }
        if o.indices.contains(i) { var c = cue; c.index = i; return .slide(c) }
        if p.loops, delta > 0, let first = firstEnabled(in: p.id, from: 0, dir: 1) {
            var c = cue; c.index = first; return .slide(c)
        }
        guard crossItems, let plid = cue.playlistID, let item = cue.itemIndex else { return nil }
        return neighbour(of: Place(playlist: plid, index: item), dir: delta > 0 ? 1 : -1, atEnd: delta < 0)
    }

    /// The service item before or after a place, whatever it is: slides, a picture, a video or a sound. Headers,
    /// placeholders and presentations with no slides are passed over.
    func neighbour(of at: Place, dir: Int, atEnd: Bool) -> Stop? {
        guard let pl = store.playlist(at.playlist) else { return nil }
        var j = at.index + dir
        while pl.items.indices.contains(j) {
            switch pl.items[j].kind {
            case .presentation(let pid):
                if let count = store.presentation(pid)?.ordered().count, count > 0 {
                    let start = atEnd ? (firstEnabled(in: pid, from: count - 1, dir: -1) ?? count - 1)
                                      : (firstEnabled(in: pid, from: 0, dir: 1) ?? 0)
                    return .slide(Cue(presentationID: pid, index: start, playlistID: at.playlist, itemIndex: j))
                }
            case .media(let m): return .media(m, Place(playlist: at.playlist, index: j))
            case .header, .placeholder: break
            }
            j += dir
        }
        return nil
    }

    /// The item of this service that comes after the one that is on, for the mark in its list.
    func itemAfterLive(in pl: Playlist) -> Int? {
        guard let at = place, at.playlist == pl.id else { return nil }
        // Under media, a song opened since is what Next starts.
        if slide == nil, announcement == nil, openedSince { return nextCue.flatMap { $0.playlistID == pl.id ? $0.itemIndex : nil } }
        return neighbour(of: at, dir: 1, atEnd: false)?.item
    }

    /// Where a video that has ended goes on to: the item after it in the service the operator is in. A video that
    /// isn't an item (a slide's background) counts from the item that is on.
    func itemAfter(_ m: MediaRef) -> Place? {
        guard let id = place?.playlist ?? focusPlaylistID, let pl = store.playlist(id) else { return nil }
        guard let from = itemIndex(of: m, in: pl) ?? place?.index else { return nil }
        return neighbour(of: Place(playlist: id, index: from), dir: 1, atEnd: false)?.item.map { Place(playlist: id, index: $0) }
    }

    /// The item of this service whose picture, video or sound is on. Nil for media no item holds (a slide's own).
    func mediaItemIndex(in pl: Playlist) -> Int? {
        // A sound that goes with a slide is the slide's.
        guard let m = media ?? (slide == nil && announcement == nil ? audio : nil) else { return nil }
        return itemIndex(of: m, in: pl)
    }

    /// True for a service item that is on: its slide is live, or its picture, video or sound is playing.
    func itemOnAir(_ index: Int, in pl: Playlist) -> Bool {
        if let cue = slide ?? announcement, cue.playlistID == pl.id, cue.itemIndex == index { return true }
        return mediaItemIndex(in: pl) == index
    }

    /// Goes on from a video that has ended to the service's next item, in its place. False when there is nothing
    /// to go on to.
    @discardableResult
    func goOn(after m: MediaRef) -> Bool {
        guard let next = itemAfter(m), let pl = store.playlist(next.playlist), pl.items.indices.contains(next.index) else { return false }
        let item = pl.items[next.index]
        switch item.kind {
        case .presentation(let pid):
            guard let first = firstEnabled(in: pid, from: 0, dir: 1) else { return false }
            applyArrangement(item, to: pid)
            log("\(m.name) ended: on to \(store.presentation(pid)?.name ?? "the next item")")
            trigger(Cue(presentationID: pid, index: first, playlistID: next.playlist, itemIndex: next.index))
        case .media(let x):
            log("\(m.name) ended: on to \(x.name)")
            play(x, at: next)
        case .header, .placeholder:
            return false
        }
        return true
    }

    private func goItem(by dir: Int) {
        let selected = focusCue().flatMap { c in c.playlistID.flatMap { pl in c.itemIndex.map { Place(playlist: pl, index: $0) } } }
        let on = slide == nil && announcement == nil && openedSince ? nil : place
        guard let plid = (on ?? selected)?.playlist ?? focusPlaylistID else { return }
        let from = on ?? selected ?? Place(playlist: plid, index: dir > 0 ? -1 : (store.playlist(plid)?.items.count ?? 0))
        if let next = neighbour(of: from, dir: dir, atEnd: false) { put(next) }
    }

    private func firstEnabled(in pid: UUID, from: Int, dir: Int) -> Int? {
        guard let p = store.presentation(pid) else { return nil }
        let o = p.ordered()
        var i = from
        while o.indices.contains(i) {
            if o[i].slide.enabled { return i }
            i += dir
        }
        return nil
    }

    private func applyArrangement(_ item: PlaylistItem, to pid: UUID) {
        guard let aid = item.arrangementID, var p = store.presentation(pid), p.arrangementID != aid else { return }
        p.arrangementID = aid
        store.withoutUndo { store.update(p) }
    }

    private func scheduleAdvance(_ s: Slide, announcements: Bool) {
        let t = Timer(timeInterval: max(0.5, s.autoAdvance ?? 0), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if announcements {
                    if let next = self.step(from: self.announcement, by: 1, crossItems: false) { self.trigger(next) }
                } else {
                    self.go(by: 1)
                }
            }
        }
        // Common modes, so the announcements keep moving while a menu is open.
        if s.autoAdvance != nil { RunLoop.main.add(t, forMode: .common) }
        if announcements { announceAdvance?.invalidate(); announceAdvance = s.autoAdvance == nil ? nil : t }
        else { slideAdvance?.invalidate(); slideAdvance = s.autoAdvance == nil ? nil : t }
        if s.autoAdvance == nil { t.invalidate() }
    }

    private func clearSlide() { slide = nil; replacedSlide = nil; slideAdvance?.invalidate() }
    private func clearAnnouncement() { announcement = nil; announceAdvance?.invalidate() }

    // MARK: Media

    /// Puts `m` on the media layer (or plays it, for audio). The same file
    /// already showing, with the same adjustments, keeps playing instead of
    /// starting over, so a background shared by a run of slides is seamless.
    func playMedia(_ m: MediaRef, transition: Transition? = nil) {
        if let transition { mediaTransitionNow = transition }
        let overlap = mediaOverlap
        if m.kind != .audio, m.showsSame(as: media) {
            if m.kind == .video { MediaDeck.shared.keep(media!) }
            return
        }
        let was = media
        switch m.kind {
        case .audio:
            audio = m
            AudioDeck.shared.play(m)
            return
        case .video:
            MediaDeck.shared.start(m, overlap: overlap) { [weak self] ended in
                guard let self, self.media?.id == ended.id else { return }
                // A video set to go on does so; with nothing to go on to, it clears like any other.
                if ended.endBehavior == .next, self.goOn(after: ended) { return }
                self.mediaTransitionNow = self.store.show.mediaTransition
                self.stopMedia()
            }
            media = m
        case .image, .color:
            if was?.kind == .video { MediaDeck.shared.stop(after: overlap) }
            media = m
        case .camera:
            if was?.kind == .video { MediaDeck.shared.stop(after: overlap) }
            media = m
            CameraFeed.shared.start(m)
        case .ndi:
            if was?.kind == .video { MediaDeck.shared.stop(after: overlap) }
            media = m
            NDIFeed.shared.start(m)
        case .window:
            if was?.kind == .video { MediaDeck.shared.stop(after: overlap) }
            media = m
            WindowFeed.shared.start(m)
        }
        // The old camera or NDI source keeps running until the new picture has come in over it.
        if was?.kind == .camera, m.kind != .camera { later(overlap) { if self.media?.kind != .camera { CameraFeed.shared.stop() } } }
        if was?.kind == .ndi, m.kind != .ndi { later(overlap) { if self.media?.kind != .ndi { NDIFeed.shared.stop() } } }
        if was?.kind == .window, !m.showsSame(as: was) { later(overlap) { if self.media?.kind != .window { WindowFeed.shared.stop() } } }
    }

    /// How long the old media keeps running under the new: the longest media fade any screen uses.
    var mediaOverlap: Double {
        let own = store.show.screens.filter { $0.enabled }.compactMap { $0.mediaTransition?.seconds }.max() ?? 0
        return max(mediaTransitionNow.seconds, own)
    }

    func stopMedia() {
        let overlap = mediaOverlap
        let was = media
        media = nil
        if was?.kind == .video { MediaDeck.shared.stop(after: overlap) }
        if was?.kind == .camera { later(overlap) { if self.media?.kind != .camera { CameraFeed.shared.stop() } } }
        if was?.kind == .ndi { later(overlap) { if self.media?.kind != .ndi { NDIFeed.shared.stop() } } }
        if was?.kind == .window { later(overlap) { if self.media?.kind != .window { WindowFeed.shared.stop() } } }
    }

    /// Clearing media always fades it out (a dissolve, as long as the show's
    /// media transition, at least half a second), whatever brings media in.
    var clearFade: Transition {
        let t = store.show.mediaTransition
        return Transition(kind: .dissolve, duration: max(0.5, t.kind == .cut ? 0.6 : t.seconds))
    }

    private func later(_ seconds: Double, _ body: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 0.15) { MainActor.assumeIsolated { body() } }
    }

    func stopAudio(fade: Double = 1.5) {
        if AudioDeck.shared.playing != nil { AudioDeck.shared.stop(fade: fade) }
        audio = nil
    }

    /// Seconds left in the playing video, for stage displays.
    var videoRemaining: Double? {
        guard media?.kind == .video, let item = player.currentItem else { return nil }
        let d = item.duration.seconds, t = player.currentTime().seconds
        guard d.isFinite, t.isFinite else { return nil }
        _ = now
        return max(0, d - t)
    }

    // MARK: Keeping cues on their slide and playlist item when things are edited

    /// A cue holds a play order index. When the live presentation changes (a slide
    /// pasted, duplicated or deleted, a group moved, the arrangement changed, a
    /// Director sync), the live slide is found again by its id and occurrence, so
    /// the screens stay on the same words. When that slide is gone the index is
    /// kept, clamped to the presentation's length: the screens show the slide now
    /// in its place rather than going blank in the middle of a song.
    func presentationChanged(from old: Presentation, to new: Presentation) {
        guard old.id == new.id else { return }
        func remap(_ cue: Cue?) -> Cue? {
            guard var c = cue, c.presentationID == new.id else { return cue }
            let o = new.ordered()
            if let (sid, occ) = old.occurrence(at: c.index) {
                let hits = o.filter { $0.slide.id == sid }.map(\.index)
                if hits.indices.contains(occ) { c.index = hits[occ]; return c }
                if let first = hits.first { c.index = first; return c }
            }
            if !o.isEmpty { c.index = min(max(0, c.index), o.count - 1) }
            return c
        }
        if let c = remap(slide), c != slide {
            let shown = slideShownAt                 // the same words: no build again
            slide = c
            slideShownAt = shown
        }
        if let c = remap(announcement), c != announcement {
            let shown = announceShownAt
            announcement = c
            announceShownAt = shown
        }
    }

    /// Each playlist's item ids in order, as of the last change, so an index can
    /// be followed to its item when a playlist is reordered.
    @ObservationIgnored private var itemOrder: [UUID: [UUID]] = [:]
    private static func itemOrder(of show: ShowConfig) -> [UUID: [UUID]] {
        Dictionary(show.playlists.map { ($0.id, $0.items.map(\.id)) }, uniquingKeysWith: { a, _ in a })
    }

    /// After any change to the show: playlist item indexes (the live cues, the
    /// operator's focus, the open item) follow their item by id. An item that is
    /// gone falls back to the presentation's first appearance in the playlist.
    func playlistsChanged() {
        let now = Self.itemOrder(of: store.show)
        defer { itemOrder = now }
        guard now != itemOrder else { return }
        func fix(_ pl: UUID?, _ index: Int?, presentation pid: UUID?) -> Int? {
            guard let pl, let index, let old = itemOrder[pl], old.indices.contains(index), let new = now[pl] else { return index }
            if let j = new.firstIndex(of: old[index]) { return j }
            if let pid, let j = itemIndex(of: pid, in: pl, near: nil) { return j }
            return new.isEmpty ? nil : min(index, new.count - 1)
        }
        if var c = slide, c.itemIndex != nil {
            c.itemIndex = fix(c.playlistID, c.itemIndex, presentation: c.presentationID)
            if c != slide { let shown = slideShownAt; slide = c; slideShownAt = shown }
        }
        if var c = replacedSlide, c.itemIndex != nil {
            c.itemIndex = fix(c.playlistID, c.itemIndex, presentation: c.presentationID)
            if c != replacedSlide { replacedSlide = c }
        }
        if let at = playedAt, let i = fix(at.playlist, at.index, presentation: nil), i != at.index { playedAt?.index = i }
        if var c = announcement, c.itemIndex != nil {
            c.itemIndex = fix(c.playlistID, c.itemIndex, presentation: c.presentationID)
            if c != announcement { let shown = announceShownAt; announcement = c; announceShownAt = shown }
        }
        let ui = UIState.shared
        let uiIndex = fix(ui.playlistID, ui.itemIndex, presentation: ui.presentationID)
        let focus = fix(focusPlaylistID, focusItemIndex, presentation: focusPresentationID)
        if uiIndex != ui.itemIndex { ui.followReorderedItem(uiIndex) }      // sets the focus too
        if focus != focusItemIndex { focusItemIndex = focus }
    }
}
