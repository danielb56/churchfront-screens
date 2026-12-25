import SwiftUI
import AppKit
import AVFoundation

/// One line of the Ready list: what was looked at, how it is, and the button that puts it right.
struct ReadyItem: Identifiable, Equatable {
    enum Fix: Equatable {
        case outputs, screens, screenOn(UUID), open(UUID), nextWeek(UUID), items([UUID], in: UUID), files, download([String]), split([UUID: [UUID]], in: UUID), sound, audio, follow
    }
    var id: String
    var ok: Bool
    var title: String
    var detail = ""
    var button: String? = nil
    var fix: Fix? = nil
}

/// What to look at before a service: the screens, the open service and everything in it, the stream, and the sound.
/// Each check reads and changes nothing; only a press of its button does.
@MainActor
enum ReadyCheck {
    /// Everything looked at now, the follower asked how it is first.
    static func look(at pl: Playlist?) async -> [ReadyItem] {
        let screens = Store.shared.show.screens.filter { $0.enabled && $0.content != nil }
        var follower: SpeakerFollow.State?
        if screens.contains(where: { $0.content == .notes }) {
            await SpeakerFollow.shared.ask()
            follower = SpeakerFollow.shared.state
        }
        if let pl { await prepare(pl, screens: screens) }
        // Stopped part way, what is left would be laid out here, on the main thread, for an answer nobody takes.
        guard !Task.isCancelled else { return [] }
        // It may have been changed or deleted meanwhile.
        return items(for: pl.flatMap { Store.shared.playlist($0.id) }, follower: follower)
    }

    /// Every check for a service, in the order things go wrong most. `follower` is what the follower beside OBS last said.
    static func items(for pl: Playlist?, today: Date = Date(), outputsOn: Bool? = nil, connected: (String) -> Bool = ScreenUse.isConnected,
                      feeds: ((ScreenConfig) -> Feed)? = nil, follower: SpeakerFollow.State? = nil) -> [ReadyItem] {
        let store = Store.shared
        var out: [ReadyItem] = []
        let on = outputsOn ?? Live.shared.showScreens
        if !on {
            out.append(ReadyItem(id: "outputs", ok: false, title: "Outputs are off", detail: "Nothing reaches the room or the stream.", button: "Turn on", fix: .outputs))
        }
        out += screens(store.show.screens, connected: connected)
        if let pl {
            if let d = day(pl, others: store.show.playlists, past: pastIDs(store.show), today: today) { out.append(d) }
            out += contents(pl)
        } else {
            out.append(ReadyItem(id: "service", ok: false, title: "No service is open"))
        }
        out += stream(store.show.screens.filter { $0.enabled && $0.content != nil }, in: pl, feeds: on ? feeds ?? feed : { _ in .elsewhere }, follower: follower)
        let sound = AudioOutput.shared
        out.append(sound.missing
            ? ReadyItem(id: "sound", ok: false, title: "\(sound.chosenName) isn't connected", detail: "Sound goes to \(sound.defaultName) until it is.", button: "Choose", fix: .audio)
            : ReadyItem(id: "sound", ok: true, title: "Sound goes to \(sound.chosenName.isEmpty ? sound.defaultName : sound.chosenName)", button: "Test", fix: .sound))
        return out
    }

    // MARK: Screens

    /// A display that is really a tablet or a phone: handy for a practice, and easily left chosen.
    static func isTablet(_ name: String) -> Bool {
        let n = name.lowercased()
        return ["ipad", "iphone", "sidecar", "opendisplay", "airplay", "tablet"].contains { n.contains($0) }
    }

