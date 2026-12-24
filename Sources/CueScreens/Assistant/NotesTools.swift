import Foundation

/// Makes a sermon's notes in the church's one format, so whoever asks, and whichever Claude does it, they come out
/// the same: the caller gives headings and points, and the app lays them out, sizes them and splits what is too long.
@MainActor
enum NotesTools {
    nonisolated static let names = ["make_notes"]
    static func handles(_ name: String) -> Bool { names.contains(name) }

    nonisolated static let rules = """
        Make sermon notes, points, definitions or Strong's word studies as slides, for the room and for the Notes panel on \
        the stream. Use this for them, never create_presentation. One call makes the whole set; the app splits a slide that \
        is too long and says what to fix. Rules: \
        (1) Use the pastor's own words. Fix only plain typing mistakes, and say which. Never add, shorten or reword a point \
        without being asked. \
        (2) One idea to a slide: a heading of up to \(StreamNotes.headingLimit) characters, then 2 to 4 points of up to 30 words. \
        (3) A point can open with a key phrase ended by a full stop or colon ("Delayed action. Putting off what..."); the \
        stream shows that phrase in gold. Don't type bullets, numbering or blank lines: the app adds them. \
        (4) Strong's: heading "Obey (G5219)", first point the original word and its meaning, then one point a sense. Take \
        the number and meaning only from what you were given or a source you name; if unsure, ask, never guess. \
        (5) Bible verses are not notes: add them with the Bible tools, so the stream shows them with their reference. \
        (6) A picture or diagram is its own slide, with no notes on it. \
        (7) Give playlist to put the notes in a service, and presentation to redo a set already made.
        """

    nonisolated(unsafe) static let definitions: [[String: Any]] = [[
        "name": "make_notes", "description": rules,
        "input_schema": ["type": "object", "properties": [
            "name": ["type": "string", "description": "What to call them, such as the sermon's title"],
            "slides": ["type": "array", "items": ["type": "object", "properties": [
                "heading": ["type": "string"],
                "points": ["type": "array", "items": ["type": "string"]],
                "plain": ["type": "boolean", "description": "true for a paragraph or quote, without bullets"],
            ] as [String: Any], "required": ["heading", "points"]] as [String: Any]],
            "playlist": ["type": "string", "description": "The service to add them to, by name or id"],
            "after": ["type": "string", "description": "With playlist: the header, presentation or placeholder to put them under, as it is named there; the end if not given"],
            "presentation": ["type": "string", "description": "Notes already made, by name or id, to replace the slides of"],
        ] as [String: Any], "required": ["name", "slides"]] as [String: Any],
    ]]

    static func run(_ name: String, _ input: [String: Any]) throws -> AssistantTools.Outcome {
        let store = Store.shared
        let asked = input["slides"] as? [[String: Any]] ?? []
        guard !asked.isEmpty else { throw AssistantTools.ToolError(message: "Give slides, each with a heading and points.") }
        var fix: [String] = [], groups: [SlideGroup] = [], count = 0
        for (i, a) in asked.enumerated() {
            let heading = (a["heading"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
            let plain = a["plain"] as? Bool ?? false
            let points = (a["points"] as? [String] ?? []).map { bare($0) }.filter { !$0.isEmpty }
            guard !heading.isEmpty, !points.isEmpty else { throw AssistantTools.ToolError(message: "Slide \(i + 1) needs a heading and at least one point. Nothing was made.") }
            if heading.count > StreamNotes.headingLimit { fix.append("\"\(heading)\" is \(heading.count) characters: shorten it to \(StreamNotes.headingLimit)") }
            for p in points where ScriptureWave.wordCount(p) > 30 { fix.append("A point under \"\(heading)\" is \(ScriptureWave.wordCount(p)) words: fine if it must be, better as two") }
            let text = heading + "\n\n" + points.map { plain ? $0 : "• " + $0 }.joined(separator: "\n\n")
            let pieces = StreamNotes.split(text)
            count += pieces.count
            groups.append(SlideGroup(name: heading, color: .white, slides: pieces.map { .text($0) }))
        }
        var place: (playlist: Playlist, after: UUID?)?
        if let want = input["playlist"] as? String, !want.isEmpty {
            guard let pl = store.show.playlists.first(where: { $0.id.uuidString == want || $0.name.caseInsensitiveCompare(want) == .orderedSame }) else {
                throw AssistantTools.ToolError(message: "There is no service called \(want). Nothing was made.")
            }
            var after: UUID?
            if let under = input["after"] as? String, !under.isEmpty {
                guard let item = pl.items.first(where: { title($0).caseInsensitiveCompare(under) == .orderedSame }) else {
                    throw AssistantTools.ToolError(message: "\(pl.name) has nothing called \(under). Nothing was made.")
                }
                after = item.id
            }
            place = (pl, after)
        }
        var p: Presentation
        if let old = input["presentation"] as? String, !old.isEmpty {
            p = try AssistantTools.presentation(old)
            guard p.kind == .message || p.kind == .other else { throw AssistantTools.ToolError(message: "\(p.name) isn't notes, so it was left alone.") }
            guard Live.shared.slide?.presentationID != p.id else { throw AssistantTools.ToolError(message: "\(p.name) is on screen now. Try again when it isn't.") }
            p.arrangements = []; p.arrangementID = nil
        } else {
            p = Presentation(name: "", kind: .message)
        }
        p.name = input["name"] as? String ?? "Notes"
        p.groups = groups
        store.update(p)
        if let place { ServiceItems.insert([PlaylistItem(kind: .presentation(p.id))], into: place.playlist.id, after: place.after) }
        UIState.shared.presentationID = p.id
        var out: [String: Any] = ["id": p.id.uuidString, "name": p.name, "slides": count]
        if count > asked.count { out["split"] = "\(count - asked.count) more than asked: long slides were split under the same heading" }
        if !fix.isEmpty { out["look_at"] = fix }
        if let place { out["in"] = place.playlist.name }
        return .init(text: AssistantTools.json(out), summary: "Made notes \(p.name), \(count) slides")
    }

    /// A point without a bullet of its own, on one line.
    private static func bare(_ s: String) -> String {
        var t = s.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
        if let f = t.first, "•▪●".contains(f) || "-–*".contains(f) && t.dropFirst().first == " " { t = t.dropFirst().trimmingCharacters(in: .whitespaces) }
        return t
    }

    private static func title(_ i: PlaylistItem) -> String {
        switch i.kind {
        case .header(let n), .placeholder(let n): n
        case .presentation(let id): Store.shared.presentation(id)?.name ?? ""
        case .media(let m): m.name
        }
    }
}
