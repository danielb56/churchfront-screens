import AppKit
import ImageIO
import SwiftUI

// Pictures are read here, decoded and ready to draw. AppKit reads a file and leaves the decoding for the first time it
// is drawn, which is on the main thread, at the moment a slide goes live: a tenth of a second and more for a 4K picture.

enum PictureFile {
    /// Two 4K screens' worth. A phone's or camera's photo is far more than any screen shows, at four bytes a pixel.
    static let mostPixels = 16_600_000.0

    /// A file's picture, decoded, upright and no larger than any screen needs; `longest` limits its longer side.
    /// Drawings (PDF, SVG) and icons stay as AppKit reads them, sharp at any size. Any thread.
    static func read(_ path: String, longest: Int? = nil) -> (image: NSImage, drawn: CGImage?)? {
        ReplacedFiles.reading(path)
        return autoreleasepool {
            guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil), let type = CGImageSourceGetType(src) as String?,
                  !["com.adobe.pdf", "com.apple.icns", "com.microsoft.ico"].contains(type) else {
                return NSImage(contentsOfFile: path).map { ($0, nil) }
            }
            let at = CGImageSourceGetPrimaryImageIndex(src)
            guard let p = CGImageSourceCopyPropertiesAtIndex(src, at, nil) as? [CFString: Any],
                  let w = (p[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue, let h = (p[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue, w > 0, h > 0 else {
                return NSImage(contentsOfFile: path).map { ($0, nil) }
            }
            let side = longest.map(Double.init) ?? (max(w, h) * min(1, (mostPixels / (w * h)).squareRoot())).rounded(.up)
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, at, [
                kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side,
            ] as CFDictionary) else { return NSImage(contentsOfFile: path).map { ($0, nil) } }
            return (NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height)), cg)
        }
    }
}

/// Full pictures, for the screens.
final class ImageCache: @unchecked Sendable {
    static let shared = ImageCache()
    private var cache: PictureCache<String>
    private let lock = NSLock()

    init(megabytes: Int = PictureCache<String>.share(one: 16, least: 512, most: 2048)) { cache = PictureCache(megabytes: megabytes) }

    func kept(_ path: String) -> NSImage? { lock.lock(); defer { lock.unlock() }; return cache.image(path) }

    /// The picture, read now when it isn't kept. Read outside the lock, so the main thread never waits for one being
    /// read ahead.
    func image(_ path: String) -> NSImage? {
        if let i = kept(path) { return i }
        guard let made = PictureFile.read(path) else { return nil }
        lock.lock(); defer { lock.unlock() }
        if let i = cache.image(path) { return i }
        if let cg = made.drawn { cache.keep(made.image, drawn: cg, for: path) } else { cache.keep(made.image, for: path) }
        return made.image
    }

    /// Reads the picture when it isn't kept, and gives the memory it takes: a 16-bit one takes twice an 8-bit one.
    func ready(_ path: String) -> Int {
        guard image(path) != nil else { return 0 }
        lock.lock(); defer { lock.unlock() }
        return cache.size(path) ?? 0
    }

    var limit: Int { lock.lock(); defer { lock.unlock() }; return cache.limit }
    func trim() { lock.lock(); cache.trim(to: cache.limit / 4); lock.unlock() }
    func drop(_ paths: Set<String>) { lock.lock(); cache.drop(paths.contains); lock.unlock() }
}

/// Small pictures, for thumbnails: a deck of forty full size ones would be over a gigabyte.
@MainActor
final class SmallPictures {
    static let shared = SmallPictures()
    nonisolated static let longest = 1024
    private var cache = PictureCache<String>(megabytes: 128)
    /// Two at a time and at low priority, so a deck being opened never takes the machine from what's live.
    private let work: OperationQueue = { let q = OperationQueue(); q.maxConcurrentOperationCount = 2; q.qualityOfService = .utility; return q }()

    func kept(_ path: String) -> NSImage? { cache.image(path) }

    func image(_ path: String) -> NSImage? {
        if let i = cache.image(path) { return i }
        guard let made = PictureFile.read(path, longest: Self.longest) else { return nil }
        keep(made, path)
        return made.image
    }

    /// Reads one off the main thread.
    func warm(_ path: String) async {
        guard cache.image(path) == nil else { return }
        let made = await withCheckedContinuation { c in work.addOperation { c.resume(returning: PictureFile.read(path, longest: Self.longest)) } }
        if let made, cache.image(path) == nil { keep(made, path) }
    }

    private func keep(_ made: (image: NSImage, drawn: CGImage?), _ path: String) {
        if let cg = made.drawn { cache.keep(made.image, drawn: cg, for: path) } else { cache.keep(made.image, for: path) }
    }

    func trim() { cache.trim(to: cache.limit / 4) }
    func drop(_ paths: Set<String>) { cache.drop(paths.contains) }
}

// MARK: Reading ahead

