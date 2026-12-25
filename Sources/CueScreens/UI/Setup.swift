import SwiftUI

// The Settings window: six pages down the left, one on the right. Each leads with what a volunteer needs, with the deeper
// settings folded under More. A settings page too big to fold opens inside the page it belongs to, with the way back at
// the top. This is the one place the app is set up.

/// Everywhere in Settings: the six pages, then the full settings that open inside one of them.
enum SetupPlace: String, CaseIterable, Identifiable {
    case screens, words, sound, library, claude, use
    case everyScreen = "every screen", outputs, inputs
    case mixer
    case macros, timers, messages, midi, network, tracks, streaming, services

    var id: String { rawValue }
    static let pages: [SetupPlace] = [.screens, .words, .sound, .library, .claude, .use]

    var title: String {
        switch self {
        case .screens: "Screens"
        case .words: "Words and backgrounds"
        case .sound: "Sound"
        case .library: "Library and backups"
        case .claude: "Claude"
        case .use: "What we use"
        case .everyScreen: "Video walls and capture cards"
        case .outputs: "Where each screen goes"
        case .inputs: "Cameras and pictures coming in"
        case .mixer: "Mixer and sound coming in"
        case .macros: "Macros"
        case .timers: "Timers"
        case .messages: "Messages and overlays"
        case .midi: "MIDI"
        case .network: "Other controllers"
        case .tracks: "Backing tracks"
        case .streaming: "Streaming from this Mac"
        case .services: "Planning Center, PraiseCharts, Cues"
        }
    }

    var icon: String {
        switch self {
        case .screens: "display"
        case .words: "textformat"
        case .sound: "speaker.wave.2"
        case .library: "externaldrive"
        case .claude: "sparkle"
        case .use: "switch.2"
        default: ""
        }
    }

    /// Which of the six it is in.
    var home: SetupPlace {
        switch self {
        case .everyScreen, .outputs, .inputs: .screens
        case .mixer: .sound
        case .macros, .timers, .messages, .midi, .network, .tracks, .streaming, .services: .use
        default: self
        }
    }

    /// The full settings a page lists under More, each with what it is for. What we use has its own way in: a feature's row.
    var inside: [(SetupPlace, String)] {
        switch self {
        case .screens: [(.inputs, "Cameras, capture cards and pictures from other computers"),
                        (.everyScreen, "One picture across several screens, and Blackmagic outputs")]
        case .sound: [(.mixer, "Levels for music and video, and everything this Mac listens to")]
        default: []
        }
    }

    /// The feature on What we use it goes with.
    var feature: Feature? {
        switch self {
        case .claude: .claude
        case .macros: .macros
        case .timers: .timers
        case .messages: .messages
        case .midi, .network: .control
        case .tracks: .tracks
        case .streaming: .streaming
        case .services: .services
        case .everyScreen, .outputs: .walls
        default: nil
        }
    }

    /// Full settings that sit side by side.
    var beside: [SetupPlace] {
        switch self {
        case .everyScreen, .outputs: [.everyScreen, .outputs]
        case .midi, .network: [.midi, .network]
        default: []
        }
    }

    /// Here, or What we use when this belongs to a feature that is off: that is where it is turned on. The screens are
    /// all on the Screens page, so what only video walls need goes back to that.
    @MainActor var fitting: SetupPlace { feature.map(WhatWeUse.on) ?? true ? self : home == .screens ? .screens : .use }

    /// Every page there was before there were six, and where it is now.
    static let moved: [(String, SetupPlace)] = [
        ("video", .screens), ("audio", .sound), ("automation", .midi), ("connections", .claude), ("general", .words), ("looks", .words), ("items", .timers),
        ("video out", .screens), ("video in", .inputs), ("sync and timecode", .tracks), ("sync", .tracks),
    ]

    /// The place a name is for: its own, or one from before.
    static func saved(_ name: String) -> SetupPlace? {
        let n = name.lowercased()
        return SetupPlace(rawValue: n) ?? moved.first { $0.0 == n }?.1
    }

