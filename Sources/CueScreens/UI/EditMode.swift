import SwiftUI

// Edit mode, rebuilt around what the AI sets up and a person checks: Slides (the words and what each
// slide does when it goes live), Macros (steps in words), and the old Screens and tools column (the
// Automation tab, later the Timeline, retired in). Every tab shows today's Changes, Claude's
// and the operator's, each one able to be taken back.

// MARK: - Tabs

struct EditTabsBar: View {
    @Bindable var ui = UIState.shared
    var store = Store.shared

    var body: some View {
        HStack(spacing: 22) {
            ForEach(UIState.EditTab.visible) { t in
                Button { ui.editTab = t } label: {
                    HStack(spacing: 6) {
                        Image(systemName: t.icon).font(.system(size: 11))
                        Text(t.rawValue.uppercased()).font(Signal.sans(11, .bold)).tracking(1)
                    }
                    .foregroundStyle(ui.editTab == t ? Signal.accent : Signal.inkSubtle)
                    .frame(height: 38)
                    .overlay(alignment: .bottom) { if ui.editTab == t { Rectangle().fill(Signal.accent).frame(height: 2) } }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(t.rawValue)
            }
            Spacer()
            let ai = store.changes.filter { $0.who == .ai && Calendar.current.isDateInToday($0.at) }.count
            if ai > 0 {
                Label("\(ai) AI change\(ai == 1 ? "" : "s") today", systemImage: "sparkles")
                    .font(Signal.sans(11, .semibold)).foregroundStyle(Signal.inkMuted)
                    .help("Changes Claude made today")
            }
        }
        .padding(.horizontal, 16)
        .background(Signal.surfaceHeader)
    }
}

/// The right column of the Slides and Macros tabs: the panel for what is picked, then Changes.
struct EditRail<Top: View>: View {
    @ViewBuilder var top: Top
    var body: some View {
        VStack(spacing: 0) {
            ScrollView { top.padding(14).frame(maxWidth: .infinity, alignment: .leading) }
                .frame(maxHeight: .infinity)
            Hairline()
            if UIState.shared.simpleEditing { ChangesPanel(compact: true) }
            else { ChangesPanel().frame(height: 260) }
        }
        .background(Signal.surface)
    }
}

// MARK: - Slides: this slide

struct SlidePanel: View {
    @Bindable var ui = UIState.shared
    var store = Store.shared
    var live = Live.shared

    /// The slide clicked last in the open presentation, else the live one, else its first.
    private var target: (Presentation, PlaySlide)? {
        // A picture's or video's panel is open: no slide is being worked on.
        if let open = ui.itemPanel, Self.isMedia(open, in: store) { return nil }
        guard let pid = ui.presentationID ?? (ui.simpleEditing ? nil : live.slide?.presentationID), let p = store.shown(pid) else { return nil }
        let o = p.ordered()
        if ui.simpleEditing && ui.sidebar == .playlists && ui.itemIndex == nil && !ui.editing { return nil }
        if let sid = ui.selectedSlideID, let ps = o.first(where: { $0.slide.id == sid }) { return (p, ps) }
        if ui.simpleEditing && !ui.editing { return nil }
        if let c = live.slide, c.presentationID == pid, o.indices.contains(c.index) { return (p, o[c.index]) }
        return o.first.map { (p, $0) }
    }

    static func isMedia(_ item: UUID, in store: Store) -> Bool {
        for pl in store.show.playlists {
            if let found = pl.items.first(where: { $0.id == item }) {
                if case .media = found.kind { return true }
                return false
            }
        }
        return false
    }

