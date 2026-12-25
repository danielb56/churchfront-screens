import SwiftUI

/// Edit's right column: what can go in the service. The library's songs, the pictures and videos, the Bible, and notes
/// and other slides. A + puts one where the line under the search box says, and any of them can be dragged there.
struct EditColumn: View {
    @Bindable var ui = UIState.shared
    var store = Store.shared
    @State private var changes = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(UIState.AddTab.allCases, id: \.self) { tab($0) }
            }
            .padding(.horizontal, 6).frame(height: 44)
            .overlay(alignment: .bottom) { Hairline() }
            switch ui.addTab {
            case .songs: EditSlidesList(tab: .songs, kinds: [.song], foot: { AnyView(foot { EditMainButton("New song", icon: "plus") { new(.song) } }) }).id(ui.addTab)
            case .pictures: EditPicturesList(foot: { AnyView(foot { chooseFile }) })
            case .bible: EditBible(foot: { inside in AnyView(foot { inside }) })
            case .notes: EditNotes(foot: { inside in AnyView(foot { inside }) }, blank: { new(.other) })
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Signal.surface)
    }

    private func tab(_ t: UIState.AddTab) -> some View {
        let on = ui.addTab == t
        return Button { ui.addTab = t } label: {
            Text(t.rawValue).font(Signal.sans(13, .semibold)).foregroundStyle(on ? Signal.ink : Signal.inkMuted).lineLimit(1).fixedSize()
                .padding(.horizontal, 9).frame(maxHeight: .infinity)
                .overlay(alignment: .bottom) { if on { Rectangle().fill(Signal.accent).frame(height: 3) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).frame(maxWidth: .infinity).accessibilityAddTraits(on ? .isSelected : [])
    }

    /// The bottom of every list: what makes a new one, the whole library, and what was changed today.
    private func foot<B: View>(@ViewBuilder _ main: () -> B) -> some View {
        HStack(spacing: 4) {
            main()
            Spacer(minLength: 0)
            Menu {
                Button("The whole library", systemImage: "books.vertical") { ui.sidebar = .library }
                Button("All media, folders and cameras", systemImage: "photo.on.rectangle") { ui.simpleMediaOpen = true }
                Divider()
                Button("What was changed today", systemImage: "clock.arrow.circlepath") { changes = true }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold)).foregroundStyle(Signal.inkMuted).frame(width: 30, height: 34).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("More").accessibilityLabel("More")
            .popover(isPresented: $changes, arrowEdge: .top) { ChangesPanel().frame(width: 340, height: 380) }
        }
        .padding(.horizontal, 14).frame(height: 58)
        .overlay(alignment: .top) { Hairline() }
    }

    private var chooseFile: some View {
        EditMainButton("Choose a file", icon: "folder") {
            let files = EditItems.chooseFiles(several: true)
            guard !files.isEmpty else { return }
            EditSlides.keep(files)
            EditAdd.add(files.map { EditAdd.item($0) })
        }
    }

    /// Something new goes in the service where a + would put it. With the library open it is only made there.
    private func new(_ kind: PresentationKind) {
        if ui.sidebar == .playlists, EditAdd.spot() != nil { ui.serviceRequest = .new(kind) } else { NewItems.presentation(kind) }
    }
}

/// The one filled button at the foot of the column.
struct EditMainButton: View {
    var title: String
    var icon: String?
    var action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false
    init(_ title: String, icon: String? = nil, action: @escaping () -> Void) { self.title = title; self.icon = icon; self.action = action }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)) }
                Text(title).font(Signal.sans(13, .bold)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(Signal.onAction).padding(.horizontal, 16).frame(height: 36)
            .background(Capsule().fill(hovering && enabled ? Signal.actionHover : Signal.action))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).opacity(enabled ? 1 : 0.4).onHover { hovering = $0 }
    }
}