    static func screens(_ all: [ScreenConfig], connected: (String) -> Bool, heldBack: (String) -> Bool = ScreenUse.isHeldBack) -> [ReadyItem] {
        let used = all.filter { $0.enabled && $0.content == nil && $0.output != .none }
        var out: [ReadyItem] = []
        if !used.contains(where: { $0.role == .audience }) {
            // One that is set up and only turned off is said by name, as Show says it.
            if let off = all.first(where: { !$0.enabled && $0.role == .audience && $0.content == nil && $0.output != .none }) {
                out.append(ReadyItem(id: "room", ok: false, title: "\(off.name) is turned off", detail: "The room sees nothing until it is turned on.", button: "Turn it on", fix: .screenOn(off.id)))
            } else {
                out.append(ReadyItem(id: "room", ok: false, title: "No screen is set up for the room", detail: "Choose the display everyone looks at.", button: "Choose", fix: .screens))
            }
        }
        for s in used {
            if s.output == .window, s.role == .audience {
                out.append(ReadyItem(id: s.id.uuidString, ok: false, title: "\(s.name) is in a window on this Mac", detail: "That isn't the projector.", button: "Choose", fix: .screens))
            }
            guard case .display(let stored) = s.output else { continue }
            let name = DisplayInfo.name(of: stored)
            if !connected(stored) {
                out.append(ReadyItem(id: s.id.uuidString, ok: false, title: "\(s.name) isn't connected", detail: "It is set to \(name). Check its power and its cable.", button: "Choose", fix: .screens))
            } else if heldBack(stored) {
                out.append(ReadyItem(id: s.id.uuidString, ok: false, title: "\(s.name) isn't showing", detail: "\(name) has this window on it, so it is left free. Choose another display, or this one again to cover it.", button: "Choose", fix: .screens))
            } else if s.role == .audience, isTablet(name) {
                out.append(ReadyItem(id: s.id.uuidString, ok: false, title: "\(s.name) is on \(name)", detail: "That isn't the projector.", button: "Choose", fix: .screens))
            } else {
                out.append(ReadyItem(id: s.id.uuidString, ok: true, title: "\(s.name) is connected", detail: name))
            }
        }
        return out
    }

    // MARK: The service

    static func pastIDs(_ show: ShowConfig) -> Set<UUID> { Set(show.playlistFolders.filter { $0.name == NextWeek.folder }.flatMap(\.items)) }

    /// Whether the open service is today's. On a day with no service nothing is wrong: it just says what is open.
    static func day(_ pl: Playlist, others: [Playlist], past: Set<UUID>, today: Date) -> ReadyItem? {
        let cal = Calendar.current, start = cal.startOfDay(for: today)
        func isToday(_ p: Playlist) -> Bool { p.date.map { cal.isDate($0, inSameDayAs: today) } ?? false }
        func sameWeekday(_ p: Playlist) -> Bool { p.date.map { cal.component(.weekday, from: $0) == cal.component(.weekday, from: today) } ?? false }
        if isToday(pl) { return ReadyItem(id: "day", ok: true, title: "Today's service is open", detail: pl.name) }
        let live = others.filter { $0.id != pl.id && !past.contains($0.id) }
        // One dated today, or else the newest of this weekday's from before. One already held is neither.
        let held = past.contains(pl.id)
        if let mine = live.first(where: isToday) ?? (sameWeekday(pl) && !held ? nil : live.filter(sameWeekday).max { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }.flatMap { ($0.date ?? start) < start ? $0 : nil }) {
            return ReadyItem(id: "day", ok: false, title: "\(pl.name) is open, not today's service", detail: "Today's is \(mine.name).", button: "Open it", fix: .open(mine.id))
        }
        guard let d = pl.date else { return ReadyItem(id: "day", ok: true, title: "\(pl.name) is open") }
        if sameWeekday(pl), d < start, !held {
            return ReadyItem(id: "day", ok: false, title: "\(pl.name) is still last time's", detail: "It is dated \(NextWeek.dayText(d)).", button: "Start next", fix: .nextWeek(pl.id))
        }
        return ReadyItem(id: "day", ok: true, title: "\(pl.name) is open", detail: NextWeek.dayText(d))
    }

