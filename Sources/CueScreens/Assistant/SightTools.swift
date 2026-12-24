import SwiftUI
import AppKit

/// Sight for whoever is working through the connector: a picture of a slide as it will look on screen, of a
/// screen as it looks now, or of the app's own windows. With it an agent can check its work the way a person
/// does, by looking, instead of trusting that the words fit.
///
/// The pictures are drawn by this app from what it already holds (its own slides, looks and windows). Nothing
/// outside the app is captured, so no screen recording permission is involved.
@MainActor
enum SightTools {
    nonisolated static let names = ["get_picture"]
    static func handles(_ name: String) -> Bool { names.contains(name) }

    nonisolated(unsafe) static let definitions: [[String: Any]] = [[
        "name": "get_picture",
        "description": "See what a person would see, as a picture. what: \"slide\" draws one slide of a presentation in its theme, with its media, as it will look on screen. \"screen\" draws an output screen as it looks right now: the live slide, announcements, props and messages in that screen's look, or the stage display for a stage screen (live video shows as a still frame). \"window\" shows the app's own window as the operator sees it, and any sheet open over it; video previews in it may be blank. Use it to check your work: that words fit, the theme is right and pictures sit where they should.",
        "input_schema": [
            "type": "object",
            "properties": [
                "what": ["type": "string", "enum": ["slide", "screen", "window"]],
                "presentation": ["type": "string", "description": "For slide: the presentation's name or id; omit for the one open in the app"],
                "slide": ["type": "integer", "description": "For slide: its number in the presentation, from 1; omit for the selected slide, or the first"],
                "screen": ["type": "string", "description": "For screen: the screen's name; omit for the first screen"],
                "window": ["type": "string", "description": "For window: part of a window's title; omit for the main window"],
            ] as [String: Any],
            "required": ["what"],
        ] as [String: Any],
    ]]

    static func run(_ name: String, _ input: [String: Any]) throws -> AssistantTools.Outcome {
        switch input["what"] as? String ?? "" {
        case "slide": return try slide(input)
        case "screen": return try screen(input)
        case "window": return try window(input)
        default: throw AssistantTools.ToolError(message: "Give what: slide, screen or window.")
        }
    }

    // MARK: A slide

    private static func slide(_ input: [String: Any]) throws -> AssistantTools.Outcome {
        let store = Store.shared, ui = UIState.shared
        let p: Presentation
        if let asked = input["presentation"] as? String, !asked.trimmingCharacters(in: .whitespaces).isEmpty {
            p = try AssistantTools.presentation(asked)
        } else if let open = store.presentation(ui.presentationID) {
            p = open
        } else {
            throw AssistantTools.ToolError(message: "No presentation is open. Give presentation.")
        }
        let order = p.ordered()
        guard !order.isEmpty else { throw AssistantTools.ToolError(message: "\(p.name) has no slides.") }
        var at = 0
        if let n = input["slide"] as? Int {
            guard order.indices.contains(n - 1) else {
                throw AssistantTools.ToolError(message: "\(p.name) has \(order.count) slides. Give slide from 1 to \(order.count).")
            }
            at = n - 1
        } else if p.id == ui.presentationID, let selected = order.firstIndex(where: { $0.slide.id == ui.selectedSlideID }) {
            at = selected
        }
        let shown = order[at]
        let view = ZStack(alignment: .topLeading) {
            Color.black
            SlideCanvas(slide: shown.slide, theme: store.theme(for: p), showsSlideMedia: true)
        }
        guard let picture = draw(view) else { throw AssistantTools.ToolError(message: "That slide could not be drawn.") }
        let about: [String: Any] = ["presentation": p.name, "slide": at + 1, "of": order.count, "group": shown.group.name,
                                    "text": shown.slide.plainText, "drawn_on": "black, where the slide is see-through"]
        return .init(text: AssistantTools.json(about), summary: "Looked at slide \(at + 1) of \(p.name)", images: [picture])
    }

    // MARK: A screen

