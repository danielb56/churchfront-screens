import AppKit
import ScreenCaptureKit

extension AppTools {
    /// Resolve symlinks before checking containment. A linked sibling with a common prefix is not a child.
    static func linkedFolder(_ path: String) throws -> URL {
        let url = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
        guard path.hasPrefix("/"), Store.shared.show.mediaFolders.contains(where: {
            url.pathComponents.starts(with: URL(fileURLWithPath: $0.path).standardizedFileURL.resolvingSymlinksInPath().pathComponents)
        }), (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
            throw ToolError(message: "Choose an existing folder inside a linked media folder.")
        }
        return url
    }

    static func workspace(_ input: [String: Any], confirm: (String) async -> Bool) async throws -> Outcome {
        let store = Store.shared
        let action = input["action"] as? String ?? ""
        let path = input["path"] as? String ?? ""
        let id = UUID(uuidString: input["id"] as? String ?? "")
        func result(_ value: Any) -> Outcome { .init(text: AssistantTools.json(value)) }
        let cancelled = ToolError(message: "Cancelled or changed while waiting. Refresh and retry.")
        switch action {
        case "drafts":
            guard let h = store.heldSlides else { return result(["pending": false]) }
            let slides = store.shown(h.presentation)?.groups.flatMap(\.slides).filter { h.all.contains($0.id) } ?? []
            return result(["pending": true, "presentation": h.presentation.uuidString,
                           "added": h.added.map(\.uuidString), "slides": try ObjectTools.dict(slides),
                           "can_save": store.presentation(h.presentation).map { h.canSave(in: $0) } ?? false])
        case "discard_drafts":
            guard let h = store.heldSlides else { return .init(text: "No pending slides.") }
            guard await confirm("Discard pending edits on \(h.all.count) slides?"), store.heldSlides == h else { throw cancelled }
            store.dropHeldSlides()
            return .init(text: "Discarded pending slides.")
        case "changes":
            return result(["changes": store.changes.reversed().map {
                ["id": $0.id.uuidString, "name": $0.name, "undone": $0.undone,
                 "date": ISO8601DateFormatter().string(from: $0.at)] as [String: Any]
            }])
        case "revert_change":
            guard let e = store.changes.first(where: { $0.id == id && !$0.undone }),
                  store.heldSlides == nil, !Store.readOnly else {
                throw ToolError(message: "Choose an active change from changes in a writable library with no drafts.")
            }
            let conflicts = store.laterChanges(over: e)
            let last = store.changes.last?.id
            let warning = conflicts.isEmpty ? "" : " This also reverses later changes to " + conflicts.joined(separator: ", ") + "."
            guard await confirm("Undo \(e.name)?\(warning)"), last == store.changes.last?.id,
                  store.heldSlides == nil, store.changes.contains(where: { $0.id == id && !$0.undone }),
                  Set(conflicts) == Set(store.laterChanges(over: e)) else { throw cancelled }
            store.revert(e)
            return .init(text: "Reverted \(e.name).")
        case "editor":
            guard UIState.shared.editing, let perform = EditorHooks.shared.command,
                  let command = input["command"] as? String, perform(command, id) else {
                throw ToolError(message: "Open the slide editor first and choose an available command or valid layer id.")
            }
            return .init(text: "Editor command applied.")
        case "media_health":
            func rows(_ items: [MediaCheck.Item]) -> [[String: Any]] {
                items.map { ["path": $0.path, "used_by": $0.usedBy] }
            }
            return result(["missing": rows(MediaCheck.missing()), "temporary": rows(MediaCheck.temporary())])
        case "relink_media":
            guard !Store.readOnly, let replacement = input["replacement"] as? String, replacement.hasPrefix("/"),
                  MediaCheck.missing().contains(where: { $0.path == path }),
                  MediaRef.from(url: URL(fileURLWithPath: replacement)) != nil,
                  await confirm("Relink every use of \(path) to \(replacement)?"),
                  FileManager.default.isReadableFile(atPath: replacement),
                  (try? URL(fileURLWithPath: replacement).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  MediaCheck.missing().contains(where: { $0.path == path }) else { throw cancelled }
            MediaCheck.relink(path, to: replacement)
            return .init(text: "Relinked media.")
        case "move_media":
            guard !Store.readOnly, let folder = MediaCheck.mainFolder,
                  MediaCheck.isTemporary(URL(fileURLWithPath: path).resolvingSymlinksInPath().path),
                  MediaCheck.temporary().contains(where: { $0.path == path }),
                  (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  await confirm("Move \(path) into \(folder.path) and relink it?"),
                  folder == MediaCheck.mainFolder, MediaCheck.temporary().contains(where: { $0.path == path }) else { throw cancelled }
            return result(["path": try MediaCheck.move(path, into: folder)])
        case "video_inputs":
            let refs = CameraFeed.devices().map(CameraFeed.ref(for:)) + NDIFeed.shared.sources().map(NDIFeed.ref(for:))
            return result(["inputs": try ObjectTools.dict(refs)])
        case "app_windows":
            guard !Connector.actsWithoutAsking, WindowFeed.permitted, await confirm("Share visible app names and window titles with the connector?") else {
                throw ToolError(message: "Screen recording permission and operator approval are required.")
            }
            let windows = try await WindowFeed.windows()
            return result(["windows": try ObjectTools.dict(windows.map { WindowFeed.ref($0) })])
        case "media_thumbnail":
            let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            guard path.hasPrefix("/"), store.show.media.contains(where: { $0.path == path }) ||
                    (try? linkedFolder(url.deletingLastPathComponent().path)) != nil,
                  let ref = MediaLibrary.ref(path), ref.kind == .image || ref.kind == .video else {
                throw ToolError(message: "Choose an image or video from the media bin or a linked folder.")
            }
            let live = Live.shared.media?.path == path || Live.shared.audio?.path == path
            let caption = AssistantTools.json(["path": path, "live": live])
            for _ in 0..<20 {
                if let image = MediaLibrary.shared.thumb(ref),
                   let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                   let data = SightTools.jpeg(cg, widest: 480) {
                    return .init(text: caption, images: [data])
                }
                try await Task.sleep(for: .milliseconds(50))
            }
            throw ToolError(message: "Thumbnail unavailable. Try again after the media loads.")
        case "media_files":
            guard let folder = input["folder"] as? String else { return result(["folders": store.show.mediaFolders.map(\.path)]) }
            let root = try linkedFolder(folder)
            let urls = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles, .skipsPackageDescendants])
            var folders = [String](), files = [MediaRef]()
            for url in urls.sorted(by: { $0.path < $1.path }) {
                guard let info = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]), info.isSymbolicLink != true else { continue }
                if info.isDirectory == true { folders.append(url.path) }
                else if let ref = MediaLibrary.ref(url.path) { files.append(ref) }
            }
            return result(["folders": folders, "files": try ObjectTools.dict(files)])
        case "reveal":
            let url = MediaCheck.allFiles()[path] == nil ? try linkedFolder(path) : URL(fileURLWithPath: path)
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return .init(text: "Revealed in Finder.")
        case "media_view":
            let defaults = UserDefaults.standard
            var updates = [String: Any]()
            for (key, value) in input["set"] as? [String: Any] ?? [:] {
                switch (key, value) {
                case ("source", let s as String):
                    if ["bin", "inputs"].contains(s) { updates["mediaSource"] = s }
                    else if let c = store.show.mediaCollections.first(where: { $0.id == UUID(uuidString: s) }) {
                        updates["mediaSource"] = "c:" + c.id.uuidString
                    } else { updates["mediaSource"] = "f:" + (try linkedFolder(s)).path }
                case ("list", let b as Bool): updates["mediaList"] = b
                case ("size", let n as NSNumber) where (100...240).contains(n.doubleValue): updates["mediaTileWidth"] = n.doubleValue
                case ("filter", let s as String) where MediaPane.Kind(rawValue: s) != nil: updates["mediaFilter"] = s
                default: throw ToolError(message: "Invalid media view setting: \(key)")
                }
            }
            for (key, value) in updates { defaults.set(value, forKey: key) }
            return result(["source": defaults.string(forKey: "mediaSource") ?? "bin", "list": defaults.bool(forKey: "mediaList"),
                           "size": defaults.object(forKey: "mediaTileWidth") ?? 150, "filter": defaults.string(forKey: "mediaFilter") ?? "All"])
        default: throw ToolError(message: "Unknown workspace action.")
        }
    }
}
