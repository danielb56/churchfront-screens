// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit
import AVFoundation
import CoreImage

/// Checks for how pictures are drawn, kept and sent: the picture cache, a placed video's size, resizing on the
/// canvas, frames and overlays used again, stage redraws, and splitting a Scripture Wave verse. Part of the main
/// regression suite (`BugfixSelfTest`). Made-up words stand in for verses; nothing is sent to a screen or the network.
extension BugfixSelfTest {
    static func renderingFixes(_ check: (String, Bool) -> Void) async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("render-check-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        pictureCache(check, folder)
        await placedVideoSize(check, folder)
        canvasResize(check)
        await framesUsedAgain(check)
        stageRedraws(check)
        waveReadings(check)
        waveSplits(check)
        waveSheet(check)
        await encoderStops(check)
    }

    /// Frames still on their way when the streaming program stops by itself don't take the app down with it.
    private static func encoderStops(_ check: (String, Bool) -> Void) async {
        if let s = try? Streamer(ffmpeg: "/usr/bin/true", targets: ["rtmp://127.0.0.1/none"], audioDevice: nil, onFail: { _ in }) {
            var pb: CVPixelBuffer?
            CVPixelBufferCreate(nil, 1920, 1080, kCVPixelFormatType_32BGRA, nil, &pb)
            try? await Task.sleep(nanoseconds: 500_000_000)
            if let pb { s.deliver(pb) }
            try? await Task.sleep(nanoseconds: 300_000_000)
            s.stop()
            check("stream.survivesEncoderStopping", true)
        } else { check("stream.survivesEncoderStopping", false) }
    }

    // MARK: Pictures

    private static func solid(_ w: Int, _ h: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: FrameCompositor.sRGB,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }

    /// The box the lit pixels of a picture fill, from its top left.
    private static func lit(_ image: CGImage) -> CGRect {
        let w = image.width, h = image.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: FrameCompositor.sRGB,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = ctx.data else { return .null }
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let p = data.assumingMemoryBound(to: UInt8.self)
        var x0 = w, y0 = h, x1 = -1, y1 = -1
        for y in 0..<h { for x in 0..<w where p[(y * w + x) * 4] > 128 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        return x1 < 0 ? .null : CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)
    }

