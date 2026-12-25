// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit
import AVFoundation
import SwiftUI

/// How loud a video is: turned up and down while it plays (`MediaDeck.setLevel`), what it starts at (`EditItems.setVolume`),
/// and both from Claude's tools. The made-up videos are silence, so nothing is heard.
extension BugfixSelfTest {
    /// A few seconds of silence. The deck plays it as a video that has sound.
    private static func silence(_ name: String) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString).wav")
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2),
              let file = try? AVAudioFile(forWriting: url, settings: format.settings),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100 * 8) else { return nil }
        buffer.frameLength = buffer.frameCapacity
        return (try? file.write(from: buffer)) == nil ? nil : url
    }

    /// The slider under a hand: each step of the drag is told and the end of it once. Taken by its knob it moves from where
    /// it is, and pressed along the bar it goes there.
    private static func volumeSlider(_ check: (String, Bool) -> Void) async {
        var steps: [Double] = [], ends: [Double] = []
        let box = CGSize(width: 240, height: 40)
        // The speaker, the slider (84 across, its knob 11) and the number sit in the middle of the box.
        let left = (box.width - (20 + 6 + 84 + 6 + 34)) / 2 + 26
        func pull(at level: Double, from: Double, by: Double) async {
            steps = []; ends = []
            await dragged(VideoVolume(level: level, speaker: {}, moving: { steps.append($0) }, moved: { ends.append($0) }), box,
                          from: CGPoint(x: left + 5.5 + 73 * from, y: 20), by: CGSize(width: 73 * by, height: 0))
        }
        func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 0.02 } ?? false }
        await pull(at: 1, from: 0.96, by: -0.5)
        check("volume.slider", steps.count >= 5 && ends.count == 1 && near(ends.first, 0.5) && steps.last == ends.first && steps == steps.sorted(by: >))
        await pull(at: 0.6, from: 0.64, by: 0)
        check("volume.sliderPressed", steps.isEmpty && ends.count <= 1 && ends.allSatisfy { near($0, 0.6) })
        await pull(at: 1, from: 0.25, by: 0)
        check("volume.sliderJumps", ends.count == 1 && near(ends.first, 0.25))
        await pull(at: 0.3, from: 0.3, by: -1.5)
        check("volume.sliderStops", ends == [0])
    }

    static func videoVolume(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared, deck = MediaDeck.shared, mixer = AudioDeck.shared
        guard let one = silence("made-up-one"), let two = silence("made-up-two") else { return check("volume.made", false) }
        let before = store.show, faders = (mixer.videoVolume, mixer.master, mixer.videoMuted, mixer.mainMuted)
        defer {
            live.perform(.clearAll, source: "test")
            (mixer.videoVolume, mixer.master, mixer.videoMuted, mixer.mainMuted) = faders
            store.editShow { $0 = before }
            for u in [one, two] { try? FileManager.default.removeItem(at: u) }
        }
        (mixer.videoVolume, mixer.master, mixer.videoMuted, mixer.mainMuted) = (1, 1, false, false)
        func until(_ ok: () -> Bool) async -> Bool {
            for _ in 0..<150 { if ok() { return true }; try? await Task.sleep(for: .milliseconds(20)) }
            return ok()
        }
        /// An undo step is what one pass of the app changes, so the next change has to wait for it to end.
        func stepEnds() async {
            if let e = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
                NSApp.postEvent(e, atStart: false)
            }
            _ = await until { store.undoManager.groupingLevel == 0 }
        }
        func near(_ a: Float, _ b: Float) -> Bool { abs(a - b) < 0.006 }
        func out(_ v: Float) -> Bool { near(deck.current.player.volume, v) && !(v > 0 && deck.current.player.isMuted) }

        let first = MediaRef(path: one.path, kind: .video, loop: false), second = MediaRef(path: two.path, kind: .video, loop: false)
        let a = PlaylistItem(kind: .media(first)), b = PlaylistItem(kind: .media(second))
        let service = Playlist(name: "Made-up volumes", items: [a, b])
        store.editShow { $0.playlists.append(service); $0.mediaTransition = Transition(kind: .dissolve, duration: 0.3) }
        func item(_ i: Int) -> MediaRef? { if case .media(let m)? = store.playlist(service.id)?.items[safe: i]?.kind { m } else { nil } }
        func play(_ i: Int) { live.perform(.triggerPlaylistItem(playlist: service.id, item: i, slide: 0), source: "test") }

        // What it starts at.
        EditItems.setVolume(a.id, in: service.id, 0.6)
        check("volume.set", item(0)?.adjust?.volume == 0.6 && item(0)?.muted == false)
        play(0)
        let started = await until { deck.current.hasSound && out(0.6) }
        check("volume.starts", started)
        func row() -> PlayheadStrip.Head? { PlayheadStrip.heads(live: live, deck: mixer, store: store).first { $0.target == .main } }
        check("volume.row", row()?.volume.map { near(Float($0), 0.6) } == true)

        // Turned down while it plays: it is heard at once, plays on, and what it starts at is as it was.
        let player = deck.current.player, showing = live.media?.id
        PlayheadStrip.setVolume(0.25)
        check("volume.down", out(0.25) && deck.current.player === player && live.media?.id == showing && player.rate > 0)
        check("volume.thisTimeOnly", item(0)?.adjust?.volume == 0.6)
        play(0)
        check("volume.pressedAgain", out(0.25) && deck.current.player === player)

        // The mixer's fader and it work together, whichever is moved.
        mixer.videoVolume = 0.5
        check("volume.underTheFader", out(0.125) && near(deck.loudness, 0.125))
        PlayheadStrip.setVolume(1)
        check("volume.fullUnderTheFader", out(0.5))
        mixer.videoVolume = 1
        PlayheadStrip.setVolume(0.25)

        // The speaker: silent, and back to where it was.
        if let m = live.media { deck.toggleSound(of: m) }
        let off = await until { deck.current.player.volume < 0.001 }
        check("volume.speakerOff", off && row()?.volume == 0)
        if let m = live.media { deck.toggleSound(of: m) }
        let on = await until { out(0.25) }
        check("volume.speakerOn", on)

        // The next video starts at its own, and so does this one when it is played again.
        play(1)
        let next = await until { live.media?.path == two.path && out(1) }
        check("volume.nextVideo", next)
        play(0)
        let again = await until { live.media?.path == one.path && out(0.6) }
        check("volume.playedAgain", again)

        // Moved while it is still coming in: the fade doesn't carry on past it.
        play(1)
        PlayheadStrip.setVolume(0.3)
        try? await Task.sleep(for: .milliseconds(450))
        check("volume.whileComingIn", out(0.3))
        play(0)
        mixer.videoVolume = 0.5
        try? await Task.sleep(for: .milliseconds(450))
        check("volume.faderWhileComingIn", out(0.3) && deck.loudness < 0.31)
        mixer.videoVolume = 1

        // Going off, it is left to fade.
        let leaving = deck.current
        live.stopMedia()
        PlayheadStrip.setVolume(1)
        mixer.videoVolume = 0.9
        try? await Task.sleep(for: .milliseconds(380))
        check("volume.goingOff", leaving.player.volume < 0.01)
        mixer.videoVolume = 1

        // All the way down in Edit is its sound off, and it can be turned on while it plays. On goes back to what it was.
        EditItems.setVolume(a.id, in: service.id, 0)
        check("volume.zeroIsOff", item(0)?.muted == true && item(0)?.adjust?.volume == 0.6)
        play(0)
        let quiet = await until { live.media?.path == one.path && row()?.volume == 0 }
        check("volume.startsSilent", quiet && deck.current.player.volume == 0 && deck.current.player.isMuted)
        if let m = live.media { deck.toggleSound(of: m) }
        let heard = await until { out(0.6) }
        check("volume.silentTurnedOn", heard)
        EditItems.setVolume(a.id, in: service.id, 1)
        check("volume.fullIsPlain", item(0)?.muted == false && item(0)?.adjust == nil)

        // Claude's tools.
        let said = try? AssistantTools.liveExtra("volume 40")
        check("volume.claudeLive", said?.contains("40%") == true && out(0.4) && AssistantTools.liveState()["video_volume"] as? Int == 40)
        check("volume.claudeRange", (try? AssistantTools.liveExtra("volume 140")) == nil && out(0.4))
        _ = try? TransitionTools.adjust(["playlist": service.name, "item": 2, "volume": 0.7])
        check("volume.claudeService", item(1)?.adjust?.volume == 0.7 && item(0)?.adjust == nil)
        live.perform(.clearAll, source: "test")
        check("volume.claudeNothingOn", (try? AssistantTools.liveExtra("volume 40")) == nil)

        // In words, for Undo and the number beside the slider.
        await stepEnds()
        let was = store.show
        EditItems.setVolume(b.id, in: service.id, 0.35)
        check("volume.undoSays", UndoWords.change(from: was, to: store.show, store.presentations) == "changed a video’s volume")
        await stepEnds()
        store.undo()
        check("volume.undo", item(1)?.adjust?.volume == 0.7)
        EditItems.setVolume(b.id, in: service.id, 0.35)
        check("volume.words", VideoVolume.words(0.354) == "35%" && VideoVolume.icon(0) == "speaker.slash.fill"
              && MediaItemPanel.summary(item(1) ?? second).hasPrefix("Sound at 35%"))
        await volumeSlider(check)
    }
}
#endif
