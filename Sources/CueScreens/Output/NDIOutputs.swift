import Foundation
import CoreVideo
import NDIBridge

/// NDI out: every screen whose output is `.ndi` becomes an
/// NDI source named after it, from its own `FrameCompositor`, at 30 frames a
/// second. With alpha the picture keeps its transparency, so a lower third
/// screen keys straight into vMix, OBS or a TriCaster.
@MainActor
final class NDIOutputs {
    static let shared = NDIOutputs()

    /// Every NDI output's source name starts with the app's name: "Churchfront Screens Front".
    nonisolated static let prefix = "Churchfront Screens "

    /// `scripture`: a Scripture Wave or Notes screen, cleared before it closes.
    private struct Config: Equatable { var name: String; var alpha: Bool; var scripture = false }
    private final class Output {
        let config: Config, compositor: FrameCompositor, sink: NDISink
        init(config: Config, compositor: FrameCompositor, sink: NDISink) { self.config = config; self.compositor = compositor; self.sink = sink }
    }
    private var outputs: [UUID: Output] = [:]
    private var sendsNotes = false
    private(set) var running: [UUID: String] = [:]
    var lastError: String?
    /// The two screens under one name last told of, so it is taken back once they aren't.
    private var clashSaid: String?
    /// Closing a Wave output sends clear frames first, which takes about a tenth of a second: done here, so hiding
    /// an output doesn't hold the window.
    private let closer = DispatchQueue(label: "CueScreens.ndi.close", qos: .userInitiated)

    /// How many are taking a screen's feed now.
    func receivers(of screen: UUID) -> Int { outputs[screen]?.sink.connections ?? 0 }

    func sync(screens: [ScreenConfig]) {
        var wanted: [UUID: Config] = [:]
        var names = Set<String>(), clash: String?          // one feed to a name: a receiver finds it by nothing else
        for s in screens where s.enabled {
            if case .ndi(let name, let alpha) = s.output {
                let config = Config(name: name.isEmpty ? s.name : name, alpha: alpha, scripture: s.content != nil)
                guard names.insert(config.name.lowercased()).inserted else {
                    clash = "\(s.name) isn't sent over NDI: another screen already uses the name \(config.name)."
                    continue
                }
                wanted[s.id] = config
            }
        }
        defer {
            if let clash {
                if clash != lastError { Live.shared.log("NDI: \(clash)") }
                lastError = clash
            } else if lastError == clashSaid { lastError = nil }
            clashSaid = clash
        }
        // The follower beside OBS is told about notes only while a Notes screen is going out.
        let notes = screens.contains { $0.content == .notes && wanted[$0.id] != nil }
        if notes { NotesCue.shared.start() } else if sendsNotes { NotesCue.shared.stop() }
        sendsNotes = notes
        for (id, out) in outputs where wanted[id] != out.config {
            close(out)
            outputs[id] = nil; running[id] = nil
        }
        // A source is never opened while an old one is still closing: the new one can have the same name.
        if wanted.keys.contains(where: { outputs[$0] == nil }) { closer.sync {} }
        for (id, config) in wanted where outputs[id] == nil {
            guard NDIFeed.runtime != nil, let handle = (Self.prefix + config.name).withCString({ ndi_send_open($0) }) else {
                lastError = "NDI isn't installed on this Mac. Install the free NDI runtime from ndi.video (it comes with the NDI SDK for Apple)."
                continue
            }
            let sink = NDISink(handle: handle, cuts: config.scripture, alpha: config.alpha)
            // NDI's BGRA is "not pre-multiplied" (docs.ndi.video, Frame Types): a receiver multiplies by alpha itself,
            // so a premultiplied soft edge would come out too dark.
            let comp = FrameCompositor(screenID: id, width: 1920, height: 1080, frameRate: 30, keying: config.alpha, straightAlpha: true)
            comp.add(sink)
            comp.start()
            outputs[id] = Output(config: config, compositor: comp, sink: sink)
            running[id] = "NDI · " + config.name + (config.alpha ? " · alpha" : "")
            lastError = nil
            Live.shared.log("NDI: sending \(config.name)")
        }
    }

