import SwiftUI
import AppKit

/// Counts displays coming and going, so what is drawn about them is drawn again when nothing else changes.
@MainActor
@Observable
final class DisplayWatch {
    static let shared = DisplayWatch()
    private(set) var changes = 0
    /// An output was held back from a display, or let onto it.
    func changed() { changes += 1 }

    private init() {
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { DisplayWatch.shared.changes += 1 }
        }
    }
}

/// Whether a screen is really reaching anyone, for the pictures beside the slides in Show mode. A screen that is set
/// up is not the same as one that is working: a projector can be unplugged, and a feed for OBS is clear most of the time.
enum ScreenUse: Equatable {
    /// Off, or with no output chosen.
    case off
    /// A display that is there. Its picture shows the whole time, black included, so it keeps its place.
    case working
    /// A feed with something on it now: a verse in the Wave bar, notes in the Notes panel.
    case sending
    /// A feed that is up with nothing on it.
    case idle
    /// Set up, but not reaching anyone, and why.
    case problem(String)

    var shows: Bool { self == .working || self == .sending }
    var problem: String? { if case .problem(let why) = self { return why }; return nil }

    @MainActor static func of(_ s: ScreenConfig, outputsOn: Bool? = nil,
                              connected: (String) -> Bool = Self.isConnected) -> ScreenUse {
        guard s.enabled, s.output != .none, outputsOn ?? Live.shared.showScreens else { return .off }
        if case .display(let stored) = s.output, !connected(stored) { return .problem("\(DisplayInfo.name(of: stored)) isn't connected. Check its power and its cable. Your slides come back by themselves.") }
        // Its display is there, but it is the one this window is on, and the output is held back from covering it.
        if case .display(let stored) = s.output, isHeldBack(stored) {
            return .problem("\(DisplayInfo.name(of: stored)) is the display this window is on, so the screen is waiting. Choose another display, or use this one from Screens.")
        }
        switch s.content {
        case .scriptureWave:
            switch ScriptureWave.liveState(for: s) {
            case .show: return .sending
            case .fault(let why): return .problem(why)
            case .clear: return .idle
            }
        case .notes:
            // A verse has the bar, and a title of a few words has no need of the panel: neither brings it up in OBS.
            if StreamNotes.liveCallsForPanel(for: s) { return .sending }
            if case .fault(let why) = StreamNotes.liveState(for: s), ScriptureWave.liveState(for: s).isClear { return .problem(why) }
            return .idle
        case nil: break
        }
        // A plain feed over the network is watched somewhere else, so it shows while it carries something.
        if case .ndi = s.output { return hasPicture(s) ? .sending : .idle }
        return .working
    }

    /// Whether a screen's display is there. A practice copy can pretend it is, so the window can be looked at as it is
    /// with a projector, without a picture going to any display.
    @MainActor static func isConnected(_ stored: String) -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["CUESCREENS_PRETEND_DISPLAYS"] != nil { return true }
        #endif
        _ = DisplayWatch.shared.changes
        return DisplayInfo.find(stored) != nil
    }

    /// Whether a display is there but left free, because the outputs would cover the one this window is on.
    @MainActor static func isHeldBack(_ stored: String) -> Bool {
        guard let id = OutputWindows.shared.spared else { return false }
        return DisplayInfo.find(stored)?.id == id
    }

    /// What goes live reaches nobody in the room: the outputs are off, or no screen people look at is working. A
    /// library with no such screen set up yet isn't told so on every slide; the column of screens says it once.
    @MainActor static func unseen(_ screens: [ScreenConfig]? = nil, outputsOn: Bool? = nil,
                                  connected: (String) -> Bool = Self.isConnected) -> Bool {
        // One that is turned off counts: it was set up, and what goes live doesn't reach it.
        let room = (screens ?? Store.shared.show.screens).filter { $0.role == .audience && $0.content == nil && $0.output != .none }
        return !room.isEmpty && room.allSatisfy {
            switch of($0, outputsOn: outputsOn, connected: connected) { case .off, .problem: true; default: false }
        }
    }

    /// What marks the live slide and its item: red and on air, or amber when the room can't see it.
    @MainActor static var liveWord: String { unseen() ? "Not seen" : "On air" }
    @MainActor static var liveInk: Color { unseen() ? Signal.warning : Signal.program }

    /// The live presentation with its slide cut into shorter ones, when the slide is too long for this feed. The
    /// first piece stays on screen, in the room too, and Next goes on to the rest.
    @MainActor static func liveSplit(for s: ScreenConfig) -> Presentation? {
        let live = Live.shared
        guard let cue = live.slide, let ps = live.playSlide(cue), let p = live.presentation(for: cue) else { return nil }
        switch s.content {
        case .scriptureWave:
            let left = s.waveLeft == true
            return ScriptureWave.splitting(slide: ps.slide.id, in: p, lines: left ? s.waveSideLines : s.waveLines, left: left)
        case .notes: return StreamNotes.splitting(slide: ps.slide.id, in: p)
        case nil: return nil
        }
    }

    /// Something is up on one of the layers its look shows (a lower-third look ignores an empty slide), or for a
    /// stage screen, a slide is live.
    @MainActor static func hasPicture(_ s: ScreenConfig) -> Bool {
        let store = Store.shared, live = Live.shared
        if s.role == .stage { return live.currentSlide != nil }
        let look = store.liveLook(for: s.id)
        let l = look.layers
        if l.contains(.media) {
            if live.media != nil || (live.logo && store.show.logo != nil) { return true }
            if let c = store.mediaCanvas(forScreen: s.id), live.canvasMedia[c.id] != nil { return true }
        }
        if l.contains(.slide), let ps = live.currentSlide {
            let lowerThird = look.themeID != nil || look.lowerThirdID != nil
            if !lowerThird || !ps.slide.flattened.elements.isEmpty { return true }
        }
        if l.contains(.announcements), live.announcement != nil { return true }
        if l.contains(.props), !live.props.isEmpty { return true }
        if l.contains(.messages), live.message != nil { return true }
        return false
    }

    /// LIVE is only for a screen that is working and has something on it.
    @MainActor static func onAir(_ s: ScreenConfig, _ use: ScreenUse) -> Bool {
        switch use {
        case .sending: true
        case .working: hasPicture(s)
        default: false
        }
    }

    /// How wide the pictures are drawn so that every one is seen whole, name and all, without scrolling: a Wave bar is
    /// at the very foot of its picture. Never under half the column, where words stop being readable; more than fit
    /// at that size scroll. `ratios`: each picture's height over its width. `taken`: what else needs height.
    static func pictureWidth(column: CGFloat, height: CGFloat, ratios: [CGFloat], taken: CGFloat) -> CGFloat {
        let sum = ratios.reduce(0, +)
        guard sum > 0 else { return column }
        return min(column, max(column / 2, (height - taken) / sum))
    }

    /// The screens with a picture beside the slides: the ones people look at first, then the feeds.
    static func pictures(_ all: [(ScreenConfig, ScreenUse)], everyScreen: Bool) -> [(ScreenConfig, ScreenUse)] {
        guard !everyScreen else { return all }
        return all.filter { $0.1 == .working } + all.filter { $0.1 == .sending }
    }
}
