import SwiftUI
import AppKit

/// Show mode's right side. During a service the operator cues from the playlist and watches what
/// goes out, so the whole column is a multiview: the screens that are working, stacked full width, each at its
/// own shape, with a red edge while it is on air. A feed for OBS joins them only while something is on it, and a
/// screen that should be working and isn't says so in words (`ScreenUse`). Macros fold into a drawer at the bottom,
/// beside one for how OBS follows the speaker in a library that sends it notes, and the output meter runs across
/// under the screens.
struct ShowMultiview: View {
    var store = Store.shared
    var live = Live.shared
    var deck = AudioDeck.shared
    /// Screens left out of the multiview, by id.
    @AppStorage("multiviewHidden") private var hiddenRaw = ""
    /// Every screen all the time, as it was before only the working ones showed.
    @AppStorage("multiviewEvery") private var everyScreen = false
    @Bindable private var ui = UIState.shared
    @AppStorage("multiviewFollowOpen") private var followOpen = false
    @AppStorage("mixerOpen") private var mixerOpen = false
    /// Classic scroll bars (a mouse plugged in) take width; overlay ones don't (as in the Outputs grid).
    @State private var scrollerStyle = NSScroller.preferredScrollerStyle
    private var scrollerGutter: CGFloat {
        scrollerStyle == .legacy ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
    }

