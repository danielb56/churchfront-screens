import AppKit
import CoreText

/// Figtree, the app's typeface and the usual one for slides, comes with the app (Resources/Fonts) and is
/// made known to this process at launch. Without it a Mac that never had Figtree installed draws another
/// font in its place and cannot draw the weights: nothing is semibold or bold, in the window or on a slide.
enum AppFonts {
    /// True once Figtree can be drawn in its weights.
    static let ready: Bool = {
        for folder in folders() where !has("Figtree-Bold") {
            let files: [URL] = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for file in files where file.pathExtension.lowercased() == "ttf" {
                _ = CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
            }
        }
        return has("Figtree-Regular") && has("Figtree-SemiBold") && has("Figtree-Bold")
    }()

    @discardableResult
    static func register() -> Bool { ready }

    static func has(_ face: String) -> Bool { NSFont(name: face, size: 12) != nil }

    /// Where the font files can be: inside the app, or in the source folder a development build runs from.
    static func folders() -> [URL] {
        var out: [URL] = []
        if let inside = Bundle.main.resourceURL { out.append(inside.appendingPathComponent("Fonts")) }
        if var dir = Bundle.main.executableURL?.deletingLastPathComponent() {
            for _ in 0..<5 {
                out.append(dir.appendingPathComponent("Resources/Fonts"))
                dir = dir.deletingLastPathComponent()
            }
        }
        out.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/Fonts"))
        return out
    }
}