    /// Closes every output and waits until all are closed, so the app can quit after it.
    func closeAll() {
        NotesCue.shared.stop(); sendsNotes = false
        for (_, out) in outputs { close(out) }
        outputs = [:]; running = [:]
        closer.sync {}
    }

    /// Closes one output, after clear frames (black without alpha): a receiver that holds the last picture it was sent
    /// is then holding an empty one.
    private func close(_ out: Output) {
        out.compositor.stop()
        let compositor = out.compositor, sink = out.sink
        closer.async {
            compositor.flushClear()
            compositor.remove(sink)
            sink.close()
        }
    }
}

/// Hands compositor frames to an NDI sender.
final class NDISink: FrameSink, @unchecked Sendable {
    private let lock = NSLock()
    private var handle: UnsafeMutableRawPointer?
    /// One NDI send at a time across every output. libndi crashed once inside
    /// a send while another output was sending; a send is a few milliseconds, so this costs
    /// nothing at 30 fps.
    private static let sendLock = NSLock()
    private let repeatStill: Double
    private let alpha: Bool
    /// A feed whose every change is a cut (the Scripture Wave): see `deliver` and `repeatStillEvery`.
    private let cuts: Bool
    private var receivers: Int32 = 0
    private var lastTimecode: Int64 = 0
    /// How far apart consecutive frames of a cut feed are stamped, in NDI's 100 ns units: five seconds.
    static let cutStep: Int64 = 50_000_000

    /// `repeatStill`: how often a still picture is sent again, in seconds.
    init(handle: UnsafeMutableRawPointer, repeatStill: Double = 1, cuts: Bool = false, alpha: Bool) {
        self.handle = handle; self.repeatStill = repeatStill; self.cuts = cuts; self.alpha = alpha
    }

    /// NDI compresses every frame it is given, even the same picture again. A still screen (stage between
    /// slides, lower thirds) is sent once and then once a second, which keeps receivers connected; video, camera
    /// and transitions still go at 30 fps.
    /// A cut feed also sends at once when a receiver joins, so it isn't left with whatever it last had.
    var repeatStillEvery: Double? {
        guard cuts else { return repeatStill }
        lock.lock(); defer { lock.unlock() }
        guard let handle else { return repeatStill }
        let now = ndi_send_connections(handle)
        defer { receivers = now }
        return Self.cadence(receivers: now, before: receivers, idle: repeatStill)
    }

    var connections: Int {
        lock.lock(); defer { lock.unlock() }
        return handle.map { Int(ndi_send_connections($0)) } ?? 0
    }

    /// How long until a still is sent again: no time at all when a receiver has just joined, else the usual pace.
    static func cadence(receivers: Int32, before: Int32, idle: Double) -> Double {
        receivers > before ? 0 : idle
    }

    /// The timecode for a cut feed's next frame: the clock's time, and never less than `cutStep` after the frame
    /// before. OBS's NDI source plays frames by their timecodes and holds each until its time comes round, so a
    /// still sent now and then ran behind (0.7 s with two a second, and seconds more after any gap). A frame
    /// stamped more than two seconds from the one before is taken as a break in the timing and shown as it
    /// arrives, which is what a cut wants. The feed has no sound to keep in step with.
    static func cutTimecode(now: Int64, last: Int64) -> Int64 { max(now, last + cutStep) }

    func deliver(_ buffer: CVPixelBuffer) {
        lock.lock(); defer { lock.unlock() }
        Self.sendLock.lock(); defer { Self.sendLock.unlock() }
        guard let handle else { return }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        let w = Int32(CVPixelBufferGetWidth(buffer)), h = Int32(CVPixelBufferGetHeight(buffer)), row = Int32(CVPixelBufferGetBytesPerRow(buffer))
        if cuts {
            lastTimecode = Self.cutTimecode(now: ndi_now(), last: lastTimecode)
            ndi_send_frame_at(handle, bytes, w, h, row, 30000, 1000, alpha, lastTimecode)
        } else {
            ndi_send_frame(handle, bytes, w, h, row, 30000, 1000, alpha)
        }
    }

    func close() {
        lock.lock(); defer { lock.unlock() }
        if let handle { ndi_send_close(handle) }
        handle = nil
    }
}
