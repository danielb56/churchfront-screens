import SwiftUI

/// A song's credit on the 1920 by 1080 canvas: small lines in a corner or along an edge, in the slide's font.
/// A long owner line wraps to two lines and then shrinks, so it never runs off the screen.
struct CreditView: View {
    var credit: CreditLine

    private var hAlign: HorizontalAlignment {
        switch credit.position {
        case .bottomLeft, .topLeft: .leading
        case .bottomCenter, .topCenter: .center
        case .bottomRight, .topRight: .trailing
        }
    }
    private var textAlign: TextAlignment {
        switch hAlign { case .leading: .leading; case .trailing: .trailing; default: .center }
    }
    private var alignment: Alignment {
        Alignment(horizontal: hAlign, vertical: credit.position.isBottom ? .bottom : .top)
    }
    /// Light letters get a soft dark shadow so they read over a picture; dark letters (a light theme) don't need one.
    private var light: Bool { 0.299 * credit.color.r + 0.587 * credit.color.g + 0.114 * credit.color.b > 0.5 }

    var body: some View {
        VStack(alignment: hAlign, spacing: credit.size * 0.18) {
            ForEach(Array(credit.lines.enumerated()), id: \.offset) { _, line in
                Text(line).lineLimit(2).minimumScaleFactor(0.6)
            }
        }
        .font(.custom(credit.font, size: credit.size).weight(.medium))
        .multilineTextAlignment(textAlign)
        .foregroundStyle(credit.color.color.opacity(0.92))
        .shadow(color: light ? .black.opacity(0.7) : .clear, radius: 3, x: 0, y: 1)
        .padding(.horizontal, 64).padding(.vertical, 26)
        .frame(width: canvasSize.width, height: canvasSize.height, alignment: alignment)
        .allowsHitTesting(false)
    }
}