    private static func screen(_ input: [String: Any]) throws -> AssistantTools.Outcome {
        let store = Store.shared, live = Live.shared
        let screens = store.show.screens
        let asked = (input["screen"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        let found = asked.isEmpty ? screens.first
            : screens.first { $0.name.caseInsensitiveCompare(asked) == .orderedSame || $0.id.uuidString == asked }
        guard let s = found else {
            throw AssistantTools.ToolError(message: asked.isEmpty ? "There are no screens yet." : "No screen called \(asked). There are: \(screens.map(\.name).joined(separator: ", ")).")
        }
        let view = ZStack(alignment: .topLeading) {
            Color.black
            // The overlay leaves live video to the outputs' own players; here a still frame stands in for it.
            if s.role != .stage, s.content == nil, let m = live.media, m.kind == .video, store.liveLook(for: s.id).layers.contains(.media) {
                SlideMediaStill(media: m)
            }
            CompositeOverlay(screenID: s.id, includeMedia: true).id(UUID())
        }
        guard let picture = draw(view) else { throw AssistantTools.ToolError(message: "That screen could not be drawn.") }
        var about: [String: Any] = ["screen": s.name, "role": s.role.rawValue, "screens_on": live.showScreens, "live": AssistantTools.liveState()]
        if !live.showScreens { about["note"] = "The screens are switched off, so the outputs are dark; this is what they would show." }
        return .init(text: AssistantTools.json(about), summary: "Looked at the \(s.name) screen", images: [picture])
    }

    // MARK: The app's windows

    /// The app's windows a person works in: on screen and with a title bar, which leaves the outputs out.
    private static var workWindows: [NSWindow] {
        NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) && !$0.isSheet }
    }

    private static func window(_ input: [String: Any]) throws -> AssistantTools.Outcome {
        let all = workWindows
        let asked = (input["window"] as? String ?? "").trimmingCharacters(in: .whitespaces)
        let found = asked.isEmpty ? (all.first { $0.isMainWindow } ?? all.first { $0.isKeyWindow } ?? all.first)
            : all.first { $0.title.localizedCaseInsensitiveContains(asked) }
        guard let w = found else {
            throw AssistantTools.ToolError(message: asked.isEmpty ? "The app has no window open." : "No window with \(asked) in its title. Open: \(all.map(\.title).joined(separator: ", ")).")
        }
        var pictures: [Data] = []
        var about: [String: Any] = ["window": w.title, "open_windows": all.map(\.title), "mode": UIState.shared.mode.rawValue]
        if let shot = capture(w) { pictures.append(shot) }
        if let sheet = w.attachedSheet, let shot = capture(sheet) {
            pictures.append(shot)
            about["sheet"] = "A sheet is open over the window; it is the second picture."
        }
        guard !pictures.isEmpty else { throw AssistantTools.ToolError(message: "That window could not be drawn.") }
        return .init(text: AssistantTools.json(about), summary: "Looked at the \(w.title.isEmpty ? "app" : w.title) window", images: pictures)
    }

    /// A window's contents, title bar included, as the app draws them.
    private static func capture(_ window: NSWindow) -> Data? {
        guard let view = window.contentView?.superview ?? window.contentView, view.bounds.width > 0, view.bounds.height > 0,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.cgImage.flatMap { jpeg($0, widest: 1600) }
    }

    // MARK: Pictures

    /// A view on the 1920 by 1080 canvas, drawn at half size.
    private static func draw(_ view: some View) -> Data? {
        let renderer = ImageRenderer(content: view.frame(width: canvasSize.width, height: canvasSize.height))
        renderer.scale = 0.5
        return renderer.cgImage.flatMap { jpeg($0, widest: 960) }
    }

    /// A JPEG no wider than given, small enough to send in a reply.
    static func jpeg(_ image: CGImage, widest: Int) -> Data? {
        var cg = image
        if image.width > widest, image.width > 0 {
            let w = widest, h = max(1, image.height * widest / image.width)
            if let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.interpolationQuality = .high
                ctx.setFillColor(CGColor(gray: 0, alpha: 1))
                ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                if let small = ctx.makeImage() { cg = small }
            }
        }
        return NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: 0.8])
    }
}

/// Whether the connector's questions are answered for the operator. Kept on this Mac, outside the library and
/// outside everything the tools can read or change, so only a person in Settings turns it on or off.
extension Connector {
    static let actsWithoutAskingKey = "connectorActsWithoutAsking"

    static var actsWithoutAsking: Bool {
        get { UserDefaults.standard.bool(forKey: actsWithoutAskingKey) }
        set { UserDefaults.standard.set(newValue, forKey: actsWithoutAskingKey) }
    }
}