/// The column's search box. Find, in the Edit menu, puts the cursor in it. With `several`, a list pasted in keeps
/// its lines, and the box grows to show them; Return still submits.
struct EditSearch: View {
    var prompt: String
    @Binding var text: String
    var several = false
    var submit: () -> Void = {}
    var ui = UIState.shared
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: several ? .firstTextBaseline : .center, spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Signal.inkSubtle)
            TextField(prompt, text: $text, axis: several ? .vertical : .horizontal).lineLimit(several ? 1...10 : 1...1)
                .textFieldStyle(.plain).font(Signal.sans(14)).focused($focused)
                .onSubmit(submit)
                .onExitCommand { if text.isEmpty { focused = false } else { text = "" } }
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Signal.inkSubtle) }
                    .buttonStyle(.plain).help("Clear").accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 11).padding(.vertical, several ? 9 : 0).frame(minHeight: 36, maxHeight: several ? nil : 36)
        .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(Signal.surfaceHeader))
        .overlay(RoundedRectangle(cornerRadius: Signal.rMD).strokeBorder(focused ? Signal.accent : Signal.lineStrong, lineWidth: focused ? 2 : 1))
        .onAppear { if ui.addSearch != Self.answered { focus() } }
        .onChange(of: ui.addSearch) { _, _ in focus() }
    }

    /// The last request for the cursor that was met, so opening another list by hand doesn't take it.
    private static var answered = 0
    private func focus() {
        Self.answered = ui.addSearch
        DispatchQueue.main.async { focused = true }
    }
}

extension EditAdd {
    /// A picture or video as a new item of a service.
    static func item(_ m: MediaRef) -> PlaylistItem {
        var c = m
        c.id = UUID()
        return PlaylistItem(kind: .media(c))
    }

    /// The + at the right of a row.
    static func plus(_ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "plus").font(.system(size: 14, weight: .medium)).foregroundStyle(Signal.accent).frame(width: 30, height: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Add to the service").accessibilityLabel("Add \(name) to the service")
    }

    /// The presentations in the service on show.
    static func inService(_ ui: UIState = .shared, _ store: Store = .shared) -> Set<UUID> {
        Set((store.playlist(ui.playlistID) ?? store.currentPlaylist)?.items.compactMap { i in
            if case .presentation(let id) = i.kind { return id }
            return nil
        } ?? [])
    }

    /// A reading of these verses to put in the service: the one the library has already with the same words, or a new one.
    static func reading(_ passages: [Bible.Passage], bible: Bible, verseNumbers: Bool) -> UUID {
        let store = Store.shared
        var made = bible.presentation(passages, verseNumbers: verseNumbers)
        let words = ScriptureItem.texts(made)
        if let same = store.presentations.first(where: { $0.kind == .scripture && $0.name == made.name && ScriptureItem.texts($0) == words }) { return same.id }
        let names = store.presentations.map(\.name)
        if names.contains(made.name) { made.name = Versions.numbered(made.name, among: names) }
        store.update(made)
        return made.id
    }

    /// Puts every reading that was found in the service, in order: an item each, and one step for Undo.
    @discardableResult
    static func verses(_ readings: [VerseList.Line], verseNumbers: Bool) -> [UUID] {
        let ui = UIState.shared
        let found = readings.compactMap { r in r.found.map { (r.bible, $0) } }
        guard !found.isEmpty, spot() != nil, ui.allows(.editPlaylist), ui.allows(.editLibrary) else { return [] }
        return Store.byHand { add(found.map { PlaylistItem(kind: .presentation(reading($0.1, bible: $0.0, verseNumbers: verseNumbers))) }) }
    }

