import SwiftUI

/// What is open in the middle of Edit: an item of the service, or something opened from the library on its own.
struct EditPageTarget: Equatable {
    var presentation: UUID
    var playlist: UUID?
    var item: UUID?
}

/// The changes a page makes to slides. What is on the screens now is never changed from here as it is typed: its
/// changes wait for Save, as every change to a live slide does (`HeldSlides`). Anything else is saved as it is made.
@MainActor
enum EditSlides {
    static var store: Store { Store.shared }

    /// True while a slide of this presentation is what the screens show.
    static func onScreens(_ presentation: UUID) -> Bool {
        let live = Live.shared
        return live.slide?.presentationID == presentation || live.announcement?.presentationID == presentation
    }

    /// The slide of this presentation that is on the screens now.
    static func liveSlide(_ presentation: UUID) -> UUID? {
        let live = Live.shared
        for cue in [live.slide, live.announcement] {
            if let cue, cue.presentationID == presentation { return live.playSlide(cue)?.slide.id }
        }
        return nil
    }

    /// Words typed now wait for Save: it is on the screens, or some of its slides are waiting already.
    static func waits(_ presentation: UUID) -> Bool { store.heldSlides?.presentation == presentation || onScreens(presentation) }

    /// Puts what was typed in a box in its slide. One spell of typing in one box is one step for Undo.
    static func type(_ text: String, in box: WordField, of presentation: UUID) {
        guard UIState.shared.allows(.editSlides) else { return }
        // The first change to a song that is in the service twice makes it a song of its own.
        let id = Versions.current(presentation)
        Store.byHand { store.typing(in: "\(box.slide) \(box.box)") { box.write(text, in: id, held: waits(id), store: store) } }
    }

    /// Changes a presentation's slides now, leaving any that wait for Save waiting.
    static func change(_ presentation: UUID, _ body: (inout Presentation) -> Void) {
        guard UIState.shared.allows(.editSlides), var p = store.shown(presentation) else { return }
        body(&p)
        store.endTyping()
        Store.byHand {
            // While it is on the screens a new slide counts as not saved, so Put it back takes it out again.
            if waits(presentation) { store.edit(p, slide: nil) } else if p != store.presentation(presentation) { store.update(p) }
        }
    }

    /// Changes what one slide shows or does. While it is on the screens the change waits for Save, as typing does.
    static func changeSlide(_ slide: UUID, in presentation: UUID, _ body: (inout Slide) -> Void) {
        guard UIState.shared.allows(.editSlides) else { return }
        store.endTyping()
        Store.byHand { store.editSlide(slide, in: presentation, held: waits(presentation), body) }
    }

    /// A blank slide under this one, or at the end, ready to type in.
    @discardableResult
    static func add(after slide: UUID?, in presentation: UUID) -> UUID? { put(Slide.text(""), after: slide, in: presentation) }

    @discardableResult
    static func duplicate(_ slide: UUID, in presentation: UUID) -> UUID? {
        guard let p = store.shown(presentation), let at = Store.place(of: slide, in: p) else { return nil }
        var copy = p.groups[at.group].slides[at.slide]
        copy.id = UUID()
        return put(copy, after: slide, in: presentation)
    }

    private static func put(_ new: Slide, after slide: UUID?, in presentation: UUID) -> UUID? {
        change(presentation) { p in
            if let slide, let at = Store.place(of: slide, in: p) { p.groups[at.group].slides.insert(new, at: at.slide + 1) }
            else if p.groups.isEmpty { p.groups = [SlideGroup.plain([new])] }
            else { p.groups[p.groups.count - 1].slides.append(new) }
        }
        let now = Versions.current(presentation)
        return store.presentation(now).flatMap { Store.place(of: new.id, in: $0) } == nil ? nil : new.id
    }