    /// The same for a link, where two of the older pages held more than one thing: the part that is in use.
    @MainActor static func named(_ name: String) -> SetupPlace? {
        switch name.lowercased() {
        case "items": return UIState.shared.itemsTab == 0 ? .timers : .messages
        case "automation": return WhatWeUse.on(.control) || !WhatWeUse.on(.tracks) ? .midi : .tracks
        default: return saved(name)
        }
    }

    /// The same from the start of a name, for a typed command.
    @MainActor static func starting(_ name: String) -> SetupPlace? {
        let n = name.lowercased()
        return named(n) ?? allCases.first { $0.title.lowercased().hasPrefix(n) } ?? moved.first { $0.0.hasPrefix(n) }?.1
    }
}

extension UIState {
    /// Opens Settings, on a page when one is asked for. Everything that leads to a setting comes through here.
    func showSettings(_ place: SetupPlace? = nil) {
        if let place { setupPlace = place.fitting }
        AppTools.settingsOpener?()
    }
}

struct SetupView: View {
    @Binding var place: SetupPlace

    var body: some View {
        let shown = place.fitting
        HStack(spacing: 0) {
            nav(shown).frame(width: 270)
            Rectangle().fill(Signal.line).frame(width: 1)
            page(shown)
                // The page takes what's left beside the list and never pushes it off the window.
                .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
        }
        .foregroundStyle(Signal.ink)
        .background(Signal.bg)
    }

    private func nav(_ shown: SetupPlace) -> some View {
        VStack(spacing: 4) {
            // Claude's page goes with Claude, as every other setting goes with what it is for.
            ForEach(SetupPlace.pages.filter { $0.fitting == $0 }) { p in
                let on = shown.home == p
                Button { place = p } label: {
                    HStack(spacing: 13) {
                        Image(systemName: p.icon).font(.system(size: 15)).frame(width: 19)
                        Text(p.title).font(Signal.sans(15, .semibold)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(on ? Signal.ink : Signal.inkMuted)
                    .padding(.horizontal, 14).frame(height: 46)
                    .background(on ? Signal.accentSoft : .clear)
                    .overlay(alignment: .leading) { if on { Rectangle().fill(Signal.accent).frame(width: 3) } }
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.top, 18)
        .frame(maxHeight: .infinity)
        .background(Signal.surface)
    }

    @ViewBuilder private func page(_ p: SetupPlace) -> some View {
        switch p {
        case .screens: ScreensPage(open: { place = $0 })
        case .words: WordsPage()
        case .sound: SoundPage(open: { place = $0 })
        case .library: SetupFormPage(title: p.title, line: "Your slides are copied every day. Bring back an earlier copy here.") { LibrarySettings() }
        case .claude: SetupFormPage(title: p.title, line: "Ask Claude to set up a service, and it works in this app.") { ConnectionsSettings() }
        case .use: WhatWeUsePage(open: { place = $0 })
        default: SetupInside(place: $place, shown: p)
        }
    }
}

/// Full settings, opened from one of the six pages.
private struct SetupInside: View {
    @Binding var place: SetupPlace
    var shown: SetupPlace

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                Button { place = shown.home } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold))
                        Text(shown.home.title).font(Signal.sans(13, .semibold))
                    }
                    .foregroundStyle(Signal.accent).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Back to \(shown.home.title)")
                Hairline(vertical: true).frame(height: 18)
                if shown.beside.isEmpty {
                    Text(shown.title).font(Signal.sans(14, .semibold))
                } else {
                    Segments(items: shown.beside.map { ($0, $0.title) }, selection: Binding(get: { shown }, set: { place = $0 }), spacing: 18).fixedSize()
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20).frame(height: 48)
            .background(Signal.surfaceHeader)
            Hairline()
            Group {
                switch shown {
                case .everyScreen: WallsPage()
                case .outputs: VideoOutPage()
                case .inputs: VideoInPage()
                case .mixer: AudioPage()
                case .macros: MacrosSettings()
                case .timers: TimersPlace()
                case .messages: ItemsSettings(tabs: [1, 2])
                case .midi: MIDIPage()
                case .network: NetworkPage()
                case .tracks: SyncPage(open: { place = $0 })
                case .streaming: StreamingPlace()
                case .services: ServicesPlace()
                default: EmptyView()
                }
            }
            .environment(\.embeddedPage, true)
            .scrollContentBackground(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

// MARK: - What the pages are made of

struct SetupTitle: View {
    var title: String
    var line: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Signal.display(32))
            Text(line).font(Signal.sans(16)).foregroundStyle(Signal.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A page whose settings are a form: the title above it, and the form scrolls.
struct SetupFormPage<Content: View>: View {
    var title: String
    var line: String
    @ViewBuilder var content: Content
    var body: some View {
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 6) {
                SetupTitle(title: title, line: line).padding(.horizontal, 36).padding(.top, 28)
                // A form keeps 20 points clear at its sides, which lines its boxes up with the title. It stops at a
                // width that is easy to read across, with the scroll bar at the edge of the window.
                content.scrollContentBackground(.hidden)
                    .contentMargins(.trailing, max(0, geo.size.width - 756), for: .scrollContent)
                    .padding(.leading, 16)
            }
        }
    }
}

/// The word that folds deeper settings away.
struct MoreRow: View {
    var title = "More"
    @Binding var open: Bool
    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 10) {
                Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 11, weight: .bold)).frame(width: 12)
                Text(title).font(Signal.sans(15, .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Signal.inkMuted).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(open ? "Hide \(title)" : title)
    }
}

