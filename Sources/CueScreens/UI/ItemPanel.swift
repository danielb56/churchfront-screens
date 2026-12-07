import SwiftUI
import AppKit

/// A service item's panel, opened by its pencil: in the middle of the window, where the slides are. From it the
/// item is swapped for another the library already has, keeping its place in the service, or opened to be
/// changed: a song or slides in the editor, a picture or video in its player settings. A reading opens on its
/// verses, which can be picked again, with the editor a button away for its wording.

// MARK: Opening and swapping

extension ServiceItems {
    /// True for the items that have a panel: a presentation the library still has, a picture or a video.
    static func hasPanel(_ item: PlaylistItem) -> Bool {
        switch item.kind {
        case .presentation(let id): return store.presentation(id) != nil
        case .media(let m): return m.kind == .image || m.kind == .video
        case .header, .placeholder: return false
        }
    }

    /// Opens an item's panel. A presentation is selected as that item, so what is done from the panel is done
    /// to it there. False for an item that has no panel.
    @discardableResult
    static func openPanel(_ item: UUID, in playlist: UUID) -> Bool {
        let ui = UIState.shared
        guard let pl = store.playlist(playlist), let i = pl.items.firstIndex(where: { $0.id == item }), hasPanel(pl.items[i]) else { return false }
        ui.editing = false
        ui.playlistID = playlist
        if case .presentation(let pid) = pl.items[i].kind {
            ui.presentationID = pid
            ui.itemIndex = i
        }
        ui.itemPanel = item
        return true
    }

    /// True while what an item shows is on the screens.
    static func isLive(_ item: UUID, in playlist: UUID) -> Bool {
        guard let found = store.playlist(playlist)?.items.first(where: { $0.id == item }) else { return false }
        let live = Live.shared
        switch found.kind {
        case .presentation(let pid): return live.slide?.presentationID == pid || live.announcement?.presentationID == pid
        case .media(let m): return live.media?.path == m.path
        case .header, .placeholder: return false
        }
    }

    /// Puts another presentation where an item is. The item keeps its place and its id; what belonged to the
    /// old presentation (the arrangement chosen for it, a title given to tell versions apart, being a
    /// duplicate) goes. False when there is nothing to swap.
    @discardableResult
    static func swap(_ item: UUID, in playlist: UUID, to presentation: UUID) -> Bool {
        guard store.presentation(presentation) != nil, let pl = store.playlist(playlist),
              let i = pl.items.firstIndex(where: { $0.id == item }) else { return false }
        guard case .presentation(let old) = pl.items[i].kind, old != presentation else { return false }
        store.editShow { s in
            guard let a = s.playlists.firstIndex(where: { $0.id == playlist }),
                  let b = s.playlists[a].items.firstIndex(where: { $0.id == item }) else { return }
            s.playlists[a].items[b].kind = .presentation(presentation)
            s.playlists[a].items[b].arrangementID = nil
            s.playlists[a].items[b].label = nil
            s.playlists[a].items[b].forksOnEdit = nil
        }
        // The window follows the item when it was on it.
        let ui = UIState.shared
        if ui.playlistID == playlist, ui.itemIndex == i, ui.presentationID == old { ui.presentationID = presentation }
        return true
    }

    /// A picture or video taking another's place. A video taking a video's place plays the way that one was
    /// set to: its sound on or off, and what it does when it ends. Its own fit and trim are its own.
    static func carried(_ new: MediaRef, from old: MediaRef) -> MediaRef {
        guard old.kind == .video, new.kind == .video else { return new }
        var m = new
        m.loop = old.loop
        m.muted = old.muted
        let end = old.adjust?.end
        if end != nil || m.adjust?.end != nil {
            var a = m.adjust ?? MediaAdjust()
            a.end = end
            m.adjust = a
        }
        return m
    }

    /// Puts another picture or video where a media item is, keeping its place and its id.
    @discardableResult
    static func swap(_ item: UUID, in playlist: UUID, toMedia new: MediaRef) -> Bool {
        guard new.kind == .image || new.kind == .video,
              let found = store.playlist(playlist)?.items.first(where: { $0.id == item }) else { return false }
        guard case .media(let old) = found.kind else { return false }
        if new.path == old.path && new.kind == old.kind { return false }
        let m = carried(new, from: old)
        store.editShow { s in
            guard let a = s.playlists.firstIndex(where: { $0.id == playlist }),
                  let b = s.playlists[a].items.firstIndex(where: { $0.id == item }) else { return }
            s.playlists[a].items[b].kind = .media(m)
        }
        return true
    }