    /// A picture, video or sound dropped on a slide. A file from Finder goes in the media bin as well.
    static func drop(_ dropped: [SlideCommand], on slide: UUID, in presentation: UUID) -> Bool {
        guard !dropped.isEmpty, UIState.shared.allows(.editSlides) else { return false }
        changeSlide(slide, in: presentation) { s in for d in dropped { d.apply(to: &s) } }
        keep(dropped.compactMap(\.media))
        return true
    }

    /// Puts files the media bin doesn't have in it.
    static func keep(_ files: [MediaRef]) {
        let new = files.filter { m in !m.isInput && !store.show.media.contains { $0.path == m.path } }
        if !new.isEmpty { Store.byHand { store.editShow { $0.media += new } } }
    }

    /// Hides a slide, so Next goes past it, or shows it again. Not the one on the screens.
    static func hide(_ slide: UUID, _ hidden: Bool, in presentation: UUID) {
        guard liveSlide(presentation) != slide else { return }
        change(presentation) { p in
            if let at = Store.place(of: slide, in: p) { p.groups[at.group].slides[at.slide].enabled = !hidden }
        }
    }

    /// Takes a slide out. Undo puts it back, so nothing is asked. Not the one on the screens. Returns the slide that
    /// takes its place, to be picked next.
    @discardableResult
    static func delete(_ slide: UUID, in presentation: UUID) -> UUID? {
        guard liveSlide(presentation) != slide, let p = store.shown(presentation) else { return slide }
        let order = p.groups.flatMap(\.slides).map(\.id)
        // Its unsaved words go with it, so Undo brings those back too.
        if UIState.shared.allows(.editSlides), Versions.nameIfChanged(presentation) == nil { store.settleHeld([slide], in: presentation) }
        change(presentation) { p in
            if let at = Store.place(of: slide, in: p) { p.groups[at.group].slides.remove(at: at.slide) }
        }
        guard let i = order.firstIndex(of: slide) else { return nil }
        return order[safe: i + 1] ?? (i > 0 ? order[i - 1] : nil)
    }

    /// Where a slide would go one place earlier or later. A song moves its whole section past the next. Nil at the
    /// ends, and while an order of its own is chosen, which is changed where that order is.
    static func moved(_ slide: UUID, later: Bool, in p: Presentation) -> Presentation? {
        guard p.arrangementID == nil || !p.arrangements.contains(where: { $0.id == p.arrangementID }) else { return nil }
        let order = p.ordered()
        guard let from = order.firstIndex(where: { $0.slide.id == slide }) else { return nil }
        let to: Int?
        if p.movesWholeSections {
            let group = order[from].groupIndex
            to = later ? order.firstIndex { $0.groupIndex > group } : order.lastIndex { $0.groupIndex < group }
        } else { to = later ? from + 1 : from - 1 }
        guard let to, order.indices.contains(to) else { return nil }
        var q = p
        return q.moveSlides(from: from, to: to, arrangement: nil) ? q : nil
    }

    static func move(_ slide: UUID, later: Bool, in presentation: UUID) {
        change(presentation) { p in if let q = moved(slide, later: later, in: p) { p = q } }
    }

    /// Save, for what was typed while it was on the screens. A blank slide that was added and then taken back has
    /// nothing to save, so it doesn't stand in the way.
    @discardableResult
    static func save() -> Bool {
        if let h = store.heldSlides, let p = store.presentation(h.presentation) {
            store.heldSlides?.added = h.added.filter { h.slides[$0] != nil || Store.place(of: $0, in: p) != nil }
        }
        store.endTyping()
        return store.saveHeldSlides()
    }
}

/// A song, reading, notes or slides in Edit: its name, then a row for each slide with its picture and its words,
/// typed straight in.
struct EditPage: View {
    var target: EditPageTarget
    var ui = UIState.shared
    var store = Store.shared
    var live = Live.shared
    @State private var renaming = false
    @State private var arranging = false
    @State private var timing = false
    @State private var credits = false
    @State private var typing: WordField?
    /// A slide just added, whose box takes the cursor.
    @State private var fresh: UUID?
    @State private var width: CGFloat = 900

