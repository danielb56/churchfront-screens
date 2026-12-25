import SwiftUI

/// The Follow tab: how OBS frames the speaker beside live notes. It sets the follower that runs beside OBS and says
/// how that is going. The camera is not shown here, but for a still of it while someone is being chosen.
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
            FollowSwitch(fill: true)

            VStack(alignment: .leading, spacing: 6) {
                LabelText("Who", size: 11).foregroundStyle(Signal.inkMuted)
                HStack(spacing: 6) {
                    PillButton(title: "Automatic", active: !follow.chosen && !follow.choosing, fill: true) { follow.chooseAutomatically() }
                        .help("Finds the speaker by itself, and stays with them when someone else comes in")
                    PillButton(title: follow.choosing ? "Cancel" : follow.chosen ? "Chosen by you" : "Choose...", active: follow.chosen && !follow.choosing, fill: true) { follow.set(choosing: !follow.choosing) }
                        .help(follow.choosing ? "Changes nothing" : "Shows who the camera sees, to click the one to follow")
                }
                if follow.choosing { FollowChooser() }
            }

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
        .onDisappear { follow.set(choosing: false) }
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
        case .missing: ("Not running", .warning, "The follow script isn't answering. In OBS, open Tools, Scripts, and reload follow-speaker. If that doesn't help, check that the WebSocket server is on (Tools, WebSocket Server Settings) and that the Strongs scene and the camera haven't been renamed. What you set here is kept.")
        case .off: ("Switched off", .neutral, "Tick its box in OBS under Tools, Scripts to use it.")
        case .nocamera: ("No camera", .warning, "The camera in OBS has no picture yet.")
        case .stopped: ("Stopped", .warning, "The camera shows its plain picture, not zoomed. The notes still come up.")
        case .ready: ("Ready", .success, "It frames the speaker when a notes slide goes live.")
        case .looking: ("Looking", .warning, "Nobody is in view of the camera.")
        case .following: ("Following", .success, nil)
        }
    }
}

/// Stops following, back to the camera's plain picture, and starts it again.
struct FollowSwitch: View {
    var fill = false
    var follow = SpeakerFollow.shared
    static let key = KeyboardShortcut("f", modifiers: [.command, .option])
    static func title(_ engaged: Bool) -> String { engaged ? "Stop following" : "Follow again" }

    var body: some View {
        PillButton(title: Self.title(follow.engaged), active: !follow.engaged, fill: fill) { follow.set(engaged: !follow.engaged) }
            .help(follow.engaged ? "Puts the camera back to its plain picture, not zoomed. The notes stay up. (Option-Command-F)"
                                 : "Finds the speaker and follows them again. (Option-Command-F)")
    }
}

/// The same in the Live menu, where its key is, for a library with a speaker to follow.
struct FollowMenuItem: View {
    var body: some View {
        if UIState.Tool.visible.contains(.follow) {
            Button(SpeakerFollow.shared.engaged ? "Stop Following the Speaker" : "Follow the Speaker Again") { SpeakerFollow.shared.set(engaged: !SpeakerFollow.shared.engaged) }
                .keyboardShortcut(FollowSwitch.key)
            Divider()
        }
    }
}

/// The camera's latest still with a box around everyone in it. A click picks the one to follow.
struct FollowChooser: View {
    var follow = SpeakerFollow.shared
    @State private var over: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let still = follow.still {
                Image(nsImage: still).resizable().aspectRatio(contentMode: .fit)
                    .overlay { GeometryReader { g in boxes(g.size) } }
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Brand.line, lineWidth: 1))
                    .accessibilityElement(children: .contain).accessibilityLabel("The camera's picture")
            } else {
                Rectangle().fill(Signal.surfaceSunken).aspectRatio(16 / 9, contentMode: .fit)
                    .overlay { Text("Waiting for the camera...").font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle) }
            }
            Text(follow.still != nil && follow.people.isEmpty ? "Nobody is in view of the camera." : "Click the person to follow.")
                .font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
        }
    }

    private func boxes(_ size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())
                .onContinuousHover { p in if case .active(let at) = p { over = SpeakerFollow.nearest(share(at, size), of: follow.people) } else { over = nil } }
                .gesture(SpatialTapGesture().onEnded { t in
                    let p = share(t.location, size)
                    if SpeakerFollow.nearest(p, of: follow.people) != nil { follow.choose(at: p) }
                })
            ForEach(Array(follow.people.enumerated()), id: \.offset) { i, r in
                RoundedRectangle(cornerRadius: 3)
                    .stroke(i == follow.him ? Signal.accent : .white.opacity(i == over ? 1 : 0.7), lineWidth: i == over || i == follow.him ? 2.5 : 1.5)
                    .background(RoundedRectangle(cornerRadius: 3).fill(i == over ? Signal.accent.opacity(0.18) : .clear))
                    .frame(width: r.width * size.width, height: r.height * size.height)
                    .offset(x: r.minX * size.width, y: r.minY * size.height)
                    .allowsHitTesting(false)
                    .accessibilityElement().accessibilityAddTraits(.isButton)
                    .accessibilityLabel("Person \(i + 1) of \(follow.people.count)" + (i == follow.him ? ", followed now" : ""))
                    .accessibilityAction { follow.choose(at: CGPoint(x: r.midX, y: r.midY)) }
            }
        }
    }

    private func share(_ p: CGPoint, _ size: CGSize) -> CGPoint { CGPoint(x: p.x / max(1, size.width), y: p.y / max(1, size.height)) }
}