    /// Puts an item back as it was before a swap: the item with its id becomes this one again.
    @discardableResult
    static func restore(_ was: PlaylistItem, in playlist: UUID) -> Bool {
        guard let pl = store.playlist(playlist), let i = pl.items.firstIndex(where: { $0.id == was.id }) else { return false }
        var before: UUID?
        if case .presentation(let id) = pl.items[i].kind { before = id }
        store.editShow { s in
            guard let a = s.playlists.firstIndex(where: { $0.id == playlist }),
                  let b = s.playlists[a].items.firstIndex(where: { $0.id == was.id }) else { return }
            s.playlists[a].items[b] = was
        }
        let ui = UIState.shared
        if case .presentation(let id) = was.kind, let before, ui.playlistID == playlist, ui.itemIndex == i, ui.presentationID == before {
            ui.presentationID = id
        }
        return true
    }
}

// MARK: A reading's verses

/// A reading in a service: which verses it was made from, and making it again from others.
@MainActor
enum ScriptureItem {
    static var store: Store { Store.shared }

    /// What a reading was made from.
    struct Source: Equatable {
        var translation: String      // its short name, as the list of translations has it
        var reference: String        // "Genesis 1:1–3"; several passages joined with "; "
        var verseNumbers: Bool
    }

    /// The translation on hand that goes by this short name or abbreviation.
    static func translation(_ abbreviation: String) -> String? {
        let wanted = abbreviation.trimmingCharacters(in: .whitespaces)
        guard !wanted.isEmpty, wanted.count <= 12, !wanted.contains(" ") else { return nil }
        let all = Bible.available()
        if let hit = all.first(where: { $0.caseInsensitiveCompare(wanted) == .orderedSame }) { return hit }
        return all.first(where: { Bible.named($0)?.abbreviation.caseInsensitiveCompare(wanted) == .orderedSame })
    }

    /// Reads back what a reading was made from. The translation is in the brackets that end its name, or the
    /// last word of its first slide; the verses are its groups' names, or its own name. Nil when it isn't
    /// scripture, or none of that reads as a reference any more.
    static func source(of p: Presentation) -> Source? {
        guard p.kind == .scripture else { return nil }
        let firstSlide: String = p.groups.first(where: { !$0.slides.isEmpty })?.slides.first?.plainText ?? ""
        var short: String?
        var plain = p.name
        if p.name.hasSuffix(")"), let open = p.name.lastIndex(of: "(") {
            let inside = String(p.name[p.name.index(after: open)...].dropLast())
            if let match = translation(inside) {
                short = match
                plain = String(p.name[..<open]).trimmingCharacters(in: .whitespaces)
            }
        }
        if short == nil, let word = firstSlide.split(whereSeparator: { $0 == " " || $0 == "\n" }).last {
            short = translation(String(word))
        }
        let chosen: String = short ?? Bible.chosen
        guard let bible = Bible.named(chosen) else { return nil }
        let grouped: String = p.groups.map(\.name).joined(separator: "; ")
        for candidate in [grouped, plain] {
            guard let passages = try? bible.passages(candidate), !passages.isEmpty else { continue }
            var numbered = false
            if let v = passages.first?.verses.first {
                let lead: String = "\(v.verse) " + String(v.text.prefix(8))
                numbered = firstSlide.hasPrefix(lead)
            }
            let reference: String = passages.map(\.reference).joined(separator: "; ")
            return Source(translation: chosen, reference: reference, verseNumbers: numbered)
        }
        return nil
    }

    /// The lists set to a passage, so it can be changed from where it is.
    static func pick(for passage: Bible.Passage) -> BiblePick {
        guard let a = passage.verses.first, let z = passage.verses.last else { return BiblePick() }
        let oneVerse = a.chapter == z.chapter && a.verse == z.verse
        return BiblePick(book: a.book, chapter: a.chapter, verse: a.verse, toChapter: z.chapter, toVerse: z.verse, endFollows: oneVerse)
    }

    /// The words on each slide, group by group.
    static func texts(_ p: Presentation) -> [[String]] { p.groups.map { g in g.slides.map(\.plainText) } }

    /// True when a reading's slides no longer say what its verses make: someone reworded them, split one or
    /// took one out. Also true when its verses can't be read back, as there is nothing to compare with.
    static func changedByHand(_ p: Presentation) -> Bool {
        guard let s = source(of: p), let bible = Bible.named(s.translation),
              let passages = try? bible.passages(s.reference) else { return true }
        return texts(bible.presentation(passages, verseNumbers: s.verseNumbers)) != texts(p)
    }

    /// How many service items, in every service, show a presentation.
    static func uses(of presentation: UUID) -> Int {
        var n = 0
        for pl in store.show.playlists {
            for item in pl.items {
                if case .presentation(let id) = item.kind, id == presentation { n += 1 }
            }
        }
        return n
    }

