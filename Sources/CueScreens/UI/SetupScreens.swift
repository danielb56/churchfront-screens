import SwiftUI

/// The words for the room are on a tablet, or set to a display that isn't there, and the one other display they could
/// move to. Worked out from what is passed in, so it can be checked without any display.
struct StrayWords: Equatable {
    var screen: UUID
    var says: String
    /// Only when there is exactly one display it could be. With two or more, or none, someone has to choose.
    var move: DisplayInfo?

    @MainActor static func find(_ screens: [ScreenConfig], displays: [DisplayInfo], mine: String?, connected: (String) -> Bool) -> StrayWords? {
        let room = screens.filter { $0.enabled && $0.role == .audience && $0.content == nil }
        var stray: StrayWords?
        for s in room {
            guard case .display(let stored) = s.output else {
                if s.output != .none { return nil }         // going out some other way, on purpose
                continue
            }
            let name = DisplayInfo.name(of: stored)
            // One that reaches a proper display is enough: the others say what is wrong on their own cards.
            if connected(stored), !ReadyCheck.isTablet(name) { return nil }
            stray = stray ?? StrayWords(screen: s.id, says: connected(stored) ? "The words are going to \(plain(name)), not the projector."
                                        : "The words are set to \(name), which isn't connected.")
        }
        guard var out = stray ?? room.first.map({ StrayWords(screen: $0.id, says: "The words aren't on a display yet.") }) else { return nil }
        // Not a tablet, not the display this window is on, and not one another screen has.
        let taken = Set(screens.filter { $0.enabled && $0.id != out.screen }.compactMap { s -> String? in
            if case .display(let stored) = s.output { return DisplayInfo.savedID(stored) } else { return nil }
        })
        // One whose saved id is gone is found by its name, so that name is taken too.
        let named = Set(screens.filter { $0.enabled && $0.id != out.screen }.compactMap { s -> String? in
            guard case .display(let stored) = s.output, connected(stored), !displays.contains(where: { $0.id == DisplayInfo.savedID(stored) }) else { return nil }
            return DisplayInfo.name(of: stored)
        })
        let could = displays.filter { !ReadyCheck.isTablet($0.name) && $0.id != mine && !taken.contains($0.id) && !named.contains($0.name) }
        out.move = could.count == 1 ? could[0] : nil
        return out
    }

    /// "the iPad" for any tablet named after its owner.
    static func plain(_ name: String) -> String {
        let n = name.lowercased()
        return n.contains("ipad") ? "the iPad" : n.contains("iphone") ? "the iPhone" : name
    }
}

/// Whether a screen is working, in a few words for its card.
struct ScreenState: Equatable {
    var ok: Bool
    var says: String

    @MainActor static func of(_ s: ScreenConfig, outputsOn: Bool, connected: (String) -> Bool, waiting: Bool = false, feed: (ScreenConfig) -> ReadyCheck.Feed) -> ScreenState {
        guard outputsOn else { return .init(ok: false, says: "Outputs are off") }
        switch s.output {
        case .display(let stored):
            let name = DisplayInfo.name(of: stored)
            if !connected(stored) { return .init(ok: false, says: "\(name) isn't connected") }
            if s.role == .audience, ReadyCheck.isTablet(name) { return .init(ok: false, says: "On \(StrayWords.plain(name))") }
            return waiting ? .init(ok: false, says: "Waiting, so it doesn't cover this window") : .init(ok: true, says: "\(name) is connected")
        case .window: return .init(ok: true, says: "In a window on this Mac")
        case .decklink, .decklinkFillKey, .decklinkGroup:
            return DeckLinkOutputs.shared.running[s.id] == nil ? .init(ok: false, says: "Not being sent") : .init(ok: true, says: "Going out through the card")
        case .ndi, .none:
            switch feed(s) {
            case .received: return .init(ok: true, says: s.content == nil ? "Being received" : "OBS is receiving it")
            case .waiting: return .init(ok: true, says: s.content == nil ? "Ready on the network" : "OBS is open")
            case .noOBS: return s.content == nil ? .init(ok: true, says: "Ready on the network") : .init(ok: false, says: "OBS isn't open")
            case .notSent, .elsewhere: return .init(ok: false, says: "Not being sent")
            }
        }
    }
}

