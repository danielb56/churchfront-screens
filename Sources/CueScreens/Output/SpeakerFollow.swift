import Foundation
import Observation

/// What the camera follower running beside OBS is asked for: how much of the speaker shows, how close, and how
/// quickly the picture moves. The camera itself stays in OBS; only these settings leave the app, on this Mac, with the
/// word that notes are up (`NotesCue`). Kept on this Mac, as the camera and OBS are, and not in the library.
@MainActor @Observable
final class SpeakerFollow {
    static let shared = SpeakerFollow()

    enum Shot: String, CaseIterable {
        case wide, full, torso, face
        var title: String { switch self { case .wide: "Wide"; case .full: "Full body"; case .torso: "Torso up"; case .face: "Face" } }
        var about: String {
            switch self {
            case .wide: "The whole height of the camera's picture"
            case .full: "Head to feet"
            case .torso: "Head to waist"
            case .face: "Their face in the middle"
            }
        }
        /// How far the zoom goes around the shot. Wide is already as wide as the camera sees.
        var range: ClosedRange<Double> { self == .wide ? 1...3 : 0.6...1.8 }
    }
    /// What the follower last said it was doing. Missing: it hasn't answered.
    enum State: String { case missing, off, nocamera, ready, looking, following }

    private(set) var shot = Shot.wide
    private(set) var zoom = 1.0
    private(set) var speed = 0.5
    private(set) var state = State.missing
    /// How many times larger than it was filmed the camera's picture is shown; over 1 it gets softer.
    private(set) var enlarged = 0.0
    static let soft = 1.6

    @ObservationIgnored private var heard: Date?
    @ObservationIgnored private var ear: NSObjectProtocol?
    @ObservationIgnored private var sending = false
    private static let key = NotesCue.name + ".follow"

    private init() {
        let d = UserDefaults.standard.dictionary(forKey: Self.key) ?? [:]
        shot = (d["shot"] as? String).flatMap(Shot.init) ?? shot
        zoom = Self.fit(d["zoom"] as? Double ?? zoom, shot)
        speed = min(1, max(0, d["speed"] as? Double ?? speed))
    }

    private static func fit(_ v: Double, _ s: Shot) -> Double { v.isFinite ? min(s.range.upperBound, max(s.range.lowerBound, v)) : 1 }

    /// A new shot starts as it comes; the zoom set for the last one means something else.
    func set(shot: Shot) { guard shot != self.shot else { return }; self.shot = shot; zoom = 1; changed() }
    func set(zoom: Double) { let z = Self.fit(zoom, shot); guard z != self.zoom else { return }; self.zoom = z; changed() }
    func set(speed: Double) { let s = speed.isFinite ? min(1, max(0, speed)) : 0.5; guard s != self.speed else { return }; self.speed = s; changed() }
    func reset() { shot = .wide; zoom = 1; speed = 0.5; changed() }
    var isStandard: Bool { shot == .wide && zoom == 1 && speed == 0.5 }

    /// What goes with the word that notes are up or down.
    var info: [String: String] { ["shot": shot.rawValue, "zoom": String(format: "%.3f", zoom), "speed": String(format: "%.3f", speed)] }

    /// A slider being dragged is told about 20 times a second at most, and always about where it stops.
    private func changed() {
        guard !sending else { return }
        sending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            MainActor.assumeIsolated {
                self.sending = false
                UserDefaults.standard.set(["shot": self.shot.rawValue, "zoom": self.zoom, "speed": self.speed] as [String: Any], forKey: Self.key)
                NotesCue.shared.tell()
            }
        }
    }

    func start() {
        guard ear == nil else { return }
        ear = DistributedNotificationCenter.default().addObserver(forName: .init(NotesCue.name + ".follower"), object: nil, queue: .main) { n in
            let state = n.userInfo?["state"] as? String, enlarged = (n.userInfo?["enlarged"] as? String).flatMap(Double.init)
            MainActor.assumeIsolated { SpeakerFollow.shared.heard(state, enlarged) }
        }
    }

    func stop() {
        if let e = ear { DistributedNotificationCenter.default().removeObserver(e) }
        ear = nil; heard = nil; state = .missing; enlarged = 0
    }

    private func heard(_ s: String?, _ e: Double?) {
        heard = Date()
        let now = s.flatMap(State.init) ?? .ready, big = e.map { $0.isFinite ? $0 : 0 } ?? 0
        if state != now { state = now }
        if enlarged != big { enlarged = big }
    }

    /// Asks the follower how it is going, for as long as someone is looking. No answer means it isn't running.
    func check() async {
        while !Task.isCancelled {
            await ask()
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// Asks once, and waits up to a second for the answer.
    func ask() async {
        let asked = Date()
        NotesCue.shared.tell()
        for _ in 0..<20 where (heard ?? .distantPast) < asked {
            try? await Task.sleep(for: .milliseconds(50))
            if Task.isCancelled { return }
        }
        if (heard ?? .distantPast) < asked, state != .missing { state = .missing; enlarged = 0 }
    }
}