    var body: some View {
        if let (p, ps) = target {
            let sid = ps.slide.id
            VStack(alignment: .leading, spacing: 16) {
                let title: String = SlideGroup.isPlain(ps.group.name) ? "SLIDE \(ps.index + 1)" : "SLIDE \(ps.index + 1) · \(ps.group.name.uppercased())"
                let onAir: Bool = live.slide?.presentationID == p.id && live.slide?.index == ps.index
                VStack(alignment: .leading, spacing: 2) {
                    // In a narrow column ON AIR goes under the title, so the title stays on one line.
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top) {
                            Text(title).font(Signal.eyebrow).tracking(1.4).foregroundStyle(Signal.accent).lineLimit(1).fixedSize()
                            Spacer(minLength: 8)
                            if onAir { onAirMark }
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title).font(Signal.eyebrow).tracking(1.4).foregroundStyle(Signal.accent).lineLimit(1)
                            if onAir { onAirMark }
                        }
                    }
                    Text(p.name).font(Signal.sans(13)).foregroundStyle(Signal.inkMuted).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                // The editor, when open, has Save and Revert in its own header.
                if !ui.editing && !ui.simpleEditing { HeldSlideBar(slide: sid, presentation: p.id) }
                words(p, ps)
                if ui.simpleEditing {
                    if !ui.editing {
                        if let hint = Versions.versionHint(p.id) {
                            Text(hint).font(Signal.sans(12)).foregroundStyle(Signal.inkMuted)
                        }
                        HeldSlideBar(slide: sid, presentation: p.id)
                    }
                    DisclosureGroup("More options", isExpanded: $ui.slideOptions) {
                        SlideExtras(presentation: p.id, slide: sid)
                    }.font(Signal.sans(13, .semibold))
                } else {
                    SlideExtras(presentation: p.id, slide: sid)
                }
            }
            .id(sid)
        } else {
            Text(ui.simpleEditing ? (ui.itemPanel == nil ? "Choose a slide to edit its words here." : "Use the centre panel to edit this item.") : "No slide selected")
                .font(Signal.sans(13)).foregroundStyle(Signal.inkSubtle)
        }
    }

    private func slide(_ id: UUID, in p: Presentation) -> Slide? { p.groups.flatMap(\.slides).first { $0.id == id } }

    private var onAirMark: some View {
        Text("ON AIR").font(Signal.sans(10, .bold)).tracking(1.2).foregroundStyle(Signal.program).lineLimit(1).fixedSize()
    }

    @ViewBuilder private func words(_ p: Presentation, _ ps: PlaySlide) -> some View {
        let sid = ps.slide.id
        if let ei = ps.slide.elements.firstIndex(where: { $0.kind == .text }) {
            VStack(alignment: .leading, spacing: 6) {
                Caps("Words")
                let shown: String = store.shown(p.id).flatMap { slide(sid, in: $0) }?.elements[safe: ei]?.text ?? ""
                // The box is as tall as its words, up to a limit, however the slide was picked: the words
                // themselves, unseen, set the height and the box to type in lies over them.
                Text(shown + "\n ").font(Signal.sans(14)).opacity(0).accessibilityHidden(true).allowsHitTesting(false)
                    .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .frame(minHeight: 70, maxHeight: 240, alignment: .top).clipped()
                    .overlay {
                        TextEditor(text: WordField(slide: sid, box: ps.slide.elements[ei].id).binding(in: p.id, store: store))
                            .font(Signal.sans(14)).scrollContentBackground(.hidden)
                            .padding(6)
                    }
                    .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.surfaceRaised))
                    .overlay(RoundedRectangle(cornerRadius: Signal.rSM).stroke(Signal.lineStrong))
                let moreBoxes: Bool = ps.slide.elements.filter { $0.kind == .text }.count > 1
                let under: String? = moreBoxes ? "More text boxes are in the editor" : (ui.simpleEditing ? nil : Versions.saveHint(p.id, in: store))
                if let under {
                    Text(under).font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
                }
            }
        }
    }

}

/// What else a slide does when it goes live, and what goes with it: its steps, its background, its sound and moving on
/// by itself. In the slide panel, and in Edit under a slide's own menu.
struct SlideExtras: View {
    var presentation: UUID
    var slide: UUID
    var ui = UIState.shared
    var store = Store.shared

    private var now: Slide? { store.shown(presentation)?.groups.flatMap(\.slides).first { $0.id == slide } }

    /// In Edit a change is saved as it is made, unless the slide is on the screens. The slide panel always waits for Save.
    private func change(_ body: (inout Slide) -> Void) {
        store.editSlide(slide, in: presentation, held: !ui.simpleEditing || ui.editing || EditSlides.waits(presentation), body)
    }

    var body: some View {
        if let s = now {
            VStack(alignment: .leading, spacing: 16) {
                actions(s)
                timed(s)
            }
        }
    }