    /// Its empty slots, its files, and a graphic left from another week.
    static func contents(_ pl: Playlist, onlineOnly: (String) -> Bool = OnlineFiles.isOnlineOnly) -> [ReadyItem] {
        let store = Store.shared
        var out: [ReadyItem] = []
        if pl.items.allSatisfy(\.isHeader) {
            out.append(ReadyItem(id: "empty", ok: false, title: "Nothing is in the service yet", detail: "Add its songs, readings, notes and pictures."))
        }
        let empty = pl.items.indices.filter { i in
            switch pl.items[i].kind {
            case .placeholder: true
            case .presentation(let id): store.presentation(id)?.ordered().isEmpty ?? true
            default: false
            }
        }
        if !empty.isEmpty {
            out.append(ReadyItem(id: "slots", ok: false, title: "\(count(empty.count, "empty slot")) in the service", detail: empty.map { slotName(pl.items[$0]) }.joined(separator: ", "),
                                 button: "Go to \(empty.count == 1 ? "it" : "them")", fix: .items(empty.map { pl.items[$0].id }, in: pl.id)))
        }
        if let i = oldGraphic(in: pl), case .media(let m) = pl.items[i].kind {
            out.append(ReadyItem(id: "graphic", ok: false, title: "The graphic \(m.shortName) is from another day", detail: "This service is \(pl.date.map(NextWeek.dayText) ?? "undated").",
                                 button: "Go to it", fix: .items([pl.items[i].id], in: pl.id)))
        }
        func named(_ paths: [String]) -> String {
            let names = paths.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension }
            return names.prefix(3).joined(separator: ", ") + (paths.count > 3 ? " and \(paths.count - 3) more" : "")
        }
        let files = MediaCheck.files(in: pl), gone = files.filter { !MediaCheck.exists($0) }.sorted()
        let online = files.filter { !gone.contains($0) && onlineOnly($0) }.sorted()
        if !gone.isEmpty {
            // Every file kept in a service goes at once when that service is signed out, so that is the first thing to look at.
            let keeper = gone.lazy.compactMap(OnlineFiles.keeper).first
            out.append(ReadyItem(id: "files", ok: false, title: "\(count(gone.count, "file")) can't be found",
                                 detail: named(gone) + (keeper.map { ". Check that \($0) is open and signed in on this Mac." } ?? ""),
                                 button: "Find \(gone.count == 1 ? "it" : "them")", fix: .files))
        }
        if !online.isEmpty {
            let coming = online.filter(OnlineFiles.shared.fetching.contains), stuck = online.contains(where: OnlineFiles.shared.failed.contains)
            let keeper = online.lazy.compactMap(OnlineFiles.keeper).first ?? "the internet"
            out.append(ReadyItem(id: "online", ok: false, title: coming.count == online.count ? "\(count(online.count, "file")) downloading from \(keeper)" : "\(count(online.count, "file")) still only in \(keeper)",
                                 detail: named(online) + (coming.count == online.count ? "" : stuck ? ". It couldn't be downloaded: check the internet and that \(keeper) is signed in." : ". Download before the service, or it waits for the internet when it is played."),
                                 button: coming.count == online.count ? nil : stuck ? "Try again" : "Download", fix: coming.count == online.count ? nil : .download(online)))
        }
        if gone.isEmpty, online.isEmpty, !files.isEmpty {
            out.append(ReadyItem(id: "files", ok: true, title: "Every picture, video and sound is here", detail: "\(count(files.count, "file")) checked"))
        }
        return out
    }

    private static func slotName(_ item: PlaylistItem) -> String {
        switch item.kind {
        case .placeholder(let n): n
        case .presentation(let id): item.label ?? Store.shared.presentation(id)?.name ?? "A song that was deleted"
        default: ""
        }
    }

    /// The day in a file name that is nothing but one, year first: 261230 is 30 December 2026. A weekly sermon graphic
    /// is saved that way, so last week's can be told from this week's.
    static func dayNamed(_ name: String) -> Date? {
        guard name.count == 6, name.allSatisfy(\.isNumber), let n = Int(name) else { return nil }
        let parts = DateComponents(year: 2000 + n / 10000, month: n / 100 % 100, day: n % 100)
        guard parts.isValidDate(in: .current) else { return nil }
        return Calendar.current.date(from: parts)
    }

    /// The item with a graphic named for another day than the service's.
    static func oldGraphic(in pl: Playlist) -> Int? {
        guard let date = pl.date else { return nil }
        let named = pl.items.indices.filter { if case .media(let m) = pl.items[$0].kind, dayNamed(m.shortName) != nil { return true } else { return false } }
        // This week's is there as well: the other was left on purpose.
        func isThis(_ i: Int) -> Bool { if case .media(let m) = pl.items[i].kind, let d = dayNamed(m.shortName) { return Calendar.current.isDate(d, inSameDayAs: date) } else { return false } }
        return named.contains(where: isThis) ? nil : named.first
    }

    // MARK: The stream

    /// How a feed for OBS is going.
    enum Feed: Equatable {
        case received, waiting, noOBS, notSent(String)
        /// Shown on a display or sent another way, or the outputs are off: nothing OBS is asked about.
        case elsewhere
    }

    static func feed(_ s: ScreenConfig) -> Feed {
        if s.output == .none { return .notSent("It has no output. Choose one in Screens.") }
        guard case .ndi = s.output else { return .elsewhere }
        let out = NDIOutputs.shared
        guard out.running[s.id] != nil else { return .notSent(out.lastError ?? "Turn it on in Screens.") }
        if out.receivers(of: s.id) > 0 { return .received }
        // OBS only takes a feed while a scene with it is up, so none being taken isn't a fault by itself.
        return NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "com.obsproject.obs-studio" } ? .waiting : .noOBS
    }

    static func stream(_ screens: [ScreenConfig], in pl: Playlist?, feeds: (ScreenConfig) -> Feed, follower: SpeakerFollow.State?) -> [ReadyItem] {
        guard !screens.isEmpty else { return [] }
        var out: [ReadyItem] = []
        func name(_ s: ScreenConfig) -> String { s.content == .notes ? "notes" : "verse bar" }
        let states = screens.map { ($0, feeds($0)) }.filter { $0.1 != .elsewhere }
        for case (let s, .notSent(let why)) in states { out.append(ReadyItem(id: "feed." + s.id.uuidString, ok: false, title: "The \(name(s)) \(s.content == .notes ? "aren't" : "isn't") being sent to OBS", detail: why, button: "Screens", fix: .screens)) }
        let sent = states.filter { if case .notSent = $0.1 { false } else { true } }
        let names = sent.map { name($0.0) }.joined(separator: " and "), many = sent.count > 1 || sent.first?.0.content == .notes
        let shut = sent.contains { $0.1 == .noOBS }
        if shut {
            out.append(ReadyItem(id: "obs", ok: false, title: "OBS isn't open", detail: "The \(names) \(many ? "go" : "goes") to the stream through it."))
        } else if !sent.isEmpty {
            out.append(sent.allSatisfy { $0.1 == .received } ? ReadyItem(id: "obs", ok: true, title: "OBS is receiving the \(names)")
                       : ReadyItem(id: "obs", ok: true, title: "OBS is open", detail: "It takes the \(names) when a scene with \(many ? "them" : "it") is up."))
        }
        if let pl {
            let long = tooLong(pl, screens: screens)
            if long.total > 0 {
                let n = long.slides.values.reduce(0) { $0 + $1.count }
                let title = "\(count(n, "slide")) too long for the stream"
                if let first = long.stuck.first {
                    let there = pl.items.filter { if case .presentation(let id) = $0.kind { return long.stuck.contains { $0.presentation == id } } else { return false } }
                    let more = long.stuck.count - 1
                    out.append(ReadyItem(id: "stuck", ok: false, title: "\(count(long.stuck.count, "slide")) won't show well on the stream",
                                         detail: "\(Store.shared.presentation(first.presentation)?.name ?? ""): \(first.why)" + (more > 0 ? " And \(more) more." : ""),
                                         button: "Go to \(there.count == 1 ? "it" : "them")", fix: .items(there.map(\.id), in: pl.id)))
                }
                if n == 0 {
                    if long.stuck.isEmpty { out.append(ReadyItem(id: "fits", ok: true, title: "Every note and verse fits the stream", detail: count(long.total, "slide"))) }
                } else if long.slides.keys.allSatisfy(isOn) {
                    out.append(ReadyItem(id: "fits", ok: false, title: title, detail: "These slides are on the screens now. Split them once they are off."))
                } else {
                    out.append(ReadyItem(id: "fits", ok: false, title: title, detail: "Splitting makes shorter slides, for the room too.",
                                         button: "Split \(n == 1 ? "it" : "them")", fix: .split(long.slides, in: pl.id)))
                }
            }
        }
        // The follower is only spoken to while the notes are going out: without them its silence means nothing.
        if sent.contains(where: { $0.0.content == .notes }), let follower {
            switch follower {
            case .missing where shut: break     // it starts with OBS, which is said already
            case .missing: out.append(ReadyItem(id: "follow", ok: false, title: "The speaker isn't being followed", detail: "The follower starts with OBS. Open OBS, or reload it under Tools, Scripts."))
            case .nocamera: out.append(ReadyItem(id: "follow", ok: false, title: "The follower has no camera", detail: "The camera has no picture in OBS yet."))
            case .off: out.append(ReadyItem(id: "follow", ok: true, title: "Following the speaker is switched off", detail: "In OBS, under Tools, Scripts."))
            case .stopped: out.append(ReadyItem(id: "follow", ok: false, title: "Following the speaker is stopped", detail: "The camera shows its plain picture beside notes.", button: "Follow again", fix: .follow))
            case .ready, .looking, .following: out.append(ReadyItem(id: "follow", ok: true, title: "The speaker can be followed", detail: "\(SpeakerFollow.shared.shot.title) shot"))
            }
        }
        return out
    }

    /// What the feeds are set to that decides what fits.
    private struct Bar: Equatable { var notes: Bool; var wave: Bool; var left: Bool; var lines: Int? }
    /// One presentation's slides that won't fit. Working it out lays out every slide, so it is kept until the
    /// presentation or the feeds change.
    private struct Fit { var of: Presentation; var bar: Bar; var slides: [UUID] = []; var stuck: [(slide: UUID, why: String)] = []; var total = 0 }
    private static var fits: [UUID: Fit] = [:]

    private static func presentations(in pl: Playlist) -> [Presentation] {
        var seen = Set<UUID>()
        return pl.items.compactMap { item in
            guard case .presentation(let id) = item.kind, seen.insert(id).inserted else { return nil }
            return Store.shared.presentation(id)
        }
    }

    private static func bar(_ screens: [ScreenConfig]) -> Bar {
        let wave = screens.first { $0.content == .scriptureWave }, left = wave?.waveLeft == true
        return Bar(notes: screens.contains { $0.content == .notes }, wave: wave != nil, left: left, lines: left ? wave?.waveSideLines : wave?.waveLines)
    }

    private static func known(_ p: Presentation, _ bar: Bar) -> Fit? { fits[p.id].flatMap { $0.bar == bar && $0.of == p ? $0 : nil } }

    private nonisolated static func laidOut(_ p: Presentation, _ bar: Bar) -> Fit {
        var f = Fit(of: p, bar: bar)
        // A verse typed into notes is looked at for both feeds, and counted once.
        func add(_ slide: UUID, splits: Bool, why: String = "This slide is too long, and can't be split by itself.") {
            guard !f.slides.contains(slide), !f.stuck.contains(where: { $0.slide == slide }) else { return }
            if splits { f.slides.append(slide) } else { f.stuck.append((slide, why)) }
        }
        if bar.notes {
            let r = StreamNotes.check([p])
            f.total += r.total
            for x in r.findings { add(x.id, splits: x.splits) }
        }
        if bar.wave {
            let r = ScriptureWave.check([p], lines: bar.lines, left: bar.left)
            f.total += r.total
            for x in r.findings {
                switch x.kind {
                case .tooLong: add(x.slideID, splits: ScriptureWave.splitting(slide: x.slideID, in: p, lines: bar.lines, left: bar.left) != nil)
                // One left empty on purpose has nothing to show.
                case .unreadable(let why): if p.groups.contains(where: { $0.slides.contains { $0.id == x.slideID && !$0.plainText.isEmpty } }) { add(x.slideID, splits: false, why: why) }
                case .tall: break
                }
            }
        }
        return f
    }

    /// Lays out the service away from the main thread, so the window never waits for it.
    static func prepare(_ pl: Playlist, screens: [ScreenConfig]) async {
        let bar = bar(screens), all = presentations(in: pl)
        guard bar.notes || bar.wave else { return }
        let here = Set(all.map(\.id))
        fits = fits.filter { here.contains($0.key) }
        for p in all {
            guard !Task.isCancelled else { return }
            if known(p, bar) == nil { fits[p.id] = await Task.detached(priority: .utility) { laidOut(p, bar) }.value }
        }
    }

    /// The service's notes and verses that won't fit their feed, by presentation: the ones that can be split, the ones to
    /// put right by hand, and how many were looked at.
    static func tooLong(_ pl: Playlist, screens: [ScreenConfig]) -> (slides: [UUID: [UUID]], stuck: [(presentation: UUID, slide: UUID, why: String)], total: Int) {
        let bar = bar(screens)
        var out: [UUID: [UUID]] = [:], stuck: [(presentation: UUID, slide: UUID, why: String)] = [], total = 0
        for p in presentations(in: pl) {
            let f = known(p, bar) ?? laidOut(p, bar)
            fits[p.id] = f
            total += f.total
            if !f.slides.isEmpty { out[p.id] = f.slides }
            stuck += f.stuck.map { (p.id, $0.slide, $0.why) }
        }
        return (out, stuck, total)
    }

    private static func isOn(_ presentation: UUID) -> Bool {
        presentation == Live.shared.slide?.presentationID || presentation == Live.shared.announcement?.presentationID
    }

    static func count(_ n: Int, _ one: String) -> String { n == 1 ? "1 \(one)" : "\(n) \(one)s" }

    // MARK: Putting it right

    static func apply(_ fix: ReadyItem.Fix) {
        let ui = UIState.shared, store = Store.shared
        switch fix {
        case .outputs:
            Live.shared.showScreens = true; OutputWindows.shared.sync()
        case .screenOn(let id): ScreenOff.turnOn(id)
        case .follow: SpeakerFollow.shared.set(engaged: true)
        case .screens:
            ui.showReady = false; ui.showSettings(.screens)
        case .open(let id):
            guard ui.allows(.switchPlaylist), DraftExit.allow() else { return }
            ui.playlistID = id; ui.itemIndex = nil; ui.presentationID = nil
        case .nextWeek(let id):
            ui.showReady = false
            // One sheet at a time: the second opens once the first has gone.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MainActor.assumeIsolated { ui.nextWeek = id } }
        case .items(let ids, let pl):
            guard ui.allows(.editPlaylist) else { return }
            ui.showReady = false; ui.sidebar = .playlists; ui.playlistID = pl; ui.mode = .program
            ServiceSections.reveal(ids, in: pl)
            if let first = ids.first, let i = store.playlist(pl)?.items.firstIndex(where: { $0.id == first }) {
                ui.itemIndex = i; ui.serviceScroll = first
                if let item = store.playlist(pl)?.items[i], ServiceItems.hasPanel(item) { ServiceItems.openPanel(first, in: pl) }
            }
        case .files, .audio:
            ui.showReady = false; ui.showSettings(fix == .files ? .library : .sound)
        case .download(let paths): OnlineFiles.shared.fetch(paths)
        case .split(let slides, let pl):
            guard ui.allows(.editSlides), DraftExit.allow(), let service = store.playlist(pl) else { return }
            split(slides, in: service)
        case .sound: SoundTest.play()
        }
    }

    /// Splits each slide that is too long. One that is on screen now is left until it isn't, so nothing on air changes.
    @discardableResult static func split(_ slides: [UUID: [UUID]], in pl: Playlist) -> Int {
        let store = Store.shared
        let wave = store.show.screens.first { $0.enabled && $0.content == .scriptureWave }, left = wave?.waveLeft == true
        var done = 0
        for (pid, ids) in slides where !isOn(pid) {
            guard var p = store.presentation(pid) else { continue }
            for id in ids {
                // A verse by its own rules first, so each piece keeps its reference.
                if let made = ScriptureWave.splitting(slide: id, in: p, lines: left ? wave?.waveSideLines : wave?.waveLines, left: left) ?? StreamNotes.splitting(slide: id, in: p) { p = made; done += 1 }
            }
            store.update(p)
        }
        return done
    }
}

