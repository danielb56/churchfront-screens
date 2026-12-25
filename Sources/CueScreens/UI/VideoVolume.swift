import SwiftUI

/// How loud one video is: a slider and its number, with a speaker to press where there is one to silence.
struct VideoVolume: View {
    /// 0 to 1, as it is now.
    var level: Double
    var width: CGFloat = 84
    /// The speaker: silent, or back to where it was. Nil leaves the speaker out.
    var speaker: (() -> Void)?
    /// Each step of a drag. Nil where only the end of it counts.
    var moving: ((Double) -> Void)?
    /// Let go, or moved without a drag (the keyboard, VoiceOver).
    var moved: (Double) -> Void
    /// Where the hand is while it drags, so the slider follows it and not what it changes.
    @State private var held: Double?
    @State private var dragging = false
    /// The last place told, until the volume changes. The slider says twice where it was let go, which is one move.
    @State private var told: Double?

    private var shown: Double { held ?? level }

    var body: some View {
        HStack(spacing: 6) {
            if let speaker {
                Button(action: speaker) {
                    Image(systemName: Self.icon(shown)).font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Self.silent(shown) ? Signal.warning : Signal.inkMuted)
                        .frame(width: 20, height: 18).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Self.silent(shown) ? "Turn its sound on" : "Turn its sound off")
                .accessibilityLabel(Self.silent(shown) ? "Turn the video’s sound on" : "Turn the video’s sound off")
            }
            Slider(value: Binding(get: { shown }, set: { v in
                guard dragging else { tell(v); return }
                held = v
                moving?(v)
            }), in: 0...1) { on in
                dragging = on
                guard !on, let v = held else { return }
                tell(v)
                held = nil
            }
            .controlSize(speaker == nil ? .small : .mini).frame(width: width)
            .focusable(false)           // the arrow keys and Space stay with the slides
            .accessibilityLabel("Video volume").accessibilityValue(Self.words(shown))
            .help("How loud this video is")
            Text(Self.words(shown)).font(Signal.sans(speaker == nil ? 13 : 11)).monospacedDigit()
                .foregroundStyle(Self.silent(shown) ? Signal.warning : Signal.inkMuted)
                .frame(width: speaker == nil ? 44 : 34, alignment: .trailing)
        }
        .fixedSize()
        .onChange(of: level) { _, _ in told = nil }
    }

    private func tell(_ v: Double) {
        guard v != told else { return }
        told = v
        moved(v)
    }

    static func silent(_ v: Double) -> Bool { v < 0.005 }
    static func words(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
    static func icon(_ v: Double) -> String {
        silent(v) ? "speaker.slash.fill" : v < 0.34 ? "speaker.wave.1.fill" : v < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }
}