    var body: some View {
        if let p = store.shown(target.presentation) {
            let slides = Self.rows(p)
            let picked = Self.picked(slides, ui.selectedSlideID)
            VStack(spacing: 0) {
                header(p)
                notices(p)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(slides) { row in
                                self.row(row, p, picked: row.id == picked).id(row.id)
                            }
                            if slides.isEmpty { empty(p) }
                        }
                        .padding(.horizontal, 20).padding(.bottom, 24)
                    }
                    .onAppear { if let id = ui.selectedSlideID, id != slides.first?.id { proxy.scrollTo(id, anchor: .center) } }
                    .onChange(of: fresh) { _, id in if let id { withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(id, anchor: .center) } } }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Signal.bg)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onDisappear { store.endTyping() }
        } else {
            Text("This isn’t in your library any more.").font(Signal.bodySm).foregroundStyle(Signal.inkSubtle)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: Rows

    struct Row: Identifiable, Equatable {
        var slide: Slide
        var number: Int
        var name: String
        var color: RGBA
        var id: UUID { slide.id }
    }

    /// Every slide once, in the order written, with its section's name. A slide of a plain set is just its number.
    static func rows(_ p: Presentation) -> [Row] {
        var out: [Row] = []
        for g in p.groups {
            for s in g.slides {
                let name = !s.label.isEmpty ? s.label : SlideGroup.isPlain(g.name) ? "" : g.name
                out.append(Row(slide: s, number: out.count + 1, name: name, color: g.color))
            }
        }
        return out
    }

    /// The slide the buttons are under: the one last clicked, else the first. The first is only lit, not selected, so
    /// a stray Delete key takes nothing out.
    static func picked(_ rows: [Row], _ selected: UUID?) -> UUID? {
        rows.contains { $0.id == selected } ? selected : rows.first?.id
    }

    private func row(_ row: Row, _ p: Presentation, picked: Bool) -> some View {
        EditSlideRow(row: row, presentation: p.id, theme: store.theme(for: p), picked: picked,
                     live: EditSlides.liveSlide(p.id) == row.id, waits: EditSlides.waits(p.id), held: store.holds(row.id, in: p.id),
                     typing: typing?.slide == row.id ? typing : nil, fresh: fresh == row.id,
                     pictureWidth: width > 1000 ? 248 : width > 700 ? 216 : 176,
                     pick: { ui.selectedSlideID = row.id },
                     drop: { EditSlides.drop($0, on: row.id, in: p.id) },
                     focus: { field, on in
                         if on { typing = field; ui.selectedSlideID = row.id; fresh = nil } else if typing == field { typing = nil; store.endTyping() }
                     },
                     type: { EditSlides.type($0, in: $1, of: p.id) },
                     buttons: { AnyView(EditSlideButtons(presentation: p, slide: row.slide, live: EditSlides.liveSlide(p.id) == row.id, added: added)) })
            .equatable()
    }

    private func added(_ id: UUID?) {
        guard let id else { return }
        ui.selectedSlideID = id
        fresh = id
    }

    private func empty(_ p: Presentation) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("No slides yet.").font(Signal.sans(14)).foregroundStyle(Signal.inkMuted)
            EditButton("Add a slide", icon: "plus") { added(EditSlides.add(after: nil, in: p.id)) }
        }
        .padding(12)
    }

    // MARK: The top

    private var item: PlaylistItem? { store.playlist(target.playlist)?.items.first { $0.id == target.item } }

    private func header(_ p: Presentation) -> some View {
        EditPageHeader(icon: Sidebar.icon(p), name: item.map(store.itemName) ?? p.name, about: Self.kindName(p.kind),
                       unsaved: store.heldCount(in: p.id) > 0, narrow: width < 700, playlist: target.playlist, item: target.item,
                       renaming: $renaming, rename: { rename(p, to: $0) }) { more(p) }
    }

    static func kindName(_ kind: PresentationKind) -> String {
        switch kind {
        case .song: "Song"
        case .message: "Notes"
        case .announcement: "Announcement"
        case .scripture: "Reading"
        case .other: "Slides"
        }
    }

    /// A name given to it for this service alone is changed here alone. Otherwise the song itself is renamed.
    private func rename(_ p: Presentation, to name: String) {
        if let item, item.label != nil, let playlist = target.playlist { EditItems.rename(item.id, in: playlist, to: name) }
        else { RenamableName.rename(p.id, to: name) }
    }

    /// The less common things, out of the way.
    private func more(_ p: Presentation) -> some View {
        Menu {
            if target.item != nil {
                Button(p.kind == .scripture ? "Change the verses…" : "Swap it for another…") { ui.itemPanel = target.item }
                Button("Duplicate in this service") { EditItems.duplicate(target.item, in: target.playlist) }
                Divider()
            }
            Button("Rename") { renaming = true }
            // Its type and its theme change how every slide looks, the one on the screens too, so they wait until it isn't.
            let on = EditSlides.onScreens(p.id)
            if on { Text("Type and theme: not while it is on the screens") }
            Menu("Type") {
                ForEach(PresentationKind.allCases, id: \.self) { k in
                    Button { EditItems.setKind(p.id, k) } label: {
                        if p.kind == k { Label(Self.kindName(k), systemImage: "checkmark") } else { Text(Self.kindName(k)) }
                    }
                }
            }
            .disabled(on)
            Menu("Theme") {
                ThemePicker(presentation: p) { theme in EditSlides.change(p.id) { $0.themeID = theme } }.pickerStyle(.inline)
            }
            .disabled(on)
            Divider()
            if !p.arrangements.isEmpty || (p.kind == .song && WhatWeUse.on(.chords)) { Button("The order it is sung…") { arranging = true } }
            if p.kind == .song {
                Button("Writers and copyright…") { credits = true }
                if WhatWeUse.on(.tracks) || !p.timeline.isEmpty { Button("Timing with a track…") { timing = true } }
            }
            Button("Paste slides at the end") { SlideClipboard.paste(into: p.id, after: nil) }.disabled(!SlideClipboard.canPaste)
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold)).foregroundStyle(Signal.inkMuted)
                .frame(width: 34, height: 34).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("More options").accessibilityLabel("More options")
        .sheet(isPresented: $arranging) { ArrangementSheet(presentationID: p.id) }
        .sheet(isPresented: $timing) { TimingEditor(presentationID: p.id) }
        .popover(isPresented: $credits, arrowEdge: .bottom) { SongCreditsForm(presentation: store.binding(p.id, editing: nil)) }
    }

    // MARK: What to know first

    @ViewBuilder private func notices(_ p: Presentation) -> some View {
        let held = store.heldCount(in: p.id), on = EditSlides.onScreens(p.id)
        if on || held > 0 {
            notice(on ? ScreenUse.liveInk : Signal.warning, on ? "On the screens now" : "Not saved yet",
                   on ? "What you type here waits. The screens change when you press Save." : "Press Save to keep what you typed.") {
                if held > 0 {
                    EditButton("Put it back", height: 32) { store.dropHeldSlides() }.help("Undo what isn’t saved")
                    EditMainButton("Save") { EditSlides.save() }.help("Save (Command S)")
                }
            }
        }
        if let name = Versions.nameIfChanged(p.id) {
            notice(Signal.accent, "In this service twice", "Change it here and this one becomes “\(name)”. The other stays as it is.") {}
        }
        if let note = p.reviewNote {
            notice(Signal.warning, note, "") {
                EditButton("Words checked", height: 32) { if var q = store.presentation(p.id) { q.reviewNote = nil; store.update(q) } }
            }
        }
        if let order = Self.order(p, item?.arrangementID) {
            notice(Signal.inkSubtle, "Sung in this order", order) { EditButton("Change", height: 32) { arranging = true } }
        }
    }

    /// The sections in the order they are sung, when that isn't the order they are written in.
    static func order(_ p: Presentation, _ own: UUID? = nil) -> String? {
        guard let a = p.arrangements.first(where: { $0.id == own }) ?? p.arrangements.first(where: { $0.id == p.arrangementID }), a.groupIDs != p.groups.map(\.id) else { return nil }
        let names = a.groupIDs.compactMap { id in p.groups.first { $0.id == id }?.name }
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }

    private func notice<B: View>(_ tint: Color, _ title: String, _ text: String, @ViewBuilder _ buttons: () -> B) -> some View {
        HStack(spacing: 10) {
            Circle().fill(tint).frame(width: 8, height: 8)
            (Text(title).font(Signal.sans(13, .bold)).foregroundColor(Signal.ink) + Text(text.isEmpty ? "" : "  " + text).font(Signal.sans(13)).foregroundColor(Signal.inkMuted))
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            buttons()
        }
        .padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 44)
        .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(Signal.surfaceHeader))
        .overlay(RoundedRectangle(cornerRadius: Signal.rMD).strokeBorder(tint.opacity(0.5)))
        .padding(.horizontal, 20).padding(.bottom, 8)
    }
}