/// The checks as they stand, looked at again every few seconds while Show mode is open and at once when something they
/// read changes.
@MainActor
@Observable
final class Readiness {
    static let shared = Readiness()
    private(set) var items: [ReadyItem] = []
    var toFix: Int { items.filter { !$0.ok }.count }

    func look() async {
        let store = Store.shared
        let now = await ReadyCheck.look(at: store.playlist(UIState.shared.playlistID) ?? store.currentPlaylist)
        guard !Task.isCancelled else { return }
        if now != items { items = now }
    }

    func keepLooking() async {
        while !Task.isCancelled {
            await look()
            try? await Task.sleep(for: .seconds(15))
        }
    }

    /// What the checks read that changes under the operator's hands.
    struct Key: Equatable { var mode: UIState.Mode; var playlist: Playlist?; var screens: [ScreenConfig]; var displays: Int; var on: Bool; var open: Bool; var coming: Set<String> }
    var key: Key {
        let store = Store.shared, ui = UIState.shared
        return Key(mode: ui.mode, playlist: store.playlist(ui.playlistID) ?? store.currentPlaylist, screens: store.show.screens,
                   displays: DisplayWatch.shared.changes, on: Live.shared.showScreens, open: ui.showReady, coming: OnlineFiles.shared.fetching)
    }
}

