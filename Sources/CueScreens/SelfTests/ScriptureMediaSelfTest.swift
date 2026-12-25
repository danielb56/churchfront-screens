// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit
import CoreVideo
import SwiftUI

/// Checks that one thing is on at a time (`Live.trigger`, `Live.makeWay`): slides, pictures, videos and sounds take
/// each other's place whichever comes second, and Next goes through a service item by item.
/// Part of the main regression suite (`BugfixSelfTest`).
extension BugfixSelfTest {
    static func scriptureOverMedia(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared, ui = UIState.shared
        let showBefore = store.show, wasShowing = live.showScreens
        let keepUI = (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex)
        live.showScreens = false; OutputWindows.shared.sync()
        live.perform(.clearAll, source: "test")

        // A real film, white all over, and a reading whose theme is blue: whichever is on the screen can be told by its colour.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("scripture-media-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("white.mov")
        guard await video(file, width: 320, height: 180) else { check("reading.film", false); return }
        let film = MediaRef(path: file.path, kind: .video), picture = MediaRef(path: "#FF0000", kind: .color)
        // Never found, so nothing is heard: `live.audio` stands in for a sound that is playing.
        let sound = MediaRef(path: "/tmp/one-at-a-time-none.mp3", kind: .audio, loop: false)
        let blue = Theme(name: "Reading check blue", background: RGBA(r: 0, g: 0, b: 1, a: 1))
        var pictured = Theme(name: "Reading check picture", background: .clear)
        pictured.media = MediaRef(path: "#0000FF", kind: .color)
        let glass = Theme(name: "Reading check see-through", background: .clear)
        func verse(_ words: String, tagged: Bool = false, media: MediaRef? = nil) -> Slide {
            var s = Slide.text(words, label: "Genesis 1:1")
            if tagged { s.scripture = ScriptureSource(reference: "Genesis 1:1", translation: "KJV", words: 10) }
            s.media = media
            return s
        }
        func made(_ name: String, _ kind: PresentationKind, _ slides: [Slide], theme: UUID) -> Presentation {
            var p = Presentation(name: "Reading check \(name)", kind: kind, groups: [SlideGroup(name: "Slides", color: .white, slides: slides)])
            p.themeID = theme
            store.update(p)
            return p
        }
        let own = MediaRef(path: "#00FF00", kind: .color)
        let screen = ScreenConfig(name: "Reading check", role: .audience, output: .none, enabled: true)
        store.editShow { $0.themes += [blue, pictured, glass]; $0.screens.append(screen); $0.slideTransition = Transition(kind: .dissolve, duration: 0.3) }
        let reading = made("reading", .scripture, [verse("one"), verse("two")], theme: blue.id)
        let backed = made("backed", .scripture, [verse("one", media: own), verse("two")], theme: blue.id)
        let overlay = made("see-through", .scripture, [verse("one")], theme: glass.id)
        let sermon = made("sermon", .message, [.text("a point"), verse("one", tagged: true)], theme: blue.id)
        let song = made("song", .song, [.text("la la")], theme: pictured.id)
        var starts = Slide.text("la la"); starts.actions = [.playMedia(film)]
        var waits = Slide.text("la la"); waits.actions = [.wait(0.3), .playMedia(film)]
        let late = made("late", .song, [waits], theme: blue.id)
        let moving = made("moving", .song, [starts, .text("la")], theme: blue.id)
        var first = Slide.text("welcome"); first.autoAdvance = 0.5
        let timed = made("timed", .other, [first, .text("welcome again")], theme: blue.id)
        var hymn = Slide.text("la la"); hymn.audio = sound
        let sung = made("sung", .song, [hymn, .text("la")], theme: blue.id)
        let notice = made("notice", .announcement, [.text("welcome")], theme: blue.id)
        let pl = Playlist(name: "Reading check service", items: [PlaylistItem(kind: .media(film)), PlaylistItem(kind: .presentation(reading.id)),
                                                                PlaylistItem(kind: .presentation(song.id)),
                                                                PlaylistItem(kind: .header("Offering")),
                                                                PlaylistItem(kind: .media(picture)), PlaylistItem(kind: .media(sound)),
                                                                PlaylistItem(kind: .placeholder("Later")),
                                                                PlaylistItem(kind: .presentation(notice.id)), PlaylistItem(kind: .presentation(reading.id))])
        store.editShow { $0.playlists.append(pl) }

        let comp = FrameCompositor(screenID: screen.id, width: 320, height: 180, frameRate: 30, keying: false)
        comp.start()
        /// The colour in a corner, clear of the words, once every fade is over.
        func corner() async -> (r: UInt8, g: UInt8, b: UInt8) {
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard let pb = comp.renderFrame() else { return (1, 1, 1) }
            return pixel(pb)
        }
        func pixel(_ pb: CVPixelBuffer) -> (r: UInt8, g: UInt8, b: UInt8) {
            CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
            guard let base = CVPixelBufferGetBaseAddress(pb) else { return (1, 1, 1) }
            let p = base.assumingMemoryBound(to: UInt8.self) + 6 * CVPixelBufferGetBytesPerRow(pb) + 6 * 4
            return (p[2], p[1], p[0])
        }
        func isWhite(_ c: (r: UInt8, g: UInt8, b: UInt8)) -> Bool { min(c.r, c.g, c.b) > 230 }
        func isBlue(_ c: (r: UInt8, g: UInt8, b: UInt8)) -> Bool { c.b > 180 && c.r < 40 && c.g < 40 }

        // From a service's video to the reading after it, as an operator does it.
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: 0, slide: 0), source: "test")
        check("reading.filmUp", isWhite(await corner()) && live.media?.kind == .video)
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: 1, slide: 0), source: "test")
        check("reading.takesFilmOff", live.media == nil && live.slide?.presentationID == reading.id)
        check("reading.fadesAsSlides", live.mediaTransitionNow == store.show.slideTransition)
        check("reading.ownBackgroundShows", isBlue(await corner()))
        check("reading.filmStopped", live.player.rate == 0)

        // A video or a picture takes the words off in turn, with its own fade. Next goes on from the verse it replaced
        // and takes it off again; Previous brings that verse back.
        func isRed(_ c: (r: UInt8, g: UInt8, b: UInt8)) -> Bool { c.r > 180 && c.g < 60 && c.b < 60 }
        // These two are in no service, as from the media bin.
        let binFile = folder.appendingPathComponent("bin.mov")
        try? FileManager.default.copyItem(at: file, to: binFile)
        for (name, media) in [("film", MediaRef(path: binFile.path, kind: .video)), ("picture", MediaRef(path: "#FE0000", kind: .color))] {
            live.perform(.triggerSlide(presentation: reading.id, index: 0), source: "test")
            live.perform(.playMedia(media), source: "test")
            check("reading.\(name)TakesWordsOff", live.media?.path == media.path && live.slide == nil)
            check("reading.\(name)FadesTogether", live.slideTransitionNow == live.mediaTransitionNow)
            let c = await corner()
            check("reading.\(name)Shows", name == "film" ? isWhite(c) : isRed(c))
            check("reading.\(name)KnowsNext", live.nextSlide?.index == 1)
            live.perform(.next, source: "test")
            check("reading.nextTakes.\(name)", live.media == nil && live.slide?.index == 1)
            live.perform(.playMedia(media), source: "test")
            live.perform(.previous, source: "test")
            check("reading.previousBringsBack.\(name)", live.media == nil && live.slide?.index == 1)
        }

        // A sermon's points and the Bible slides among them do the same.
        for index in 0...1 {
            live.perform(.playMedia(film), source: "test")
            live.perform(.triggerSlide(presentation: sermon.id, index: index), source: "test")
            check("reading.inSermon.\(index)", live.media == nil && live.slide?.index == index)
        }

        // So does a song clicked in the service after its video. Its theme has no colour of its own, only a picture.
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: 0, slide: 0), source: "test")
        check("reading.filmUpAgain", isWhite(await corner()))
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: 2, slide: 0), source: "test")
        check("reading.songTakesFilmOff", live.media == nil && live.slide?.presentationID == song.id)
        check("reading.songBackgroundShows", isBlue(await corner()))

        // And the service's picture or video clicked after the song.
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: 0, slide: 0), source: "test")
        check("reading.itemTakesSongOff", live.media?.path == film.path && live.slide == nil)
        check("reading.itemOnAir", live.itemOnAir(0, in: pl) && !live.itemOnAir(2, in: pl))
        live.perform(.clearAll, source: "test")
        check("reading.clearForgets", live.replacedSlide == nil)

        // The words fade out whole over the picture coming in: at no point do the screens drop toward black.
        // Measured on a video output and on a display's own view.
        let host = NSHostingView(rootView: ScreenComposite(screenID: screen.id).frame(width: 320, height: 180))
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 320, height: 180), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderBack(nil)
        func displayBlue() -> Int {
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return 0 }
            host.cacheDisplay(in: host.bounds, to: rep)
            return Int(((rep.colorAt(x: 6, y: 6)?.usingColorSpace(.sRGB)?.blueComponent ?? 0) * 255).rounded())
        }
        live.perform(.triggerSlide(presentation: song.id, index: 0), source: "test")
        _ = await corner()
        check("reading.displayBackground", displayBlue() > 200)
        store.editShow { $0.mediaTransition = Transition(kind: .dissolve, duration: 0.6) }
        live.perform(.playMedia(MediaRef(path: "#0000FF", kind: .color)), source: "test")
        var darkest = 255, displayDarkest = 255
        for _ in 0..<8 {
            try? await Task.sleep(nanoseconds: 60_000_000)
            if let pb = comp.renderFrame() { darkest = min(darkest, Int(pixel(pb).b)) }
            displayDarkest = min(displayDarkest, displayBlue())
        }
        check("reading.noDip", darkest > 150)
        check("reading.displayNoDip", displayDarkest > 150)
        if displayDarkest <= 150 || darkest <= 150 { print("reading.noDip output \(darkest) display \(displayDarkest)") }
        window.close()
        live.perform(.clearAll, source: "test")

        // A macro can put things on together: the first takes the place of what was on, the rest join it.
        live.perform(.playMedia(picture), source: "test")
        live.run([.triggerSlide(presentation: song.id, index: 0), .playMedia(film)])
        try? await Task.sleep(nanoseconds: 200_000_000)
        check("reading.macroTogether", live.slide?.presentationID == song.id && live.media?.path == film.path)
        live.run([.playMedia(picture)])
        try? await Task.sleep(nanoseconds: 200_000_000)
        check("reading.macroReplaces", live.slide == nil && live.media?.path == picture.path)

        // Something the operator puts on while a macro waits is on alone: what the macro has left takes its place.
        live.run([.triggerSlide(presentation: song.id, index: 0), .wait(0.3), .playMedia(film)])
        try? await Task.sleep(nanoseconds: 100_000_000)
        live.perform(.triggerSlide(presentation: reading.id, index: 0), source: "test")
        try? await Task.sleep(nanoseconds: 500_000_000)
        check("reading.macroLate", live.slide == nil && live.media?.path == film.path)
        // What a slide has left to put on goes with that slide.
        live.perform(.triggerSlide(presentation: late.id, index: 0), source: "test")
        try? await Task.sleep(nanoseconds: 100_000_000)
        live.perform(.triggerSlide(presentation: reading.id, index: 0), source: "test")
        try? await Task.sleep(nanoseconds: 500_000_000)
        check("reading.slideLate", live.slide?.presentationID == reading.id && live.media == nil)

        // A background one of the song's slides starts with an action is the song's own, and runs on under the rest.
        live.perform(.triggerSlide(presentation: moving.id, index: 0), source: "test")
        try? await Task.sleep(nanoseconds: 200_000_000)      // a slide's actions run just after it goes live
        check("reading.actionStartsMedia", live.media?.path == film.path)
        live.perform(.next, source: "test")
        check("reading.actionMediaStays", live.slide?.index == 1 && live.media?.path == film.path)

        // Slides that change on a timer keep what a macro put up with them, and stop for a video played by hand.
        live.run([.triggerSlide(presentation: timed.id, index: 0), .playMedia(film)])
        try? await Task.sleep(nanoseconds: 900_000_000)
        check("reading.timerKeepsMedia", live.slide?.index == 1 && live.media?.path == film.path)
        live.perform(.triggerSlide(presentation: timed.id, index: 0), source: "test")
        live.perform(.playMedia(film), source: "test")
        try? await Task.sleep(nanoseconds: 700_000_000)
        check("reading.timerStops", live.slide == nil && live.media?.path == film.path)

        // An announcement and a video replace each other too.
        live.perform(.clearAll, source: "test")
        live.perform(.playMedia(film), source: "test")
        live.perform(.triggerSlide(presentation: notice.id, index: 0), source: "test")
        check("reading.noticeTakesFilmOff", live.media == nil && live.announcement?.presentationID == notice.id)
        live.perform(.playMedia(film), source: "test")
        check("reading.filmTakesNoticeOff", live.media?.path == film.path && live.announcement == nil)
        live.perform(.clearAll, source: "test")

        // A background the reading brought itself stays for the rest of it, and takes the video's place.
        live.perform(.triggerSlide(presentation: backed.id, index: 0), source: "test")
        check("reading.bringsItsOwn", live.media?.path == own.path)
        live.perform(.next, source: "test")
        check("reading.keepsItsOwn", live.slide?.index == 1 && live.media?.path == own.path)

        // A see-through theme is no exception.
        live.perform(.playMedia(film), source: "test")
        live.perform(.triggerSlide(presentation: overlay.id, index: 0), source: "test")
        check("reading.seeThroughTakesMedia", live.media == nil)
        live.perform(.playMedia(picture), source: "test")
        check("reading.seeThroughMakesWay", live.slide == nil && live.media?.path == picture.path)

        // A sound stops for a slide, a video and the logo, and clears the screens itself.
        func playing() { live.audio = sound }
        live.perform(.clearAll, source: "test"); playing()
        live.perform(.triggerSlide(presentation: song.id, index: 0), source: "test")
        check("sound.stopsForSlide", live.audio == nil)
        playing(); live.perform(.playMedia(film), source: "test")
        check("sound.stopsForVideo", live.audio == nil && live.media?.path == film.path)
        live.perform(.playMedia(sound), source: "test")
        check("sound.clearsVideo", live.media == nil)
        live.perform(.triggerSlide(presentation: song.id, index: 0), source: "test")
        live.perform(.playMedia(sound), source: "test")
        check("sound.clearsWords", live.slide == nil)
        playing(); live.perform(.clearToLogo, source: "test")
        check("sound.stopsForLogo", live.audio == nil)
        // What sits over the screens stays: overlays and messages.
        let overlayID = UUID()
        live.props = [overlayID]; live.message = Live.LiveMessage(id: overlayID, text: "Parent of 12")
        live.perform(.triggerSlide(presentation: song.id, index: 0), source: "test")
        live.perform(.playMedia(film), source: "test")
        check("sound.overlaysStay", live.props == [overlayID] && live.message != nil)
        live.perform(.clearAll, source: "test")

        // A sound on a slide plays through its presentation, and stops with it.
        live.perform(.triggerSlide(presentation: sung.id, index: 0), source: "test"); playing()
        live.perform(.next, source: "test")
        check("sound.ownStays", live.slide?.index == 1 && live.audio != nil)
        live.perform(.triggerSlide(presentation: song.id, index: 0), source: "test")
        check("sound.ownStopsAfter", live.audio == nil)

        // A sound that can't be found doesn't leave the one before it marked as playing.
        live.perform(.clearAll, source: "test"); playing()
        live.perform(.playMedia(MediaRef(path: "/tmp/one-at-a-time-missing.mp3", kind: .audio)), source: "test")
        check("sound.missing", live.audio == nil)
        // Nor does a music playlist whose files are all gone go round for ever.
        let lost = AudioPlaylist(name: "Reading check lost", tracks: [sound, MediaRef(path: "/tmp/one-at-a-time-gone.mp3", kind: .audio)])
        store.editShow { $0.audioPlaylists.append(lost) }
        live.perform(.playAudioPlaylist(lost.id), source: "test")
        check("sound.playlistMissing", live.audio == nil && AudioDeck.shared.playing == nil && AudioDeck.shared.playlistID == nil)
        store.editShow { $0.audioPlaylists.removeAll { $0.id == lost.id } }

        // Slides and announcements take each other's place.
        live.perform(.triggerSlide(presentation: notice.id, index: 0), source: "test")
        check("reading.noticeTakesSlide", live.slide == nil && live.announcement?.presentationID == notice.id)
        live.perform(.triggerSlide(presentation: song.id, index: 0), source: "test")
        check("reading.slideTakesNotice", live.announcement == nil && live.slide?.presentationID == song.id)

        // Next goes through the service: video, reading, song, picture, sound, announcement, past the header and
        // the empty slot. Previous comes back the same way.
        live.perform(.clearAll, source: "test")
        ui.playlistID = pl.id
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: 0, slide: 0), source: "test")
        var walk: [Int?] = [live.place?.index]
        check("walk.marks", live.itemOnAir(0, in: pl) && live.itemAfterLive(in: pl) == 1)
        for _ in 0..<7 { live.perform(.next, source: "test"); walk.append(live.place?.index) }
        check("walk.next", walk == [0, 1, 1, 2, 4, 5, 7, 8])
        walk = []
        for _ in 0..<6 { live.perform(.previous, source: "test"); walk.append(live.place?.index) }
        check("walk.previous", walk == [7, 5, 4, 2, 1, 1])
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: 5, slide: 0), source: "test"); playing()
        check("walk.soundMarked", live.itemOnAir(5, in: pl) && !live.itemOnAir(4, in: pl) && live.itemAfterLive(in: pl) == 7)
        live.perform(.nextItem, source: "test")
        check("walk.nextItem", live.announcement?.itemIndex == 7 && live.audio == nil)
        live.perform(.previousItem, source: "test")
        check("walk.previousItem", live.place?.index == 5)
        // The Next monitor says what is coming, and stage displays show no words when it isn't a slide.
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: 2, slide: 0), source: "test")
        check("walk.upNext", live.upNext == .media(picture, Live.Place(playlist: pl.id, index: 4)) && live.nextSlide == nil)
        // A song opened while a video plays is what Next starts; the video plays on until then.
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: 0, slide: 0), source: "test")
        ui.presentationID = song.id; ui.itemIndex = 2
        check("walk.openingKeepsVideo", live.media?.path == film.path && live.slide == nil)
        check("walk.openedMarked", live.itemAfterLive(in: pl) == 2 && live.nextCue?.itemIndex == 2)
        live.perform(.next, source: "test")
        check("walk.openedStarts", live.slide?.presentationID == song.id && live.slide?.itemIndex == 2 && live.media == nil)
        // Items moved while one plays: Next still goes on from it.
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: 0, slide: 0), source: "test")
        store.editShow { s in
            if let k = s.playlists.firstIndex(where: { $0.id == pl.id }) { s.playlists[k].items.move(fromOffsets: IndexSet(integer: 0), toOffset: 3) }
        }
        live.perform(.next, source: "test")
        check("walk.followsReorder", live.media?.path == picture.path)

        // The same film cleared and put on again at once is a new showing, and one cleared again doesn't run on unseen.
        live.perform(.clearAll, source: "test"); live.perform(.playMedia(film), source: "test")
        let firstShowing = live.media?.id
        live.run([.clearAll, .playMedia(film)])
        try? await Task.sleep(nanoseconds: 100_000_000)
        check("video.againIsNew", live.media?.path == film.path && live.media?.id != firstShowing)
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        live.perform(.clearAll, source: "test"); live.perform(.playMedia(film), source: "test"); live.perform(.clearAll, source: "test")
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        check("video.noneRunsOn", MediaDeck.shared.slots.allSatisfy { $0.media == nil })
        // A video resting on its last picture starts over when it is played again.
        let once = MediaRef(path: file.path, kind: .video, loop: false)
        live.perform(.playMedia(once), source: "test")
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        check("video.held", live.media?.path == once.path && MediaDeck.shared.heldAtEnd)
        live.perform(.playMedia(once), source: "test")
        check("video.playsAgain", live.media?.path == once.path && !MediaDeck.shared.heldAtEnd && live.player.rate > 0)
        // Looping, then played as one that stops: it stops.
        live.perform(.playMedia(film), source: "test"); live.perform(.playMedia(once), source: "test")
        check("video.newEnding", live.media?.endBehavior == .hold)
        live.perform(.clearAll, source: "test")
        // A slide's own transition holds when the slide also does something.
        var quick = Slide.text("la la"); quick.transition = .cut; quick.actions = [.hideStageMessage]
        let cutting = made("cutting", .song, [quick], theme: blue.id)
        live.perform(.triggerSlide(presentation: cutting.id, index: 0), source: "test")
        try? await Task.sleep(nanoseconds: 100_000_000)
        check("reading.ownTransitionHolds", live.slideTransitionNow == .cut)
        live.perform(.clearAll, source: "test"); store.delete(cutting.id)
        // A video cut in on a player that was fading another out keeps its sound.
        live.perform(.clearAll, source: "test")
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        live.playMedia(film, transition: .cut)
        live.playMedia(MediaRef(path: binFile.path, kind: .video), transition: Transition(kind: .dissolve, duration: 0.8))
        live.playMedia(film, transition: .cut)
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        check("video.cutKeepsSound", MediaDeck.shared.gain == 0 || live.player.volume > 0)
        live.perform(.clearAll, source: "test")
        live.perform(.playMedia(MediaRef(path: "/tmp/one-at-a-time-none.mov", kind: .video)), source: "test")
        check("video.missingSaid", live.activity.last?.contains("Couldn't play one-at-a-time-none.mov") == true)
        live.perform(.clearAll, source: "test")

        // Put the library back as it was.
        comp.stop()
        live.perform(.clearAll, source: "test")
        for p in [reading, backed, overlay, sermon, song, moving, timed, notice, sung, late] { store.delete(p.id) }
        store.editShow { s in
            s.themes = showBefore.themes; s.screens = showBefore.screens; s.playlists = showBefore.playlists
            s.slideTransition = showBefore.slideTransition; s.mediaTransition = showBefore.mediaTransition
        }
        (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex) = keepUI
        live.showScreens = wasShowing
        OutputWindows.shared.sync()
    }
}
#endif
