import AppKit
import SwiftUI

/// More of what a person does by hand, for the `app` tool: where the sound goes, the app's windows and sheets,
/// the media folders and the stream's quality. Each calls what its picker, menu item or button calls.
extension AppTools {
    /// The Settings window's opener, handed over by the main window when it appears, as the Design window's is.
    static var settingsOpener: OpenSettingsAction?

    // MARK: Sound

    /// The devices on this Mac that play or take in sound, and which are chosen.
    static func audioDevices() -> Outcome {
        let out = AudioOutput.shared
        let c = Store.shared.show.control
        let outputs = AudioOutput.outputs(), inputs = AudioInputs.inputs()
        func name(_ uid: String) -> String {
            uid.isEmpty ? "the Mac's default" : (inputs.first { $0.uid == uid }?.name ?? "not connected (\(uid))")
        }
        var about: [String: Any] = [
            "outputs": outputs.map { ["name": $0.name, "uid": $0.uid, "channels": $0.channels] as [String: Any] },
            "inputs": inputs.map { ["name": $0.name, "uid": $0.uid, "channels": $0.channels] as [String: Any] },
            "mac_default_output": AudioOutput.defaultOutputName() ?? "",
            "output": out.chosenName.isEmpty ? "the Mac's default" : out.chosenName,
            "guide_input": name(c.guideDevice),
            "vocal_input": name(c.vocalDevice),
            "how": "Choose the output with set_audio_output. Choose an input with set_object on setting control: guideDevice or vocalDevice, a uid from inputs (empty for the Mac's default).",
        ]
        let here = outputs.contains { $0.uid == out.chosenUID || (!out.chosenName.isEmpty && $0.name == out.chosenName) }
        if !out.chosenName.isEmpty, !here {
            about["note"] = "\(out.chosenName) isn't connected, so the sound is on the Mac's default output until it returns."
        }
        return .init(text: AssistantTools.json(about))
    }

