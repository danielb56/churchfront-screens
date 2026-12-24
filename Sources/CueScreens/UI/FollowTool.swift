import SwiftUI

/// The Follow tab: how OBS frames the speaker beside live notes. It sets the follower that runs beside OBS and says
/// how that is going; there is no camera here.
struct FollowTool: View {
    var follow = SpeakerFollow.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Badge(text: status.word, tone: status.tone, dot: true)
                Spacer()
                if follow.enlarged > 0 {
                    Text(String(format: "Camera %.1f×", follow.enlarged)).font(Signal.mono(11)).foregroundStyle(Signal.inkMuted)
                        .help("How much the camera's picture is enlarged")
                }
            }
            if let help = status.help { note(help, Signal.inkSubtle) }

            VStack(alignment: .leading, spacing: 6) {
                LabelText("Shot", size: 11).foregroundStyle(Signal.inkMuted)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(SpeakerFollow.Shot.allCases, id: \.self) { s in
                        PillButton(title: s.title, active: follow.shot == s, fill: true) { follow.set(shot: s) }
                            .help(s.about)
                            .accessibilityAddTraits(follow.shot == s ? .isSelected : [])
                    }
                }
            }
            slider("Zoom", value: String(format: "%.1f×", follow.zoom), ends: ("Wider", "Closer"), get: { log($0.zoom) }, set: { $0.set(zoom: exp($1)) },
                   in: log(follow.shot.range.lowerBound)...log(follow.shot.range.upperBound), help: "On top of the shot. 1.0× is the shot as it comes.")
            if follow.enlarged > SpeakerFollow.soft {
                note("This close, the picture looks soft. Zooming the camera's own lens in, or moving it closer, keeps it sharp.", Signal.warning)
            }
            slider("Speed", value: speedWord, ends: ("Smooth", "Quick"), get: { $0.speed }, set: { $0.set(speed: $1) }, in: 0...1, help: "How quickly the picture catches up with the speaker")
            HStack {
                Spacer()
                PillButton(title: "Back to standard", quiet: true) { follow.reset() }.disabled(follow.isStandard)
            }
        }
        .font(Signal.bodySm)
        .task { await follow.check() }
    }

    private var speedWord: String {
        switch follow.speed { case ..<0.2: "Slow"; case ..<0.42: "Smooth"; case ..<0.58: "Standard"; case ..<0.8: "Quick"; default: "Fast" }
    }

    private func note(_ s: String, _ color: Color) -> some View {
        Text(s).font(Signal.sans(11)).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }

    private func slider(_ title: String, value: String, ends: (String, String), get: @escaping (SpeakerFollow) -> Double, set: @escaping (SpeakerFollow, Double) -> Void,
                        in range: ClosedRange<Double>, help: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                LabelText(title, size: 11).foregroundStyle(Signal.inkMuted)
                Spacer()
                Text(value).font(Signal.mono(11)).foregroundStyle(Signal.ink)
            }
            Slider(value: Binding(get: { get(follow) }, set: { set(follow, $0) }), in: range).controlSize(.small)
                .accessibilityLabel(title).accessibilityValue(value)
            HStack { Text(ends.0); Spacer(); Text(ends.1) }.font(Signal.sans(10)).foregroundStyle(Signal.inkSubtle)
        }
        .help(help)
    }

    private var status: (word: String, tone: Badge.Tone, help: String?) {
        switch follow.state {
        case .missing: ("Not running", .warning, "The follow script isn't answering. In OBS, open Tools, Scripts, and reload follow-speaker. What you set here is kept for when it is.")
        case .off: ("Switched off", .neutral, "Tick its box in OBS under Tools, Scripts to use it.")
        case .nocamera: ("No camera", .warning, "The camera in OBS has no picture yet.")
        case .ready: ("Ready", .success, "It frames the speaker when a notes slide goes live.")
        case .looking: ("Looking", .warning, "Nobody is in view of the camera.")
        case .following: ("Following", .success, nil)
        }
    }
}