/// Everything that leaves this Mac, on one page: a card for each screen in use, the ones that are turned off below them,
/// and the ones with nowhere to go folded away.
struct ScreensPage: View {
    var open: (SetupPlace) -> Void
    var store = Store.shared
    var live = Live.shared
    @State private var unused = false
    @State private var more = false
    @State private var settings: UUID?
    @State private var checking: UUID?
    /// OBS picking a feed up isn't announced, so the cards are looked at again every few seconds.
    @State private var looked = 0

    var body: some View {
        let _ = (looked, DisplayWatch.shared.changes)
        let used = store.show.screens.filter(Self.used), off = ScreenOff.waiting(store.show.screens)
        let rest = store.show.screens.filter { s in !Self.used(s) && !off.contains { $0.id == s.id } }
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    SetupTitle(title: SetupPlace.screens.title, line: "Everything that leaves this Mac, on one page.")
                    ScreenUndoStrip()
                    if let stray = StrayWords.find(store.show.screens, displays: Self.displays, mine: OutputWindows.operatorDisplay?.id, connected: ScreenUse.isConnected) {
                        strip(stray)
                    }
                    ForEach(Array(DisplayCheck.swappable.enumerated()), id: \.offset) { _, pair in swapped(pair.0, pair.1, pair.2, pair.3) }
                    let columns = min(3, max(1, Int((geo.size.width - 72 + 22) / (290 + 22))))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 22, alignment: .top), count: columns), spacing: 22) {
                        ForEach(used) { card($0) }
                    }
                    buttons(used)
                    Hairline()
                    if !off.isEmpty { TurnedOffList(screens: off) { settings = $0 }.padding(.leading, 16) }
                    if !rest.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            // Open when there is nothing else, so the screens never look deleted.
                            let shown = unused || (used.isEmpty && off.isEmpty)
                            MoreRow(title: "Not used (\(rest.count)): " + rest.map(\.name).joined(separator: ", "), open: Binding(get: { shown }, set: { unused = $0 }))
                            if shown { ForEach(rest) { unusedRow($0) } }
                        }
                        .padding(.leading, 16)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        MoreRow(open: $more)
                        if more { SetupLinks(home: .screens, open: open) }
                    }
                    .padding(.leading, 16)
                }
                .padding(.vertical, 28).padding(.horizontal, 36)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .sheet(item: Binding(get: { settings.map(IDBox.init) }, set: { settings = $0?.id })) { ScreenSettingsSheet(id: $0.id) }
        .sheet(item: Binding(get: { checking.map(IDBox.init) }, set: { checking = $0?.id })) { FeedCheckSheet(id: $0.id) }
        .task {
            while !Task.isCancelled { looked += 1; try? await Task.sleep(for: .seconds(4)) }
        }
    }

    // MARK: What is there

    /// In use: on, with somewhere to go.
    static func used(_ s: ScreenConfig) -> Bool { s.enabled && (s.output != .none || pretendsFeed(s)) }

    /// The displays to choose from. A practice copy can name some that aren't there.
    static var displays: [DisplayInfo] {
        var all = DisplayInfo.all()
        #if DEBUG
        if let named = ProcessInfo.processInfo.environment["CUESCREENS_PRETEND_DISPLAYS"], named != "1" {
            all += named.split(separator: ",").map { DisplayInfo(id: String($0), name: String($0), frame: .zero, pixels: CGSize(width: 1920, height: 1080), isMain: false, number: 0) }
        }
        #endif
        return all
    }

    /// A practice copy shows its feeds as they are with OBS open, without sending any.
    private static func pretendsFeed(_ s: ScreenConfig) -> Bool {
        #if DEBUG
        s.content != nil && ProcessInfo.processInfo.environment["CUESCREENS_PRETEND_FEEDS"] != nil
        #else
        false
        #endif
    }

    private func state(_ s: ScreenConfig) -> ScreenState {
        .of(s, outputsOn: live.showScreens, connected: ScreenUse.isConnected, waiting: waiting(s), feed: { Self.pretendsFeed($0) ? .received : ReadyCheck.feed($0) })
    }

    /// Held back because it would cover the display this window is on.
    private func waiting(_ s: ScreenConfig) -> Bool {
        guard case .display(let stored) = s.output, let id = OutputWindows.shared.spared else { return false }
        return DisplayInfo.find(stored)?.id == id
    }

    static func title(_ s: ScreenConfig) -> String {
        if s.content == .scriptureWave, s.name == ScriptureWave.screenName { return Feature.verses.title }
        if s.content == .notes, s.name == StreamNotes.screenName { return Feature.notes.title }
        return s.name
    }

    /// What it is, in one grey line.
    static func about(_ s: ScreenConfig) -> String {
        switch s.content {
        case .scriptureWave: return "The Scripture Wave bar"
        case .notes: return "The panel beside the camera"
        case nil: break
        }
        let size = "\(s.width) by \(s.height)"
        if s.role == .stage { return "Words for the band, \(size)" }
        switch s.output {
        case .ndi: return "For OBS, \(size)"
        default: return "Words and pictures, \(size)"
        }
    }

    // MARK: The strip

    private func strip(_ stray: StrayWords) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 18)).foregroundStyle(Signal.warning)
            Text(stray.says).font(Signal.sans(17, .bold)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            if let d = stray.move {
                Button { ScreensPage.send(stray.screen, to: d) } label: { stripFace("Move them to \(d.name)") }.buttonStyle(.plain)
            } else {
                Menu { choices(stray.screen) } label: { stripFace("Choose a display") }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 9).frame(minHeight: 60)
        .background(RoundedRectangle(cornerRadius: 8).fill(Signal.warningSoft))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Signal.warning))
    }

    private func stripFace(_ title: String) -> some View {
        Text(title).font(Signal.sans(14, .bold)).lineLimit(1).foregroundStyle(Signal.bg)
            .padding(.horizontal, 16).frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 5).fill(Signal.warning)).contentShape(Rectangle())
    }

    /// The displays a screen can go to, by the number Which display is which? shows on each.
    @ViewBuilder private func choices(_ id: UUID) -> some View {
        let mine = OutputWindows.operatorDisplay?.id
        ForEach(Self.displays) { d in
            Button("\(d.number > 0 ? "\(d.number). " : "")\(d.name)\(d.id == mine ? ", where this window is" : "")") { ScreensPage.send(id, to: d) }
        }
    }

    /// Two displays of the same model can come up the other way round after a restart, so their screens can change places.
    private func swapped(_ d1: DisplayInfo, _ s1: ScreenConfig, _ d2: DisplayInfo, _ s2: ScreenConfig) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "arrow.left.arrow.right").font(.system(size: 18)).foregroundStyle(Signal.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text("Two displays are the same model, \(d1.name)").font(Signal.sans(15, .bold)).fixedSize(horizontal: false, vertical: true)
                Text("The Mac can mix them up when it starts. If \(s1.name) and \(s2.name) are the wrong way round, swap them.")
                    .font(Signal.sans(13)).foregroundStyle(Signal.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            SetupButton(title: "Swap them") { DisplayCheck.swap(s1.id, s2.id) }
        }
        .padding(.horizontal, 22).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 8).fill(Signal.surface))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Signal.lineStrong))
    }

    // MARK: Adding and assigning

    /// The screens there are to add: only the kinds this church uses, and one of each feed OBS takes.
    enum NewScreen: String, CaseIterable, Identifiable {
        case room = "For the room", stage = "For the band", verses = "Verses on the stream, for OBS", notes = "Notes on the stream, for OBS"
        var id: String { rawValue }

        @MainActor static var offered: [NewScreen] {
            let has = Set(Store.shared.show.screens.compactMap(\.content))
            return allCases.filter {
                switch $0 {
                case .room: true
                case .stage: WhatWeUse.on(.stage)
                case .verses: WhatWeUse.on(.verses) && !has.contains(.scriptureWave)
                case .notes: WhatWeUse.on(.notes) && !has.contains(.notes)
                }
            }
        }

        /// Adds it, going nowhere until a display is chosen. The feeds for OBS start being sent at once. Gives the new
        /// screen, when there is something left to choose for it.
        @MainActor func add() -> UUID? {
            let store = Store.shared
            switch self {
            case .room, .stage:
                let names = Set(store.show.screens.map(\.name)), word = self == .stage ? "Stage" : "Screen"
                let n = (1...).first { !names.contains($0 == 1 ? word : "\(word) \($0)") } ?? 1
                var made = ScreenConfig(name: n == 1 ? word : "\(word) \(n)", role: self == .stage ? .stage : .audience)
                if self == .stage { made.stageLayoutID = store.show.stageLayouts.first?.id }
                store.editShow { $0.screens.append(made) }
                return made.id
            case .verses: ScriptureWave.setUp()
            case .notes: StreamNotes.setUp()
            }
            return nil
        }
    }

    @ViewBuilder private var addButton: some View {
        let kinds = NewScreen.offered
        if kinds == [.room] {
            SetupButton(title: "Add a screen", icon: "plus") { settings = NewScreen.room.add() }
        } else {
            Menu {
                ForEach(kinds) { k in Button(k.rawValue) { settings = k.add() } }
            } label: { SetupButtonFace(title: "Add a screen", icon: "plus") }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        }
    }

    /// Puts a screen on a display.
    static func send(_ screenID: UUID, to d: DisplayInfo) {
        if d.id == OutputWindows.operatorDisplay?.id {
            let a = NSAlert()
            a.messageText = "Use the screen you're working on?"
            a.informativeText = "\(d.name) is where Churchfront Screens is open. The output will cover it. Press Command 1 at any time to hide every output."
            a.addButton(withTitle: "Use this display")
            a.addButton(withTitle: "Cancel")
            guard a.runModal() == .alertFirstButtonReturn else { return }
            OutputWindows.shared.coverOperator = true
        }
        // One screen per display: whatever was there moves off.
        Store.shared.editShow { s in
            for i in s.screens.indices {
                if case .display(let stored) = s.screens[i].output, DisplayInfo.find(stored)?.id == d.id, s.screens[i].id != screenID {
                    s.screens[i].output = .none
                }
            }
            if let i = s.screens.firstIndex(where: { $0.id == screenID }) {
                s.screens[i].output = d.target
                s.screens[i].width = Int(d.pixels.width)
                s.screens[i].height = Int(d.pixels.height)
                s.screens[i].enabled = true
            }
        }
        if !Live.shared.showScreens { Live.shared.showScreens = true }
        OutputWindows.shared.sync()
    }

    // MARK: Cards

    private func card(_ s: ScreenConfig) -> some View {
        let state = state(s)
        return VStack(alignment: .leading, spacing: 0) {
            ZStack {
                Color.black
                picture(s)
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Signal.line))
            HStack(spacing: 14) {
                Text(Self.title(s)).font(Signal.sans(21, .bold)).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                SignalSwitch(label: "On", isOn: Binding(get: { s.enabled }, set: { if !$0 { ScreenOff.ask(.off, s.id) } }))
                    .help("Turn this screen off. It moves to the bottom.").accessibilityLabel("Turn off \(Self.title(s))")
            }
            .padding(.top, 14)
            HStack(spacing: 8) {
                Image(systemName: state.ok ? "checkmark" : "exclamationmark.triangle").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(state.ok ? Signal.success : Signal.warning).frame(width: 18)
                Text(state.says).font(Signal.sans(15, .semibold)).lineLimit(1)
            }
            .padding(.top, 4)
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Text(Self.about(s)).font(Signal.sans(14)).foregroundStyle(Signal.inkMuted).lineLimit(1)
                Spacer(minLength: 0)
                Button("More") { settings = s.id }.buttonStyle(.plain).font(Signal.sans(13, .semibold)).foregroundStyle(Signal.accent)
                    .help("Everything else about this screen")
            }
            .padding(.top, 5)
            Group {
                if s.content == .scriptureWave {
                    SetupButton(title: "Check this service's verses", icon: "book", fill: true) { checking = s.id }
                } else if s.content == .notes {
                    SetupButton(title: "Check this service's notes", icon: "doc.text", fill: true) { checking = s.id }
                } else if case .display = s.output {
                    Menu { choices(s.id) } label: { SetupButtonFace(title: "Change display", icon: "display", fill: true) }
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                } else {
                    SetupButton(title: "Change where it goes", icon: "display", fill: true) { settings = s.id }
                }
            }
            .padding(.top, 24)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 8).fill(Signal.surface))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Signal.line))
        .accessibilityElement(children: .contain)
    }

    /// What the screen shows now. What is clear in a feed for OBS, where the camera goes, is a checkerboard.
    @ViewBuilder private func picture(_ s: ScreenConfig) -> some View {
        if let content = s.content {
            ZStack {
                Checkerboard()
                CanvasFit(background: .clear) {
                    if content == .notes { StreamNotesScreen(screenID: s.id) } else { ScriptureWaveScreen(screenID: s.id) }
                }
            }
            .environment(\.screenContext, s.id)
        } else {
            ScreenComposite(screenID: s.id).aspectRatio(CGFloat(s.width) / CGFloat(max(1, s.height)), contentMode: .fit)
        }
    }

    private func turn(_ id: UUID, _ change: (inout ScreenConfig) -> Void) {
        store.editShow { s in if let i = s.screens.firstIndex(where: { $0.id == id }) { change(&s.screens[i]) } }
        OutputWindows.shared.sync()
    }

    // MARK: Under the cards

    /// Never a feed for OBS or a switcher: the test picture would go straight to the stream.
    static func takesTestPicture(_ s: ScreenConfig) -> Bool {
        guard s.content == nil else { return false }
        switch s.output {
        case .none, .ndi, .decklink(_, _, true), .decklinkFillKey: return false
        default: return true
        }
    }

    private func buttons(_ used: [ScreenConfig]) -> some View {
        let room = used.filter(Self.takesTestPicture).map(\.id), testing = !TestPatterns.shared.active.isEmpty
        return FlowRow(spacing: 12) {
            addButton
            SetupButton(title: testing ? "Take the test picture off" : "Test picture", icon: "photo", on: testing) {
                if testing { TestPatterns.shared.clear() } else { for id in room { TestPatterns.shared.set(id, .grid) } }
            }
            // It covers what is on, so it waits until nothing is. It can always be taken off.
            .disabled(!testing && (room.isEmpty || live.onNow != nil))
            .help(!testing && live.onNow != nil ? "Something is on the screens now. Clear it first." : "Shows a grid on the screens in the room until you take it off")
            SetupButton(title: "Which display is which?", icon: "display") { OutputWindows.shared.identify() }
                .disabled(live.onNow != nil)        // it covers the room for its three seconds
                .help("Shows a number and a name on every display for three seconds")
            SetupButton(title: live.showScreens ? "Turn the outputs off" : "Turn the outputs on", icon: live.showScreens ? "eye.slash" : "eye", on: !live.showScreens) {
                live.showScreens.toggle(); OutputWindows.shared.sync()
            }
            .help("Command 1")
        }
    }

    private func unusedRow(_ s: ScreenConfig) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(Self.title(s)).font(Signal.sans(15, .semibold))
                Text(Self.about(s)).font(Signal.sans(13)).foregroundStyle(Signal.inkMuted)
            }
            Spacer(minLength: 8)
            Button("More") { settings = s.id }.buttonStyle(.plain).font(Signal.sans(13, .semibold)).foregroundStyle(Signal.accent)
            if s.content != nil {
                SetupButton(title: "Send it to OBS") { turn(s.id) { $0.output = .ndi(name: $0.name, alpha: true); $0.enabled = true } }
            } else {
                Menu { choices(s.id) } label: { SetupButtonFace(title: "Choose a display") }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            }
        }
        .frame(minHeight: 62)
        .overlay(alignment: .bottom) { Hairline() }
    }
}

