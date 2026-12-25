// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit
import ImageIO
import IOKit.pwr_mgt
import SwiftUI
import UniformTypeIdentifiers

/// Checks for getting through a service: pictures read off the main thread and ahead of time, the Mac kept awake, and
/// library files that can't be read never saved over. Part of the main regression suite (`BugfixSelfTest`).
extension BugfixSelfTest {
    static func serviceReady(_ check: (String, Bool) -> Void) async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("service-check-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        await pictureFiles(check, folder)
        await otherService(check, folder)
        await keptAwake(check)
        damagedLibrary(check, folder)
    }

    /// A picture red on its left half and blue on its right, saved with an orientation.
    private static func halves(_ url: URL, _ w: Int, _ h: Int, type: UTType = .png, orientation: Int = 1) -> Bool {
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: FrameCompositor.sRGB,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w / 2, height: h))
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)); ctx.fill(CGRect(x: w / 2, y: 0, width: w - w / 2, height: h))
        guard let cg = ctx.makeImage(), let d = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(d, cg, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        return CGImageDestinationFinalize(d)
    }

    private static func colour(_ image: NSImage?, _ x: Double, _ y: Double) -> NSColor? {
        guard let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return NSBitmapImageRep(cgImage: cg).colorAt(x: Int(Double(cg.width) * x), y: Int(Double(cg.height) * y))?.usingColorSpace(.sRGB)
    }
    private static func isRed(_ c: NSColor?) -> Bool { c.map { $0.redComponent > 0.9 && $0.blueComponent < 0.1 } ?? false }
    private static func isBlue(_ c: NSColor?) -> Bool { c.map { $0.blueComponent > 0.9 && $0.redComponent < 0.1 } ?? false }

    @MainActor private static func pictureFiles(_ check: (String, Bool) -> Void, _ folder: URL) async {
        // The same size and colours as the file, turned upright; an enormous one no larger than a screen needs.
        let plain = folder.appendingPathComponent("plain.png"), turned = folder.appendingPathComponent("turned.jpg"), wide = folder.appendingPathComponent("wide.png")
        let big = folder.appendingPathComponent("big.jpg")
        guard halves(plain, 640, 360), halves(turned, 400, 200, type: .jpeg, orientation: 6), halves(wide, 9000, 600), halves(big, 7000, 5000, type: .jpeg) else {
            check("pictures.made", false); return
        }
        let p = PictureFile.read(plain.path)
        check("pictures.asInFile", p?.drawn?.width == 640 && p?.drawn?.height == 360 && isRed(colour(p?.image, 0.2, 0.5)) && isBlue(colour(p?.image, 0.8, 0.5)))
        let t = PictureFile.read(turned.path)
        check("pictures.upright", t?.drawn?.width == 200 && t?.drawn?.height == 400 && isRed(colour(t?.image, 0.5, 0.2)) && isBlue(colour(t?.image, 0.5, 0.8)))
        check("pictures.wideWallKept", PictureFile.read(wide.path)?.drawn?.width == 9000)
        let b = PictureFile.read(big.path)?.drawn
        check("pictures.hugeLimited", b.map { Double($0.width * $0.height) <= PictureFile.mostPixels * 1.01 && $0.width > 4000 && abs(Double($0.width) / Double($0.height) - 1.4) < 0.01 } ?? false)
        check("pictures.missing", PictureFile.read(folder.appendingPathComponent("none.png").path) == nil)

        func room(_ gb: UInt64) -> Int { PictureCache<String>.share(ofMemory: gb << 30, one: 16, least: 512, most: 2048) }
        check("pictures.roomByMemory", room(8) == 512 && room(16) == 1024 && room(64) == 2048 && room(512) == 2048)

        // A thumbnail waits for its small picture, then shows it, and never reads the full one.
        let thumb = SlideMediaStill(media: MediaRef(path: plain.path, kind: .image)).environment(\.isThumbnail, true).frame(width: canvasSize.width, height: canvasSize.height)
        func drawn() -> NSImage? { ImageRenderer(content: thumb).nsImage }
        let before = colour(drawn(), 0.2, 0.5)
        await SmallPictures.shared.warm(plain.path)
        check("pictures.thumbnailLater", !isRed(before) && isRed(colour(drawn(), 0.2, 0.5)) && ImageCache.shared.kept(plain.path) == nil)
        check("pictures.wholeAtOnce", isRed(colour(ImageRenderer(content: SlideMediaStill(media: MediaRef(path: turned.path, kind: .image))
            .frame(width: canvasSize.width, height: canvasSize.height)).nsImage, 0.5, 0.2)))

        // Opening a presentation reads its pictures before a slide is clicked.
        var one = Slide.text("one"), two = Slide.text("two")
        one.media = MediaRef(path: plain.path, kind: .image)
        two.elements.append(PlacedMedia.element(for: MediaRef(path: wide.path, kind: .image)))
        check("pictures.ofSlide", PicturesAhead.pictures(one) == [plain.path] && PicturesAhead.pictures(two) == [wide.path])
        PicturesAhead.shared.open(Presentation(name: "Pictures", kind: .other, groups: [SlideGroup(name: "A", color: .white, slides: [one, two])]))
        await PicturesAhead.shared.finished()
        check("pictures.readAhead", ImageCache.shared.kept(plain.path) != nil && ImageCache.shared.kept(wide.path) != nil)

        // A deck with more pictures than fit is read from the slide in use on, and moving through it reads only what is
        // new. Each of these takes just under a megabyte, and half of the room is two.
        let deck = (0..<8).map { folder.appendingPathComponent("deck\($0).png") }
        guard deck.allSatisfy({ halves($0, 640, 360) }) else { check("pictures.deckMade", false); return }
        let slides = deck.map { url in var s = Slide.text(""); s.media = MediaRef(path: url.path, kind: .image); return s }
        let p8 = Presentation(name: "Deck", kind: .other, groups: [SlideGroup(name: "A", color: .white, slides: slides)])
        let room4 = ImageCache(megabytes: 4), ahead = PicturesAhead(cache: room4)
        func kept() -> [Int] { deck.indices.filter { room4.kept(deck[$0].path) != nil } }
        ahead.open(p8, first: slides[3]); await ahead.finished()
        let first = kept(), five = room4.kept(deck[5].path)
        check("pictures.aheadFromHere", first == [3, 4, 5])
        ahead.open(p8, first: slides[3]); await ahead.finished()
        check("pictures.aheadStops", kept() == first)
        ahead.open(p8, first: slides[4]); await ahead.finished()
        check("pictures.aheadReadsOnlyNew", kept() == [3, 4, 5, 6] && five != nil && room4.kept(deck[5].path) === five)

        // A 16-bit picture is counted at what it takes.
        let deep = folder.appendingPathComponent("deep.png")
        if let ctx = CGContext(data: nil, width: 320, height: 180, bitsPerComponent: 16, bytesPerRow: 0, space: FrameCompositor.sRGB,
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let cg = ctx.makeImage(),
           let d = CGImageDestinationCreateWithURL(deep as CFURL, UTType.png.identifier as CFString, 1, nil) {
            CGImageDestinationAddImage(d, cg, nil); CGImageDestinationFinalize(d)
        }
        let drawnDeep = PictureFile.read(deep.path)?.drawn
        check("pictures.realSize", drawnDeep != nil && room4.ready(deep.path) == drawnDeep.map { $0.bytesPerRow * $0.height } && room4.ready(deep.path) >= 320 * 180 * 8)
        // Saved again under the same name by another app, the new picture is the one shown.
        let again = folder.appendingPathComponent("again.png")
        if halves(again, 640, 360) {
            _ = ImageCache.shared.image(again.path)
            let resaved = halves(again, 320, 180)
            await ReplacedFiles.shared.look()
            check("pictures.savedAgain", resaved && ImageCache.shared.image(again.path)?.size.width == 320)
        } else { check("pictures.savedAgain", false) }
        let away = folder.appendingPathComponent("away.mov")
        await StillFrames.shared.warm(MediaRef(path: away.path, kind: .video))
        check("pictures.awayNotFailed", !StillFrames.shared.settled(MediaRef(path: away.path, kind: .video)))
    }

    /// Moving to another service lets go of the first one's pictures, but never of what is live or what both use.
    @MainActor private static func otherService(_ check: (String, Bool) -> Void, _ folder: URL) async {
        let store = Store.shared, live = Live.shared, ui = UIState.shared, before = store.show
        let was = (ui.playlistID, ui.presentationID, ui.itemIndex)
        let names = ["midweek", "both", "weekend"], files = names.map { folder.appendingPathComponent("\($0).png") }
        guard files.allSatisfy({ halves($0, 640, 360) }) else { check("services.made", false); return }
        let path = files.map(\.path)
        func deck(_ name: String, _ pictures: [String]) -> Presentation {
            Presentation(name: name, kind: .other, groups: [SlideGroup(name: "A", color: .white, slides: pictures.map { var s = Slide.text(""); s.media = MediaRef(path: $0, kind: .image); return s })])
        }
        let first = deck("Midweek deck", [path[0], path[1]]), second = deck("Weekend deck", [path[1], path[2]])
        store.update(first); store.update(second)
        let services = [first, second].map { Playlist(name: $0.name, items: [PlaylistItem(kind: .presentation($0.id))]) }
        store.editShow { $0.playlists += services }
        func open(_ i: Int) async {
            ui.playlistID = services[i].id; ui.itemIndex = 0; ui.presentationID = [first, second][i].id
            await PicturesAhead.shared.finished()
            for p in [first, second][i].groups[0].slides.compactMap(\.media?.path) { await SmallPictures.shared.warm(p) }
        }
        func kept() -> [Bool] { path.map { ImageCache.shared.kept($0) != nil } }

        live.perform(.clearAll, source: "test"); live.slideLeftAt = .distantPast
        await open(0)
        check("services.onlyTheOpenOne", kept() == [true, true, false])
        await open(1)
        ServicePictures.shared.release()
        check("services.otherLetGo", kept() == [false, true, true] && SmallPictures.shared.kept(path[0]) == nil && SmallPictures.shared.kept(path[1]) != nil)

        // Looking at another service while this one is live takes nothing from the screens.
        await open(0)
        live.perform(.triggerSlide(presentation: first.id, index: 0), source: "test")
        await open(1)
        ServicePictures.shared.release()
        check("services.liveKept", kept() == [true, true, true])
        live.perform(.clearAll, source: "test")
        ServicePictures.shared.release()
        check("services.fadingKept", kept()[0])
        live.slideLeftAt = .distantPast
        ServicePictures.shared.release()
        check("services.letGoOnceClear", kept() == [false, true, true])

        // A picture that is an item of the service is read while the slide before it is on.
        let alone = folder.appendingPathComponent("alone.png")
        if halves(alone, 640, 360) {
            let run = Playlist(name: "Picture next", items: [PlaylistItem(kind: .presentation(second.id)), PlaylistItem(kind: .media(MediaRef(path: alone.path, kind: .image)))])
            store.editShow { $0.playlists.append(run) }
            live.trigger(Live.Cue(presentationID: second.id, index: 1, playlistID: run.id, itemIndex: 0))
            await PicturesAhead.shared.finished()
            check("pictures.itemReadAhead", ImageCache.shared.kept(alone.path) != nil)
            live.perform(.clearAll, source: "test")
        } else { check("pictures.itemReadAhead", false) }

        ui.playlistID = was.0; ui.presentationID = was.1; ui.itemIndex = was.2
        store.delete(first.id); store.delete(second.id)
        store.editShow { $0 = before }
    }

    /// Whether macOS has this app down as keeping the displays awake.
    private static func holdsDisplay() -> Bool {
        var all: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&all) == kIOReturnSuccess, let d = all?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
        return (d[NSNumber(value: getpid())] ?? []).contains { ($0[kIOPMAssertionTypeKey] as? String)?.contains("DisplaySleep") == true }
    }

    @MainActor private static func keptAwake(_ check: (String, Bool) -> Void) async {
        func needed(_ o: [OutputTarget], _ showing: Bool = false, playing: Bool = false, sending: Bool = false) -> Bool {
            StayAwake.needed(outputs: o, showing: showing, playing: playing, sending: sending)
        }
        check("awake.outputs", needed([.none, .display("Projector")]) && needed([.ndi(name: "", alpha: false)]) && needed([.decklink(device: 0, mode: "1080p30", keyer: false)]))
        check("awake.asleepInTheWeek", !needed([]) && !needed([.none, .none], true) && !needed([.window]))
        check("awake.playing", needed([.window], true) && needed([], playing: true) && needed([], sending: true))

        let store = Store.shared, live = Live.shared, before = store.show, wasShowing = live.showScreens
        live.perform(.clearAll, source: "test")
        store.editShow { $0.screens = [ScreenConfig(name: "Awake check", role: .audience, output: .window, enabled: true)] }
        live.showScreens = true
        try? await Task.sleep(nanoseconds: 150_000_000)
        let idle = StayAwake.shared.isHeld
        live.perform(.playMedia(MediaRef(path: "#203040", kind: .color)), source: "test")
        try? await Task.sleep(nanoseconds: 150_000_000)
        check("awake.heldWhileShowing", !idle && StayAwake.shared.isHeld && holdsDisplay())
        live.showScreens = false
        try? await Task.sleep(nanoseconds: 150_000_000)
        check("awake.releasedWhenHidden", !StayAwake.shared.isHeld)
        live.perform(.clearAll, source: "test")
        store.editShow { $0 = before }
        live.showScreens = wasShowing
        OutputWindows.shared.sync()
    }

    @MainActor private static func damagedLibrary(_ check: (String, Bool) -> Void, _ folder: URL) {
        let fm = FileManager.default, root = folder.appendingPathComponent("library"), dir = root.appendingPathComponent("Presentations")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let damaged = Data("{\"name\": \"Evening So".utf8), file = dir.appendingPathComponent("Evening Song.json")
        try? damaged.write(to: file)
        let s = Store(root: root)
        check("library.damagedReported", s.problems.contains { $0.contains("evening song.json") })
        s.update(Presentation(name: "Evening Song", groups: [SlideGroup(name: "V", color: .white, slides: [.text("x")])]))
        s.saveNow()
        check("library.damagedKept", (try? Data(contentsOf: file)) == damaged && fm.fileExists(atPath: dir.appendingPathComponent("Evening Song 2.json").path))

        // A damaged show.json is moved aside, or, when it can't be, left alone.
        let show = root.appendingPathComponent("show.json")
        try? damaged.write(to: show)
        let moved = Store(root: root)
        let aside = ((try? fm.contentsOfDirectory(atPath: root.path)) ?? []).first { $0.hasPrefix("show.unreadable") }
        check("library.showMovedAside", aside.flatMap { try? Data(contentsOf: root.appendingPathComponent($0)) } == damaged && !moved.problems.isEmpty)
        try? damaged.write(to: show)
        try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: root.path)
        let locked = Store(root: root)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
        locked.editShow { $0.playlists.append(Playlist(name: "Not saved")) }
        locked.saveNow()
        check("library.showNeverSavedOver", locked.showFileLocked && (try? Data(contentsOf: show)) == damaged)
    }
}
#endif