    /// Pasted words as the slides of a set of notes: a heading, its points under it, and a blank line before the next.
    /// A line alone is the heading of what comes after it. A paragraph with no heading goes under the notes' own name.
    static func noteSlides(_ text: String, name: String) -> [[String: Any]] {
        let blocks = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .split(whereSeparator: \.isEmpty).map(Array.init)
        var out: [[String: Any]] = [], waiting: String?
        func bulleted(_ s: String) -> Bool { s.first.map { "•▪●-–*".contains($0) } ?? false }
        for (i, b) in blocks.enumerated() {
            let title = name.isEmpty ? "Notes" : name
            if let heading = waiting {
                waiting = nil
                out.append(["heading": heading, "points": b, "plain": b.count == 1 && !bulleted(b[0])])
            } else if b.count == 1 {
                if i + 1 < blocks.count, b[0].count <= StreamNotes.headingLimit, !bulleted(b[0]) { waiting = b[0] }
                else { out.append(["heading": title, "points": b, "plain": !bulleted(b[0])]) }
            } else if bulleted(b[0]) {
                out.append(["heading": title, "points": b])
            } else {
                out.append(["heading": b[0], "points": Array(b.dropFirst())])
            }
        }
        return out
    }

    /// Makes notes from pasted words, puts them in the service and opens them.
    @discardableResult
    static func notes(_ text: String, name raw: String) throws -> UUID? {
        let ui = UIState.shared, store = Store.shared
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let slides = noteSlides(text, name: name)
        guard !slides.isEmpty, ui.allows(.editLibrary), ui.allows(.editPlaylist), DraftExit.allow() else { return nil }
        let place = ui.sidebar == .playlists ? spot() : nil
        let before = Set(store.presentations.map(\.id))
        _ = try NotesTools.make(["name": name.isEmpty ? "Notes" : name, "slides": slides])
        guard let made = store.presentations.first(where: { !before.contains($0.id) })?.id else { return nil }
        if let place, let item = add([PlaylistItem(kind: .presentation(made))], at: place).first { EditItems.open(item, in: place.playlist) }
        return made
    }
}

/// Under the search box: where a + puts things.
struct EditAddLine: View {
    var before = ""
    var drags = true
    var body: some View {
        Text(before + EditAdd.line(EditAdd.spot(), drags: drags)).font(Signal.sans(12)).foregroundStyle(Signal.inkMuted)
            .lineLimit(2).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The library's songs, or its notes and other slides, each with a +.
struct EditSlidesList: View {
    var tab: UIState.AddTab
    var kinds: [PresentationKind]
    var foot: () -> AnyView
    var ui = UIState.shared
    var store = Store.shared
    @State private var query = ""

    var body: some View {
        let found = ServiceAddPicker.hits(store.presentations, kinds: kinds, query: query)
        let here = EditAdd.inService()
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                EditSearch(prompt: tab == .songs ? "Find a song by its name or words" : "Find notes or slides", text: $query) {
                    // Return adds the first one found, ready for the next search.
                    if !query.isEmpty, let first = found.first?.presentation { add(first); query = "" }
                }
                EditAddLine()
            }
            .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 8)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(found, id: \.presentation.id) { hit in
                        let p = hit.presentation
                        EditSlidesListRow(id: p.id, name: p.name, icon: Sidebar.icon(p), here: here.contains(p.id), line: hit.line) { add(p) }.equatable()
                    }
                    if found.isEmpty {
                        Text(query.isEmpty ? (tab == .songs ? "No songs yet." : "No notes yet.") : "Nothing found for “\(query)”.")
                            .font(Signal.sans(13)).foregroundStyle(Signal.inkSubtle).padding(.vertical, 16)
                    }
                }
                .padding(.horizontal, 14)
            }
            .frame(maxHeight: .infinity)
            foot()
        }
    }

    private func add(_ p: Presentation) { EditAdd.add([PlaylistItem(kind: .presentation(p.id))]) }
}

struct EditSlidesListRow: View, Equatable {
    var id: UUID
    var name: String
    var icon: String
    var here: Bool
    /// The line it was found by, when that was its words and not its name.
    var line: String? = nil
    var add: () -> Void
    @State private var hovering = false

