import SwiftUI
import CoreText

/// Operator artwork and typography from https://www.hshwministries.org/.
/// Keep these assets separate from Figtree and the presentation defaults.
enum HSHWBrand {
    static let folder: URL = {
        #if DEBUG
        if Bundle.main.url(forResource: "Brand", withExtension: nil) == nil {
            return URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/Brand")
        }
        #endif
        return Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Brand")
    }()

    static let mark = NSImage(contentsOf: folder.appendingPathComponent("hshw-mark-light.png"))

    static func registerFonts() {
        for family in ["Manrope", "Fraunces"] {
            let url = folder.appendingPathComponent(family + ".ttf")
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}

struct HSHWLogo: View {
    let showName: Bool

    var body: some View {
        HStack(spacing: 8) {
            if let mark = HSHWBrand.mark {
                Image(nsImage: mark).resizable().scaledToFit().frame(width: 28, height: 30)
            }
            if showName {
                VStack(alignment: .leading, spacing: 0) {
                    Text("He Sent His Word").font(Signal.display(14)).tracking(-0.25).foregroundStyle(Signal.ink)
                    Text("MINISTRIES").font(Signal.sans(9, .bold)).tracking(1.5).foregroundStyle(Signal.inkMuted)
                }
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("He Sent His Word Ministries")
    }
}