/// The top of a page: what it is, its name with a pencil, that it is saved, and taking it out of the service.
struct EditPageHeader<More: View>: View {
    var icon: String
    var name: String
    var about: String
    var unsaved = false
    var narrow = false
    var playlist: UUID?
    var item: UUID?
    @Binding var renaming: Bool
    var rename: (String) -> Void
    @ViewBuilder var more: () -> More

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 18)).foregroundStyle(Signal.accent)
            EditName(name: name, editing: $renaming, save: rename)
            Text(about).font(Signal.sans(13)).foregroundStyle(Signal.inkMuted).fixedSize()
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Image(systemName: unsaved ? "circle.fill" : "checkmark").font(.system(size: unsaved ? 8 : 11, weight: .semibold))
                    .foregroundStyle(unsaved ? Signal.warning : Signal.success)
                Text(unsaved ? "Not saved" : "Saved").font(Signal.sans(13, .medium)).foregroundStyle(unsaved ? Signal.warning : Signal.ink)
            }
            .fixedSize()
            if let playlist, let item {
                EditButton(narrow ? "Remove" : "Remove from service") { EditItems.remove(item, from: playlist) }.fixedSize().help("Remove from service")
            }
            more()
        }
        .padding(.horizontal, 20).frame(height: 60)
    }
}

