import AppKit

extension AppTools {
    static func operatorAction(_ input: [String: Any], confirm: (String) async -> Bool) async throws -> Outcome {
        let command = input["command"] as? String ?? ""
        let id = UUID(uuidString: input["id"] as? String ?? "")
        let invalid = ToolError(message: "Choose a supported command and an available target.")
        let cancelled = ToolError(message: "Cancelled or the target changed.")
        switch input["action"] as? String {
        case "resource":
            let url: URL?
            switch command {
            case "library": url = Store.shared.root
            case "backups": url = Backups.shared.folder
            case "connector": url = Connector.connectorFile
            case "bibles":
                url = Bible.libraryFolder
                try FileManager.default.createDirectory(at: Bible.libraryFolder, withIntermediateDirectories: true)
            case "license", "notice": url = Bundle.main.url(forResource: command.uppercased(), withExtension: "txt")
            case "support": url = URL(string: "https://churchfront.com")
            case "ndi": url = URL(string: "https://ndi.video")
            default: throw invalid
            }
            guard let url else { throw invalid }
            if ["library", "backups", "connector"].contains(command) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } else if !NSWorkspace.shared.open(url) { throw invalid }
        case "theme_preview":
            guard let kind = PresentationKind(rawValue: command) else { throw invalid }
            DesignWindow.shared.sample = kind
            DesignWindow.shared.previewStart = Date()
        case "praisecharts_test":
            return .init(text: AssistantTools.json(["account": try await PraiseCharts.accountName()]))
        case "edit_menu":
            // Only target the operator window. Never expose pasteboard contents in a tool response.
            guard ["cut", "copy", "paste", "paste_plain", "select_all"].contains(command),
                  StandardEdit.operatorWindowIsKey, let window = NSApp.keyWindow else { throw invalid }
            let focus = window.firstResponder
            if command != "select_all" {
                guard !Connector.actsWithoutAsking, await confirm("Use Edit > \(command) with the Mac clipboard?"),
                      NSApp.keyWindow === window, window.firstResponder === focus else { throw cancelled }
            }
            switch command {
            case "cut": StandardEdit.perform("cut:", slide: "x")
            case "copy": StandardEdit.perform("copy:", slide: "c")
            case "paste": StandardEdit.perform("paste:", slide: "v")
            case "paste_plain":
                guard NSApp.sendAction(#selector(NSTextView.pasteAsPlainText(_:)), to: nil, from: nil) else { throw invalid }
            default: StandardEdit.selectAll()
            }
        case "stream_routing":
            let b = Broadcast.shared
            if let set = input["set"] as? [String: Any], !set.isEmpty {
                guard !b.streaming, !b.recording, set.keys.allSatisfy({ ["input", "destinations"].contains($0) }) else { throw invalid }
                var source: MediaRef?
                if let path = set["input"] {
                    guard let path = path as? String else { throw invalid }
                    if !path.isEmpty {
                        let refs = CameraFeed.devices().map(CameraFeed.ref(for:)) + NDIFeed.shared.sources().map(NDIFeed.ref(for:))
                        guard let match = refs.first(where: { $0.path == path }) else { throw invalid }
                        source = match
                    }
                }
                var destinations = b.destinations
                if let raw = set["destinations"] {
                    guard let names = raw as? [String] else { throw invalid }
                    let parsed = names.compactMap(Broadcast.Destination.init(rawValue:))
                    guard parsed.count == names.count else { throw invalid }
                    destinations = Set(parsed)
                }
                let target = destinations.map(\.rawValue).sorted().joined(separator: ", ")
                let label = set["input"] == nil ? "unchanged" : source?.name ?? "none"
                guard await confirm("Set stream input to \(label) and destinations to \(target.isEmpty ? "none" : target)?"),
                      !b.streaming, !b.recording else { throw cancelled }
                if set["destinations"] != nil { b.destinations = destinations }
                if set["input"] != nil { b.setInput(source) }
            }
            return .init(text: AssistantTools.json(["input": b.input?.path ?? "", "destinations": b.destinations.map(\.rawValue).sorted(),
                                                    "choices": Broadcast.Destination.allCases.map(\.rawValue)]))
        case "cues":
            let link = CueStackLink.shared
            await link.poll()
            if command.isEmpty || command == "status" {
                return .init(text: AssistantTools.json(["show": link.show, "status": String(describing: link.status),
                    "next": link.nextID?.uuidString ?? "", "current": link.currentID?.uuidString ?? "",
                    "lists": link.lists.map { ["id": $0.id.uuidString, "name": $0.name] },
                    "cues": link.cues.map { ["id": $0.id.uuidString, "name": $0.name, "number": $0.number] }]))
            }
            if command == "launch" { link.launch(); break }
            if command == "reveal" { link.reveal(); break }
            guard link.status == .connected else { throw invalid }
            let next = link.nextID, list = link.listID
            let cue = link.cues.first { $0.id == id }
            if ["go", "start", "stop", "stop_all", "pause_all", "resume_all", "clear_current", "next", "list", "follow"].contains(command) {
                guard await confirm("Churchfront Cues: \(command) \(cue?.name ?? "") in \(link.show)?"),
                      link.status == .connected, link.listID == list, link.nextID == next else { throw cancelled }
            } else { throw invalid }
            switch command {
            case "go" where next != nil: link.go()
            case "stop_all": link.stopAll()
            case "pause_all": link.pauseAll()
            case "resume_all": link.resumeAll()
            case "clear_current": link.clearCurrent()
            case "follow": link.chosenList = nil
            case "list" where link.lists.contains(where: { $0.id == id }): link.chosenList = id
            case "start", "stop", "next":
                guard let cue, link.cues.contains(cue) else { throw invalid }
                if command == "start" { link.start(cue.id) }
                else if command == "stop" { link.stop(cue.id) }
                else { link.setNext(cue.id) }
            default: throw invalid
            }
        default: throw invalid
        }
        return .init(text: "Command sent.")
    }
}