/// In the top bar: green when a service can start, amber with how many things to fix.
struct ReadyPill: View {
    var words = true
    var ready = Readiness.shared

    var body: some View {
        let n = ready.toFix
        if !ready.items.isEmpty {
            Button { UIState.shared.showReady = true } label: {
                HStack(spacing: 6) {
                    Circle().fill(n == 0 ? Signal.success : Signal.warning).frame(width: 7, height: 7)
                    if words || n > 0 { Text(n == 0 ? "Ready" : words ? "\(n) to fix" : "\(n)").font(Signal.sans(12, .semibold)).lineLimit(1).fixedSize() }
                }
                .foregroundStyle(Signal.ink)
                .padding(.horizontal, 10).frame(height: 26)
                .background(Capsule().fill(n == 0 ? .clear : Signal.warningSoft))
                .overlay(Capsule().stroke(n == 0 ? Signal.line : Signal.warning.opacity(0.7), lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(n == 0 ? "Everything checked is ready" : "See what to fix before the service")
            .accessibilityLabel(n == 0 ? "Ready" : "\(n) to fix")
        }
    }
}

/// The list behind the pill.
struct ReadySheet: View {
    var ready = Readiness.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        // What needs a hand first, each group in the order it was checked.
        let items = ready.items.filter { !$0.ok } + ready.items.filter(\.ok)
        VStack(alignment: .leading, spacing: 0) {
            Text(ready.items.isEmpty ? "Checking…" : ready.toFix == 0 ? "Ready" : ready.toFix == 1 ? "1 thing to fix" : "\(ready.toFix) things to fix").font(Signal.display(26))
                .padding(.bottom, 14)
            // It scrolls only when there is more than fits, clear of the buttons.
            ViewThatFits(in: .vertical) {
                list(items)
                ScrollView { list(items).padding(.trailing, 18) }
            }
            .frame(maxHeight: 560)
            HStack(spacing: 10) {
                PillButton(title: "Which display is which?", height: 32) { OutputWindows.shared.identify() }
                    .help(Live.shared.onNow == nil ? "Shows a number and a name on every display for three seconds" : "Clear the screens first")
                    .disabled(Live.shared.onNow != nil).opacity(Live.shared.onNow == nil ? 1 : 0.4)
                Spacer()
                PrimaryButton(title: "Done", height: 32) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(.top, 20)
        }
        .padding(24).frame(width: 540)
        .background(Signal.surface).foregroundStyle(Signal.ink)
    }

    private func list(_ items: [ReadyItem]) -> some View {
        VStack(spacing: 0) { ForEach(items) { row($0); Hairline() } }
    }

    private func row(_ i: ReadyItem) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: i.ok ? "checkmark" : "exclamationmark.triangle").font(.system(size: 14, weight: .semibold))
                .foregroundStyle(i.ok ? Signal.success : Signal.warning).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(i.title).font(Signal.sans(14, .semibold)).fixedSize(horizontal: false, vertical: true)
                if !i.detail.isEmpty { Text(i.detail).font(Signal.sans(12)).foregroundStyle(Signal.inkMuted).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            if let b = i.button, let fix = i.fix {
                PillButton(title: b, height: 28) { ReadyCheck.apply(fix); Task { await ready.look() } }
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .contain)
    }
}

/// Two soft notes on the app's own sound output, to hear that it reaches the speakers.
@MainActor
enum SoundTest {
    private static var player: AVAudioPlayer?

    static func play() {
        guard let p = try? AVAudioPlayer(data: chime()) else { return }
        p.currentDevice = AudioOutput.shared.resolvedUID
        player = p
        p.play()
    }

    /// A WAV of an E then the G above it, each fading away, well under full level.
    static func chime(rate: Double = 44100) -> Data {
        let notes = [659.26, 783.99], each = 0.45, n = Int(rate * each) * notes.count
        var pcm = Data(capacity: n * 2)
        for i in 0..<n {
            let t = Double(i) / rate, at = t.truncatingRemainder(dividingBy: each)
            let v = sin(2 * .pi * notes[min(Int(t / each), notes.count - 1)] * at) * exp(-6 * at) * min(1, at * 200) * 0.25
            withUnsafeBytes(of: Int16(v * 32767).littleEndian) { pcm.append(contentsOf: $0) }
        }
        var d = Data()
        func put(_ s: String) { d.append(contentsOf: s.utf8) }
        func put32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func put16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        put("RIFF"); put32(36 + pcm.count); put("WAVEfmt "); put32(16); put16(1); put16(1); put32(Int(rate)); put32(Int(rate) * 2); put16(2); put16(16)
        put("data"); put32(pcm.count)
        return d + pcm
    }
}