    private var hidden: Set<String> { Set(hiddenRaw.split(separator: ",").map(String.init)) }
    private var screens: [ScreenConfig] { store.show.screens.filter(\.enabled) }
    private var shown: [ScreenConfig] { screens.filter { !hidden.contains($0.id.uuidString) } }
    private var macrosOpen: Bool { get { ui.macrosOpen } nonmutating set { ui.macrosOpen = newValue } }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                PanelHeader(title: "Outputs", trailing: AnyView(screenPicker))
                // The tiles' width is fixed from the space outside the scroll view, with room kept for a
                // classic scroll bar. Letting the bar narrow the tiles made them shorter, which hid the bar,
                // which made them taller again: a layout loop AppKit aborts on (every launch crashed
                // once the stacked screens were about as tall as the panel).
                GeometryReader { inner in
                    let all = shown.map { ($0, ScreenUse.of($0)) }
                    let pictures = ScreenUse.pictures(all, everyScreen: everyScreen)
                    // Hiding a screen's picture doesn't hide that it has stopped working.
                    let problems = screens.map { ($0, ScreenUse.of($0)) }.filter { $0.1.problem != nil }
                    let room = store.show.screens.filter { $0.role == .audience && $0.content == nil && $0.output != .none }
                    let roomOff = room.contains(where: \.enabled) ? nil : room.first
                    let notices = problems.count + (live.showScreens ? 0 : 1) + (roomOff == nil ? 0 : 1)
                    let column = max(0, inner.size.width - scrollerGutter - 14 - max(4, 14 - scrollerGutter))
                    // Padding above and below, then a name and a gap for each picture.
                    let wide = ScreenUse.pictureWidth(column: column, height: inner.size.height, ratios: pictures.map { CGFloat($0.0.height) / CGFloat(max(1, $0.0.width)) },
                                                      taken: 24 + CGFloat(pictures.count) * 36 + CGFloat(notices) * 112)
                    ScrollView {
                        VStack(spacing: 14) {
                            if !live.showScreens {
                                notice("Outputs are off", "Nothing is reaching the room or the stream.", button: "Turn them on") {
                                    live.showScreens = true; OutputWindows.shared.sync()
                                }
                            }
                            if live.showScreens, !screens.isEmpty, let roomOff {
                                notice("\(roomOff.name) is turned off", "The room sees nothing until it is turned on.", button: "Turn it on") { ScreenOff.turnOn(roomOff.id) }
                            }
                            ForEach(problems, id: \.0.id) { s, use in
                                if s.content == nil {
                                    notice(s.role == .audience && ScreenUse.unseen() ? "Nothing is reaching the room" : s.name, use.problem ?? "", button: "Choose a display") { ui.showSettings(.screens) }
                                } else {
                                    let made = ScreenUse.liveSplit(for: s)
                                    notice(s.name, use.problem ?? "", button: made == nil ? nil : "Split it for the stream") {
                                        if let made, DraftExit.allow() { store.update(made) }
                                    }
                                }
                            }
                            ForEach(pictures, id: \.0.id) { s, use in tile(s, use).frame(width: wide) }
                            if screens.isEmpty {
                                let _ = store.undoTurn
                                let undo = store.screenUndoWords != nil
                                notice("Every screen is turned off", "Nothing is reaching the room or the stream.", button: undo ? "Undo" : "Turn one on") {
                                    if undo { store.undo() } else { ui.showSettings(.screens) }
                                }
                            } else if shown.isEmpty, problems.isEmpty {
                                Text("Every screen is hidden. Pick screens from the menu above.")
                                    .font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle).padding(.top, 20)
                            } else if live.showScreens, pictures.isEmpty, problems.isEmpty, room.isEmpty {
                                notice("No screen is set up", "Choose the display the room looks at.", button: "Choose a display") { ui.showSettings(.screens) }
                            }
                        }
                        .padding(.leading, 14).padding(.trailing, max(4, 14 - scrollerGutter)).padding(.vertical, 12)
                        .frame(width: max(0, inner.size.width - scrollerGutter))
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: NSScroller.preferredScrollerStyleDidChangeNotification)) { _ in
                    scrollerStyle = NSScroller.preferredScrollerStyle
                }
                // The Next monitor above the slides shows the same picture, when that is open.
                if !ui.monitorsVisible { NextUp() }
                PlayheadStrip()     // what is timed on the outputs, just above the meter
                Hairline()
                meterBar
                if mixerOpen { Hairline(); MixerPanel() }
                Hairline()
                // One drawer open at a time, so the screens keep their room.
                if UIState.Tool.visible.contains(.follow) {
                    HStack(spacing: 0) {
                        drawerHeader("Follow", icon: "person.crop.rectangle", open: followOpen, help: "How OBS follows the speaker") {
                            followOpen.toggle(); if followOpen { macrosOpen = false }
                        } trailing: { if SpeakerFollow.shared.engaged { Text(SpeakerFollow.shared.shot.title).font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle) } }
                        // In reach without opening anything: it is for when the picture has gone wrong.
                        if !followOpen {
                            FollowSwitch().padding(.trailing, 10)
                                .disabled(UIState.shared.gate(.follow) == .locked)
                        }
                    }
                    .background(Signal.surfaceHeader)
                    if followOpen {
                        ScrollView { FollowTool().padding(.horizontal, 14).padding(.vertical, 12) }
                            .frame(height: min(340, geo.size.height * 0.5))
                            .disabled(UIState.shared.gate(.follow) == .locked)
                    }
                    Hairline()
                }
                IfUsed(.macros) { drawerHeader("Macros", icon: "bolt.fill", open: macrosOpen, help: "One button for something you do every week") {
                    macrosOpen.toggle(); if macrosOpen { followOpen = false }
                } trailing: {
                    // The keys work while the drawer is open, so that is when it says so.
                    if macrosOpen, OperatorPanel.macroForKey(1, in: store.show) != nil {
                        Text("Number keys on").font(Signal.sans(11, .semibold)).foregroundStyle(Signal.accent)
                    } else {
                        Text("\(store.show.macros.count)").font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
                    }
                } }
                if macrosOpen, WhatWeUse.on(.macros) {
                    OperatorPanel()
                        .frame(height: OperatorPanel.height(store.show, room: geo.size.height))
                }
            }
        }
        .background(Brand.panel)
    }

    // MARK: Screens

    private func tile(_ s: ScreenConfig, _ use: ScreenUse) -> some View {
        let onAir = ScreenUse.onAir(s, use)
        return VStack(alignment: .leading, spacing: 5) {
            ScreenComposite(screenID: s.id)
                .aspectRatio(CGFloat(s.width) / CGFloat(max(1, s.height)), contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(onAir ? Signal.program : Brand.line, lineWidth: onAir ? 2 : 1))
            HStack(spacing: 6) {
                // Beside the name and not on the picture, where it hid the first words of one.
                if onAir {
                    Text("LIVE").font(Signal.sans(10, .bold)).tracking(0.6).foregroundStyle(.white)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Signal.program))
                } else {
                    Circle().fill(use == .off ? Signal.inkSubtle : (use.problem == nil ? Signal.success : Signal.warning)).frame(width: 6, height: 6)
                }
                Text(s.name).font(Signal.sans(12, .semibold)).lineLimit(1)
                Spacer(minLength: 8)
                Text(outputName(s)).font(Signal.sans(11)).foregroundStyle(Signal.inkMuted).lineLimit(1).truncationMode(.middle)
            }
            .frame(height: 17)
        }
        .contextMenu {
            Button("Hide from the multiview") { toggle(s) }
            Divider()
            ScreenOrder.menu(s.id)
        }
    }

    /// A screen that should be reaching someone and isn't, in words, with the button that fixes it.
    private func notice(_ title: String, _ why: String, button: String?, _ act: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 14)).foregroundStyle(Signal.warning)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Signal.sans(13, .semibold)).foregroundStyle(Signal.ink)
                Text(why).font(Signal.sans(12)).foregroundStyle(Signal.inkMuted).fixedSize(horizontal: false, vertical: true)
                if let button { PillButton(title: button, height: 26, action: act).padding(.top, 5) }
            }
            Spacer(minLength: 0)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(Signal.warningSoft))
        .overlay(RoundedRectangle(cornerRadius: Signal.rMD).stroke(Signal.warning.opacity(0.6)))
        .accessibilityElement(children: .combine)
    }

    private var screenPicker: some View {
        Menu {
            Toggle("Every screen, all the time", isOn: $everyScreen)
            Section("Show here when working") {
                ForEach(screens) { s in
                    Toggle(s.name, isOn: Binding(get: { !hidden.contains(s.id.uuidString) }, set: { _ in toggle(s) }))
                }
            }
            Divider()
            Button("Show every screen") { hiddenRaw = "" }
        } label: {
            Image(systemName: "rectangle.stack").font(.system(size: 11, weight: .semibold)).foregroundStyle(Signal.inkMuted)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Screens shown here").accessibilityLabel("Screens shown here")
    }

    private func toggle(_ s: ScreenConfig) {
        var h = hidden
        let id = s.id.uuidString
        if h.contains(id) { h.remove(id) } else { h.insert(id) }
        hiddenRaw = h.sorted().joined(separator: ",")
    }

    private func outputName(_ s: ScreenConfig) -> String {
        switch s.output {
        case .none: "off"
        case .window: "window"
        case .display(let stored): DisplayInfo.name(of: stored)
        case .decklink(_, _, let key): key ? "fill + key" : "SDI"
        case .decklinkFillKey: "fill + key"
        case .decklinkGroup(let t): "SDI × \(t.count)"
        case .ndi: s.content == nil ? "NDI" : "to OBS"
        }
    }

    // MARK: Meter and drawer

    private var meterBar: some View {
        HStack(spacing: 8) {
            Text("Out").font(Signal.sans(10, .semibold)).foregroundStyle(Signal.inkSubtle)
            AudioReadout { HMeter(levels: deck.mainMuted ? (-80, -80) : deck.levels) }
                .help("Sound going out")
            Button { withAnimation(.easeOut(duration: 0.15)) { mixerOpen.toggle() } } label: {
                Image(systemName: "slider.vertical.3").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(mixerOpen ? Signal.accent : Signal.inkMuted).frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(mixerOpen ? "Hide the mixer" : "Show the mixer").accessibilityLabel(mixerOpen ? "Hide the mixer" : "Show the mixer")
        }
        .padding(.horizontal, 14).frame(height: 34)
        .onAppear { deck.startMeter() }
        .help("Sound going out")
    }

    private func drawerHeader(_ title: String, icon: String, open: Bool, help: String, toggle: @escaping () -> Void, @ViewBuilder trailing: () -> some View) -> some View {
        Button { withAnimation(.easeOut(duration: 0.18)) { toggle() } } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 10)).frame(width: 14)
                Text(title).font(Signal.sans(12, .semibold))
                Spacer()
                trailing()
                Image(systemName: open ? "chevron.down" : "chevron.up").font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(Signal.inkMuted)
            .padding(.horizontal, 14).frame(height: 34)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Signal.surfaceHeader)
        .help(help)
        .accessibilityLabel(title)
    }
}