/// A plain outlined button, as wide as its words unless it is told to fill.
struct SetupButton: View {
    var title: String
    var icon: String? = nil
    var on = false
    var fill = false
    var action: () -> Void
    var body: some View {
        Button(action: action) { SetupButtonFace(title: title, icon: icon, on: on, fill: fill) }.buttonStyle(.plain)
    }
}

struct SetupButtonFace: View {
    var title: String
    var icon: String? = nil
    var on = false
    var fill = false
    var body: some View {
        HStack(spacing: 8) {
            if let icon { Image(systemName: icon).font(.system(size: 13)).accessibilityHidden(true) }
            Text(title).font(Signal.sans(14, .semibold)).lineLimit(1)
        }
        .foregroundStyle(Signal.ink)
        .padding(.horizontal, 15).frame(maxWidth: fill ? .infinity : nil).frame(height: 42)
        .background(RoundedRectangle(cornerRadius: 6).fill(on ? Signal.accentSoft : .clear))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(on ? Signal.accent : Signal.lineStrong, lineWidth: on ? 2 : 1))
        .contentShape(Rectangle())
    }
}

/// The rows that open a page's full settings.
struct SetupLinks: View {
    var home: SetupPlace
    var open: (SetupPlace) -> Void
    var body: some View {
        ForEach(home.inside.filter { $0.0.fitting == $0.0 }, id: \.0) { place, line in
            Button { open(place) } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(place.title).font(Signal.sans(15, .semibold)).foregroundStyle(Signal.ink)
                        Text(line).font(Signal.sans(13)).foregroundStyle(Signal.inkMuted)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Signal.inkSubtle)
                }
                .frame(minHeight: 56).contentShape(Rectangle())
                .overlay(alignment: .bottom) { Hairline() }
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Words and backgrounds

struct WordsPage: View {
    var store = Store.shared
    @State private var more = false
    @State private var screenFades = false
    @AppStorage(LyricParser.importLinesPerSlideKey) private var importLinesPerSlide = 0