/// The large name at the top of a page, with a pencil to change it.
struct EditName: View {
    var name: String
    @Binding var editing: Bool
    var save: (String) -> Void
    @State private var draft = ""
    @State private var cancelled = false
    @FocusState private var focused: Bool

    var body: some View {
        if editing {
            TextField("Name", text: $draft).textFieldStyle(.plain).font(Signal.display(24))
                .focused($focused)
                .onSubmit { commit() }
                .onExitCommand { cancelled = true; editing = false }
                .onChange(of: focused) { _, f in if !f, editing, !cancelled { commit() } }
                .onAppear {
                    draft = name; cancelled = false
                    DispatchQueue.main.async { focused = true }
                }
                // The page can go while a name is being typed: another item was picked.
                .onDisappear { if editing, !cancelled { commit() } }
                .padding(.horizontal, 8).frame(height: 38)
                .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(Signal.surface))
                .overlay(RoundedRectangle(cornerRadius: Signal.rMD).strokeBorder(Signal.accent, lineWidth: 2))
        } else {
            HStack(spacing: 8) {
                Text(name).font(Signal.display(24)).foregroundStyle(Signal.ink).lineLimit(1).help(HoverName.fits(name) ? name : "Name")
                    .onTapGesture(count: 2) { editing = true }
                Button { editing = true } label: {
                    Image(systemName: "pencil").font(.system(size: 14)).foregroundStyle(Signal.inkMuted).frame(width: 28, height: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Rename").accessibilityLabel("Rename")
            }
        }
    }

    private func commit() {
        editing = false
        let v = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !v.isEmpty, v != name { save(v) }
    }
}

/// One slide: its number and section, its picture, and its words in a box. Drawn again only when what it shows
/// changes, so typing in one slide leaves the rest of a long song alone.
struct EditSlideRow: View, Equatable {
    var row: EditPage.Row
    var presentation: UUID
    var theme: Theme
    var picked: Bool
    var live: Bool
    var waits: Bool
    var held: Bool
    var typing: WordField?
    var fresh: Bool
    var pictureWidth: CGFloat
    @State private var targeted = false
    var pick: () -> Void
    var drop: ([SlideCommand]) -> Bool
    var focus: (WordField, Bool) -> Void
    var type: (String, WordField) -> Void
    var buttons: () -> AnyView

