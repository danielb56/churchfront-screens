import Foundation

/// The translations on hand: the ones built into the app, and any the church puts in its library's Bibles
/// folder. A translation is a .json file laid out like the built in ones (translation, abbreviation, and books
/// with their chapters as lists of verses), named for its short name, such as NIV.json. A verse it leaves out is
/// an empty string. A church adds only text it has the right to show.
extension Bible {
    /// Where the operator's choice is kept: on this Mac, not in the library.
    static let choiceKey = "bibleTranslation"

    /// The app's own Bibles folder.
    private static var builtInFolder: URL? {
        var url = Bundle.main.resourceURL?.appendingPathComponent("Bibles", isDirectory: true)
        if let u = url, !FileManager.default.fileExists(atPath: u.path) { url = nil }
        #if DEBUG
        if url == nil {
            // A development build runs from .build, next to the project's Resources. Debug only, so a release
            // binary doesn't carry the path of the folder it was built in.
            let here = URL(fileURLWithPath: #filePath)
            url = here.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Resources/Bibles", isDirectory: true)
        }
        #endif
        return url
    }

    /// The church's own translations, in its library.
    static var libraryFolder: URL { Store.shared.root.appendingPathComponent("Bibles", isDirectory: true) }

    private static var folders: [URL] { [builtInFolder, libraryFolder].compactMap { $0 } }

    private static func files(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.lowercased().hasSuffix(".json") && !$0.hasPrefix(".") }
            .sorted()
    }

    /// The short name of every translation on hand, built in ones first. A library file named like a built in
    /// one is passed over, so the built in text can't be swapped out by accident.
    static func available() -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for folder in folders {
            for file in files(in: folder) {
                let short = String(file.dropLast(5))
                if seen.insert(short.uppercased()).inserted { out.append(short) }
            }
        }
        return out.isEmpty ? [kjv.abbreviation] : out
    }

    nonisolated(unsafe) private static var loaded: [String: (stamp: Date?, bible: Bible)] = [:]
    private static let lock = NSLock()

    /// The translation with this short name, in any letter case. Read once and kept, and read again when its
    /// file changes. Nil when there is none, or its file can't be read as a Bible.
    static func named(_ short: String) -> Bible? {
        let wanted = short.trimmingCharacters(in: .whitespaces).uppercased()
        guard !wanted.isEmpty else { return nil }
        // The King James Version is loaded its own way (its source needs its punctuation tidied).
        if wanted == "KJV" { return kjv.books.isEmpty ? nil : kjv }
        for folder in folders {
            guard let file = files(in: folder).first(where: { $0.uppercased() == wanted + ".JSON" }) else { continue }
            let url = folder.appendingPathComponent(file)
            let stamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            lock.lock()
            defer { lock.unlock() }
            if let hit = loaded[url.path], hit.stamp == stamp { return hit.bible }
            let bible = Bible(file: url)
            guard !bible.books.isEmpty else { return nil }
            loaded[url.path] = (stamp, bible)
            return bible
        }
        return nil
    }

    /// The short name the operator chose, while that translation is still on hand; otherwise the King James
    /// Version.
    static var chosen: String {
        let all = available()
        if let saved = UserDefaults.standard.string(forKey: choiceKey),
           let match = all.first(where: { $0.caseInsensitiveCompare(saved) == .orderedSame }) {
            return match
        }
        return all.first(where: { $0.uppercased() == "KJV" }) ?? all[0]
    }

    static func choose(_ short: String) { UserDefaults.standard.set(short, forKey: choiceKey) }

    /// The translation scripture is made from when none is asked for.
    static var current: Bible { named(chosen) ?? kjv }
}
