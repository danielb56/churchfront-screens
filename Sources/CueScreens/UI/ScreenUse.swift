import SwiftUI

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
        if case .display(let stored) = s.output, !connected(stored) { return .problem("\(DisplayInfo.name(of: stored)) isn't connected.") }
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
        return DisplayInfo.find(stored) != nil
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