    nonisolated static func == (a: EditSlideRow, b: EditSlideRow) -> Bool {
        a.row == b.row && a.presentation == b.presentation && a.picked == b.picked && a.live == b.live && a.waits == b.waits
            && a.held == b.held && a.typing == b.typing && a.fresh == b.fresh && a.pictureWidth == b.pictureWidth && a.theme == b.theme
    }

    private var title: String { row.name.isEmpty ? "Slide \(row.number)" : row.name }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("\(row.number)").font(Signal.sans(13)).foregroundStyle(Signal.inkSubtle).monospacedDigit()
                Text(title).font(Signal.sans(13, .bold)).foregroundStyle(Signal.ink).lineLimit(1)
                if live { Text(ScreenUse.liveWord).font(Signal.sans(12, .semibold)).foregroundStyle(ScreenUse.liveInk) }
                if !row.slide.enabled { Label("Hidden", systemImage: "eye.slash").font(Signal.sans(12)).foregroundStyle(Signal.warning) }
                if held { Text("Not saved").font(Signal.sans(12)).foregroundStyle(Signal.warning) }
                ForEach(extras, id: \.self) { Text($0).font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle).lineLimit(1) }
                Spacer(minLength: 0)
            }
            HStack(alignment: .top, spacing: 14) {
                picture
                words
            }
            if picked { buttons() }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture { pick() }
    }

    /// What else it does, in a few words, so nothing it does is a surprise.
    private var extras: [String] {
        var out: [String] = []
        if let a = row.slide.audio { out.append("Plays \(a.shortName)") }
        if let s = row.slide.autoAdvance { out.append("Moves on after \(Int(s.rounded())) s") }
        if !row.slide.actions.isEmpty { out.append(row.slide.actions.count == 1 ? "Does 1 other thing" : "Does \(row.slide.actions.count) other things") }
        return out
    }

    private var picture: some View {
        CanvasFit(transparent: true) { SlideCanvas(slide: row.slide, theme: theme, showsSlideMedia: true) }
            .environment(\.isThumbnail, true)
            .frame(width: pictureWidth, height: pictureWidth * 9 / 16)
            .clipShape(RoundedRectangle(cornerRadius: Signal.rSM))
            .overlay(RoundedRectangle(cornerRadius: Signal.rSM).strokeBorder(live ? ScreenUse.liveInk : picked || targeted ? Signal.accent : Signal.line, lineWidth: live || picked || targeted ? 2 : 1))
            .overlay(alignment: .topTrailing) {
                if let m = row.slide.media, MediaCheck.isMissing(m) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(Signal.warning).padding(6).help("Picture missing")
                }
            }
            .opacity(row.slide.enabled ? 1 : 0.4)
            // A picture, video or sound dropped on it goes with the slide, as it does on any other slide in the app.
            .dropDestination(for: SlideCommand.self) { items, _ in drop(items) } isTargeted: { targeted = $0 }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var words: some View {
        let boxes = row.slide.elements.filter { $0.kind == .text }
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(boxes.enumerated()), id: \.element.id) { i, box in
                let field = WordField(slide: row.id, box: box.id)
                WordsBox(text: box.text, size: 16, least: boxes.count == 1 ? pictureWidth * 9 / 16 : 40, waits: waits, takesFocus: fresh && i == 0,
                         name: "\(title), slide \(row.number)" + (boxes.count > 1 ? ", box \(i + 1)" : "") + ", words",
                         changed: { type($0, field) }, focused: { focus(field, $0) })
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(picked ? Signal.surfaceHeader : Signal.surface))
                    .overlay(RoundedRectangle(cornerRadius: Signal.rMD).strokeBorder(picked ? Signal.accent : Signal.line, lineWidth: picked && (typing == field || boxes.count == 1) ? 2 : 1))
            }
            if boxes.isEmpty {
                Text("No words on this slide").font(Signal.sans(13)).foregroundStyle(Signal.inkSubtle)
                    .frame(maxWidth: .infinity, minHeight: pictureWidth * 9 / 16, alignment: .center)
                    .background(RoundedRectangle(cornerRadius: Signal.rMD).strokeBorder(Signal.line))
            }
        }
    }
}

