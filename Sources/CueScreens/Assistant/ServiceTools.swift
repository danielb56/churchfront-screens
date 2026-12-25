import Foundation

/// Before a service and after it, for Claude: the Ready list as the top bar's pill has it, and carrying a weekly service
/// on to its next date.
@MainActor
enum ServiceTools {
    nonisolated static let names = ["ready_check", "start_next_week"]
    static func handles(_ name: String) -> Bool { names.contains(name) }

    nonisolated(unsafe) static let definitions: [[String: Any]] = [[
        "name": "ready_check",
        "description": "What is ready for a service and what to fix first: the screens, whether today's service is open, empty slots, missing files, "
            + "notes and verses too long for the stream, OBS and the sound. The same list as Ready in the app. It changes nothing.",
        "input_schema": ["type": "object", "properties": [
            "playlist": ["type": "string", "description": "The service, by name or id; the open one if not given"],
        ] as [String: Any]] as [String: Any],
    ], [
        "name": "start_next_week",
        "description": "Carry a weekly service on to its next date. The service keeps its name and its place; last time's order is kept as a copy in "
            + "\(NextWeek.folder). Both use the same presentations, so changing the words of one that stays changes it in both: duplicate it first (app, duplicate) to keep last time's. Refused while something from it is on the screens. undo takes it back.",
        "input_schema": ["type": "object", "properties": [
            "playlist": ["type": "string", "description": "The service, by name or id"],
            "date": ["type": "string", "description": "YYYY-MM-DD; its next weekday if not given"],
            "keep": ["type": "array", "items": ["type": "string", "enum": NextWeek.Part.allCases.map(\.rawValue)],
                     "description": "What stays in the service; headings, media, slides and slots if not given. notes are sermon notes, slides other slides"],
        ] as [String: Any], "required": ["playlist"]] as [String: Any],
    ]]

    static func run(_ name: String, _ input: [String: Any]) async throws -> AssistantTools.Outcome {
        name == "ready_check" ? try await ready(input) : try next(input)
    }

    private static func ready(_ input: [String: Any]) async throws -> AssistantTools.Outcome {
        let store = Store.shared
        let pl = try input["playlist"].map(AssistantTools.playlist) ?? store.playlist(UIState.shared.playlistID) ?? store.currentPlaylist
        let items = await ReadyCheck.look(at: pl), fix = items.filter { !$0.ok }
        func line(_ i: ReadyItem) -> [String: Any] {
            var d: [String: Any] = ["what": i.title]
            if !i.detail.isEmpty { d["detail"] = i.detail }
            if !i.ok, let how = i.fix.flatMap(how) { d["how"] = how }
            return d
        }
        var out: [String: Any] = ["ready": fix.isEmpty, "to_fix": fix.map(line), "fine": items.filter(\.ok).map(line)]
        if let pl { out["service"] = pl.name }
        return .init(text: AssistantTools.json(out), summary: "")
    }

    /// How Claude can put a line right, or who can.
    private static func how(_ fix: ReadyItem.Fix) -> String? {
        switch fix {
        case .outputs: "live: outputs on, once the operator says so"
        case .screens: "The operator chooses it in Screens"
        case .screenOn: "set_screen, enabled true, once the operator says so"
        case .open(let id): "open, playlist \(Store.shared.playlist(id)?.name ?? "")"
        case .nextWeek: "start_next_week"
        case .items: "edit_playlist, or update_presentation for its slides"
        case .files: "The operator finds it in Settings, Library and backups"
        case .download: "It is being downloaded, or the operator presses Download in Ready"
        case .split: "check_notes splits notes; the operator's Split button in Ready does verses as well"
        case .audio: "The operator chooses it in Settings, Sound"
        case .follow: "follow_speaker, following true"
        case .sound: nil
        }
    }

    private static func next(_ input: [String: Any]) throws -> AssistantTools.Outcome {
        let store = Store.shared
        // Everything is checked before anything is changed.
        let pl = try AssistantTools.playlist(input["playlist"])
        guard !ReadyCheck.pastIDs(store.show).contains(pl.id) else {
            throw AssistantTools.ToolError(message: "\(pl.name) is a past service. Give the one that is in use.")
        }
        var date = NextWeek.date(after: pl)
        if let s = input["date"] as? String {
            guard let d = AssistantTools.day(s) else { throw AssistantTools.ToolError(message: "date is YYYY-MM-DD.") }
            if let own = pl.date, d <= Calendar.current.startOfDay(for: own) { throw AssistantTools.ToolError(message: "\(pl.name) is dated \(NextWeek.dayText(own)) already. Give a later date.") }
            date = d
        }
        var keep = NextWeek.usual
        if let k = input["keep"] {
            let parts = (k as? [String])?.map { NextWeek.Part(rawValue: $0) }
            guard let parts, !parts.contains(nil) else {
                throw AssistantTools.ToolError(message: "keep is a list of \(NextWeek.Part.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
            keep = Set(parts.compactMap { $0 })
        }
        guard !NextWeek.isOn(pl) else {
            throw AssistantTools.ToolError(message: "Something from \(pl.name) is on the screens, so nothing was changed. Clear it first, if the operator wants that.")
        }
        guard let id = NextWeek.start(pl.id, on: date, keep: keep), let old = store.playlist(id), let now = store.playlist(pl.id) else {
            throw AssistantTools.ToolError(message: "\(pl.name) couldn't be started again. Nothing was changed.")
        }
        // The window's place in it may be an item that has gone.
        let ui = UIState.shared
        if ui.playlistID == pl.id { ui.itemIndex = nil; ui.itemPanel = nil }
        let day = DateFormatter(); day.dateFormat = "yyyy-MM-dd"
        func has(_ p: NextWeek.Part) -> Bool { pl.items.contains { NextWeek.part(of: $0) == p } }
        let parts = NextWeek.Part.allCases.filter(has)
        let out: [String: Any] = ["service": ["id": now.id.uuidString, "name": now.name, "date": day.string(from: date), "items": now.items.count] as [String: Any],
                                  "kept": parts.filter(keep.contains).map(\.title), "left_out": parts.filter { !keep.contains($0) }.map(\.title),
                                  "last_time": ["id": old.id.uuidString, "name": old.name, "folder": NextWeek.folder, "items": old.items.count] as [String: Any]]
        return .init(text: AssistantTools.json(out), summary: "Started \(now.name) for \(NextWeek.dayText(date)); last time's is \(old.name) in \(NextWeek.folder)")
    }
}
