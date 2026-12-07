import Foundation
import SwiftUI

/// A folder's rule: keep the media bin in step with it. A folder shown in the browser can be marked to sync
/// (`MediaFolder.syncsToBin`). Its pictures, videos and sounds, and those in the folders inside it, are then
/// put in the media bin as they arrive, and a file that leaves the folder leaves the bin. Nothing is copied
/// or moved on disk: the bin holds the files where they are.
///
/// The folders are read again every few seconds instead of asking the system to report changes, because a
/// folder on a file server or kept by a cloud drive doesn't report what another computer changed.
@MainActor
final class FolderSync {
    static let shared = FolderSync()

    /// One reading of a folder and the folders inside it.
    struct Found: Equatable, Sendable {
        struct File: Equatable, Sendable {
            var size: Int
            /// Not written to in the last moments, so it isn't a file still being copied in.
            var quiet: Bool
        }
        /// The folder is there. A drive that is unplugged or a server that is away reads as not there, and
        /// then nothing is taken out of the bin.
        var exists = false
        /// The reading stopped at the most it takes, so what it lists is not all there is.
        var truncated = false
        var files: [String: File] = [:]
    }

    /// The most files one folder's rule looks after.
    nonisolated static let limit = 5000
    /// How often the folders are read.
    nonisolated static let every: TimeInterval = 3

    private var timer: Timer?
    private var busy = false
    /// The last reading of each folder, to tell a file that has stopped growing.
    private var last: [String: Found] = [:]
    private let work = DispatchQueue(label: "cuescreens.folder.sync", qos: .utility)

    private init() {}

    /// Starts reading the folders that have the rule. The screens engine never does: the app owns the library.
    func start() {
        guard timer == nil, !Store.readOnly else { return }
        timer = Timer.scheduledTimer(withTimeInterval: Self.every, repeats: true) { _ in
            MainActor.assumeIsolated { FolderSync.shared.check() }
        }
        check()
    }

    /// Reads the folders with the rule now, off the main thread, and brings the bin in step when it's done.
    func check() {
        guard !busy, !Store.readOnly else { return }
        let folders = Store.shared.show.mediaFolders.filter(\.syncsToBin).map(\.path)
        guard !folders.isEmpty else { last = [:]; return }
        busy = true
        let before = last
        work.async {
            var now: [String: Found] = [:]
            for f in folders { now[f] = FolderSync.scan(f) }
            let read = now
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    FolderSync.shared.busy = false
                    FolderSync.shared.take(read, before: before)
                }
            }
        }
    }

    /// Brings the bin in step with these readings, for the folders that still have the rule. The change is
    /// not an undo step: the folder is what decides it. Returns how many went in and came out.
    @discardableResult
    func take(_ now: [String: Found], before: [String: Found]) -> (added: Int, removed: Int) {
        last = now
        let store = Store.shared
        var media = store.show.media, collections = store.show.mediaCollections
        var added = 0, removed = 0
        var names: [String] = []
        for f in store.show.mediaFolders where f.syncsToBin {
            guard let found = now[f.path] else { continue }
            let r = Self.apply(f.path, found: found, settled: Self.settled(found, before: before[f.path]), media: &media, collections: &collections)
            if r.added + r.removed > 0 { names.append(f.name) }
            added += r.added
            removed += r.removed
        }
        guard added + removed > 0 else { return (0, 0) }
        store.withoutUndo {
            store.editShow { s in
                s.media = media
                s.mediaCollections = collections
            }
        }
        var parts: [String] = []
        if added > 0 { parts.append("\(added) added") }
        if removed > 0 { parts.append("\(removed) removed") }
        Live.shared.log("Media bin in step with \(names.joined(separator: ", ")): \(parts.joined(separator: ", "))")
        return (added, removed)
    }

    /// The rule of one of the browser's folders, for its menu. Turning it on reads the folder straight away.
    static func rule(_ id: UUID) -> Binding<Bool> {
        Binding(get: { Store.shared.show.mediaFolders.first { $0.id == id }?.syncsToBin ?? false },
                set: { on in
                    Store.shared.editShow { s in
                        if let i = s.mediaFolders.firstIndex(where: { $0.id == id }) { s.mediaFolders[i].syncsToBin = on }
                    }
                    if on { FolderSync.shared.check() }
                })
    }

    // MARK: Reading and deciding

    /// The media files in a folder and the folders inside it. Hidden files and folders are left out, and so
    /// is what is inside an app or a bundle.
    nonisolated static func scan(_ root: String, limit: Int = FolderSync.limit) -> Found {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: root, isDirectory: &isDir), isDir.boolValue, let all = fm.enumerator(atPath: root) else { return Found() }
        var found = Found(exists: true)
        let now = Date()
        while let inside = all.nextObject() as? String {
            let name = (inside as NSString).lastPathComponent
            let about = all.fileAttributes
            let folder = (about?[.type] as? FileAttributeType) == .typeDirectory
            if name.hasPrefix(".") {
                if folder { all.skipDescendants() }
                continue
            }
            if folder {
                let ext = (name as NSString).pathExtension.lowercased()
                if ext == "app" || ext == "bundle" { all.skipDescendants() }
                continue
            }
            let path = (root as NSString).appendingPathComponent(inside)
            guard MediaRef.from(url: URL(fileURLWithPath: path)) != nil else { continue }
            if found.files.count >= limit {
                found.truncated = true
                break
            }
            let size = (about?[.size] as? NSNumber)?.intValue ?? 0
            let written = about?[.modificationDate] as? Date
            let quiet = written.map { now.timeIntervalSince($0) >= 2 } ?? false
            found.files[path] = Found.File(size: size, quiet: quiet)
        }
        return found
    }

    /// The files ready to go in the bin, by name: those that hold something and are either not written to
    /// lately or the same size as at the reading before. A video still being copied in waits until it's whole.
    nonisolated static func settled(_ now: Found, before: Found?) -> [String] {
        let ready = now.files.filter { $0.value.size > 0 && ($0.value.quiet || before?.files[$0.key]?.size == $0.value.size) }
        return ready.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Brings a bin in step with one folder's reading: the settled files that aren't in it go in, and its
    /// files from this folder that the reading no longer holds come out, of the bin and of its collections.
    /// Nothing comes out when the folder isn't there, the reading was cut short, or it reads as empty: a
    /// cloud drive that isn't running shows an empty folder, and that must not empty the bin.
    nonisolated static func apply(_ root: String, found: Found, settled: [String], media: inout [MediaRef],
                                  collections: inout [ItemCollection]) -> (added: Int, removed: Int) {
        guard found.exists else { return (0, 0) }
        var have = Set(media.map(\.path))
        var added = 0
        for path in settled where !have.contains(path) {
            guard var m = MediaRef.from(url: URL(fileURLWithPath: path)) else { continue }
            // The id the browser gives the file in its folder, so it is the same item in both places.
            m.id = MediaLibrary.stableID(path)
            media.append(m)
            have.insert(path)
            added += 1
        }
        guard !found.truncated, !found.files.isEmpty else { return (added, 0) }
        let inside = root.hasSuffix("/") ? root : root + "/"
        let files: Set<MediaKind> = [.image, .video, .audio]
        let gone = Set(media.filter { files.contains($0.kind) && $0.path.hasPrefix(inside) && found.files[$0.path] == nil }.map(\.id))
        guard !gone.isEmpty else { return (added, 0) }
        media.removeAll { gone.contains($0.id) }
        for i in collections.indices { collections[i].items.removeAll { gone.contains($0) } }
        return (added, gone.count)
    }
}
