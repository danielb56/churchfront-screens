import SwiftUI

/// What we use: every feature with its switch, and the way to the settings of the ones that are on.
struct WhatWeUsePage: View {
    var open: (SetupPlace) -> Void
    var use = WhatWeUse.shared
    @State private var more = false

    var body: some View {
        GeometryReader { geo in
            let on = use.on, off = Feature.allCases.filter { !use.isOn($0) }
            // Three columns, or two in a narrow window: On has the first, or the first two when most are on.
            let width = geo.size.width - 72, three = width > 860, wide = three && on.count > 9
            let column = three ? min(480, (width - 88) / 3) : (width - 48) / 2
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    SetupTitle(title: SetupPlace.use.title, line: "Turn something off and it goes from every window, menu and key. Nothing is deleted, so it comes straight back.")
                    HStack(alignment: .top, spacing: 48) {
                        VStack(alignment: .leading, spacing: 10) {
                            heading("On", on.count)
                            rows(on, columns: wide ? 2 : 1)
                            HStack(spacing: 12) {
                                SetupButton(title: "Just what we use", on: use.isJustWhatWeUse) { use.justWhatWeUse() }
                                    .help("Verses, notes, following the speaker, Claude and macros")
                                SetupButton(title: "Everything", on: use.isEverything) { use.everything() }
                            }
                            .padding(.top, 10)
                        }
                        // Its Settings links need a little more room than the rows that are off.
                        .frame(width: wide ? column * 2 + 40 : max(column, 330), alignment: .leading)
                        if !off.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                heading("Off", off.count)
                                rows(off, columns: three && !wide ? 2 : 1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    Hairline()
                    VStack(alignment: .leading, spacing: 12) {
                        MoreRow(open: $more)
                        if more {
                            VStack(alignment: .leading, spacing: 10) { ShowExtrasToggle(); EditingToolsToggle() }
                                .toggleStyle(.checkbox).font(Signal.sans(14)).padding(.leading, 22)
                        }
                    }
                }
                .padding(.vertical, 28).padding(.horizontal, 36)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func heading(_ word: String, _ n: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(word).font(Signal.sans(18, .semibold))
            Text("\(n)").font(Signal.sans(14)).foregroundStyle(Signal.inkMuted)
        }
    }

    /// Down one column and then the next.
    private func rows(_ list: [Feature], columns: Int) -> some View {
        let each = (list.count + columns - 1) / columns
        return HStack(alignment: .top, spacing: 40) {
            ForEach(0..<columns, id: \.self) { c in
                VStack(spacing: 0) { ForEach(list.dropFirst(c * each).prefix(each)) { row($0) } }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
    }

    private func row(_ f: Feature) -> some View {
        let on = use.isOn(f), wanted = use.isChosen(f)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(f.title).font(Signal.sans(16, .semibold))
                // Turned off but still here: why, and when it will go.
                if on, !wanted, let why = use.working(f) { Text(why).font(Signal.sans(13.5)).foregroundStyle(Signal.warning) }
                else { Text(f.line).font(Signal.sans(13.5)).foregroundStyle(Signal.inkMuted) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if on, let go = Self.settings(f, open: open) {
                Button("Settings", action: go).buttonStyle(.plain).font(Signal.sans(13, .semibold)).foregroundStyle(Signal.accent)
                    .accessibilityLabel("Settings for \(f.title)")
            }
            // Pressed again while it waits for something to stop, it stays after all.
            Toggle(f.title, isOn: Binding(get: { on }, set: { _ in use.set(f, !wanted) })).toggleStyle(FeatureSwitch())
        }
        .padding(.vertical, 8).frame(minHeight: 62)
        .overlay(alignment: .bottom) { Hairline() }
    }

    /// Where a feature's own settings are. Nil for one that has none beside its switch.
    static func settings(_ f: Feature, open: @escaping (SetupPlace) -> Void) -> (() -> Void)? {
        if let p = place(f) { return { open(p) } }
        switch f {
        case .looks: return { DesignWindow.open(.look(nil)) }
        case .stage: return { DesignWindow.open(.stage(nil)) }
        default: return nil
        }
    }

    static func place(_ f: Feature) -> SetupPlace? {
        switch f {
        case .claude: .claude
        case .messages: .messages
        case .control: .midi
        case .streaming: .streaming
        case .services: .services
        case .macros: .macros
        case .timers: .timers
        case .tracks: .tracks
        case .walls: .everyScreen
        case .verses, .notes: .screens
        case .follow, .timed, .stage, .chords, .looks, .music: nil
        }
    }
}

/// A switch big enough to press without aiming, and blue when on whichever window is in front.
struct FeatureSwitch: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View {
        Button { c.isOn.toggle() } label: {
            ZStack(alignment: c.isOn ? .trailing : .leading) {
                Capsule().fill(c.isOn ? Signal.action : Signal.surfaceSunken).overlay(Capsule().stroke(c.isOn ? Signal.accent : Signal.lineStrong))
                Circle().fill(c.isOn ? Signal.ink : Signal.inkMuted).frame(width: 18, height: 18).padding(4)
            }
            .frame(width: 46, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.14), value: c.isOn)
        .accessibilityRepresentation { Toggle(isOn: c.$isOn) { c.label } }
    }
}
