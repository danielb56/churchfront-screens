import Foundation
import Observation

/// Keeps the Mac and its displays awake during a service. macOS dims and then turns off every display after a few
/// minutes without the mouse or keyboard, and slows an app whose windows are covered; a sermon point can stay up for
/// far longer than that. Released when the outputs are hidden and nothing plays, so the Mac still sleeps in the week.
@MainActor
final class StayAwake {
    static let shared = StayAwake()
    private var token: NSObjectProtocol?
    private var started = false
    var isHeld: Bool { token != nil }

    func start() {
        guard !started else { return }
        started = true
        watch()
    }

    private func watch() {
        let live = Live.shared, b = Broadcast.shared
        let need = withObservationTracking {
            Self.needed(outputs: live.showScreens ? Store.shared.show.screens.filter(\.enabled).map(\.output) : [],
                        showing: live.slide != nil || live.media != nil || live.announcement != nil || live.message != nil || !live.props.isEmpty || !live.canvasMedia.isEmpty,
                        playing: live.audio != nil, sending: b.streaming || b.recording)
        } onChange: {
            DispatchQueue.main.async { MainActor.assumeIsolated { StayAwake.shared.watch() } }
        }
        hold(need)
    }

    /// A display, a video card or NDI is awake while it is on, with or without something on it: a projector loses its
    /// signal when the display sleeps. A window for trying things out only counts while it shows something.
    static func needed(outputs: [OutputTarget], showing: Bool, playing: Bool, sending: Bool) -> Bool {
        if playing || sending { return true }
        return outputs.contains { o in
            switch o {
            case .none: false
            case .window: showing
            case .display, .decklink, .decklinkFillKey, .decklinkGroup, .ndi: true
            }
        }
    }

    private func hold(_ on: Bool) {
        if on, token == nil {
            token = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled],
                                                          reason: "Showing a service on the screens")
        } else if !on, let t = token {
            ProcessInfo.processInfo.endActivity(t)
            token = nil
        }
    }
}
