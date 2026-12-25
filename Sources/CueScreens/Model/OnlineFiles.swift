import Foundation
import Observation

/// Media the library uses straight from Google Drive, Dropbox, OneDrive or iCloud, where a file can be listed on this
/// Mac without its contents being here yet. One like that waits for the internet when it is played, so the open
/// service's are brought down ahead of time, and Ready says when one isn't here.
@MainActor @Observable
final class OnlineFiles {
    static let shared = OnlineFiles()

    /// The files on their way down now.
    private(set) var fetching: Set<String> = []
    /// The files that couldn't be brought down when last tried.
    private(set) var failed: Set<String> = []

    /// One at a time, off the main thread: each one waits for its download.
    @ObservationIgnored private let line = DispatchQueue(label: "screens.online.files", qos: .utility)

    /// Whether the file is listed here with its contents still online. Asking never starts a download.
    nonisolated static func isOnlineOnly(_ path: String) -> Bool {
        var about = stat()
        return lstat(path, &about) == 0 && about.st_flags & UInt32(SF_DATALESS) != 0
    }

    /// The service that keeps this file, by its name, when it is in one of the folders macOS gives them.
    nonisolated static func keeper(of path: String) -> String? {
        if path.contains("/Library/Mobile Documents/") { return "iCloud Drive" }
        guard let r = path.range(of: "/Library/CloudStorage/") else { return nil }
        let name = path[r.upperBound...].prefix { $0 != "/" && $0 != "-" }
        return name == "GoogleDrive" ? "Google Drive" : name.isEmpty ? nil : String(name)
    }

    /// Brings down the ones that aren't here yet. Nothing is moved, copied or changed.
    func fetch(_ paths: some Sequence<String>, onlineOnly: @escaping @Sendable (String) -> Bool = OnlineFiles.isOnlineOnly,
               read: @escaping @Sendable (String) -> Void = OnlineFiles.read) {
        for path in Set(paths).subtracting(fetching).sorted() where onlineOnly(path) {
            fetching.insert(path); failed.remove(path)
            line.async {
                read(path)
                let still = onlineOnly(path)
                DispatchQueue.main.async { MainActor.assumeIsolated {
                    self.fetching.remove(path)
                    if still { self.failed.insert(path) }
                } }
            }
        }
    }

    /// Opens the file for reading, which is what asks the service for its contents, and waits until they are here.
    nonisolated static func read(_ path: String) {
        NSFileCoordinator().coordinate(readingItemAt: URL(fileURLWithPath: path), options: .withoutChanges, error: nil) { url in
            guard let file = try? FileHandle(forReadingFrom: url) else { return }
            _ = try? file.read(upToCount: 1)
            try? file.close()
        }
    }
}
