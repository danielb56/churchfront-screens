import AppKit

/// What a person does from the app's menus and windows that the other tools don't reach: redo, save, backups,
/// exporting, duplicating, choosing what is selected, the outputs' test tools, this Mac's preferences, where the
/// sound goes, the app's windows, the media folders and the stream's quality (the last four in AppToolsMore). One
/// tool, `app`, with an action, so the list every chat reads stays short.
///
/// Each action calls what its menu item or button calls. Left to the operator on purpose: moving or switching
/// the library, relaunching, a capture card's keying profile, API keys and the connector's own switch.
@MainActor
enum AppTools {
    nonisolated static let names = ["app"]
    static func handles(_ name: String) -> Bool { names.contains(name) }

    /// The actions that change the library. Each is one undo step, like any other change; the rest leave it
    /// as it is, and so leave the undo history alone (redo most of all).
    nonisolated static let changing: Set<String> = ["duplicate", "restore_backup", "set_audio_output", "save", "discard_drafts", "relink_media", "move_media", "stream_routing"]

    nonisolated static func leavesLibrary(_ name: String, _ input: [String: Any]) -> Bool {
        if name == "app", input["action"] as? String == "stream_routing", input["set"] == nil { return true }
        return name == "app" && !changing.contains(input["action"] as? String ?? "")
    }

    nonisolated static let actions = ["redo", "save", "back_up", "list_backups", "restore_backup", "export", "duplicate",
                                      "select", "reopen_outputs", "identify_displays", "test_pattern", "preferences",
                                      "audio_devices", "set_audio_output", "open_window", "close_window", "reload_media",
                                      "stream_settings", "drafts", "discard_drafts", "changes", "revert_change",
                                      "media_health", "relink_media", "move_media", "media_files", "video_inputs",
                                      "app_windows", "media_thumbnail", "editor", "media_view", "reveal",
                                      "resource", "theme_preview", "praisecharts_test", "edit_menu", "stream_routing", "cues"]