    /// The Audio page's output picker: a device by name or uid, or default.
    static func setAudioOutput(_ input: [String: Any]) throws -> Outcome {
        let asked = (input["device"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        guard !asked.isEmpty else {
            throw ToolError(message: "Give device: a name or uid from audio_devices, or default for the Mac's default output.")
        }
        if asked.caseInsensitiveCompare("default") == .orderedSame {
            AudioOutput.shared.choose(nil)
            return .init(text: "The sound plays through the Mac's default output.", summary: "Sound to the Mac's default output")
        }
        let all = AudioOutput.outputs()
        guard let d = all.first(where: { $0.uid == asked }) ?? all.first(where: { $0.name.caseInsensitiveCompare(asked) == .orderedSame }) else {
            throw ToolError(message: "No output called \(asked). There are: \(all.map(\.name).joined(separator: ", ")), or default.")
        }
        AudioOutput.shared.choose(d)
        return .init(text: "The sound plays through \(d.name).", summary: "Sound to \(d.name)")
    }

    // MARK: Windows and sheets

    nonisolated static let windows = ["main", "screen_setup", "design", "help", "settings", "import", "bible", "paste_lyrics",
                                      "adjust_timing", "media_browser", "audio_browser", "editor", "item_panel", "customize_show"]
    nonisolated static let designPages = ["looks", "themes", "stage", "lower_thirds"]
    nonisolated static let settingsPages = SetupPlace.allCases.map { $0.rawValue.replacingOccurrences(of: " ", with: "_") }
    nonisolated static let qualities = Broadcast.Preset.allCases.map(\.rawValue)
    /// What page means for open_window, for the tool's description.
    nonisolated static let pageHelp = ["For open_window. settings: ", settingsPages.joined(separator: ", "), ". design: ",
                                       designPages.joined(separator: ", ")].joined()

    /// Opens one of the app's windows, sheets or browsers in front of the operator, as its menu item does.
    static func openWindow(_ input: [String: Any]) throws -> Outcome {
        let ui = UIState.shared
        let what = input["window"] as? String ?? ""
        let page = (input["page"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        let notYet = ToolError(message: "The app's main window has not opened yet, so no other window can be opened from here.")
        let locked = ToolError(message: "Show mode has changing the library locked, so that window stays closed.")
        switch what {
        case "main", "help":
            guard let open = DesignWindow.shared.opener else { throw notYet }
            open(id: what)
        case "screen_setup":        // the Screens page of Settings, by the name it had as a window
            guard settingsOpener != nil else { throw notYet }
            ui.showSettings(.screens)
        case "design":
            var pick: DesignWindow.Pick?
            switch page {
            case "": pick = nil
            case "looks": pick = .look(nil)
            case "themes": pick = .themes(nil)
            case "stage": pick = .stage(nil)
            case "lower_thirds": pick = .lowerThird(nil)
            default: throw ToolError(message: "For design, page is one of: \(designPages.joined(separator: ", ")).")
            }
            guard DesignWindow.shared.opener != nil else { throw notYet }
            DesignWindow.open(pick)
        case "settings":
            guard settingsOpener != nil else { throw notYet }
            var place: SetupPlace?
            if !page.isEmpty {
                // A page's name from before there were six still opens where it went.
                guard let p = SetupPlace.named(page.replacingOccurrences(of: "_", with: " ")) else {
                    throw ToolError(message: "For settings, page is one of: \(settingsPages.joined(separator: ", ")).")
                }
                if let f = p.feature, p.fitting == .use {
                    throw ToolError(message: "\(f.title) is off in What we use, so it has no settings page. Turn it on with the what_we_use preference (\(f.rawValue)) first.")
                }
                place = p
            }
            ui.showSettings(place)
        case "import":
            guard ui.allows(.editLibrary) else { throw locked }
            ui.showImport = true
        case "bible":
            guard ui.allows(.editLibrary) else { throw locked }
            ui.showBible = true
        case "paste_lyrics":
            guard ui.allows(.editLibrary) else { throw locked }
            ui.showLyricPaste = true
        case "adjust_timing":
            guard ui.presentationID != nil else { throw ToolError(message: "No presentation is open. Open one first.") }
            ui.showTiming = true
        case "editor", "item_panel":
            guard ui.allows(.editLibrary), Store.shared.heldSlides == nil else { throw locked }
            if what == "editor" {
                guard Store.shared.presentation(ui.presentationID) != nil else { throw ToolError(message: "Select a presentation first.") }
                ui.mode = .program
                ui.editing = true
            } else {
                guard let pl = Store.shared.show.playlists.first(where: { $0.id == ui.playlistID }),
                      let i = ui.itemIndex, pl.items.indices.contains(i) else { throw ToolError(message: "Select an item first.") }
                ui.mode = .program
                guard ServiceItems.openPanel(pl.items[i].id, in: pl.id) else { throw ToolError(message: "This item has no panel.") }
            }
        case "customize_show":
            guard ui.allows(.editLibrary), Store.shared.heldSlides == nil else { throw locked }
            if !ui.customizingShow { ui.customizeShowMode() }
        case "media_browser":
            if ui.simpleEditing { ui.simpleMediaOpen = true; break }
            ui.bottom = .media
            ui.browserOff = false
        case "audio_browser":
            guard UIState.Bottom.visible.contains(.audio) else { throw ToolError(message: "Music playlists is off in What we use. Turn it on with the what_we_use preference (music) first.") }
            ui.bottom = .audio
            ui.browserOff = false
        default:
            throw ToolError(message: "Give window: \(windows.joined(separator: ", ")).")
        }
        return .init(text: "Opened. get_picture with what window shows it.", summary: "Opened \(what.replacingOccurrences(of: "_", with: " "))")
    }

    /// Closes what open_window opens. The main window stays: without it there are only the outputs.
    static func closeWindow(_ input: [String: Any]) throws -> Outcome {
        let ui = UIState.shared
        let what = input["window"] as? String ?? ""
        // A window made by a scene carries the scene's id at the start of its own.
        func close(_ mark: String) -> Bool {
            let open = NSApp.windows.filter { $0.isVisible && ($0.identifier?.rawValue.contains(mark) ?? false) }
            open.forEach { $0.performClose(nil) }
            return !open.isEmpty
        }
        let wasOpen: Bool
        switch what {
        case "main": throw ToolError(message: "The main window stays open: without it there are only the outputs.")
        case "design": wasOpen = close("design")
        case "help": wasOpen = close("help")
        case "settings", "screen_setup": wasOpen = close("Settings")
        case "import": wasOpen = ui.showImport; ui.showImport = false
        case "bible": wasOpen = ui.showBible; ui.showBible = false
        case "paste_lyrics": wasOpen = ui.showLyricPaste; ui.showLyricPaste = false
        case "adjust_timing": wasOpen = ui.showTiming; ui.showTiming = false
        case "editor":
            guard Store.shared.heldSlides == nil else { throw ToolError(message: "Save or discard drafts first.") }
            wasOpen = ui.editing; ui.editing = false
        case "item_panel": wasOpen = ui.itemPanel != nil; ui.itemPanel = nil
        case "customize_show":
            wasOpen = ui.customizingShow
            if wasOpen { ui.finishCustomizing() }
        case "media_browser" where ui.simpleEditing: wasOpen = ui.simpleMediaOpen; ui.simpleMediaOpen = false
        case "media_browser", "audio_browser": wasOpen = !ui.browserOff; ui.browserOff = true
        default: throw ToolError(message: "Give window: \(windows.joined(separator: ", ")).")
        }
        return .init(text: wasOpen ? "Closed." : "It was not open.")
    }

    // MARK: Media folders

    /// A media folder's Reload: reads the folder again, so files added in Finder show in the browser.
    static func reloadMedia(_ input: [String: Any]) throws -> Outcome {
        let folders = Store.shared.show.mediaFolders
        let asked = (input["folder"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        let wanted = asked.isEmpty ? folders : folders.filter { $0.name.caseInsensitiveCompare(asked) == .orderedSame || $0.path == asked }
        guard !wanted.isEmpty else {
            throw ToolError(message: asked.isEmpty ? "The browser has no media folders yet. Add one with set_object, kind media_folder."
                                : "No media folder called \(asked). There are: \(folders.map(\.name).joined(separator: ", ")).")
        }
        wanted.forEach { MediaLibrary.shared.refresh($0.path) }
        // A folder with the rule that keeps the bin in step with it is read for that too.
        FolderSync.shared.check()
        return .init(text: "Reading \(wanted.map(\.name).joined(separator: ", ")) again.", summary: "Reloaded \(wanted.count == 1 ? wanted[0].name : "the media folders")")
    }

    // MARK: The stream's quality

    /// The Broadcast page's quality and bitrate: read, or set for the next time the stream starts.
    static func streamSettings(_ input: [String: Any]) throws -> Outcome {
        let b = Broadcast.shared
        var preset: Broadcast.Preset?
        if let q = input["quality"] as? String {
            guard let p = Broadcast.Preset(rawValue: q) else {
                throw ToolError(message: "quality is one of: \(qualities.joined(separator: ", ")).")
            }
            preset = p
        }
        let rate = input["bitrate_kbps"] as? Int
        if let rate, !(500...20000).contains(rate) { throw ToolError(message: "bitrate_kbps is 500 to 20000.") }
        // A quality brings its usual bitrate; a bitrate given with it wins.
        if let preset, preset != b.preset { b.preset = preset }
        if let rate { b.bitrateKbps = rate }
        var about: [String: Any] = ["quality": b.preset.rawValue, "bitrate_kbps": b.bitrateKbps,
                                    "qualities": qualities,
                                    "encodes_on_this_mac": b.enabled, "streaming": b.streaming]
        let changed = preset != nil || rate != nil
        if changed, b.streaming { about["note"] = "The stream running now keeps its quality; this applies the next time it starts." }
        return .init(text: AssistantTools.json(about), summary: changed ? "Set the stream's quality" : nil)
    }
}