    private func actions(_ s: Slide) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Caps(ui.simpleEditing ? "Also do this" : "When it goes live")
                Spacer()
                ByBadge(by: s.actions.isEmpty ? nil : s.cuesBy)
            }
            StepList(actions: Binding(get: { now?.actions ?? [] }, set: { new in change { $0.actions = new } }),
                     numbered: false, empty: "Nothing extra")
        }
    }

    /// The slide's own timed things: its background, its sound, and moving on by itself.
    @ViewBuilder private func timed(_ s: Slide) -> some View {
        // Setting a time goes with slides that change by themselves. One a slide already has always shows.
        let times = WhatWeUse.on(.timed) || s.autoAdvance != nil
        if times || s.media != nil || s.audio != nil { VStack(alignment: .leading, spacing: 8) {
            Caps(ui.simpleEditing && times ? "Automatic timing" : "Also with this slide")
            if let m = s.media { fact("film", "Media layer plays \(m.name)" + (m.loop ? ", looping" : "")) }
            if let a = s.audio { fact("music.note", "Plays the sound \(a.name)") }
            if times { HStack(spacing: 8) {
                Image(systemName: "timer").font(.system(size: 11)).foregroundStyle(Signal.inkMuted).frame(width: 16)
                Toggle("Moves on by itself after", isOn: Binding(
                    get: { s.autoAdvance != nil },
                    set: { on in change { $0.autoAdvance = on ? ($0.autoAdvance ?? 10) : nil } }))
                    .toggleStyle(.checkbox).font(Signal.sans(12))
                if let t = s.autoAdvance {
                    TextField("", value: Binding(get: { t }, set: { v in change { $0.autoAdvance = max(0.5, v) } }),
                              format: .number.precision(.fractionLength(0...1)))
                        .textFieldStyle(.roundedBorder).frame(width: 52).font(Signal.mono(12))
                    Text("s").font(Signal.sans(12)).foregroundStyle(Signal.inkMuted)
                }
            }
            .help("Goes on by itself") }
        } }
    }

    private func fact(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(Signal.inkMuted).frame(width: 16)
            Text(text).font(Signal.sans(12)).lineLimit(2)
        }
    }
}

// MARK: - Macros

struct MacrosWorkspace: View {
    @Bindable var ui = UIState.shared
    var store = Store.shared
    @State private var search = ""

    private var selected: UUID? {
        if let id = ui.macroToEdit, store.show.macros.contains(where: { $0.id == id }) { return id }
        return store.show.macros.first?.id
    }