    nonisolated(unsafe) static let definitions: [[String: Any]] = [[
        "name": "app",
        "description": "Things a person does from the menus that the other tools don't cover. action: stream_routing (read or set input path from video_inputs or empty to remove, destinations array from choices), resource, theme_preview, praisecharts_test, edit_menu, cues (see command), drafts (pending slides), save (including pending slides), discard_drafts, changes (history), revert_change (id), media_health, relink_media (path to replacement), move_media (temporary path to main media folder), media_thumbnail (path in bin or linked folder), media_files (folder path under a linked folder), video_inputs (cameras and NDI), app_windows (requires permission), reveal (path to known media or linked folder), media_view (set source: bin, inputs, collection UUID or linked folder path, list boolean, size 100-240, filter All/Video/Image), editor (command), redo (Edit, Redo). save (write the library to disk now). back_up (a backup of the library now; note says why). list_backups. restore_backup (put the library back as a backup had it; backup is its name from list_backups; the operator is asked, and a backup of now is made first). export (save playlists and presentations with their media to one file at path, to open on another Mac). duplicate (kind: presentation, which makes a numbered version; playlist; playlist_item, which puts the same thing in the service again; or slide). select (choose what is selected in the operator's window: a slide of a presentation, or an item of a playlist). reopen_outputs (the Screens menu's Reopen: put the output windows back on their displays). identify_displays (show each display's name on it for a few seconds). test_pattern (a pattern on a screen, or every screen; pattern off takes it away). preferences (this Mac's settings: omit set to read them, or give set to change some). audio_devices (the outputs and inputs on this Mac, and which are chosen). set_audio_output (device: a name or uid from audio_devices, or default). open_window and close_window (window: one of the app's windows, sheets or browsers, put in front of the operator or taken away; get_picture with what window shows it; page picks a Settings page or a part of the design window). reload_media (read a media folder again after files were added in Finder; folder is its name, omit for all). stream_settings (the stream's quality and bitrate_kbps: omit both to read them; they apply the next time the stream starts).",
        "input_schema": [
            "type": "object",
            "properties": [
                "action": ["type": "string", "enum": actions],
                "id": ["type": "string", "description": "Change, cue, cue list or layer id"],
                "replacement": ["type": "string", "description": "Replacement media path"],
                "command": ["type": "string", "description": "resource: library, backups, connector, bibles, license, notice, support, ndi. theme_preview: song, scripture, message, announcement, other. edit_menu: cut, copy, paste, paste_plain, select_all. cues: status, launch, reveal, go, pause_all, resume_all, stop_all, clear_current, follow, list (id), next/start/stop (cue id). editor: undo, redo, select_all, slides, words, settings, layers, notes, chords, hide_options, snap_on/off, guides_on/off, full, simple, text, canvas, select_layer (id)"],
                "kind": ["type": "string", "enum": ["presentation", "playlist", "playlist_item", "slide"], "description": "For duplicate"],
                "presentation": ["type": "string", "description": "A presentation's name or id (duplicate, select)"],
                "slide": ["type": "integer", "description": "A slide's number in the presentation, from 1 (duplicate, select)"],
                "playlist": ["type": "string", "description": "A playlist's name or id (duplicate, select); omit for the service on show"],
                "item": ["type": "integer", "description": "An item's number in the playlist, from 1 (duplicate, select)"],
                "playlists": ["type": "array", "items": ["type": "string"], "description": "For export"],
                "presentations": ["type": "array", "items": ["type": "string"], "description": "For export"],
                "path": ["type": "string", "description": "For export: where to save the file"],
                "backup": ["type": "string", "description": "For restore_backup"],
                "note": ["type": "string", "description": "For back_up"],
                "screen": ["type": "string", "description": "For test_pattern: a screen's name; omit for every screen"],
                "pattern": ["type": "string", "enum": TestPatterns.Kind.allCases.map(\.rawValue) + ["off"], "description": "For test_pattern"],
                "device": ["type": "string", "description": "For set_audio_output"],
                "window": ["type": "string", "enum": windows, "description": "For open_window and close_window"],
                "page": ["type": "string", "description": pageHelp],
                "folder": ["type": "string", "description": "For reload_media"],
                "quality": ["type": "string", "enum": qualities, "description": "For stream_settings"],
                "bitrate_kbps": ["type": "integer", "description": "For stream_settings: 500 to 20000"],
                "set": ["type": "object", "description": "For media_view or preferences: all_editing_tools, cue_stack, clock_bar (the By the clock strip, and announcements that change by themselves; off by default), show_extras (every button in Show mode: Overlays, Messages, cue lists, song settings, pane buttons; off by default), key_help, slide_options, items_tab (timers/messages/overlays), collapsed_sections (array of presentation kinds or playlists), bible_translation (a short name from the bible tool's translations), slides_import_as (pictures or text), import_lines_per_slide (0 keeps an imported song's stanzas as written, 1 to 6 splits them), show_program_and_next, show_playlists, show_service_panel (true or false), what_we_use (which features show on this Mac, as an object of names and true or false: \(Feature.allCases.map { "\($0.rawValue) (\($0.title))" }.joined(separator: ", ")). Off only hides a feature: nothing is deleted or stopped, and one that is at work shows until it stops)"],
            ] as [String: Any],
            "required": ["action"],
        ] as [String: Any],
    ]]

    typealias Outcome = AssistantTools.Outcome
    typealias ToolError = AssistantTools.ToolError

