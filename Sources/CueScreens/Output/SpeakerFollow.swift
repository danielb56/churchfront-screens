import AppKit
import Observation

/// What the camera follower running beside OBS is asked for: how much of the speaker shows, how close, and how
/// quickly the picture moves, who to follow, and whether to follow at all. The camera itself stays in OBS; only these
/// settings leave the app, on this Mac, with the word that notes are up (`NotesCue`). A still of the camera is shown only
/// while someone is being chosen. Kept on this Mac, as the camera and OBS are, and not in the library.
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
    enum State: String { case missing, off, nocamera, stopped, ready, looking, following }

    private(set) var shot = Shot.wide
    private(set) var zoom = 1.0
    private(set) var speed = 0.5
    private(set) var state = State.missing
    /// How many times larger than it was filmed the camera's picture is shown; over 1 it gets softer.
    private(set) var enlarged = 0.0
    static let soft = 1.6
    /// Off, the camera shows its plain picture, not zoomed and not moving, though the notes still come up. It isn't kept:
    /// a Stop pressed last week must not be found out in the middle of a service.
    private(set) var engaged = true
    /// The person followed was picked by hand, and hasn't been lost since.
    private(set) var chosen = false

    /// While someone is being chosen: the camera's latest still, who is in it, in shares of it from the top left, and
    /// which of them is followed.
    private(set) var choosing = false
    private(set) var still: NSImage?
    private(set) var people: [CGRect] = []
    private(set) var him: Int?
    @ObservationIgnored private var pick: (text: String, at: Date)?
    /// Where the follower puts the still: this user's own temporary folder, and only while it is asked to.
    static let stillFile = URL(fileURLWithPath: NSTemporaryDirectory() + NotesCue.name + ".jpg")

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
    var info: [String: String] {
        var i = ["shot": shot.rawValue, "zoom": String(format: "%.3f", zoom), "speed": String(format: "%.3f", speed), "engaged": engaged ? "1" : "0"]
        if choosing { i["choose"] = "1" }
        // Said for a moment only: someone picked a while ago has moved.
        if let pick, Date().timeIntervalSince(pick.at) < 2 { i["pick"] = pick.text }
        return i
    }

    /// Stops following, back to the camera's plain picture, or starts again. Told at once, as it is pressed in a hurry.
    func set(engaged on: Bool) {
        guard on != engaged else { return }
        engaged = on
        NotesCue.shared.tell()
    }

    /// Shows who is in the camera's picture, to pick one of them.
    func set(choosing on: Bool) {
        guard on != choosing else { return }
        choosing = on
        if !on { still = nil; people = []; him = nil }
        NotesCue.shared.tell()
    }

    /// Follows whoever is at this place in the picture, in shares of it, and nobody else until they have been gone a while.
    func choose(at p: CGPoint) {
        let now = Date()
        pick = (String(format: "%.3f %.4f %.4f", now.timeIntervalSince1970, p.x, p.y), now)
        chosen = true
        engaged = true
        set(choosing: false)
        NotesCue.shared.tell()
    }

    /// Back to finding the speaker by itself.
    func chooseAutomatically() {
        let now = Date()
        pick = (String(format: "%.3f auto", now.timeIntervalSince1970), now)
        chosen = false
        set(choosing: false)
        NotesCue.shared.tell()
    }

    /// Who is under a place in the picture, or the nearest person to it.
    static func nearest(_ p: CGPoint, of people: [CGRect]) -> Int? {
        func far(_ r: CGRect) -> CGFloat { hypot(max(0, max(r.minX - p.x, p.x - r.maxX)), max(0, max(r.minY - p.y, p.y - r.maxY))) + abs(r.midX - p.x) * 0.1 }
        return people.indices.min { far(people[$0]) < far(people[$1]) }.flatMap { far(people[$0]) < 0.12 ? $0 : nil }
    }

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
            let info = (n.userInfo ?? [:]).reduce(into: [String: String]()) { if let k = $1.key as? String, let v = $1.value as? String { $0[k] = v } }
            MainActor.assumeIsolated { SpeakerFollow.shared.heard(info) }
        }
    }

    func stop() {
        if let e = ear { DistributedNotificationCenter.default().removeObserver(e) }
        ear = nil; heard = nil; state = .missing; enlarged = 0
        choosing = false; still = nil; people = []; him = nil; pick = nil; chosen = false; engaged = true
    }

    private func heard(_ info: [String: String]) {
        heard = Date()
        let now = info["state"].flatMap(State.init) ?? .ready, big = info["enlarged"].flatMap(Double.init).map { $0.isFinite ? $0 : 0 } ?? 0
        if state != now { state = now }
        if enlarged != big { enlarged = big }
        // A pick takes a moment to reach it: an answer sent before that would undo what was just pressed.
        let hand = info["chosen"] == "1"
        if chosen != hand, pick.map({ Date().timeIntervalSince($0.at) > 1 }) ?? true { chosen = hand }
        guard choosing, let list = info["people"] else { return }
        people = list.split(separator: ";").compactMap { p in
            let n = p.split(separator: " ").compactMap { Double($0) }
            return n.count == 4 && n.allSatisfy(\.isFinite) ? CGRect(x: n[0], y: n[1], width: n[2], height: n[3]) : nil
        }
        him = info["him"].flatMap(Int.init).flatMap { people.indices.contains($0) ? $0 : nil }
        if let d = try? Data(contentsOf: Self.stillFile), let i = NSImage(data: d) { still = i }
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
        if (heard ?? .distantPast) < asked, state != .missing { state = .missing; enlarged = 0; chosen = false; still = nil; people = []; him = nil }
    }
}