/// Under the picked slide: what can be done with it.
struct EditSlideButtons: View {
    var presentation: Presentation
    var slide: Slide
    var live: Bool
    var added: (UUID?) -> Void
    @Bindable var ui = UIState.shared

    private var pid: UUID { presentation.id }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { main; Spacer(minLength: 8); looks }
            VStack(alignment: .leading, spacing: 8) { HStack(spacing: 8) { main }; HStack(spacing: 8) { looks } }
        }
    }

    @ViewBuilder private var main: some View {
        EditButton("Add a slide", icon: "plus", height: 32) { added(EditSlides.add(after: slide.id, in: pid)) }
        EditButton("Duplicate", icon: "plus.square.on.square", height: 32) { if let id = EditSlides.duplicate(slide.id, in: pid) { ui.selectedSlideID = id } }
        EditButton(slide.enabled ? "Hide" : "Show", icon: slide.enabled ? "eye.slash" : "eye", height: 32) { EditSlides.hide(slide.id, slide.enabled, in: pid) }.disabled(live)
        EditButton("Delete", icon: "trash", height: 32) { ui.selectedSlideID = EditSlides.delete(slide.id, in: pid) }.disabled(live)
            .help(live ? "On the screens now" : "Delete this slide")
    }

    @ViewBuilder private var looks: some View {
        EditButton("Change how it looks", icon: "textformat", height: 32, quiet: true) {
            guard ui.allows(.editSlides) else { return }
            ui.selectedSlideID = slide.id
            ui.editing = true
        }
        Menu {
            Button("What else it does…") { ui.slideOptions = true }
            Divider()
            let section = presentation.movesWholeSections
            Button(section ? "Move this section up" : "Move up") { EditSlides.move(slide.id, later: false, in: pid) }
                .disabled(EditSlides.moved(slide.id, later: false, in: presentation) == nil)
            Button(section ? "Move this section down" : "Move down") { EditSlides.move(slide.id, later: true, in: pid) }
                .disabled(EditSlides.moved(slide.id, later: true, in: presentation) == nil)
            Divider()
            Button("Copy") { _ = SlideClipboard.copy([slide.id], from: pid) }
            Button("Paste under this") { if let last = SlideClipboard.paste(into: pid, after: slide.id).last { ui.selectedSlideID = last } }
                .disabled(!SlideClipboard.canPaste)
            if !slide.elements.contains(where: { $0.kind == .text }) {
                Button("Add words") { EditSlides.changeSlide(slide.id, in: pid) { $0.elements.append(SlideElement(text: "")) } }
            }
            if let m = slide.media { Button("Take off \(m.shortName)") { EditSlides.changeSlide(slide.id, in: pid) { $0.media = nil } } }
            if let a = slide.audio { Button("Take off \(a.shortName)") { EditSlides.changeSlide(slide.id, in: pid) { $0.audio = nil } } }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).foregroundStyle(Signal.inkMuted)
                .frame(width: 28, height: 32).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("More").accessibilityLabel("More for this slide")
        .popover(isPresented: $ui.slideOptions, arrowEdge: .bottom) {
            ScrollView { SlideExtras(presentation: pid, slide: slide.id).padding(16) }.frame(width: 380).frame(maxHeight: 520)
        }
    }
}