    var body: some View {
        HSplitView {
            list.frame(minWidth: 220, idealWidth: 250, maxWidth: 320)
            Group {
                if let id = selected, let i = store.show.macros.firstIndex(where: { $0.id == id }) {
                    ScrollView { MacroDetail(macro: store.item(\.macros, i)).padding(22) }
                } else {
                    VStack(spacing: 10) {
                        Text("No macros yet").font(Signal.heading)
                        Button("New macro") { newMacro() }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
            EditRail { MacroUses(id: selected) }.frame(minWidth: 260, idealWidth: 320, maxWidth: 420)
        }
    }

    private var list: some View {
        let s = store.show
        let match: (Macro) -> Bool = { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        let byID = Dictionary(s.macros.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let inSome = Set(s.macroCollections.flatMap(\.items))
        let loose = s.macros.filter { !inSome.contains($0.id) && match($0) }
        return VStack(spacing: 0) {
            TextField("Find a macro", text: $search).textFieldStyle(.roundedBorder).padding(10)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(s.macroCollections) { c in
                        let ms = c.items.compactMap { byID[$0] }.filter(match)
                        if !ms.isEmpty {
                            Text(c.name.uppercased()).font(Signal.eyebrow).tracking(1.4).foregroundStyle(Signal.inkSubtle)
                                .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 4)
                            ForEach(ms) { row($0) }
                        }
                    }
                    if !loose.isEmpty {
                        Text(s.macroCollections.isEmpty ? "MACROS" : "NOT ON A SHOW MODE PAGE").font(Signal.eyebrow).tracking(1.4).foregroundStyle(Signal.inkSubtle)
                            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 4)
                        ForEach(loose) { row($0) }
                    }
                }
            }
            Hairline()
            HStack {
                Button { newMacro() } label: { Label("New macro", systemImage: "plus") }.help("New macro")
                Spacer()
            }
            .buttonStyle(.borderless).font(Signal.sans(12, .semibold)).padding(10)
        }
        .background(Signal.surface)
    }

    private func row(_ m: Macro) -> some View {
        let on = selected == m.id
        return Button { ui.macroToEdit = m.id } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 2).fill(m.color.color).frame(width: 8, height: 8)
                Text(m.name).font(Signal.sans(13)).lineLimit(1).foregroundStyle(on ? Signal.accent : Signal.ink)
                Spacer(minLength: 4)
                if m.stepsBy == "ai" { Image(systemName: "sparkles").font(.system(size: 9)).foregroundStyle(Signal.inkSubtle).help("Set up by AI") }
                Text("\(m.actions.count)").font(Signal.mono(11)).foregroundStyle(Signal.inkSubtle)
            }
            .padding(.horizontal, 14).frame(height: 30)
            .background(on ? Signal.accentSoft : .clear)
            .overlay(alignment: .leading) { if on { Rectangle().fill(Signal.accent).frame(width: 2) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(MacroTile.summary(m))
    }

    private func newMacro() {
        let m = Macro(name: "New macro")
        store.editShow { $0.macros.append(m) }
        ui.macroToEdit = m.id
    }
}

struct MacroDetail: View {
    @Binding var macro: Macro
    var store = Store.shared
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("MACRO").font(Signal.eyebrow).tracking(1.4).foregroundStyle(Signal.accent)
                    TextField("Name", text: $macro.name).textFieldStyle(.plain).font(Signal.sans(22, .bold))
                    Text(MacroTile.summary(macro)).font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle).lineLimit(2)
                }
                Spacer()
                ByBadge(by: macro.actions.isEmpty ? nil : macro.stepsBy)
                Button("Run now") { Live.shared.perform(.macro(macro.id)) }
                    .help("Run it now")
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Caps("Steps, in order")
                    Spacer()
                    Text("Drag the handle to reorder").font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
                }
                StepList(actions: $macro.actions, empty: "No steps yet. Add what this button should do, in order.", excludeMacro: macro.id)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(Signal.surface))
                    .overlay(RoundedRectangle(cornerRadius: Signal.rMD).stroke(Signal.line))
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Caps("Its Show mode button")
                    HStack(spacing: 8) {
                        Image(systemName: macro.icon ?? "bolt.fill").font(.system(size: 14)).foregroundStyle(macro.color.color).frame(width: 20)
                        Text(macro.name).font(Signal.sans(13, .semibold)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).frame(width: 240, height: 46)
                    .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(Signal.surfaceRaised))
                    HStack(spacing: 12) {
                        ColorPicker("Color", selection: Binding(get: { macro.color.color }, set: { macro.color = RGBA($0) })).fixedSize()
                        Menu {
                            ForEach(MacrosSettings.icons, id: \.self) { i in Button { macro.icon = i } label: { Label(i, systemImage: i) } }
                        } label: { Label("Icon", systemImage: macro.icon ?? "bolt.fill") }
                        .fixedSize().help("Button icon")
                    }
                    Toggle("A moment of the service", isOn: $macro.moment).toggleStyle(.checkbox)
                        .help("Stays lit in Show mode")
                    collections
                }
                .font(Signal.sans(12))
                Spacer(minLength: 0)
            }
            Button("Delete this macro…", role: .destructive) { confirmDelete = true }
                .buttonStyle(.borderless).font(Signal.sans(12))
                .confirmationDialog("Delete \(macro.name)?", isPresented: $confirmDelete) {
                    Button("Delete", role: .destructive) {
                        let id = macro.id
                        store.editShow { s in
                            s.macros.removeAll { $0.id == id }
                            for i in s.macroCollections.indices { s.macroCollections[i].items.removeAll { $0 == id } }
                        }
                        UIState.shared.macroToEdit = store.show.macros.first?.id
                    }
                } message: { Text("Slides and buttons that run it will do nothing in its place. Changes can take it back today.") }
        }
    }

    private var collections: some View {
        let id = macro.id
        return HStack(spacing: 6) {
            Text("On the page").foregroundStyle(Signal.inkSubtle)
            ForEach(store.show.macroCollections) { c in
                let on = c.items.contains(id)
                Button {
                    store.editShow { s in
                        guard let j = s.macroCollections.firstIndex(where: { $0.id == c.id }) else { return }
                        if on { s.macroCollections[j].items.removeAll { $0 == id } } else { s.macroCollections[j].items.append(id) }
                    }
                } label: {
                    Text(c.name).font(Signal.sans(11, .semibold)).foregroundStyle(on ? Signal.accent : Signal.inkMuted)
                        .padding(.horizontal, 10).frame(height: 22)
                        .background(Capsule().fill(on ? Signal.accentSoft : Signal.surfaceRaised))
                }
                .buttonStyle(.plain)
                .help(on ? "Remove from this page" : "Add to this page")
            }
        }
    }
}

