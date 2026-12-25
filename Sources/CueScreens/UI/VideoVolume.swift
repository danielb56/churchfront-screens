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
    /// Let go, or moved by VoiceOver.
    var moved: (Double) -> Void
    /// Where the hand is while it drags, so the slider follows it and not what it changes.
    @State private var held: Double?
    /// How far from the middle of the knob it was taken hold of, so pressing it doesn't move it.
    @State private var grip: CGFloat = 0
    private var knob: CGFloat { speaker == nil ? 14 : 11 }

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
            slider
            Text(Self.words(shown)).font(Signal.sans(speaker == nil ? 13 : 11)).monospacedDigit()
                .foregroundStyle(Self.silent(shown) ? Signal.warning : Signal.inkMuted)
                .frame(width: speaker == nil ? 44 : 34, alignment: .trailing)
        }
        .fixedSize()
    }

    /// Drawn here, like the playhead above it. The system's slider reports the end of a drag differently from one macOS
    /// to the next, and this one never takes the keyboard from the slides.
    private var slider: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(speaker == nil ? Signal.line : Signal.surfaceRaised).frame(height: 4)
            Capsule().fill(speaker == nil ? Signal.accent : Signal.inkMuted).frame(width: knob / 2 + (width - knob) * shown, height: 4)
            Circle().fill(Signal.ink).frame(width: knob, height: knob)
                .shadow(color: .black.opacity(0.4), radius: 1.5).offset(x: (width - knob) * shown)
        }
        .frame(width: width, height: 20).contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { v in
                if held == nil {
                    // Taken by the knob it moves from where it is. Anywhere else along the bar it goes there.
                    let off = v.startLocation.x - (knob / 2 + (width - knob) * level)
                    grip = abs(off) <= knob / 2 + 2 ? off : 0
                }
                let to = place(v.location.x)
                guard to != shown || held == nil else { return }
                held = to
                if abs(to - level) > 0.002 { moving?(to) }
            }
            .onEnded { v in
                let to = place(v.location.x)
                // Pressed and let go where it was: nothing to keep, and nothing for Undo.
                if abs(to - level) > 0.002 || moving != nil { moved(to) }
                held = nil
            })
        .help("How loud this video is")
        .accessibilityElement().accessibilityLabel("Video volume").accessibilityValue(Self.words(shown))
        .accessibilityAdjustableAction { d in moved(min(1, max(0, level + (d == .increment ? 0.05 : -0.05)))) }
    }

    /// The volume at a place along the bar.
    private func place(_ x: CGFloat) -> Double {
        min(1, max(0, Double((x - grip - knob / 2) / (width - knob))))
    }

    static func silent(_ v: Double) -> Bool { v < 0.005 }
    static func words(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
    static func icon(_ v: Double) -> String {
        silent(v) ? "speaker.slash.fill" : v < 0.34 ? "speaker.wave.1.fill" : v < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }
}
