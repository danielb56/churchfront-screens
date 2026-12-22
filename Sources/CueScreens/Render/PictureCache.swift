import AppKit

/// Pictures kept by how much memory they take, the least recently used let go first. A limit on how many said
/// nothing about memory: one full screen still is as large as a hundred thumbnails.
struct PictureCache<Key: Hashable> {
    private struct Entry { var image: NSImage; var bytes: Int; var used: UInt64 }
    let limit: Int
    private(set) var bytes = 0
    private var entries: [Key: Entry] = [:]
    private var clock: UInt64 = 0

    init(megabytes: Int) { limit = megabytes << 20 }

    /// Room for pictures on this Mac: a share of its memory, at least `least` and at most `most` megabytes, so a Mac
    /// with plenty keeps a whole service's pictures ready and a small one is never crowded.
    static func share(ofMemory memory: UInt64 = ProcessInfo.processInfo.physicalMemory, one part: UInt64, least: Int, most: Int) -> Int {
        min(most, max(least, Int((memory / part) >> 20)))
    }

    var count: Int { entries.count }

    /// The memory one kept picture takes; nil when it isn't kept.
    func size(_ key: Key) -> Int? { entries[key]?.bytes }

    /// The picture kept for a key, counted as used now.
    mutating func image(_ key: Key) -> NSImage? {
        guard let i = entries.index(forKey: key) else { return nil }
        clock += 1
        entries.values[i].used = clock
        return entries.values[i].image
    }

    /// Keeps a picture made from pixels already drawn, counted by those.
    mutating func keep(_ image: NSImage, drawn: CGImage, for key: Key) {
        keep(image, for: key, size: drawn.bytesPerRow * drawn.height)
    }

    /// Keeps a picture read from a file.
    mutating func keep(_ image: NSImage, for key: Key) { keep(image, for: key, size: Self.bytes(image)) }

    /// The newest always stays, even when it is over the limit by itself.
    private mutating func keep(_ image: NSImage, for key: Key, size: Int) {
        clock += 1
        if let old = entries[key] { bytes -= old.bytes }
        entries[key] = Entry(image: image, bytes: size, used: clock)
        bytes += size
        trim(to: limit)
    }

    /// Lets go of every picture kept under a key that matches.
    mutating func drop(_ matches: (Key) -> Bool) {
        for key in entries.keys.filter(matches) { bytes -= entries.removeValue(forKey: key)?.bytes ?? 0 }
    }

    /// Lets the oldest go until no more than `most` bytes are kept, but always leaves one.
    mutating func trim(to most: Int) {
        while bytes > most, entries.count > 1, let oldest = entries.min(by: { $0.value.used < $1.value.used }) {
            bytes -= oldest.value.bytes
            entries[oldest.key] = nil
        }
    }

    /// What a file's picture takes once it is drawn: four bytes for each pixel of its largest version. Not for one
    /// made from a CGImage: on a Retina Mac that says it has twice the pixels each way.
    private static func bytes(_ image: NSImage) -> Int {
        image.representations.map { max(1, $0.pixelsWide) * max(1, $0.pixelsHigh) * 4 }.max()
            ?? Int(image.size.width * image.size.height) * 4
    }
}