    nonisolated static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.name == b.name && a.icon == b.icon && a.here == b.here && a.line == b.line }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 13)).foregroundStyle(Signal.inkSubtle).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(Signal.sans(14)).foregroundStyle(Signal.ink).lineLimit(1)
                if let line { Text(line).font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle).lineLimit(1) }
            }
            Spacer(minLength: 4)
            if here { Text("In this service").font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle).fixedSize() }
            EditAdd.plus(name, add)
        }
        .frame(height: line == nil ? 38 : 50)
        .background(hovering ? Signal.surfaceRaised.opacity(0.5) : .clear)
        .overlay(alignment: .bottom) { Hairline().opacity(0.6) }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .draggable(id.uuidString) { CommandChip(title: name, icon: icon) }
        .contextMenu {
            Button("Add to the service", action: add)
            Button("Open it in the library") { openInLibrary() }
        }
        .help(name)
    }

    private func openInLibrary() {
        let ui = UIState.shared
        guard DraftExit.allow() else { return }
        ui.sidebar = .library
        ui.editing = false
        ui.itemPanel = nil
        ui.itemIndex = nil
        ui.presentationID = id
    }
}

/// The media bin's pictures and videos, newest first. With a picture's or video's page open, pressing one puts it in
/// that one's place.
struct EditPicturesList: View {
    var foot: () -> AnyView
    var ui = UIState.shared
    var store = Store.shared
    @State private var query = ""

    /// Newest first: the bin keeps them in the order they were added.
    static func matches(_ all: [MediaRef], query: String) -> [MediaRef] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return all.reversed().filter { ($0.kind == .image || $0.kind == .video) && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q)) }
    }

    var body: some View {
        let found = Self.matches(store.show.media, query: query)
        let open = EditItems.openMedia
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                EditSearch(prompt: "Find a picture or video", text: $query)
                if let open {
                    Text("Newest first. Press one to swap it for “\(open.name)”, or + to add it").font(Signal.sans(12)).foregroundStyle(Signal.inkMuted)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                } else { EditAddLine(before: "Newest first. ") }
            }
            .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 8)
            GeometryReader { geo in
                let wide = max(80, (geo.size.width - 28 - 12) / 2)
                ScrollView {
                    LazyVGrid(columns: [GridItem(.fixed(wide), spacing: 12), GridItem(.fixed(wide))], alignment: .leading, spacing: 12) {
                        ForEach(found) { m in tile(m, wide, swaps: open != nil) }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 2)
                    if found.isEmpty {
                        Text(query.isEmpty ? "No pictures or videos yet. Choose a file to start." : "Nothing found for “\(query)”.")
                            .font(Signal.sans(13)).foregroundStyle(Signal.inkSubtle).padding(16)
                    }
                }
            }
            foot()
        }
    }

    private func tile(_ m: MediaRef, _ wide: CGFloat, swaps: Bool) -> some View {
        EditPictureTile(media: m, wide: wide, swaps: swaps,
                        press: { if let open = EditItems.openMedia { EditItems.swap(open.item, in: open.playlist, to: m) } else { add(m) } },
                        add: { add(m) })
    }

    private func add(_ m: MediaRef) { EditAdd.add([EditAdd.item(m)]) }
}

struct EditPictureTile: View {
    var media: MediaRef
    var wide: CGFloat
    var swaps: Bool
    var press: () -> Void
    var add: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            EditThumb(media: media, width: wide, radius: Signal.rMD)
                .overlay(RoundedRectangle(cornerRadius: Signal.rMD).strokeBorder(hovering ? Signal.accent : Signal.line, lineWidth: hovering ? 2 : 1))
                .contentShape(Rectangle())
                .onTapGesture(perform: press)
                .help(swaps ? "Swap to this one" : "Add to the service")
                .accessibilityHidden(false).accessibilityElement().accessibilityLabel(media.shortName)
                .accessibilityAddTraits(.isButton).accessibilityAction { press() }
            HStack(spacing: 6) {
                Image(systemName: Sidebar.icon(media.kind)).font(.system(size: 11)).foregroundStyle(Signal.inkSubtle)
                Text(media.shortName).font(Signal.sans(12, .medium)).foregroundStyle(Signal.ink).lineLimit(1).help(media.shortName)
                Spacer(minLength: 0)
                EditAdd.plus(media.shortName, add)
            }
            .frame(width: wide)
        }
        .onHover { hovering = $0 }
        .slideCommand(SlideCommand(title: media.shortName, media: media))
        .contextMenu {
            if swaps { Button("Swap to this one", action: press) }
            Button("Add to the service", action: add)
        }
    }
}