    static func run(_ name: String, _ input: [String: Any], confirm: (String) async -> Bool) async throws -> Outcome {
        let store = Store.shared
        switch input["action"] as? String ?? "" {
        case "redo":
            guard store.canRedo else { return .init(text: "There is nothing to redo.") }
            store.redo()
            return .init(text: "Redone.", summary: "Redo")
        case "save":
            if store.heldSlides != nil, !store.saveHeldSlides() {
                throw ToolError(message: "Cannot save every pending slide. Drafts have been kept.")
            }
            store.saveNow()
            return .init(text: "Saved.")
        case "resource", "theme_preview", "praisecharts_test", "edit_menu", "stream_routing", "cues":
            return try await operatorAction(input, confirm: confirm)
        case "media_thumbnail", "drafts", "discard_drafts", "changes", "revert_change", "media_health", "relink_media",
             "move_media", "media_files", "video_inputs", "app_windows", "editor", "media_view", "reveal":
            return try await workspace(input, confirm: confirm)
        case "back_up":
            let note = (input["note"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            guard let made = Backups.shared.backUp(note: note.isEmpty ? "asked for through the connector" : note) else {
                throw ToolError(message: Backups.shared.lastError ?? "The backup could not be made.")
            }
            return .init(text: AssistantTools.json(["backup": made.lastPathComponent]), summary: "Backed up the library")
        case "list_backups":
            Backups.shared.refresh()
            let stamp = ISO8601DateFormatter()
            let list = Backups.shared.entries.map { e in
                ["backup": e.id, "date": stamp.string(from: e.date), "presentations": e.presentations, "note": e.note] as [String: Any]
            }
            return .init(text: AssistantTools.json(["backups": list]))
        case "restore_backup":
            Backups.shared.refresh()
            let asked = (input["backup"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            guard let entry = Backups.shared.entries.first(where: { $0.id == asked }) else {
                throw ToolError(message: "No backup called \(asked). Use list_backups for the names.")
            }
            guard await confirm("Put the library back as it was in the backup from \(entry.id)? A backup of now is made first.") else {
                return .init(text: "The operator said no. Nothing was changed.", isError: true, summary: "Didn't restore the backup")
            }
            try Backups.shared.restore(entry)
            return .init(text: "Restored. The library is as it was in \(entry.id).", summary: "Restored the backup from \(entry.id)")
        case "export": return try await export(input, confirm: confirm)
        case "duplicate": return try duplicate(input)
        case "select": return try select(input)
        case "reopen_outputs":
            if let display = OutputWindows.shared.spared, !OutputWindows.shared.coverOperator {
                guard await confirm("Cover the operator display (\(display)) with output?"), OutputWindows.shared.spared == display else {
                    throw ToolError(message: "Kept the operator display free.")
                }
            }
            if OutputWindows.shared.spared != nil { OutputWindows.shared.coverOperator = true }
            OutputWindows.shared.sync(force: true)
            return .init(text: "The output windows were put back on their displays.")
        case "identify_displays":
            OutputWindows.shared.identify()
            return .init(text: "Each display is showing its name for a few seconds.")
        case "test_pattern": return try testPattern(input)
        case "preferences": return try preferences(input)
        case "audio_devices": return audioDevices()
        case "set_audio_output": return try setAudioOutput(input)
        case "open_window": return try openWindow(input)
        case "close_window": return try closeWindow(input)
        case "reload_media": return try reloadMedia(input)
        case "stream_settings": return try streamSettings(input)
        default:
            throw ToolError(message: "Give action: \(actions.joined(separator: ", ")).")
        }
    }

    // MARK: Export

    private static func export(_ input: [String: Any], confirm: (String) async -> Bool) async throws -> Outcome {
        let playlists = try (input["playlists"] as? [String] ?? []).map { try AssistantTools.playlist($0) }
        let presentations = try (input["presentations"] as? [String] ?? []).map { try AssistantTools.presentation($0) }
        guard !playlists.isEmpty || !presentations.isEmpty else { throw ToolError(message: "Give playlists or presentations to export.") }
        let given = (input["path"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        guard !given.isEmpty else { throw ToolError(message: "Give path: where to save the file, such as ~/Desktop/Sunday.\(LibraryBundle.fileExtension).") }
        var file = URL(fileURLWithPath: (given as NSString).expandingTildeInPath)
        if file.pathExtension.lowercased() != LibraryBundle.fileExtension { file.appendPathExtension(LibraryBundle.fileExtension) }
        let fm = FileManager.default
        var isFolder: ObjCBool = false
        guard fm.fileExists(atPath: file.deletingLastPathComponent().path, isDirectory: &isFolder), isFolder.boolValue else {
            throw ToolError(message: "There is no folder at \(file.deletingLastPathComponent().path).")
        }
        // Nothing is written over, and a file anywhere but the usual places needs the operator's yes.
        guard !fm.fileExists(atPath: file.path) else { throw ToolError(message: "There is already a file at \(file.path). Give another name.") }
        if !DocumentText.isUsualPlace(file.path) {
            guard await confirm("Let Claude save \(file.path)?") else {
                return .init(text: "The operator said no.", isError: true, summary: "Didn't export")
            }
        }
        let r = try LibraryBundle.export(playlists: playlists, presentations: presentations, to: file)
        let out: [String: Any] = ["saved": file.path, "playlists": r.playlists, "presentations": r.added,
                                  "missing_files": r.missing, "check_on_the_other_mac": r.notes]
        return .init(text: AssistantTools.json(out), summary: "Exported \(file.lastPathComponent)")
    }

    // MARK: Duplicate

    /// The playlist named, or the service on show.
    private static func playlist(_ input: [String: Any]) throws -> Playlist {
        if let asked = input["playlist"] as? String, !asked.trimmingCharacters(in: .whitespaces).isEmpty { return try AssistantTools.playlist(asked) }
        guard let pl = UIState.shared.playlistID.flatMap({ Store.shared.playlist($0) }) ?? Store.shared.currentPlaylist else {
            throw ToolError(message: "There is no playlist yet.")
        }
        return pl
    }

    /// The presentation named, or the one open.
    private static func presentation(_ input: [String: Any]) throws -> Presentation {
        if let asked = input["presentation"] as? String, !asked.trimmingCharacters(in: .whitespaces).isEmpty { return try AssistantTools.presentation(asked) }
        guard let p = Store.shared.presentation(UIState.shared.presentationID) else { throw ToolError(message: "No presentation is open. Give presentation.") }
        return p
    }

    /// A numbered slide of a presentation, counted the way the slides are shown (its arrangement).
    private static func slide(_ input: [String: Any], of p: Presentation) throws -> PlaySlide {
        let order = p.ordered()
        guard let n = input["slide"] as? Int, n > 0, order.indices.contains(n - 1) else {
            throw ToolError(message: "\(p.name) has \(order.count) slides. Give slide from 1 to \(order.count).")
        }
        return order[n - 1]
    }

    private static func item(_ input: [String: Any], of pl: Playlist) throws -> Int {
        guard let n = input["item"] as? Int, pl.items.indices.contains(n - 1) else {
            throw ToolError(message: "\(pl.name) has \(pl.items.count) items. Give item from 1 to \(pl.items.count).")
        }
        return n - 1
    }

    private static func duplicate(_ input: [String: Any]) throws -> Outcome {
        let store = Store.shared
        switch input["kind"] as? String ?? "" {
        case "presentation":
            var copy = try presentation(input)
            let original = copy.name
            copy.id = UUID(); copy.name = Versions.numbered(original, among: store.presentations.map(\.name))
            store.update(copy)
            return .init(text: AssistantTools.json(["id": copy.id.uuidString, "name": copy.name]), summary: "Duplicated \(original)")
        case "playlist":
            let pl = try playlist(input)
            let before = Set(store.show.playlists.map(\.id))
            LibraryPicks.duplicate([pl])
            guard let copy = store.show.playlists.first(where: { !before.contains($0.id) }) else { throw ToolError(message: "\(pl.name) could not be duplicated.") }
            return .init(text: AssistantTools.json(["id": copy.id.uuidString, "name": copy.name]), summary: "Duplicated the playlist \(pl.name)")
        case "playlist_item":
            let pl = try playlist(input)
            let at = try item(input, of: pl)
            guard ServiceItems.duplicate(pl.items[at].id, in: pl.id) != nil else { throw ToolError(message: "That item could not be duplicated.") }
            return .init(text: "Duplicated. It is item \(at + 2) of \(pl.name). A presentation is in the service twice, not copied: it becomes one of its own when the operator changes it there.", summary: "Duplicated item \(at + 1) of \(pl.name)")
        case "slide":
            let p = try presentation(input)
            let shown = try slide(input, of: p)
            guard let id = SlideClipboard.duplicate(shown.slide.id, in: p.id) else { throw ToolError(message: "That slide could not be duplicated.") }
            return .init(text: AssistantTools.json(["id": id.uuidString]), summary: "Duplicated slide \(shown.index + 1) of \(p.name)")
        default:
            throw ToolError(message: "Give kind: presentation, playlist, playlist_item or slide.")
        }
    }

    // MARK: Select

    private static func select(_ input: [String: Any]) throws -> Outcome {
        let ui = UIState.shared
        if let held = Store.shared.heldSlides {
            if input["item"] == nil, input["slide"] != nil, held.presentation == ui.presentationID,
               try presentation(input).id == held.presentation, let shown = Store.shared.shown(held.presentation) {
                let target = try slide(input, of: shown)
                ui.selectedSlideID = target.slide.id
                return .init(text: "Selected slide \(target.index + 1). Drafts kept.")
            }
            throw ToolError(message: "Save or revert the slide changes before selecting another item.")
        }
        var did: [String] = []
        if input["item"] != nil {
            let pl = try playlist(input)
            let at = try item(input, of: pl)
            ui.sidebar = .playlists
            ui.playlistID = pl.id
            ui.itemIndex = at
            if case .presentation(let id) = pl.items[at].kind {
                if id != ui.presentationID { ui.editing = false }
                ui.presentationID = id
            }
            did.append("item \(at + 1) of \(pl.name)")
        }
        if input["presentation"] != nil && input["slide"] == nil {
            let p = try presentation(input)
            ui.editing = false
            ui.sidebar = .library
            ui.presentationID = p.id
            ui.selectedSlideID = nil
            did.append(p.name)
        }
        if input["slide"] != nil {
            let p = try presentation(input)
            let shown = try slide(input, of: p)
            if p.id != ui.presentationID { ui.editing = false; ui.presentationID = p.id }
            if ui.simpleEditing && ui.sidebar == .playlists {
                if let spot = Live.shared.itemIndex(of: p.id, in: ui.playlistID, near: ui.itemIndex) {
                    ui.itemIndex = spot
                } else {
                    ui.sidebar = .library
                    ui.itemIndex = nil
                }
            }
            ui.selectedSlideID = shown.slide.id
            did.append("slide \(shown.index + 1) of \(p.name)")
        }
        guard !did.isEmpty else { throw ToolError(message: "Give item (with playlist) or slide (with presentation).") }
        return .init(text: "Selected \(did.joined(separator: " and ")).")
    }

    // MARK: Test patterns

    private static func testPattern(_ input: [String: Any]) throws -> Outcome {
        let screens = Store.shared.show.screens
        let asked = (input["screen"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        let pattern = input["pattern"] as? String ?? ""
        let kind = TestPatterns.Kind(rawValue: pattern)
        guard kind != nil || pattern == "off" else {
            throw ToolError(message: "Give pattern: \((TestPatterns.Kind.allCases.map(\.rawValue) + ["off"]).joined(separator: ", ")).")
        }
        if asked.isEmpty {
            if let kind { for s in screens { TestPatterns.shared.set(s.id, kind) } } else { TestPatterns.shared.clear() }
            return .init(text: kind == nil ? "The test patterns are off." : "Every screen shows the \(pattern) pattern. Turn it off with pattern off.",
                         summary: kind == nil ? "Test patterns off" : "Test pattern on every screen")
        }
        guard let s = screens.first(where: { $0.name.caseInsensitiveCompare(asked) == .orderedSame || $0.id.uuidString == asked }) else {
            throw ToolError(message: "No screen called \(asked). There are: \(screens.map(\.name).joined(separator: ", ")).")
        }
        TestPatterns.shared.set(s.id, kind)
        return .init(text: kind == nil ? "\(s.name) is back to the show." : "\(s.name) shows the \(pattern) pattern. Turn it off with pattern off.",
                     summary: kind == nil ? "Test pattern off on \(s.name)" : "Test pattern on \(s.name)")
    }

    // MARK: This Mac's preferences

    static func currentPreferences() -> [String: Any] {
        let ui = UIState.shared
        return ["key_help": ui.showKeyHelp, "slide_options": ui.slideOptions,
                "items_tab": ["timers", "messages", "overlays"][ui.itemsTab], "collapsed_sections": ui.collapsed.sorted(),
                "all_editing_tools": ui.allEditingTools, "cue_stack": ui.cueStackPanel, "clock_bar": ui.clockBar, "show_extras": ui.showExtras,
                "what_we_use": Dictionary(uniqueKeysWithValues: Feature.allCases.map { ($0.rawValue, WhatWeUse.on($0)) }),
                "bible_translation": Bible.chosen, "slides_import_as": SlideDeckImport.mode.rawValue,
                "import_lines_per_slide": LyricParser.importLinesPerSlide,
                "show_program_and_next": !ui.monitorsOff, "show_playlists": ui.playlistBinOpen, "show_service_panel": !ui.serviceOff]
    }

    private static func preferences(_ input: [String: Any]) throws -> Outcome {
        guard let changes = input["set"] as? [String: Any], !changes.isEmpty else {
            return .init(text: AssistantTools.json(currentPreferences()))
        }
        let ui = UIState.shared
        // Everything is checked before anything is changed.
        var apply: [() -> Void] = []
        for (key, value) in changes {
            switch key {
            case "bible_translation":
                let asked = (value as? String ?? "").trimmingCharacters(in: .whitespaces)
                guard let short = Bible.available().first(where: { $0.caseInsensitiveCompare(asked) == .orderedSame }) else {
                    throw ToolError(message: "No translation called \(asked). There are: \(Bible.available().joined(separator: ", ")).")
                }
                apply.append { Bible.choose(short) }
            case "slides_import_as":
                guard let mode = SlideDeckImport.Mode(rawValue: value as? String ?? "") else { throw ToolError(message: "slides_import_as is pictures or text.") }
                apply.append { SlideDeckImport.mode = mode }
            case "import_lines_per_slide":
                guard let lines = value as? Int, (0...6).contains(lines) else {
                    throw ToolError(message: "import_lines_per_slide is 0 (as written) to 6.")
                }
                apply.append { LyricParser.importLinesPerSlide = lines }
            case "items_tab":
                guard let tab = ["timers", "messages", "overlays"].firstIndex(of: value as? String ?? "") else { throw ToolError(message: "Use timers, messages or overlays.") }
                apply.append { ui.itemsTab = tab }
            case "collapsed_sections":
                let keys = PresentationKind.allCases.map(\.rawValue) + ["playlists"]
                guard let sections = value as? [String], sections.allSatisfy(keys.contains) else { throw ToolError(message: "Unknown library section.") }
                apply.append { ui.collapsed = Set(sections) }
            case "key_help", "slide_options":
                guard let on = value as? Bool else { throw ToolError(message: "Expected a boolean.") }
                apply.append {
                    if key == "key_help" { ui.showKeyHelp = on }
                    else { ui.slideOptions = on }
                }
            case "all_editing_tools", "cue_stack", "clock_bar", "show_extras":
                guard let on = value as? Bool else { throw ToolError(message: "Expected a boolean.") }
                if key == "cue_stack" { apply.append { ui.cueStackPanel = on } }
                else if key == "clock_bar" { apply.append { ui.clockBar = on } }
                else if key == "show_extras" { apply.append { ui.showExtras = on } }
                else if on != ui.allEditingTools {
                    guard Store.shared.heldSlides == nil else { throw ToolError(message: "Save or discard drafts first.") }
                    apply.append { ui.simpleMediaOpen = false; ui.allEditingTools = on }
                }
            case "what_we_use":
                guard let asked = value as? [String: Any], !asked.isEmpty else { throw ToolError(message: "what_we_use is an object of feature names, each true or false.") }
                for (name, on) in asked {
                    guard let f = Feature(rawValue: name) else {
                        throw ToolError(message: "There is no feature called \(name). There are: \(Feature.allCases.map(\.rawValue).joined(separator: ", ")).")
                    }
                    guard let on = on as? Bool else { throw ToolError(message: "\(name) is true or false.") }
                    // Only whether it shows. Nothing here opens the Mac to other controllers or starts anything.
                    apply.append { WhatWeUse.shared.set(f, on) }
                }
            case "show_program_and_next", "show_playlists", "show_service_panel":
                guard let on = value as? Bool else { throw ToolError(message: "\(key) is true or false.") }
                switch key {
                case "show_program_and_next": apply.append { ui.monitorsOff = !on }
                case "show_playlists": apply.append { ui.playlistBinOpen = on }
                default: apply.append { ui.serviceOff = !on }
                }
            default:
                throw ToolError(message: "There is no preference called \(key). There are: \(currentPreferences().keys.sorted().joined(separator: ", ")).")
            }
        }
        apply.forEach { $0() }
        return .init(text: AssistantTools.json(currentPreferences()), summary: "Changed \(changes.keys.sorted().joined(separator: ", "))")
    }
}