/// Reads the pictures the operator is about to need, off the main thread: the next slide's, then those after it, then
/// the rest of the presentation's. It stops at half the room for pictures, so it never pushes out what is on the
/// screens or what it has just read.
@MainActor
final class PicturesAhead {
    static let shared = PicturesAhead()
    private let cache: ImageCache
    /// One at a time and at low priority: what is live comes first, and a newer request finds the picture an older one
    /// was still reading.
    private let work: OperationQueue = { let q = OperationQueue(); q.maxConcurrentOperationCount = 1; q.qualityOfService = .utility; return q }()

    init(cache: ImageCache = .shared) { self.cache = cache }

    func open(_ p: Presentation?, first slide: Slide? = nil) {
        guard let p else { return }
        work.cancelAllOperations()                 // a newer request ends the older one
        var slides = p.ordered().map(\.slide)
        if let slide, let at = slides.firstIndex(where: { $0.id == slide.id }) { slides = Array(slides[at...] + slides[..<at]) }
        var seen = Set<String>()
        let paths = (Self.paths(Store.shared.theme(for: p).media.map { [$0] } ?? []) + slides.flatMap(Self.pictures)).filter { seen.insert($0).inserted }
        guard !paths.isEmpty else { return }
        let read = BlockOperation()
        read.addExecutionBlock { [cache, unowned read] in
            var room = cache.limit / 2
            for path in paths where !read.isCancelled && room > 0 { room -= cache.ready(path) }
        }
        work.addOperation(read)
    }

    /// Reads one picture that comes next by itself, an item of the service.
    func open(picture m: MediaRef) {
        guard m.kind == .image else { return }
        work.cancelAllOperations()
        let path = m.path
        work.addOperation { [cache] in _ = cache.ready(path) }
    }

    /// Waits for what has been asked for so far.
    func finished() async { await withCheckedContinuation { c in work.addBarrierBlock { c.resume() } } }

    /// Every picture and video file a slide shows or fires.
    nonisolated static func files(_ s: Slide) -> [String] { [s.media].compactMap { $0?.path } + files(s.elements) }
    nonisolated static func files(_ e: [SlideElement]) -> [String] {
        e.flatMap { e -> [String] in
            var f = [e.media?.path, e.imagePath].compactMap { $0 }
            if case .media(let r)? = e.source { f.append(r.path) }
            return f
        }
    }

    /// The picture files a slide shows or fires.
    nonisolated static func pictures(_ s: Slide) -> [String] {
        paths([s.media].compactMap { $0 } + s.elements.flatMap { e -> [MediaRef] in
            var m = [e.media].compactMap { $0 }
            if case .media(let r)? = e.source { m.append(r) }
            return m
        }) + s.elements.compactMap(\.imagePath)
    }
    nonisolated private static func paths(_ m: [MediaRef]) -> [String] { m.filter { $0.kind == .image }.map(\.path) }
}

/// Lets go of a service's pictures once the operator has moved to another one, so only the service in use takes memory.
/// Pictures both services use stay, and so does anything still live or open, whichever service it is from.
@MainActor
final class ServicePictures {
    static let shared = ServicePictures()
    /// After any fade, and long enough that a quick look at another service and back reads nothing again.
    private static let wait = 10.0
    private var loaded: Set<UUID> = []             // services whose pictures may still be kept
    private var waiting = false

    /// The window moved to another service or presentation, or what is live changed.
    func changed() {
        let used = inUse()
        loaded.formUnion(used)
        guard loaded != used, !waiting else { return }
        waiting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.wait) {
            MainActor.assumeIsolated { self.waiting = false; self.release() }
        }
    }

    func release() {
        let used = inUse(), left = loaded.subtracting(used)
        guard !left.isEmpty else { return }
        let staying = used.reduce(into: Set<String>()) { $0.formUnion(files($1)) }, held = heldFiles()
        var going = Set<String>()
        loaded = used
        for id in left {
            let own = files(id).subtracting(staying)
            if !own.isDisjoint(with: held) { loaded.insert(id) }      // looked at again at the next change
            going.formUnion(own.subtracting(held))
        }
        guard !going.isEmpty else { return }
        ImageCache.shared.drop(going); AdjustedImages.shared.drop(going); StillFrames.shared.drop(going)
        SmallPictures.shared.drop(going.subtracting(Store.shared.show.media.map(\.path)))      // the media bin shows these
    }

    /// The service in the window, and any with something live.
    private func inUse() -> Set<UUID> {
        let live = Live.shared
        return Set([UIState.shared.playlistID ?? Store.shared.currentPlaylist?.id, live.slide?.playlistID, live.announcement?.playlistID].compactMap { $0 })
    }

    private func files(_ service: UUID) -> Set<String> {
        var all = Set<String>()
        for item in Store.shared.playlist(service)?.items ?? [] {
            switch item.kind {
            case .presentation(let id): all.formUnion(files(of: Store.shared.presentation(id)))
            case .media(let m): all.insert(m.path)
            default: break
            }
        }
        return all
    }

    private func files(of p: Presentation?) -> Set<String> {
        guard let p else { return [] }
        return Set(p.groups.flatMap(\.slides).flatMap(PicturesAhead.files) + [Store.shared.theme(for: p).media?.path].compactMap { $0 })
    }

    /// What is on a screen, fading off one, or open in the window.
    private func heldFiles() -> Set<String> {
        let live = Live.shared, store = Store.shared
        var cues = [live.slide, live.announcement]
        if Date().timeIntervalSince(live.slideLeftAt) < Self.wait - 1 { cues.append(live.leftSlide) }
        var all = files(of: store.presentation(UIState.shared.presentationID))
        for c in cues { all.formUnion(files(of: live.presentation(for: c))) }
        all.formUnion(([live.media, store.show.logo] + live.canvasMedia.values.map { $0 }).compactMap { $0?.path })
        all.formUnion(store.show.props.flatMap { PicturesAhead.files($0.elements) })
        return all
    }
}