/// The changes a page makes to an item of the service.
@MainActor
enum EditItems {
    static var store: Store { Store.shared }

    static func change(_ item: UUID, in playlist: UUID, _ body: (inout PlaylistItem) -> Void) {
        guard UIState.shared.allows(.editPlaylist) else { return }
        Store.byHand {
            store.editShow { s in
                guard let a = s.playlists.firstIndex(where: { $0.id == playlist }),
                      let b = s.playlists[a].items.firstIndex(where: { $0.id == item }) else { return }
                body(&s.playlists[a].items[b])
            }
        }
    }

    /// The name it goes by in this service. Nothing, or its own name again, goes back to its own name.
    static func rename(_ item: UUID, in playlist: UUID, to raw: String) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        change(item, in: playlist) { i in
            i.label = nil
            if !name.isEmpty, name != store.itemName(i) { i.label = name }
        }
    }

    /// Takes an item out of the service and picks the one that takes its place. What it shows stays in the library,
    /// and on the screens if it is there now.
    static func remove(_ item: UUID, from playlist: UUID) {
        let ui = UIState.shared
        guard ui.allows(.editPlaylist), let pl = store.playlist(playlist),
              let i = pl.items.firstIndex(where: { $0.id == item }) else { return }
        let wasOpen = Sidebar.selectedItem(in: pl, ui) == item
        guard !wasOpen || DraftExit.allow() else { return }
        let under = ServiceSections.section(at: i, in: pl.items).dropFirst().map { pl.items[$0].id }
        store.endTyping()
        Store.byHand {
            store.editShow { s in
                if let a = s.playlists.firstIndex(where: { $0.id == playlist }) { s.playlists[a].items.removeAll { $0.id == item } }
            }
        }
        ServiceSections.reveal(under, in: playlist)
        ServiceItems.letGo(pl.items[i], of: playlist)
        guard wasOpen else { return }
        ui.itemPanel = nil
        ui.itemIndex = nil
        // The next one down with a page of its own, else the one above.
        guard let now = store.playlist(playlist)?.items else { return }
        if let next = now[min(i, now.count)...].first(where: ServiceItems.hasPanel) ?? now[..<min(i, now.count)].last(where: ServiceItems.hasPanel) {
            open(next.id, in: playlist)
        }
    }

    /// Opens an item's page.
    static func open(_ item: UUID, in playlist: UUID) {
        let ui = UIState.shared
        guard let pl = store.playlist(playlist), let found = pl.items.first(where: { $0.id == item }), ServiceItems.openPanel(item, in: playlist) else { return }
        if case .presentation = found.kind { ui.itemPanel = nil }
        ui.addTarget = nil
        ui.addedUnder = nil
    }

    static func duplicate(_ item: UUID?, in playlist: UUID?) {
        let ui = UIState.shared
        guard let item, let playlist, ui.allows(.editPlaylist), ui.allows(.editLibrary) else { return }
        store.endTyping()
        ServiceItems.duplicate(item, in: playlist)
    }

    static func setKind(_ id: UUID, _ kind: PresentationKind) {
        guard UIState.shared.allows(.editLibrary), var p = store.presentation(id), p.kind != kind else { return }
        p.kind = kind
        if kind == .announcement, UIState.shared.clockBar { p.loops = true }
        store.update(p)
    }
}