/// Everywhere a macro runs from: slides, other macros, timers, MIDI and other triggers.
struct MacroUses: View {
    var id: UUID?
    var store = Store.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Caps("Runs from")
            let uses = id.map(uses(of:)) ?? []
            if uses.isEmpty {
                Text("Only its Show mode button").font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle)
            }
            ForEach(Array(uses.enumerated()), id: \.offset) { _, u in
                HStack(spacing: 8) {
                    Image(systemName: u.icon).font(.system(size: 11)).foregroundStyle(Signal.inkMuted).frame(width: 16)
                    Text(u.text).font(Signal.sans(12)).lineLimit(2)
                }
            }
        }
    }

    private func uses(of id: UUID) -> [(icon: String, text: String)] {
        var out: [(String, String)] = []
        let runs: ([Action]) -> Bool = { $0.contains(.macro(id)) }
        for p in store.presentations {
            for (i, ps) in p.ordered().enumerated() where runs(ps.slide.actions) {
                out.append(("rectangle.on.rectangle", "\(p.name), slide \(i + 1)"))
            }
        }
        for m in store.show.macros where m.id != id && runs(m.actions) { out.append(("square.grid.2x2", "The \(m.name) macro")) }
        for t in store.show.timers {
            for c in t.cues where runs(c.actions) { out.append(("timer", "\(t.name) at \(TimelineMath.clock(c.at))")) }
        }
        for m in store.show.mappings where m.action == .macro(id) { out.append(("pianokeys", "Trigger: \(m.trigger)")) }
        return Array(out.prefix(30))
    }
}

// MARK: - Clock text

enum TimelineMath {
    static func clock(_ t: Double) -> String {
        let s = max(0, Int(t.rounded()))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

// MARK: - Changes

struct ChangesPanel: View {
    var compact = false
    var store = Store.shared
    @State private var confirm: ChangeEntry?
    @State private var conflicts: [String] = []

    var body: some View {
        let today = store.changes.filter { Calendar.current.isDateInToday($0.at) }.reversed()
        VStack(alignment: .leading, spacing: 0) {
            if compact {
                HStack {
                    Text("\(today.count) change\(today.count == 1 ? "" : "s") today")
                        .foregroundStyle(Signal.inkMuted)
                    Spacer()
                    if let latest = today.first(where: { !$0.undone }) {
                        Button("Undo last") { takeBack(latest) }
                            .buttonStyle(.borderless).help("Undo last change")
                    }
                }
                .font(Signal.sans(12, .semibold)).padding(12)
            } else {
            HStack {
                Caps("Changes today")
                Spacer()
                Text("\(today.count)").font(Signal.mono(11)).foregroundStyle(Signal.inkSubtle)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            if today.isEmpty {
                Text("Nothing changed yet today")
                    .font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle).padding(.horizontal, 14)
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(today.prefix(60))) { row($0) }
                    }
                }
            }
            }
        }
        .alert("Take back \"\(confirm?.name ?? "")\"?", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } })) {
            Button("Take it back", role: .destructive) { if let c = confirm { store.revert(c) }; confirm = nil }
            Button("Cancel", role: .cancel) { confirm = nil }
        } message: {
            Text("Later changes also touched \(conflicts.joined(separator: ", ")). Taking this back puts those back as they were before it too. Command-Z undoes this.")
        }
    }

    private func takeBack(_ e: ChangeEntry) {
        let c = store.laterChanges(over: e)
        if c.isEmpty { store.revert(e) } else { conflicts = c; confirm = e }
    }

    private func row(_ e: ChangeEntry) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(e.who.rawValue.uppercased()).font(Signal.sans(9, .bold)).tracking(0.8)
                .foregroundStyle(e.who == .ai ? Signal.accent : Signal.inkMuted)
                .frame(width: 30, height: 18)
                .background(RoundedRectangle(cornerRadius: Signal.rXS).fill(e.who == .ai ? Signal.accentSoft : Signal.surfaceRaised))
            VStack(alignment: .leading, spacing: 1) {
                Text(e.name).font(Signal.sans(12)).foregroundStyle(e.undone ? Signal.inkSubtle : Signal.ink).strikethrough(e.undone).lineLimit(3)
                Text(e.at.formatted(date: .omitted, time: .shortened)).font(Signal.mono(10)).foregroundStyle(Signal.inkSubtle)
            }
            Spacer(minLength: 4)
            if e.undone {
                Text("Taken back").font(Signal.sans(10)).foregroundStyle(Signal.inkSubtle)
            } else {
                Button("Undo") { takeBack(e) }
                .buttonStyle(.borderless).font(Signal.sans(11, .semibold))
                .help("Take back this change")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 7)
        .overlay(alignment: .bottom) { Rectangle().fill(Signal.line).frame(height: 1) }
    }
}