/// Everything about one screen, from More on its card.
struct ScreenSettingsSheet: View {
    var id: UUID
    var store = Store.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let i = store.show.screens.firstIndex(where: { $0.id == id }) {
                Text(ScreensPage.title(store.show.screens[i])).font(Signal.display(26))
                ScrollView {
                    ScreenRow(screen: store.item(\.screens, i), displays: ScreensPage.displays, onAssign: { ScreensPage.send(id, to: $0) }, onDelete: {
                        ScreenOff.ask(.delete, id) { dismiss() }
                    })
                }
                .fixedSize(horizontal: false, vertical: true).frame(maxHeight: 560)
            }
            HStack { Spacer(); PrimaryButton(title: "Done", height: 32) { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(24).frame(width: 900)
        .background(Signal.surface).foregroundStyle(Signal.ink)
    }
}

/// The open service's verses or notes that won't fit their feed, each with a way to split it.
private struct FeedCheckSheet: View {
    var id: UUID
    var store = Store.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let service = store.playlist(UIState.shared.playlistID) ?? store.currentPlaylist
        VStack(alignment: .leading, spacing: 14) {
            if let i = store.show.screens.firstIndex(where: { $0.id == id }) {
                let s = store.show.screens[i]
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.content == .notes ? "This service's notes" : "This service's verses").font(Signal.display(26))
                    Text(service?.name ?? "No service is open.").font(Signal.sans(14)).foregroundStyle(Signal.inkMuted)
                }
                if let service {
                    let long = ReadyCheck.tooLong(service, screens: [s]).slides, n = long.values.reduce(0) { $0 + $1.count }
                    ScrollView {
                        Group {
                            if s.content == .notes { StreamNotesPanel(screen: s, only: Self.presentations(service)) }
                            else { ScriptureWavePanel(screen: store.item(\.screens, i), checking: true, only: Self.presentations(service)) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 420).fixedSize(horizontal: false, vertical: true)
                    // What is on the screens is left whole until it is off, and the button counts only the rest.
                    let off = long.filter { !EditSlides.onScreens($0.key) }, m = off.values.reduce(0) { $0 + $1.count }
                    if n > 1, m > 0 {
                        SetupButton(title: "Split all \(m)") { ReadyCheck.apply(.split(off, in: service.id)) }
                            .help("Makes shorter slides, for the room too. Undo takes it back.")
                    }
                    if m < n {
                        Text("Some of these are on the screens now. Split them once they are off.").font(Signal.sans(13)).foregroundStyle(Signal.inkMuted)
                    }
                }
            }
            HStack { Spacer(); PrimaryButton(title: "Done", height: 32) { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(24).frame(width: 680)
        .background(Signal.surface).foregroundStyle(Signal.ink)
    }

    private static func presentations(_ pl: Playlist) -> [Presentation] {
        var seen = Set<UUID>()
        return pl.items.compactMap { item in
            guard case .presentation(let id) = item.kind, seen.insert(id).inserted else { return nil }
            return Store.shared.presentation(id)
        }
    }
}