    private static func pictureCache(_ check: (String, Bool) -> Void, _ folder: URL) {
        var cache = PictureCache<Int>(megabytes: 1)         // room for four pictures of 256 by 256
        func keep(_ side: Int, for key: Int) {
            guard let cg = solid(side, side) else { return }
            cache.keep(NSImage(cgImage: cg, size: NSSize(width: side, height: side)), drawn: cg, for: key)
        }
        for i in 0..<4 { keep(256, for: i) }
        check("cache.fills", cache.count == 4 && cache.bytes == 1 << 20)
        _ = cache.image(0)                                  // used again, so 1 is now the oldest
        keep(256, for: 4)
        check("cache.oldestGoes", cache.image(1) == nil && cache.image(0) != nil && cache.image(4) != nil && cache.bytes <= cache.limit)
        keep(1024, for: 5)
        check("cache.newestStays", cache.image(5) != nil && cache.count == 1)
        keep(64, for: 5)
        check("cache.replacedCountsOnce", cache.count == 1 && cache.bytes == 64 * 64 * 4)

        // A drag's pictures are drawn but not kept, and trim or volume don't make a second copy of one.
        let file = folder.appendingPathComponent("still.png")
        guard let cg = solid(160, 90), let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]), (try? png.write(to: file)) != nil else {
            check("cache.dragNotKept", false); return
        }
        var media = MediaRef(path: file.path, kind: .image)
        let images = AdjustedImages.shared, before = images.cachedCount
        for w in 0..<20 { _ = images.image(media, size: CGSize(width: 200 + w, height: 100), scale: 0.75, passing: true) }
        check("cache.dragNotKept", images.cachedCount == before && images.image(media, size: CGSize(width: 200, height: 100), scale: 0.75, passing: true) != nil)
        _ = images.image(media, size: CGSize(width: 200, height: 100), scale: 1.5)
        var a = MediaAdjust(); a.inPoint = 2; a.speed = 1.5; a.volume = 0.3; a.end = .hold; a.width = 700; a.height = 50
        media.adjust = a
        _ = images.image(media, size: CGSize(width: 200, height: 100), scale: 1.5)
        check("cache.onlyPictureCounts", images.cachedCount == before + 1)
        a.scaling = .custom
        check("cache.customSizeCounts", a.pictureOnly.width == 700 && a.pictureOnly.height == 50 && a.pictureOnly.speed == 1)
    }

    // MARK: A placed video

    /// A white video, a second long.
    static func video(_ url: URL, width: Int, height: Int) async -> Bool {
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return false }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        guard writer.startWriting() else { return false }
        writer.startSession(atSourceTime: .zero)
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()] as CFDictionary, &pb)
        guard let pb else { return false }
        CVPixelBufferLockBaseAddress(pb, [])
        memset(CVPixelBufferGetBaseAddress(pb), 255, CVPixelBufferGetBytesPerRow(pb) * height)
        CVPixelBufferUnlockBaseAddress(pb, [])
        for i in 0..<10 {
            for _ in 0..<100 where !input.isReadyForMoreMediaData { try? await Task.sleep(nanoseconds: 10_000_000) }
            guard adaptor.append(pb, withPresentationTime: CMTime(value: Int64(i), timescale: 10)) else { return false }
        }
        input.markAsFinished()
        await writer.finishWriting()
        return writer.status == .completed
    }

    private static func placedVideoSize(_ check: (String, Bool) -> Void, _ folder: URL) async {
        let url = folder.appendingPathComponent("placed.mov")
        guard await video(url, width: 320, height: 180) else { check("placedVideo.made", false); return }
        let asset = AVURLAsset(url: url), box = CGSize(width: 800, height: 450)
        var a = MediaAdjust(); a.scaling = .custom; a.width = 400; a.height = 225; a.offsetX = 100
        // As a still: 400 by 225, its middle 100 to the right of the box's.
        let wanted = CGRect(x: 300, y: 112.5, width: 400, height: 225)
        func near(_ r: CGRect, _ k: CGFloat) -> Bool {
            abs(r.minX - wanted.minX * k) <= 2 && abs(r.minY - wanted.minY * k) <= 2 && abs(r.width - wanted.width * k) <= 3 && abs(r.height - wanted.height * k) <= 3
        }
        func frame(_ comp: AVVideoComposition?) async -> CGRect {
            let gen = AVAssetImageGenerator(asset: asset)
            gen.videoComposition = comp
            return (try? await gen.image(at: .zero).image).map(lit) ?? .null
        }
        let onAir = await frame(MediaFilter.composition(for: asset, a, renderSize: box, designSize: box))
        check("placedVideo.customSize", near(onAir, 1))
        let half = CGSize(width: 400, height: 225)
        let preview = await frame(MediaFilter.composition(for: asset, a, renderSize: half, designSize: box))
        check("placedVideo.previewSameShape", near(preview, 0.5))
        if let still = AdjustedImages.shared.image(MediaRef(path: url.path, kind: .video, adjust: a), size: box, scale: 1)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            check("placedVideo.likeItsStill", near(lit(still), 1))
        } else { check("placedVideo.likeItsStill", false) }

        // An adjusted video in two boxes of different sizes is drawn for each; one left as it is is shared.
        let players = ElementPlayers.shared
        let adjusted = MediaRef(path: url.path, kind: .video, adjust: a), plain = MediaRef(path: url.path, kind: .video)
        let small = CGSize(width: 400, height: 300)
        let one = players.retain(.init(media: adjusted, size: box)), two = players.retain(.init(media: adjusted, size: small))
        let three = players.retain(.init(media: plain, size: box)), four = players.retain(.init(media: plain, size: small))
        check("placedVideo.perBox", one !== two && two.player.currentItem?.videoComposition?.renderSize == small && three === four)
        players.release(.init(media: adjusted, size: box))
        check("placedVideo.releasedApart", one.users == 0 && two.users == 1)
        players.release(.init(media: adjusted, size: small))
        players.release(.init(media: plain, size: box)); players.release(.init(media: plain, size: small))
        check("placedVideo.allReleased", two.users == 0 && three.users == 0)
    }

    // MARK: Resizing on the canvas

    private static func canvasResize(_ check: (String, Bool) -> Void) {
        let start = Box(x: 100, y: 100, w: 800, h: 450)
        let shape = start.w / start.h
        let corners = BoxHandle.allCases.filter(\.isCorner)
        check("resize.cornersKeepShape", corners.count == 4 && corners.allSatisfy { h in
            // Sides land on whole points, so the shape is kept to the nearest point.
            let b = h.resize(start, dx: 90, dy: 10, rules: .init(keepShape: true)).box
            return abs(b.w / shape - b.h) <= 1 && b.w != start.w
        })
        let side = BoxHandle.right.resize(start, dx: 120, dy: 40).box
        check("resize.sidesApart", side.w == 920 && side.h == 450)
    }

    // MARK: Frames and overlays used again

    private final class Kept: FrameSink, @unchecked Sendable {
        let repeatStillEvery: Double?
        private let lock = NSLock(); private var frames: [CVPixelBuffer] = []
        init(every: Double?) { repeatStillEvery = every }
        func deliver(_ b: CVPixelBuffer) { lock.lock(); frames.append(b); lock.unlock() }
        func take() -> [CVPixelBuffer] { lock.lock(); defer { frames = []; lock.unlock() }; return frames }
    }

    private static func middle(_ pb: CVPixelBuffer) -> UInt8 {
        CVPixelBufferLockBaseAddress(pb, .readOnly); defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return 0 }
        return base.assumingMemoryBound(to: UInt8.self)[(CVPixelBufferGetHeight(pb) / 2) * CVPixelBufferGetBytesPerRow(pb) + (CVPixelBufferGetWidth(pb) / 2) * 4 + 2]
    }

    @MainActor private static func framesUsedAgain(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared
        let showBefore = store.show, wasShowing = live.showScreens
        live.showScreens = false; OutputWindows.shared.sync()
        live.perform(.clearAll, source: "test")
        let screen = ScreenConfig(name: "Render check", role: .audience, output: .none, enabled: true)
        store.editShow { $0.screens.append(screen); $0.mediaTransition = Transition(kind: .dissolve, duration: 0.4) }
        let comp = FrameCompositor(screenID: screen.id, width: 320, height: 180, frameRate: 30, keying: false)
        let sink = Kept(every: nil)
        comp.add(sink); comp.start()
        // A colour fades in from nothing, then stays: the frame that is repeated must be the finished one.
        live.perform(.playMedia(MediaRef(path: "#FF0000", kind: .color)), source: "test")
        try? await Task.sleep(nanoseconds: 900_000_000)
        // A slow Mac can still be drawing the fade.
        for _ in 0..<60 { if sink.take().last.map({ middle($0) >= 250 }) == true { break }; try? await Task.sleep(nanoseconds: 100_000_000) }
        let drawn = comp.repeatedFrames
        try? await Task.sleep(nanoseconds: 300_000_000)
        let held = sink.take()
        check("frames.stillRepeats", held.count >= 5 && comp.repeatedFrames > drawn && held.dropFirst().allSatisfy { $0 === held[0] })
        check("frames.finishedPictureHeld", held.last.map { middle($0) >= 250 } ?? false)
        // A change is drawn, not the kept frame.
        live.perform(.playMedia(MediaRef(path: "#000000", kind: .color)), source: "test")
        var black = false
        for _ in 0..<70 {
            try? await Task.sleep(nanoseconds: 100_000_000)
            black = sink.take().last.map { middle($0) <= 5 } ?? false
            if black { break }
        }
        check("frames.changeReplacesKept", black)

        // Words: drawn once, used again after an unrelated edit, drawn again when they change.
        let song = Presentation(name: "Render check song", kind: .other, groups: [SlideGroup(name: "A", color: .white, slides: [.text("one two"), .text("three four")])])
        let other = Presentation(name: "Render check other", kind: .other, groups: [SlideGroup(name: "A", color: .white, slides: [.text("elsewhere")])])
        store.update(song); store.update(other)
        live.perform(.triggerSlide(presentation: song.id, index: 0), source: "test")
        try? await Task.sleep(nanoseconds: 100_000_000)
        comp.refreshOverlay()
        let first = comp.overlaysDrawn
        var edited = other; edited.name = "Render check, renamed"
        store.update(edited)
        comp.refreshOverlay()
        check("overlay.usedAgain", first > 0 && comp.overlaysDrawn == first)
        var words = song; words.groups[0].slides[0].elements[0].text = "five six"
        store.update(words)
        comp.refreshOverlay()
        check("overlay.drawnOnChange", comp.overlaysDrawn > first)
        // A clock is drawn every time, and so is a slide whose picture couldn't be read.
        words.groups[0].slides[0].elements[0].text = "{time:seconds}"
        store.update(words); comp.refreshOverlay()
        let clock = comp.overlaysDrawn; comp.refreshOverlay()
        check("overlay.clockDrawn", comp.overlaysDrawn == clock + 1)
        words.groups[0].slides[0].elements = [SlideElement(text: "plain", box: Box(x: 0, y: 0, w: 900, h: 300)), PlacedMedia.element(for: MediaRef(path: "/not-there/\(UUID()).png", kind: .image))]
        store.update(words); comp.refreshOverlay()
        let missing = comp.overlaysDrawn; comp.refreshOverlay()
        check("overlay.missingPictureRetried", comp.overlaysDrawn == missing + 1)

        comp.stop()
        live.perform(.clearAll, source: "test")
        store.delete(song.id); store.delete(other.id)
        store.editShow { $0 = showBefore }
        live.showScreens = wasShowing; OutputWindows.shared.sync()
    }

    // MARK: Stage screens

    @MainActor private static func stageRedraws(_ check: (String, Bool) -> Void) {
        let store = Store.shared, live = Live.shared, showBefore = store.show
        let box = Box(x: 0, y: 0, w: 900, h: 500)
        var layout = StageLayout(name: "Render check"), screen = ScreenConfig(name: "Render check stage", role: .stage, output: .none, enabled: true)
        layout.items = [StageItem(kind: .currentSlide, box: box), StageItem(kind: .nextText, box: box), StageItem(kind: .stageMessage, box: box)]
        screen.stageLayoutID = layout.id
        store.editShow { $0.stageLayouts.append(layout); $0.screens.append(screen) }
        func set(_ kinds: [StageItemKind]) {
            store.editShow { s in if let i = s.stageLayouts.firstIndex(where: { $0.id == layout.id }) { s.stageLayouts[i].items = kinds.map { StageItem(kind: $0, box: box) } } }
        }
        var song = Presentation(name: "Render check stage song", kind: .other, groups: [SlideGroup(name: "A", color: .white, slides: [.text("one"), .text("two")])])
        store.update(song)
        live.perform(.triggerSlide(presentation: song.id, index: 0), source: "test")
        check("stage.stillNotRedrawn", !OverlayStage.ticks(screen))
        for kind in [StageItemKind.clock, .timer, .videoCountdown, .playback, .screen] {
            set([.currentText, kind])
            check("stage.ticks.\(kind.rawValue)", OverlayStage.ticks(screen))
        }
        set([.currentSlide])
        song.groups[0].slides[0].elements[0].text = "It is {time}"
        store.update(song)
        check("stage.ticks.tokenOnSlide", OverlayStage.ticks(screen))
        live.perform(.clearAll, source: "test")
        store.delete(song.id)
        store.editShow { $0 = showBefore }
    }

    // MARK: Scripture Wave

    private static func verse(_ words: String, _ last: String, _ source: ScriptureSource? = nil) -> Slide {
        var s = Slide.text(words + "\n" + last, label: "John 3:16")
        s.scripture = source
        return s
    }
    private static func reading(_ s: Slide, _ p: Presentation) -> ScriptureWave.Reading? {
        if case .reading(let r) = ScriptureWave.reading(of: s, in: p) { return r }
        return nil
    }
    private static func passage(_ slides: [Slide]) -> Presentation {
        Presentation(name: "Render check verse", kind: .scripture, groups: [SlideGroup(name: "Reading", color: .white, slides: slides)])
    }

    private static func waveReadings(_ check: (String, Bool) -> Void) {
        for (n, name) in ["NIV-UK", "NASB'95", "NRSV(CE)", "NIV UK", "The Long Bible Name"].enumerated() {
            let s = verse("mercy and peace", "John 3:16 " + name, ScriptureSource(reference: "John 3:16", translation: name))
            let r = reading(s, passage([s]))
            check("wave.translation.\(n)", r?.body == "mercy and peace" && r?.translation == name && r?.passage == "3:16")
            check("wave.translation.slide.\(n)", ScriptureReference.split("mercy and peace\nJohn 3:16 " + name, label: "John 3:16", translation: name)?.verse == "mercy and peace")
        }
        // Words that only begin like a reference stay in the verse.
        let s = verse("mercy and peace", "John 3:16 is where it says", ScriptureSource(reference: "John 3:16", translation: "KJV"))
        check("wave.translation.notWords", reading(s, passage([s]))?.body.contains("is where it says") == true)
    }

    private static func waveSplits(_ check: (String, Bool) -> Void) {
        func words(_ n: Int) -> String { (1...n).map { $0 % 6 == 0 ? "mercy," : "mercy" }.joined(separator: " ") }
        func slides(_ p: Presentation) -> [Slide] { p.groups[0].slides }
        func sizes(_ p: Presentation) -> Set<Int> { Set(slides(p).compactMap { ScriptureWave.state(of: $0, in: p).content?.percent }) }
        let source = ScriptureSource(reference: "John 3:16", translation: "KJV")

        // The left panel holds more than the bar, so its splits are longer.
        let long = verse(words(90), "John 3:16 KJV", source), p = passage([long])
        let bar = ScriptureWave.split(long, in: p), panel = ScriptureWave.split(long, in: p, left: true)
        check("wave.split.panelNeedsFewer", (bar?.count ?? 0) > max(1, panel?.count ?? 1))
        check("wave.split.panelFits", (panel ?? [long]).allSatisfy { s in
            guard let c = ScriptureWave.state(of: s, in: passage(panel ?? [long]), left: true).content else { return false }
            return ScriptureWaveLayout(c).fits
        })

        // Splitting a piece again keeps the verse whole: one size, pieces numbered through, every word once.
        guard let made = ScriptureWave.splitting(slide: long.id, in: p) else { check("wave.resplit.made", false); return }
        var fuller = made                                   // one piece is edited to more words, so it can be split again
        fuller.groups[0].slides[1].elements[0].text = words(60) + "\nJohn 3:16 KJV"
        let before = slides(made).count
        if let again = ScriptureWave.splitting(slide: slides(fuller)[1].id, in: fuller) {
            let tags = slides(again).compactMap(\.scripture)
            check("wave.resplit.oneVerse", tags.count > before && Set(tags.compactMap(\.split)).count == 1 && tags.compactMap(\.part) == Array(1...tags.count)
                  && tags.allSatisfy { $0.parts == tags.count })
            check("wave.resplit.oneSize", sizes(again).count == 1 && sizes(again) == sizes(fuller))
            check("wave.resplit.everyWord", slides(again).compactMap { reading($0, again)?.body }.joined(separator: " ") == slides(fuller).compactMap { reading($0, fuller)?.body }.joined(separator: " "))
        } else { check("wave.resplit.oneVerse", false) }

        // The same with pieces made before sources were kept.
        var old = fuller
        for i in old.groups[0].slides.indices { old.groups[0].slides[i].scripture = nil }
        if let again = ScriptureWave.splitting(slide: slides(old)[1].id, in: old) {
            check("wave.resplit.legacy", slides(again).count > before && sizes(again).count == 1 && sizes(again) == sizes(old))
        } else { check("wave.resplit.legacy", false) }
    }

    private static func waveSheet(_ check: (String, Bool) -> Void) {
        func content(_ body: String, left: Bool = false, opacity: Double = 0.75) -> ScriptureWave.Content {
            .init(reading: .init(book: "Psalm", passage: "107:20", translation: "KJV", body: body, words: 3), percent: 100, opacity: opacity, left: left)
        }
        // Drawn from the start, in one go.
        func fresh(_ c: ScriptureWave.Content, _ scale: CGFloat) -> CFData? {
            let w = Int(1920 * scale), h = Int(1080 * scale)
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
            ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: scale, y: -scale)
            ScriptureWaveRenderer.draw(c, in: ctx)
            return ctx.makeImage()?.dataProvider?.data
        }
        var same = true
        for (c, scale) in [(content("grace and truth"), 1.0), (content("peace be still"), 1.0), (content("grace and truth", left: true), 1.0),
                           (content("grace and truth", opacity: 0.25), 1.0), (content("grace and truth"), 0.5), (content("peace be still"), 1.0)] {
            let kept = ScriptureWaveRenderer.image(c, scale: scale)?.dataProvider?.data
            same = same && kept != nil && kept == fresh(c, scale)
        }
        check("wave.sheet.sameToThePixel", same)
        let tooLong = ScriptureWaveRenderer.image(content(Array(repeating: "mercy", count: 600).joined(separator: " ")), scale: 0.5)
        check("wave.sheet.tooLongStaysClear", tooLong.map { lit($0).isNull } ?? false)
    }
}
#endif