    /// Changes the verses a service item reads. A reading no other item uses, and that isn't on screen, is
    /// made again where it is. One that is used elsewhere or is on screen is left as it is, and the item gets
    /// a reading of its own: the one the library already has for these verses, or a new one. Returns the
    /// presentation the item now shows.
    @discardableResult
    static func update(_ item: UUID, in playlist: UUID, to passages: [Bible.Passage], bible: Bible, verseNumbers: Bool) -> UUID? {
        guard !passages.isEmpty, let found = store.playlist(playlist)?.items.first(where: { $0.id == item }) else { return nil }
        guard case .presentation(let oldID) = found.kind, let old = store.presentation(oldID) else { return nil }
        var made = bible.presentation(passages, verseNumbers: verseNumbers)
        let wanted = texts(made)
        let name = made.name
        // The library already has this reading, with these words: the item shows that one.
        let already = store.presentations.first(where: { (q: Presentation) -> Bool in
            guard q.id != oldID, q.kind == .scripture, q.name == name else { return false }
            return texts(q) == wanted
        })
        if let same = already {
            ServiceItems.swap(item, in: playlist, to: same.id)
            return same.id
        }
        // A different reading already has the name (its words were changed, or it has verse numbers): this
        // one is numbered, so the library has no two alike in name.
        let others: [String] = store.presentations.filter { $0.id != oldID }.map(\.name)
        if others.contains(name) { made.name = Versions.numbered(name, among: others) }
        let live = Live.shared
        let onScreen = live.slide?.presentationID == oldID || live.announcement?.presentationID == oldID
        store.dropHeldSlide()
        if uses(of: oldID) == 1, !onScreen {
            var p = old
            p.name = made.name
            p.groups = made.groups
            p.arrangements = []
            p.arrangementID = nil
            p.timeline = []
            store.update(p)
            if found.arrangementID != nil {
                store.editShow { s in
                    guard let a = s.playlists.firstIndex(where: { $0.id == playlist }),
                          let b = s.playlists[a].items.firstIndex(where: { $0.id == item }) else { return }
                    s.playlists[a].items[b].arrangementID = nil
                }
            }
            return oldID
        }
        store.update(made)
        ServiceItems.swap(item, in: playlist, to: made.id)
        return made.id
    }
}

// MARK: The panel

/// A question the panel asks before it goes on: the item is on screen, or changes made by hand would go.
struct ItemPanelQuestion {
    var title: String
    var message: String
    var go: String
    var run: () -> Void
}

/// Shows a panel's question. The question is kept while the dialog closes, so its button still has it to run.
private struct AsksFirst: ViewModifier {
    @Binding var asking: Bool
    var question: ItemPanelQuestion?

    func body(content: Content) -> some View {
        content.confirmationDialog(question?.title ?? "", isPresented: $asking) {
            Button(question?.go ?? "Go on") { question?.run() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(question?.message ?? "")
        }
    }
}

struct ItemPanel: View {
    var playlistID: UUID
    var itemID: UUID
    var store = Store.shared
    var ui = UIState.shared

    private var item: PlaylistItem? { store.playlist(playlistID)?.items.first(where: { $0.id == itemID }) }

    var body: some View {
        VStack(spacing: 0) {
            if let item {
                switch item.kind {
                case .presentation(let pid):
                    if let p = store.presentation(pid) {
                        header(icon: Sidebar.icon(p), title: item.label ?? p.name, meta: Self.meta(p))
                        Hairline()
                        if p.kind == .scripture {
                            ScriptureItemPanel(playlistID: playlistID, itemID: itemID, presentation: p)
                        } else {
                            SlidesItemPanel(playlistID: playlistID, itemID: itemID, presentation: p)
                        }
                    } else {
                        gone
                    }
                case .media(let m):
                    header(icon: m.kind == .video ? "film" : "photo", title: m.name, meta: m.kind == .video ? "Video" : "Picture")
                    Hairline()
                    MediaItemPanel(playlistID: playlistID, itemID: itemID, media: m)
                case .header, .placeholder:
                    gone
                }
            } else {
                gone
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Signal.bg)
    }

    /// "Song · 8 slides".
    static func meta(_ p: Presentation) -> String {
        let n = p.groups.reduce(0) { $0 + $1.slides.count }
        return "\(p.kind.title) · \(n) slide\(n == 1 ? "" : "s")"
    }

    private func header(icon: String, title: String, meta: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 16)).foregroundStyle(Signal.inkSubtle)
            Text(title).font(Signal.sans(20, .medium)).foregroundStyle(Signal.ink).lineLimit(1)
            Text(meta).font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle).lineLimit(1)
            Spacer(minLength: 12)
            PillButton(title: "Done") { ui.itemPanel = nil }
                .help("Close this and go back to the slides")
        }
        .padding(.horizontal, 22).frame(height: 60)
    }

    private var gone: some View {
        VStack(spacing: 10) {
            Text("This item is no longer in the service.").font(Signal.sans(14)).foregroundStyle(Signal.inkSubtle)
            PillButton(title: "Done") { ui.itemPanel = nil }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A card in the panel.
struct ItemPanelCard<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Signal.rLG).fill(Signal.surface))
            .overlay(RoundedRectangle(cornerRadius: Signal.rLG).stroke(Signal.line, lineWidth: 1))
    }
}

