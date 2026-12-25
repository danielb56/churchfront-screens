import Foundation

/// Makes a sermon's notes in the church's one format, so whoever asks, and whichever Claude does it, they come out
/// the same: the caller gives headings and points, and the app lays them out, sizes them and splits what is too long.
/// Beside it, what a person does for the notes on the stream: finding ones too long to read, and how OBS frames the speaker.
@MainActor
enum NotesTools {
    nonisolated static let names = ["make_notes", "check_notes", "follow_speaker"]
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
    ], [
        "name": "check_notes",
        "description": "The notes slides in the services that are too long to read on a phone in the stream's Notes panel, or to be sent at all. "
            + "split makes each into shorter slides under the same heading, for the room too: \"all\", or one's id from the list. Ask before splitting; undo takes it back.",
        "input_schema": ["type": "object", "properties": [
            "split": ["type": "string", "description": "\"all\", or the id of one slide to split"],
        ] as [String: Any]] as [String: Any],
    ], [
        "name": "follow_speaker",
        "description": "How OBS frames the speaker beside live notes, as the Follow drawer sets it. With no input it says how it is set and whether the "
            + "follower beside OBS is running. It changes the stream's picture at once while notes are live. The camera stays in OBS; this app never sees it.",
        "input_schema": ["type": "object", "properties": [
            "shot": ["type": "string", "enum": SpeakerFollow.Shot.allCases.map(\.rawValue) + ["standard"],
                     "description": "wide: the camera's whole height. full: head to feet. torso: head to waist. face: their face in the middle. standard: wide, no zoom, standard speed. A new shot starts with no zoom"],
            "zoom": ["type": "number", "description": "On top of the shot, 1 as it comes: 1 to 3 for wide, 0.6 (wider) to 1.8 (closer) for the others"],
            "speed": ["type": "number", "description": "How quickly the picture moves: 0 smooth, 0.5 standard, 1 quick"],
            "following": ["type": "boolean", "description": "false: stop following, back to the camera's plain picture, not zoomed; the notes stay up. true: follow again"],
            "who": ["type": "string", "enum": ["automatic"], "description": "Forget who was picked and find the speaker by itself. A person is picked by hand, in the Follow drawer"],
        ] as [String: Any]] as [String: Any],
    ]]

    static func run(_ name: String, _ input: [String: Any]) async throws -> AssistantTools.Outcome {
        switch name {
        case "check_notes": try check(input)
        case "follow_speaker": try await follow(input)
        default: try make(input)
        }
    }

    private static func check(_ input: [String: Any]) throws -> AssistantTools.Outcome {
        func now() -> (findings: [StreamNotes.Finding], total: Int) { StreamNotes.check(ScriptureWave.serviceReadings()) }
        let (found, _) = now()
        var done: [String] = [], left: [String] = []
        if let want = (input["split"] as? String)?.trimmingCharacters(in: .whitespaces), !want.isEmpty {
            let picked = want.lowercased() == "all" ? found : found.filter { $0.id.uuidString.caseInsensitiveCompare(want) == .orderedSame }
            guard want.lowercased() == "all" || !picked.isEmpty else { throw AssistantTools.ToolError(message: "No notes slide with that id is too long. Nothing was changed.") }
            guard Store.shared.heldSlides == nil else { throw AssistantTools.ToolError(message: "The operator has unsaved slides open. Ask them to save or discard those first.") }
            for f in picked {
                if !f.splits { left.append("\(f.title): it can't be split by itself, so shorten it") }
                else if Live.shared.slide?.presentationID == f.presentation { left.append("\(f.title): on screen now, so split it when it isn't") }
                else { StreamNotes.splitInPlace(slide: f.id, in: f.presentation); done.append(f.title) }
            }
        }
        let (findings, total) = now()
        var out: [String: Any] = ["notes_slides": total, "too_long": findings.map { f in
            ["id": f.id.uuidString, "presentation": Store.shared.presentation(f.presentation)?.name ?? "", "heading": f.title, "words": f.words,
             "problem": f.hidden ? "too long, so it is not sent to the stream" : "small on a phone", "can_split": f.splits] as [String: Any]
        }]
        if !done.isEmpty { out["split"] = done }
        if !left.isEmpty { out["left"] = left }
        return .init(text: AssistantTools.json(out), summary: done.isEmpty ? "" : "Split \(done.count) long notes slide\(done.count == 1 ? "" : "s")")
    }

    private static func follow(_ input: [String: Any]) async throws -> AssistantTools.Outcome {
        let f = SpeakerFollow.shared
        guard Store.shared.show.screens.contains(where: { $0.content == .notes }) else {
            throw AssistantTools.ToolError(message: "There is no Notes screen, so nothing brings up a speaker to follow. Add one with set_screen, content notes.")
        }
        // Everything is checked before anything is changed.
        let shot = input["shot"] as? String, zoom = (input["zoom"] as? NSNumber)?.doubleValue, speed = (input["speed"] as? NSNumber)?.doubleValue
        let standard = shot == "standard", pick = shot.flatMap(SpeakerFollow.Shot.init)
        guard shot == nil || standard || pick != nil else { throw AssistantTools.ToolError(message: "shot is \(SpeakerFollow.Shot.allCases.map(\.rawValue).joined(separator: ", ")) or standard.") }
        let range = (standard ? .wide : pick ?? f.shot).range
        if let zoom, !range.contains(zoom) { throw AssistantTools.ToolError(message: "For that shot, zoom is \(range.lowerBound) to \(range.upperBound).") }
        if let speed, !(0...1).contains(speed) { throw AssistantTools.ToolError(message: "speed is 0 to 1.") }
        let following = input["following"] as? Bool, who = input["who"] as? String
        guard who == nil || who == "automatic" else { throw AssistantTools.ToolError(message: "who is automatic. A person is picked in the Follow drawer, from the camera's picture.") }
        if standard { f.reset() }
        if let pick { f.set(shot: pick) }
        if let zoom { f.set(zoom: zoom) }
        if let speed { f.set(speed: speed) }
        if who != nil { f.chooseAutomatically() }
        if let following { f.set(engaged: following) }
        await f.ask()
        return .init(text: AssistantTools.json(state()), summary: following == false ? "Stopped following the speaker" : shot != nil || zoom != nil || speed != nil ? "Follow set to \(f.shot.title)" : following == true || who != nil ? "Following the speaker" : "")
    }

    /// How the speaker is framed, and how the follower beside OBS last said it was going.
    static func state() -> [String: Any] {
        let f = SpeakerFollow.shared
        var d: [String: Any] = ["shot": f.shot.rawValue, "zoom": (f.zoom * 100).rounded() / 100, "speed": (f.speed * 100).rounded() / 100, "notes_live": NotesCue.shared.up, "following": f.engaged, "who": f.chosen ? "picked by hand" : "automatic"]
        d["follower"] = switch f.state {
        case .missing: "not answering: in OBS, Tools, Scripts, reload follow-speaker"
        case .off: "turned off in OBS"
        case .nocamera: "running, but the camera has no picture"
        case .stopped: "stopped by hand: the camera shows its plain picture"
        case .ready: "ready"
        case .looking: "notes are live, looking for the speaker"
        case .following: "following the speaker"
        }
        if f.enlarged > SpeakerFollow.soft { d["note"] = "The camera's picture is enlarged \((f.enlarged * 10).rounded() / 10) times, so it looks soft. Zooming the camera's own lens keeps it sharp." }
        return d
    }

    static func make(_ input: [String: Any]) throws -> AssistantTools.Outcome {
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
            guard store.heldSlides?.presentation != p.id else { throw AssistantTools.ToolError(message: "The operator has unsaved slides open in \(p.name). Ask them to save or discard those first.") }
            p.arrangements = []; p.arrangementID = nil
        } else {
            p = Presentation(name: "", kind: .message)
        }
        p.name = input["name"] as? String ?? "Notes"
        p.groups = groups
        store.update(p)
        let there = place?.playlist.items.contains { if case .presentation(let id) = $0.kind { return id == p.id } else { return false } } ?? false
        if let place, !there { ServiceItems.insert([PlaylistItem(kind: .presentation(p.id))], into: place.playlist.id, after: place.after) }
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
