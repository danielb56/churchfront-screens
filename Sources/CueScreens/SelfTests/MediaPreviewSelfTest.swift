// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit
import SwiftUI

/// Checks for the thumbnail a picture or video item has in a service's run sheet (`MediaThumb`).
/// Part of the main regression suite (`BugfixSelfTest`).
extension BugfixSelfTest {
    static func mediaPreviews(_ check: (String, Bool) -> Void) async {
        // Everything with a picture has a thumbnail; a sound has none.
        check("mediaPreview.kinds", MediaThumb.shows(.image) && MediaThumb.shows(.video) && MediaThumb.shows(.color) && !MediaThumb.shows(.audio))

        // A picture is drawn in its thumbnail: a plain red picture in the library's Media folder, drawn and read back.
        let url = Store.shared.mediaDir.appendingPathComponent("preview-check.png")
        defer { try? FileManager.default.removeItem(at: url) }
        let size = NSSize(width: 64, height: 36)
        let picture = NSImage(size: size)
        picture.lockFocus()
        NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        picture.unlockFocus()
        guard let tiff = picture.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]),
              (try? png.write(to: url)) != nil, let media = MediaRef.from(url: url) else {
            check("mediaPreview.picture", false)
            return
        }
        await SmallPictures.shared.warm(media.path)            // read in the background, as the thumbnail does itself
        let renderer = ImageRenderer(content: MediaThumb(media: media, isLive: false) {}.frame(width: 320, height: 180))
        renderer.scale = 1
        let middle = renderer.cgImage.flatMap { cg -> NSColor? in
            NSBitmapImageRep(cgImage: cg).colorAt(x: cg.width / 2, y: cg.height / 2)?.usingColorSpace(.sRGB)
        }
        check("mediaPreview.picture", middle.map { $0.redComponent > 0.8 && $0.greenComponent < 0.2 && $0.blueComponent < 0.2 } ?? false)

        // A file that isn't there is not drawn as a picture: its thumbnail stays dark, with the warning over it.
        let gone = MediaRef(path: Store.shared.mediaDir.appendingPathComponent("not-here.png").path, kind: .image)
        let goneRenderer = ImageRenderer(content: MediaThumb(media: gone, isLive: false) {}.frame(width: 320, height: 180))
        goneRenderer.scale = 1
        let corner = goneRenderer.cgImage.flatMap { cg -> NSColor? in
            NSBitmapImageRep(cgImage: cg).colorAt(x: 12, y: 12)?.usingColorSpace(.sRGB)
        }
        check("mediaPreview.missingStaysDark", corner.map { $0.redComponent < 0.2 && $0.greenComponent < 0.2 && $0.blueComponent < 0.2 } ?? false)
    }
}
#endif