/// Notices a picture or video saved again under the same name by another app, so the new one is shown the next time it
/// is needed. Files are looked at as this app comes to the front. One that can't be found now is left as it was kept.
@MainActor
@Observable
final class ReplacedFiles {
    static let shared = ReplacedFiles()
    /// Moves on when kept pictures were let go of, so thumbnails draw again.
    private(set) var turn = 0

    struct Stamp: Equatable { var date: Date; var size: Int }
    nonisolated private static let lock = NSLock()
    nonisolated(unsafe) private static var stamps: [String: Stamp] = [:]

    nonisolated static func stamp(_ path: String) -> Stamp? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: path), let date = a[.modificationDate] as? Date else { return nil }
        return Stamp(date: date, size: (a[.size] as? NSNumber)?.intValue ?? 0)
    }

    /// Called just before a file is read. The first reading counts, as an older picture may still be kept from it.
    nonisolated static func reading(_ path: String) {
        lock.lock(); let known = stamps[path] != nil; lock.unlock()
        guard !known, let now = stamp(path) else { return }
        lock.lock(); if stamps[path] == nil { stamps[path] = now }; lock.unlock()
    }

    func watch() {
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in await ReplacedFiles.shared.look() }
        }
    }

    /// Looks off the main thread: the files may be on a file server.
    func look() async {
        let changed = await Task.detached(priority: .utility) { () -> Set<String> in
            Self.lock.lock(); let known = Self.stamps; Self.lock.unlock()
            return Set(known.filter { path, was in Self.stamp(path).map { $0 != was } ?? false }.keys)
        }.value
        if !changed.isEmpty { letGo(changed) }
    }

    /// Drops everything kept from these files, so they are read again.
    func letGo(_ changed: Set<String>) {
        Self.lock.lock(); for path in changed { Self.stamps[path] = nil }; Self.lock.unlock()
        ImageCache.shared.drop(changed); SmallPictures.shared.drop(changed)
        AdjustedImages.shared.drop(changed); StillFrames.shared.drop(changed); MediaLibrary.shared.forget(changed)
        turn += 1
    }
}

/// Lets go of pictures nothing is showing when the Mac runs out of memory, before macOS starts closing apps. What is on
/// a screen is held by that screen.
@MainActor
enum LowMemory {
    private static var source: DispatchSourceMemoryPressure?
    static func watch() {
        let s = DispatchSource.makeMemoryPressureSource(eventMask: .critical, queue: .main)
        s.setEventHandler { MainActor.assumeIsolated { trim(); Live.shared.log("This Mac is low on memory. Close other apps.") } }
        s.resume()
        source = s
    }
    static func trim() {
        ImageCache.shared.trim(); SmallPictures.shared.trim(); AdjustedImages.shared.trim(); StillFrames.shared.trim()
    }
}

// MARK: In thumbnails

private struct IsThumbnailKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Drawn as a thumbnail in the window: its pictures are small, and are read in the background, so opening a deck of
    /// pictures doesn't hold the window. Never set for an output or a one-off drawing, which must be whole at once.
    var isThumbnail: Bool {
        get { self[IsThumbnailKey.self] }
        set { self[IsThumbnailKey.self] = newValue }
    }
}

/// A thumbnail's picture once it has been read; nothing until then.
struct ThumbnailPicture<Content: View>: View {
    var media: MediaRef
    @ViewBuilder var content: () -> Content
    @State private var read = false

    private var ready: Bool {
        switch media.kind {
        case .image: SmallPictures.shared.kept(media.path) != nil
        case .video: StillFrames.shared.settled(media)
        default: true
        }
    }

    var body: some View {
        let _ = ReplacedFiles.shared.turn
        ZStack {
            if read || ready { content() } else { Color(white: 0.08) }
        }
        .task(id: media.path) {
            guard !ready else { return }
            if media.kind == .image { await SmallPictures.shared.warm(media.path) } else { await StillFrames.shared.warm(media) }
            read = true
        }
    }
}