/// The first slides of a presentation, small, and how many more there are.
struct ItemPanelSlides: View {
    var presentation: Presentation
    var store = Store.shared

    var body: some View {
        let slides = presentation.ordered()
        let theme = store.theme(for: presentation)
        HStack(spacing: 8) {
            ForEach(Array(slides.prefix(3))) { ps in
                CanvasFit(transparent: true) { SlideCanvas(slide: ps.slide, theme: theme, showsSlideMedia: true) }
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .frame(height: 74)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Signal.line, lineWidth: 1))
            }
            if slides.count > 3 {
                Text("+\(slides.count - 3)").font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle)
                    .frame(width: 52, height: 74)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Signal.surfaceRaised))
            }
            if slides.isEmpty {
                Text("No slides yet").font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle)
            }
        }
    }
}

/// The small button that swaps, on the row or tile under the pointer.
struct ItemPanelSwapButton: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text("Swap").font(Signal.sans(11, .bold)).foregroundStyle(Signal.onAction)
                .padding(.horizontal, 12).frame(height: 24)
                .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.action))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Put this one in its place. The service keeps its order.")
    }
}

/// What a swap did, with a way back.
struct ItemPanelSwapNote: View {
    var text: String
    var undo: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(Signal.success)
            Text(text).font(Signal.sans(12)).foregroundStyle(Signal.ink).lineLimit(2)
            PillButton(title: "Undo", height: 24, action: undo).help("Put back what was here")
        }
    }
}

// MARK: A song or slides

struct SlidesItemPanel: View {
    var playlistID: UUID
    var itemID: UUID
    var presentation: Presentation
    var store = Store.shared
    var ui = UIState.shared
    @State private var query = ""
    @State private var hovered: UUID?
    /// The row that is open, showing every slide of its presentation before it is swapped in.
    @State private var opened: UUID?
    /// The last swap made here: what it said, and the item as it was.
    @State private var swapped: (text: String, was: PlaylistItem)?
    @State private var question: ItemPanelQuestion?
    @State private var asking = false

    private var isSong: Bool { presentation.kind == .song }
    /// A song is swapped for a song; other slides for any slides, each with its type beside it.
    private var kinds: [PresentationKind] { isSong ? ServiceAdd.song.kinds : ServiceAdd.slides.kinds }
    private var canSwap: Bool { ui.gate(.editPlaylist) == .open }
    private var canEdit: Bool { ui.gate(.editSlides) == .open }

    /// How many slides a row's preview shows across.
    static let previewColumns = 3

    /// The row that is open after a click on one: the one clicked, or none when it was the open one.
    static func toggled(_ open: UUID?, _ clicked: UUID) -> UUID? { open == clicked ? nil : clicked }