/// Verses for the service: typed as people say them, a whole list pasted at once, or picked from lists, with a look at
/// what was found first.
struct EditBible: View {
    var foot: (AnyView) -> AnyView
    @State var typed = ""
    var ui = UIState.shared
    var store = Store.shared
    @State private var pick = BibleSheet.lastPick
    @State private var translation = Bible.chosen
    @AppStorage("editVerseNumbers") private var verseNumbers = false

    private var bible: Bible { Bible.named(translation) ?? Bible.kjv }
    private var typing: Bool { !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// The readings asked for: each line typed or pasted, else the one picked.
    private var readings: [VerseList.Line] {
        if typing { return VerseList.read(typed, chosen: bible) }
        guard let p = pick.passage(in: bible) else {
            return [.init(text: "", bible: bible, passages: .failure(Bible.Problem(message: "The \(bible.abbreviation) leaves that out.")))]
        }
        return [.init(text: "", bible: bible, passages: .success([p]))]
    }

    var body: some View {
        let readings = readings
        let ready = readings.filter { $0.found != nil }.count
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                EditSearch(prompt: "Type a verse, or paste a list", text: $typed, several: true) { add(readings) }
                if !typing { BiblePickRow(pick: $pick, bible: bible, stacked: true) }
                HStack(spacing: 10) {
                    Picker("Translation", selection: $translation) {
                        ForEach(Bible.available(), id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden().fixedSize().help("Translation")
                    .onChange(of: translation) { _, short in Bible.choose(short); pick.fit(to: bible) }
                    Toggle("Verse numbers", isOn: $verseNumbers).toggleStyle(.checkbox).font(Signal.sans(13))
                }
                EditAddLine(drags: false)
            }
            .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 8)
            ScrollView { look(readings).padding(.horizontal, 14).padding(.bottom, 14).frame(maxWidth: .infinity, alignment: .leading) }
                .frame(maxHeight: .infinity)
            foot(AnyView(EditMainButton(Self.addTitle(ready, of: readings.count), icon: "plus") { add(readings) }.disabled(ready == 0 || EditAdd.spot() == nil)))
        }
        .onAppear { translation = Bible.chosen; pick.fit(to: bible) }
        .onDisappear { BibleSheet.lastPick = pick }
    }

    /// The button says how many of a list are ready to go in.
    static func addTitle(_ ready: Int, of all: Int) -> String {
        all < 2 || ready == 0 ? "Add to the service" : ready == 1 ? "Add 1 verse" : "Add \(ready) verses"
    }

    private static func count(_ slides: Int) -> String { slides == 1 ? "1 slide" : "\(slides) slides" }

    @ViewBuilder private func look(_ readings: [VerseList.Line]) -> some View {
        if readings.count > 1 {
            VStack(alignment: .leading, spacing: 10) { ForEach(Array(readings.enumerated()), id: \.offset) { _, r in row(r) } }
        } else if let r = readings.first {
            if let problem = r.problem { Text(problem).font(Signal.sans(13)).foregroundStyle(Signal.warning) }
            words(r)
        }
    }