    var body: some View {
        SetupFormPage(title: SetupPlace.words.title, line: "How your words look, and what sits behind them.") {
            Form {
                Section("How the words look") {
                    LabeledContent("Typeface, size, colour and place") {
                        Button("Open \(DesignWindow.name)") { DesignWindow.open() }
                    }
                    Text("Each kind of slide has a theme: songs, readings, messages and the rest. Change the theme and every slide that uses it follows.")
                        .font(Signal.sans(12)).foregroundStyle(.secondary)
                }
                Section("Backgrounds") {
                    LabeledContent("Pictures and videos to go behind the words") {
                        Button("Open Media") {
                            let ui = UIState.shared
                            ui.mode = .program
                            guard ui.mode == .program else { return }
                            if ui.simpleEditing { ui.simpleMediaOpen = true } else { ui.bottom = .media; ui.browserOff = false }
                            DesignWindow.shared.opener?(id: "main")
                        }
                    }
                    LabeledContent("Logo, shown by To logo and the F6 key") {
                        HStack {
                            Text(store.show.logo?.name ?? "None").foregroundStyle(.secondary).lineLimit(1)
                            Button("Choose") { if let p = pickFile(), let m = MediaRef.from(url: URL(fileURLWithPath: p)) { store.editShow { $0.logo = m } } }
                            if store.show.logo != nil { Button("Remove") { store.editShow { $0.logo = nil } } }
                        }
                    }
                }
                Section("Going from one slide to the next") {
                    ShowTransitions()
                    LabeledContent("One screen with fades of its own") {
                        Button("Choose") { screenFades = true }
                            .popover(isPresented: $screenFades, arrowEdge: .top) { ScreenTransitionsTable().padding(14) }
                    }
                }
                Section("Bible translations") { TranslationsSettings() }
                Section {
                    MoreRow(open: $more)
                }
                if more {
                    Section("Songs you bring in") {
                        Picker("Lines on each slide", selection: Binding(
                            get: { (0...6).contains(importLinesPerSlide) ? importLinesPerSlide : 0 },
                            set: { importLinesPerSlide = $0 }
                        )) {
                            Text("As written").tag(0)
                            ForEach(1...6, id: \.self) { Text("\($0)").tag($0) }
                        }
                        Text("For songs you import, and the first choice when you paste words in. Kept on this Mac.")
                            .font(Signal.sans(12)).foregroundStyle(.secondary)
                    }
                    SongCreditsSettings()
                }
            }
            .formStyle(.grouped)
        }
    }
}

// MARK: - Sound

struct SoundPage: View {
    var open: (SetupPlace) -> Void
    @State private var more = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                SetupTitle(title: SetupPlace.sound.title, line: "Where music, videos and slide sounds play.")
                VStack(alignment: .leading, spacing: 16) {
                    AudioSettings(piece: .output)
                    SetupButton(title: "Play a test sound", icon: "speaker.wave.2") { SoundTest.play() }
                }
                .padding(20)
                .background(RoundedRectangle(cornerRadius: 8).fill(Signal.surface))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Signal.line))
                // What comes in, for the features that listen.
                IfUsed(.tracks) { AudioSettings(piece: .guide); AudioSettings(piece: .vocal) }
                IfUsed(.streaming) { AudioSettings(piece: .record) }
                MoreRow(open: $more)
                if more { SetupLinks(home: .sound, open: open) }
            }
            .padding(.vertical, 28).padding(.horizontal, 36)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Inside What we use

/// Timers, with the service times some of them count down to.
private struct TimersPlace: View {
    @State private var times = false
    var body: some View {
        VStack(spacing: 0) {
            ItemsSettings(tabs: [0])
            Hairline()
            VStack(alignment: .leading, spacing: 12) {
                MoreRow(title: "Service times", open: $times)
                if times { ServiceTimesEditor().font(Signal.sans(13)) }
            }
            .padding(20).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The stream this Mac makes itself: the switch for it, then where it goes.
private struct StreamingPlace: View {
    var b = Broadcast.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                RowSwitch(isOn: Binding(get: { b.enabled }, set: { b.enabled = $0 }))
                    .disabled(b.streaming)
                VStack(alignment: .leading, spacing: 2) {
                    Text("This Mac sends the live stream").font(Signal.sans(15, .semibold))
                    Text(b.streaming ? "Stop the stream before you turn this off." : b.enabled ? "Stream is in the switch at the top, beside Show and Edit."
                         : "Leave this off when OBS makes the stream. The record and stream tools work either way.")
                        .font(Signal.sans(13)).foregroundStyle(Signal.inkMuted)
                }
                Spacer(minLength: 0)
            }
            .padding(20)
            Hairline()
            if b.enabled { BroadcastSetupPage() }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

private struct ServicesPlace: View {
    @Bindable private var ui = UIState.shared
    var body: some View {
        Form {
            PlanningCenterSettings()
            PraiseChartsSettings()
            Section("Churchfront Cues") {
                Toggle("Show the cue lists under the service", isOn: $ui.cueStackPanel)
                Text("They follow the show that is open in Churchfront Cues.").font(Signal.sans(12)).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped).frame(maxWidth: 740)
    }
}