    /// The first words of a presentation, to tell one from another in the list.
    static func firstLine(_ p: Presentation) -> String {
        for g in p.groups {
            for s in g.slides {
                let lines = s.plainText.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                if let line = lines.first(where: { !$0.isEmpty }) { return line }
            }
        }
        return ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Caps(isSong ? "This song" : "These slides")
                ItemPanelCard {
                    HStack(spacing: 14) {
                        ItemPanelSlides(presentation: presentation)
                        Spacer(minLength: 12)
                        VStack(alignment: .trailing, spacing: 6) {
                            PrimaryButton(title: "Edit slides", icon: "pencil", height: Signal.controlLG) { editSlides() }
                                .disabled(!canEdit).opacity(canEdit ? 1 : 0.4)
                            Text(canEdit ? "Change its words, layout and look" : "Show mode has editing slides locked")
                                .font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Caps(isSong ? "Swap for another song" : "Swap for other slides")
                if canSwap {
                    TextField(isSong ? "Search songs and lyrics" : "Search slides and their words", text: $query)
                        .textFieldStyle(.roundedBorder)
                    list
                    if let swapped {
                        ItemPanelSwapNote(text: swapped.text) { undo() }
                    } else {
                        Text("The service keeps its order. What you swap out stays in the library.")
                            .font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle)
                    }
                } else {
                    Text("Show mode has changing the service locked.").font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(22)
        .modifier(AsksFirst(asking: $asking, question: question))
    }

    private var list: some View {
        let found = ServiceAddPicker.matches(store.presentations, kinds: kinds, query: query)
        let items = store.playlist(playlistID)?.items ?? []
        let inService = Set(items.compactMap { item -> UUID? in
            if case .presentation(let id) = item.kind { return id }
            return nil
        })
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(found) { p in
                    row(p, inService: inService.contains(p.id))
                    if opened == p.id { slides(of: p) }
                    Hairline()
                }
                if found.isEmpty {
                    Text(query.trimmingCharacters(in: .whitespaces).isEmpty ? "Nothing in the library yet." : "Nothing matches \"\(query.trimmingCharacters(in: .whitespaces))\".")
                        .font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle).padding(10)
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(Signal.surface))
        .overlay(RoundedRectangle(cornerRadius: Signal.rMD).stroke(Signal.line, lineWidth: 1))
        .frame(maxHeight: .infinity)
    }

    /// A row of the list. A click opens it to show its slides; Swap is on the row under the pointer and on
    /// the open one.
    private func row(_ p: Presentation, inService: Bool) -> some View {
        let here = p.id == presentation.id
        let open = opened == p.id
        let over = (hovered == p.id || open) && !here
        return HStack(spacing: 10) {
            Image(systemName: open ? "chevron.down" : "chevron.right").font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Signal.inkSubtle).frame(width: 10)
            Image(systemName: Sidebar.icon(p)).font(.system(size: 12)).foregroundStyle(Signal.inkSubtle).frame(width: 16)
            Text(p.name).font(Signal.sans(13)).foregroundStyle(Signal.ink).lineLimit(1).frame(width: 240, alignment: .leading)
            Text(Self.firstLine(p)).font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle).lineLimit(1)
            Spacer(minLength: 8)
            if kinds.count > 1 { Text(p.kind.title).font(Signal.sans(10)).foregroundStyle(Signal.inkSubtle) }
            if here {
                Text("Here now").font(Signal.sans(11, .semibold)).foregroundStyle(Signal.success)
            } else if over {
                ItemPanelSwapButton { swap(to: p) }
            } else if inService {
                Text("in this service").font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
            }
        }
        .padding(.horizontal, 10).frame(height: 34)
        .background(hovered == p.id || open ? Signal.surfaceRaised : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { opened = Self.toggled(opened, p.id) }
        .onHover { inside in hovered = inside ? p.id : (hovered == p.id ? nil : hovered) }
        .help(open ? "Click to close" : "Click to see its slides")
    }

    /// Every slide of a presentation, in the order it plays, three across, under its open row.
    private func slides(of p: Presentation) -> some View {
        let all = p.ordered()
        let theme = store.theme(for: p)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: Self.previewColumns)
        return VStack(alignment: .leading, spacing: 8) {
            if all.isEmpty {
                Text("It has no slides yet.").font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                ForEach(all) { ps in slide(ps, theme: theme) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Signal.bg)
    }

    private func slide(_ ps: PlaySlide, theme: Theme) -> some View {
        let label: String = ps.slide.label.isEmpty ? ps.group.name : ps.slide.label
        return VStack(alignment: .leading, spacing: 4) {
            CanvasFit(transparent: true) { SlideCanvas(slide: ps.slide, theme: theme, showsSlideMedia: true) }
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Signal.line, lineWidth: 1))
            HStack(spacing: 6) {
                Text("\(ps.index + 1)").font(Signal.mono(10, .medium)).foregroundStyle(Signal.inkSubtle)
                Circle().fill(ps.group.color.color).frame(width: 6, height: 6)
                Text(label).font(Signal.sans(11, .semibold)).foregroundStyle(Signal.inkMuted).lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .opacity(ps.slide.enabled ? 1 : 0.35)
    }

    private func editSlides() {
        guard let i = store.playlist(playlistID)?.items.firstIndex(where: { $0.id == itemID }) else { return }
        ServiceItems.edit(presentation.id, in: playlistID, at: i)
    }

    private func swap(to p: Presentation) {
        guard ui.allows(.editPlaylist), let was = store.playlist(playlistID)?.items.first(where: { $0.id == itemID }) else { return }
        let old = presentation.name, new = p.name, target = p.id
        let item = itemID, playlist = playlistID
        let go: () -> Void = {
            if ServiceItems.swap(item, in: playlist, to: target) { swapped = (text: "\(new) is in its place. \(old) is still in the library.", was: was) }
        }
        if ServiceItems.isLive(item, in: playlist) {
            question = ItemPanelQuestion(title: "\(old) is on screen now",
                                         message: "The screens keep showing it until you show something else.",
                                         go: "Swap anyway", run: go)
            asking = true
        } else {
            go()
        }
    }

    private func undo() {
        guard let was = swapped?.was, ui.allows(.editPlaylist) else { return }
        ServiceItems.restore(was, in: playlistID)
        swapped = nil
    }
}

// MARK: A reading

struct ScriptureItemPanel: View {
    var playlistID: UUID
    var itemID: UUID
    var presentation: Presentation
    var store = Store.shared
    var ui = UIState.shared
    @State private var translation = Bible.chosen
    @State private var pick = BiblePick()
    @State private var reference = ""
    /// The verses are typed, not picked from the lists.
    @State private var typing = false
    @State private var verseNumbers = false
    /// What the reading in the service was made from; nil when that can't be read back.
    @State private var saved: ScriptureItem.Source?
    @State private var note: String?
    @State private var question: ItemPanelQuestion?
    @State private var asking = false

    private var bible: Bible { Bible.named(translation) ?? Bible.kjv }

    private var lookup: Result<[Bible.Passage], Error> {
        if typing { return Result { try bible.passages(reference) } }
        guard let p = pick.passage(in: bible) else {
            return .failure(Bible.Problem(message: "The \(bible.abbreviation) leaves that out."))
        }
        return .success([p])
    }

    /// What the lists or the typed reference would make.
    private var chosen: ScriptureItem.Source? {
        guard case .success(let passages) = lookup else { return nil }
        let joined: String = passages.map(\.reference).joined(separator: "; ")
        return ScriptureItem.Source(translation: translation, reference: joined, verseNumbers: verseNumbers)
    }

    private var changed: Bool { chosen != nil && chosen != saved }
    private var canUpdate: Bool { changed && ui.gate(.editPlaylist) == .open && ui.gate(.editLibrary) == .open }
    private var canEdit: Bool { ui.gate(.editSlides) == .open }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    Caps("Which verses")
                    ItemPanelCard { chooser }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Caps("The slides themselves")
                    ItemPanelCard {
                        HStack(spacing: 14) {
                            ItemPanelSlides(presentation: presentation)
                            Text(canEdit ? "To reword a verse, break it over two slides or move the words, open the slides."
                                         : "Show mode has editing slides locked.")
                                .font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle)
                                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 300, alignment: .leading)
                            Spacer(minLength: 12)
                            PillButton(title: "Edit scripture slides", height: Signal.controlLG) { editSlides() }
                                .disabled(!canEdit).opacity(canEdit ? 1 : 0.4)
                        }
                    }
                }
            }
            .padding(22)
        }
        .onAppear { load() }
        .onChange(of: presentation) { _, now in
            // Changed from somewhere else (an undo, the editor): the lists follow it.
            if ScriptureItem.source(of: now) != saved { load() }
        }
        .onChange(of: translation) { _, _ in pick.fit(to: bible) }
        .onChange(of: pick) { _, now in
            if !typing, let p = now.passage(in: bible) { reference = p.reference }
        }
        .onChange(of: typing) { _, on in
            // Back at the lists, they start from what was typed when it is one passage.
            if !on, let typed = try? bible.passages(reference), typed.count == 1 { pick = ScriptureItem.pick(for: typed[0]) }
        }
        .modifier(AsksFirst(asking: $asking, question: question))
    }

    private var chooser: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if typing {
                    TextField("John 3:16, Psalm 23, 1 Cor 13:4-7; Matthew 11:28-30", text: $reference)
                        .textFieldStyle(.roundedBorder).font(Signal.sans(14))
                        .onSubmit { if canUpdate { update() } }
                } else {
                    BiblePickRow(pick: $pick, bible: bible)
                }
                Picker("Translation", selection: $translation) {
                    ForEach(Bible.available(), id: \.self) { short in Text(short).tag(short) }
                }
                .labelsHidden().fixedSize()
                .help("The translation these verses are read from")
            }
            HStack(spacing: 16) {
                Picker("How the verses are given", selection: $typing) {
                    Text("Pick").tag(false)
                    Text("Type").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                .help("Pick the book, chapter and verses from lists, or type the reference")
                Toggle("Verse numbers", isOn: $verseNumbers).toggleStyle(.checkbox)
                Text("Each verse is a slide of its own.").foregroundStyle(Signal.inkMuted)
            }
            .font(Signal.bodySm)
            preview.frame(height: 220)
            HStack(spacing: 10) {
                status
                Spacer(minLength: 12)
                if changed, saved != nil {
                    PillButton(title: "Revert") { load() }.help("Put the verses back to what the service has")
                }
                PrimaryButton(title: "Update verses") { update() }
                    .disabled(!canUpdate).opacity(canUpdate ? 1 : 0.4)
                    .help("Make this reading again from these verses")
            }
        }
    }

    @ViewBuilder private var status: some View {
        if changed {
            HStack(spacing: 8) {
                Circle().fill(Signal.warning).frame(width: 7, height: 7)
                Text(saved.map { "Not saved - the service still has \($0.reference)" } ?? "Pick its verses, then press Update verses")
                    .font(Signal.sans(12)).foregroundStyle(Signal.warning).lineLimit(2)
            }
        } else if let note {
            Text(note).font(Signal.sans(12)).foregroundStyle(Signal.inkMuted).lineLimit(2)
        }
    }

    @ViewBuilder private var preview: some View {
        if typing, reference.trimmingCharacters(in: .whitespaces).isEmpty {
            Text("Type a reference. Book names can be short (jn, ps, 1 cor), and several passages go together with a semicolon.")
                .font(Signal.bodySm).foregroundStyle(Signal.inkSubtle)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            switch lookup {
            case .failure(let e):
                Text(e.localizedDescription).font(Signal.bodySm).foregroundStyle(Signal.warning)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            case .success(let passages):
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(passages.enumerated()), id: \.offset) { _, p in verses(p) }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.surfaceSunken))
            }
        }
    }

    private func verses(_ p: Bible.Passage) -> some View {
        let slides = bible.slides(for: p, verseNumbers: verseNumbers)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                LabelText(p.reference, size: 11).foregroundStyle(Signal.accent)
                Spacer()
                Text("\(slides.count) slide\(slides.count == 1 ? "" : "s"), a verse each")
                    .font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
            }
            ForEach(Array(slides.enumerated()), id: \.offset) { i, s in
                HStack(alignment: .top, spacing: 8) {
                    Text("\(i + 1)").font(Signal.mono(11)).foregroundStyle(Signal.inkSubtle).frame(width: 22, alignment: .trailing)
                    Text(s.text).font(Signal.sans(13)).foregroundStyle(Signal.ink).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Sets the lists to the reading the service has.
    private func load() {
        note = nil
        let source = ScriptureItem.source(of: presentation)
        saved = source
        if let s = source, let b = Bible.named(s.translation), let passages = try? b.passages(s.reference), !passages.isEmpty {
            translation = s.translation
            verseNumbers = s.verseNumbers
            reference = s.reference
            if passages.count == 1 {
                pick = ScriptureItem.pick(for: passages[0])
                typing = false
            } else {
                typing = true
            }
            return
        }
        // Its verses can't be read back (it was renamed, or its translation is gone): the lists start where
        // they were last left.
        let b = Bible.named(Bible.chosen) ?? Bible.kjv
        var start = BibleSheet.lastPick
        start.fit(to: b)
        translation = Bible.chosen
        pick = start
        typing = false
        note = "The app can't tell which verses this reading has. Pick them again to change it."
    }

    private func editSlides() {
        guard let i = store.playlist(playlistID)?.items.firstIndex(where: { $0.id == itemID }) else { return }
        ServiceItems.edit(presentation.id, in: playlistID, at: i)
    }

    private func update() {
        guard case .success(let passages) = lookup, ui.allows(.editPlaylist), ui.allows(.editLibrary) else { return }
        let b = bible, numbers = verseNumbers, next = chosen
        let item = itemID, playlist = playlistID
        let go: () -> Void = {
            guard let id = ScriptureItem.update(item, in: playlist, to: passages, bible: b, verseNumbers: numbers),
                  let now = Store.shared.presentation(id) else { return }
            saved = next
            let n = now.groups.reduce(0) { $0 + $1.slides.count }
            note = "\(now.name): \(n) slide\(n == 1 ? "" : "s")."
        }
        var why: [String] = []
        if ServiceItems.isLive(item, in: playlist) {
            why.append("It is on screen now. The screens keep showing it as it is until you show something else.")
        }
        if ScriptureItem.changedByHand(presentation) {
            why.append("Its slides were changed by hand. The new verses make the slides again, without those changes.")
        }
        if why.isEmpty {
            go()
        } else {
            question = ItemPanelQuestion(title: "Update \(presentation.name)?", message: why.joined(separator: " "),
                                         go: "Update verses", run: go)
            asking = true
        }
    }
}

// MARK: A picture or video

struct MediaItemPanel: View {
    var playlistID: UUID
    var itemID: UUID
    var media: MediaRef
    var store = Store.shared
    var ui = UIState.shared
    @State private var query = ""
    @State private var hovered: UUID?
    @State private var editing = false
    @State private var swapped: (text: String, was: PlaylistItem)?
    @State private var question: ItemPanelQuestion?
    @State private var asking = false

    private var canChange: Bool { ui.gate(.editPlaylist) == .open }

    /// How a media item plays, in a line.
    static func summary(_ m: MediaRef) -> String {
        guard m.kind == .video else { return "It stays up until something else is shown." }
        let end: String
        switch m.endBehavior {
        case .loop: end = "loops when it ends"
        case .hold: end = "holds its last frame"
        case .clear: end = "clears when it ends"
        case .next: end = "goes to the next item when it ends"
        }
        return "Sound \(m.muted ? "off" : "on") · \(end)"
    }

    /// The words on the panel, which differ for a picture: it has no sound, trim or ending.
    static func editTitle(_ kind: MediaKind) -> String { kind == .video ? "Edit how it plays" : "Edit how it looks" }
    static func editHint(_ kind: MediaKind) -> String {
        kind == .video ? "Fit, trim, sound, and what happens when it ends" : "How it fits the screen, and its colour"
    }
    static func swapHint(_ kind: MediaKind) -> String {
        kind == .video ? "The new one takes this spot. A video keeps this one's sound and what it does when it ends."
                       : "The new one takes this spot."
    }
    /// What the note says after a swap: the one that left is still in the bin when it came from there.
    static func swapNote(new: String, old: MediaRef, bin: [MediaRef]) -> String {
        let kept = bin.contains { $0.path == old.path && $0.kind == old.kind }
        return kept ? "\(new) is in its place. \(old.name) is still in the media bin." : "\(new) is in its place."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Caps(media.kind == .video ? "This video" : "This picture")
                ItemPanelCard {
                    HStack(spacing: 14) {
                        still(media).frame(width: 132, height: 74)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Signal.line, lineWidth: 1))
                        Text(Self.summary(media)).font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle)
                        Spacer(minLength: 12)
                        VStack(alignment: .trailing, spacing: 6) {
                            PrimaryButton(title: Self.editTitle(media.kind), icon: "pencil", height: Signal.controlLG) {
                                if ui.allows(.editPlaylist) { editing = true }
                            }
                            .disabled(!canChange).opacity(canChange ? 1 : 0.4)
                            Text(canChange ? Self.editHint(media.kind) : "Show mode has changing the service locked")
                                .font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle)
                        }
                    }
                }
            }
            if canChange {
                VStack(alignment: .leading, spacing: 8) {
                    Caps("Swap for another picture or video")
                    TextField("Search the media bin", text: $query).textFieldStyle(.roundedBorder)
                    grid
                    if let swapped {
                        ItemPanelSwapNote(text: swapped.text) { undo() }
                    } else {
                        Text(Self.swapHint(media.kind))
                            .font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .padding(22)
        .sheet(isPresented: $editing) { MediaEditorSheet(media: binding) }
        .modifier(AsksFirst(asking: $asking, question: question))
    }

    private func still(_ m: MediaRef) -> some View {
        Color.black
            .overlay {
                if let image = AdjustedImages.shared.image(m, size: canvasSize, scale: 0.25) {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                }
            }
            .clipped()
    }

    private var grid: some View {
        let found = ServiceMediaPicker.matches(store.show.media, query: query)
        return ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 12)], alignment: .leading, spacing: 12) {
                ForEach(found) { m in tile(m) }
            }
            .padding(1)
            if found.isEmpty {
                Text(query.trimmingCharacters(in: .whitespaces).isEmpty ? "The media bin has no pictures or videos yet." : "Nothing matches \"\(query.trimmingCharacters(in: .whitespaces))\".")
                    .font(Signal.sans(12)).foregroundStyle(Signal.inkSubtle).padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func tile(_ m: MediaRef) -> some View {
        let here = m.path == media.path && m.kind == media.kind
        let over = hovered == m.id && !here
        let edge: Color = here ? Signal.success : (over ? Signal.accent : Signal.line)
        return VStack(spacing: 0) {
            still(m).aspectRatio(16.0 / 9.0, contentMode: .fit)
                .overlay { if over { ItemPanelSwapButton { swap(to: m) } } }
            HStack(spacing: 6) {
                Text(m.name).font(Signal.sans(12)).foregroundStyle(Signal.ink).lineLimit(1)
                Spacer(minLength: 4)
                Text(here ? "here now" : (m.kind == .video ? "video" : "picture"))
                    .font(Signal.sans(10)).foregroundStyle(here ? Signal.success : Signal.inkSubtle)
            }
            .padding(.horizontal, 8).frame(height: 28)
        }
        .background(Signal.surface)
        .clipShape(RoundedRectangle(cornerRadius: Signal.rMD))
        .overlay(RoundedRectangle(cornerRadius: Signal.rMD).stroke(edge, lineWidth: 1))
        .contentShape(Rectangle())
        .onHover { inside in hovered = inside ? m.id : (hovered == m.id ? nil : hovered) }
    }

    /// The item's media for its editor: read and written by the item's id, as the service may have changed
    /// since the panel was drawn.
    private var binding: Binding<MediaRef> {
        let first = media, playlist = playlistID, item = itemID
        return Binding(get: {
            if let now = Store.shared.playlist(playlist)?.items.first(where: { $0.id == item }), case .media(let m) = now.kind { return m }
            return first
        }, set: { v in
            guard UIState.shared.allows(.editPlaylist) else { return }
            Store.shared.editShow { s in
                guard let a = s.playlists.firstIndex(where: { $0.id == playlist }),
                      let b = s.playlists[a].items.firstIndex(where: { $0.id == item }) else { return }
                s.playlists[a].items[b].kind = .media(v)
            }
        })
    }

    private func swap(to m: MediaRef) {
        guard ui.allows(.editPlaylist), let was = store.playlist(playlistID)?.items.first(where: { $0.id == itemID }) else { return }
        let old = media.name
        let note = Self.swapNote(new: m.name, old: media, bin: store.show.media)
        let item = itemID, playlist = playlistID
        let go: () -> Void = {
            if ServiceItems.swap(item, in: playlist, toMedia: m) { swapped = (text: note, was: was) }
        }
        if ServiceItems.isLive(item, in: playlist) {
            question = ItemPanelQuestion(title: "\(old) is on screen now",
                                         message: "The screens keep showing it until you show something else.",
                                         go: "Swap anyway", run: go)
            asking = true
        } else {
            go()
        }
    }

    private func undo() {
        guard let was = swapped?.was, ui.allows(.editPlaylist) else { return }
        ServiceItems.restore(was, in: playlistID)
        swapped = nil
    }
}