    /// One reading of a list: what it was read as, or why it couldn't be.
    private func row(_ r: VerseList.Line) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: r.found != nil ? "checkmark" : "exclamationmark").font(.system(size: 11, weight: .bold))
                .foregroundStyle(r.found != nil ? Signal.success : Signal.warning).frame(width: 14)
            if let found = r.found {
                Text("\(Text(found.map(\.reference).joined(separator: "; ")).foregroundStyle(Signal.ink)) \(Text(r.bible.abbreviation).foregroundStyle(Signal.inkMuted))")
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Text(Self.count(found.reduce(0) { $0 + r.bible.slides(for: $1, verseNumbers: verseNumbers).count })).font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle).fixedSize()
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.text).foregroundStyle(Signal.ink)
                    Text(r.problem ?? "").foregroundStyle(Signal.warning)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(Signal.sans(13))
        .accessibilityElement(children: .combine)
    }

    /// One reading's words, slide by slide.
    private func words(_ r: VerseList.Line) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array((r.found ?? []).enumerated()), id: \.offset) { _, p in
                let slides = r.bible.slides(for: p, verseNumbers: verseNumbers)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(p.reference) \(Text(r.bible.abbreviation).font(Signal.sans(13)).foregroundStyle(Signal.inkMuted))").font(Signal.sans(13, .bold)).foregroundStyle(Signal.ink)
                        Spacer()
                        Text(Self.count(slides.count)).font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle)
                    }
                    // A long passage is not laid out whole just to be glanced at.
                    ForEach(Array(slides.prefix(12).enumerated()), id: \.offset) { _, s in
                        Text(s.text).font(Signal.sans(13)).foregroundStyle(Signal.inkMuted).fixedSize(horizontal: false, vertical: true)
                    }
                    if slides.count > 12 { Text("and \(slides.count - 12) more").font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle) }
                }
            }
        }
    }

    /// What couldn't be read stays in the box, to be put right.
    private func add(_ readings: [VerseList.Line]) {
        guard !EditAdd.verses(readings, verseNumbers: verseNumbers).isEmpty else { return }
        typed = readings.filter { $0.found == nil }.map(\.text).joined(separator: "\n")
    }
}

/// Notes, announcements and other slides in the library, and new notes from pasted words.
struct EditNotes: View {
    var foot: (AnyView) -> AnyView
    var blank: () -> Void
    @State private var writing = false
    @State private var name = ""
    @State private var text = ""
    @State private var problem: String?

    var body: some View {
        if writing { paste } else {
            EditSlidesList(tab: .notes, kinds: [.message, .announcement, .other], foot: {
                foot(AnyView(HStack(spacing: 6) {
                    EditMainButton("New notes", icon: "plus") { writing = true }
                    EditButton("Blank slides", height: 34, quiet: true, action: blank)
                }))
            })
        }
    }

    private var paste: some View {
        let slides = EditAdd.noteSlides(text, name: name)
        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("New notes").font(Signal.sans(15, .bold))
                TextField("Name, such as the sermon’s title", text: $name).textFieldStyle(.plain).font(Signal.sans(14))
                    .padding(.horizontal, 11).frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(Signal.surfaceHeader))
                    .overlay(RoundedRectangle(cornerRadius: Signal.rMD).strokeBorder(Signal.lineStrong))
                Text("Paste the notes. Put a heading on its own line, its points under it, and a blank line before the next heading.")
                    .font(Signal.sans(12)).foregroundStyle(Signal.inkMuted).fixedSize(horizontal: false, vertical: true)
                TextEditor(text: $text).font(Signal.sans(14)).scrollContentBackground(.hidden).padding(6)
                    .frame(maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(Signal.surfaceHeader))
                    .overlay(RoundedRectangle(cornerRadius: Signal.rMD).strokeBorder(Signal.lineStrong))
                    .accessibilityLabel("Notes")
                Text(problem ?? (slides.isEmpty ? " " : slides.count == 1 ? "Makes 1 slide, or more if it is long" : "Makes \(slides.count) slides, or more if one is long"))
                    .font(Signal.sans(12)).foregroundStyle(problem == nil ? Signal.inkMuted : Signal.warning).lineLimit(2)
            }
            .padding(14)
            foot(AnyView(HStack(spacing: 6) {
                EditMainButton("Make the notes") {
                    do { if try EditAdd.notes(text, name: name) != nil { writing = false; name = ""; text = ""; problem = nil } }
                    catch { problem = error.localizedDescription }
                }
                .disabled(slides.isEmpty)
                EditButton("Cancel", height: 34, quiet: true) { writing = false; problem = nil }
            }))
        }
    }
}
