import CoreTransferable
import SwiftUI

/// Where something added to the service in Edit goes, and putting it there. Everything that adds, from the + beside
/// a heading to the column on the right, asks here, so they all agree and the column can say where it will land.
@MainActor
enum EditAdd {
    struct Spot: Equatable {
        var playlist: UUID
        /// The item it goes under. Nil puts it at the end.
        var after: UUID?
        /// The empty slot it fills.
        var slot: UUID?
        /// The heading it goes under, or the empty slot's name.
        var name: String?
        /// The name of the item it goes right under, when one is picked.
        var under: String?
    }

    /// The empty slot or heading that was picked to add to, else right under the picked item, else the end of the one
    /// section left open, else the end of the service. What is added one after another under a picked item goes in the
    /// order it was added.
    static func spot(_ ui: UIState = .shared, _ store: Store = .shared) -> Spot? {
        guard let pl = store.playlist(ui.playlistID) ?? store.currentPlaylist else { return nil }
        if let target = ui.addTarget, let i = pl.items.firstIndex(where: { $0.id == target }) {
            if pl.items[i].isPlaceholder { return Spot(playlist: pl.id, after: target, slot: target, name: store.itemName(pl.items[i])) }
            return end(of: i, in: pl, store)
        }
        if ui.addTarget != pl.id, let picked = Sidebar.selectedItem(in: pl, ui), let i = pl.items.firstIndex(where: { $0.id == picked }) {
            if pl.items[i].isHeader { return end(of: i, in: pl, store) }
            var under = i
            if let last = ui.addedUnder, last.picked == picked, let j = pl.items.firstIndex(where: { $0.id == last.item }), j > i { under = j }
            return Spot(playlist: pl.id, after: pl.items[under].id, under: store.itemName(pl.items[under]))
        }
        if ui.addTarget == pl.id { return end(of: pl.items.count - 1, in: pl, store) }
        let headers = pl.items.indices.filter { pl.items[$0].isHeader }
        let open = headers.filter { !ui.foldedHeaders.contains(pl.items[$0].id) }
        if headers.count > 1, open.count == 1 { return end(of: open[0], in: pl, store) }
        return end(of: pl.items.count - 1, in: pl, store)
    }

    /// What to add to for the end of a service: its last heading, or the service itself when it has none.
    static func end(of pl: Playlist) -> UUID { pl.items.last(where: \.isHeader)?.id ?? pl.id }

    /// Remembers what was just added under the picked item, so the next thing goes under that.
    static func landed(_ placed: [UUID], in playlist: UUID, _ ui: UIState = .shared, _ store: Store = .shared) {
        guard ui.addTarget == nil, let last = placed.last, let pl = store.playlist(playlist), let picked = Sidebar.selectedItem(in: pl, ui) else { return }
        ui.addedUnder = (picked, last)
    }

    /// The end of the section an item is in.
    private static func end(of i: Int, in pl: Playlist, _ store: Store) -> Spot {
        guard pl.items.indices.contains(i) else { return Spot(playlist: pl.id) }
        guard let header = pl.items[...i].lastIndex(where: \.isHeader) else {
            let last = (pl.items.firstIndex(where: \.isHeader) ?? pl.items.count) - 1
            return Spot(playlist: pl.id, after: pl.items[last].id)
        }
        let section = ServiceSections.section(at: header, in: pl.items)
        return Spot(playlist: pl.id, after: pl.items[section.upperBound - 1].id, name: store.itemName(pl.items[header]))
    }

    /// A heading typed with its letters spaced out ("W O R D"), as one word to be read in a sentence.
    static func joined(_ heading: String) -> String {
        var out: [String] = [], run: [String] = []
        func close() { if run.count > 2 { out.append(run.joined()) } else { out += run }; run = [] }
        for word in heading.split(separator: " ") { if word.count == 1 { run.append(String(word)) } else { close(); out.append(String(word)) } }
        close()
        return out.joined(separator: " ")
    }

    /// The line above the right column's lists that says where a + puts things.
    static func line(_ spot: Spot?, drags: Bool = true) -> String {
        guard let spot else { return "Make a service first, then add to it" }
        if spot.slot != nil { return "Fills the empty slot \(spot.name.map { "“\($0)”" } ?? "")".trimmingCharacters(in: .whitespaces) }
        if let under = spot.under { return "Adds under “\(under)”" + (drags ? ", or drag it where you want it" : "") }
        return "Adds to the end\(spot.name.map { " of \(joined($0))" } ?? "")" + (drags ? ", or drag it where you want it" : "")
    }

    /// Puts items in the service where `spot` says, in order, and brings them into view in the list on the left.
    @discardableResult
    static func add(_ items: [PlaylistItem], at spot: Spot? = nil) -> [UUID] {
        let ui = UIState.shared
        guard ui.allows(.editPlaylist), let spot = spot ?? Self.spot() else { return [] }
        Store.shared.endTyping()     // each press is a step of its own for Undo
        let placed = Store.byHand { ServiceItems.insert(items, into: spot.playlist, after: spot.after, skipExisting: false, filling: spot.slot) }
        // The slot is filled: what is added next goes under the same heading.
        if spot.slot != nil, let first = placed.first, let all = Store.shared.playlist(spot.playlist)?.items,
           let i = all.firstIndex(where: { $0.id == first }) {
            ui.addTarget = all[..<i].last(where: \.isHeader)?.id
        }
        landed(placed, in: spot.playlist)
        if let last = placed.last { ui.serviceScroll = last }
        return placed
    }

    /// Opens the right column on a list, to add to a heading or fill an empty slot.
    static func open(_ tab: UIState.AddTab, for target: UUID?) {
        let ui = UIState.shared
        ui.addTarget = target
        ui.addTab = tab
        ui.addSearch += 1
    }

    /// Things dropped on an empty slot: the first fills it and the rest go under it. Files go in the media bin as well.
    static func fill(_ dropped: [ServiceDrop], slot: UUID, in playlist: UUID) -> Bool {
        let store = Store.shared
        guard UIState.shared.allows(.editPlaylist) else { return false }
        let new = dropped.compactMap { $0.item(store) }
        guard !new.isEmpty else { return false }
        store.endTyping()
        let placed = Store.byHand { ServiceItems.insert(new, into: playlist, after: slot, skipExisting: false, filling: slot) }
        EditSlides.keep(new.compactMap { if case .media(let m) = $0.kind { return m }; return nil })
        return !placed.isEmpty
    }

    /// Things dropped between two rows of the service list. `row` counts the rows that show, so a folded section is
    /// passed over whole. A file from Finder goes in the media bin as well, as one chosen from disk does.
    @discardableResult
    static func drop(_ dropped: [ServiceDrop], at row: Int, in playlist: UUID) -> [UUID] {
        let ui = UIState.shared, store = Store.shared
        guard ui.allows(.editPlaylist), let pl = store.playlist(playlist) else { return [] }
        let new = dropped.compactMap { $0.item(store) }
        guard !new.isEmpty else { return [] }
        let rows = ServiceSections.rows(pl.items, folded: ui.foldedHeaders)
        let at = rows.indices.contains(row) ? rows[row] : pl.items.count
        store.endTyping()
        Store.byHand {
            store.editShow { s in
                guard let i = s.playlists.firstIndex(where: { $0.id == playlist }) else { return }
                for case .media(let m) in new.map(\.kind) where !m.isInput && !s.media.contains(where: { $0.path == m.path }) { s.media.append(m) }
                s.playlists[i].items.insert(contentsOf: new, at: min(at, s.playlists[i].items.count))
            }
        }
        ServiceSections.reveal(new.map(\.id), in: playlist)
        return new.map(\.id)
    }
}

extension MediaRef {
    /// A camera, a network feed, a window or a colour: nothing on disk.
    var isInput: Bool { ![.image, .video, .audio].contains(kind) }
}

/// What can be dropped on the service list: something from the library, a picture or video from the media bin, or a
/// file from Finder.
struct ServiceDrop: Transferable {
    var presentation: UUID?
    var media: MediaRef?

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(importing: { (c: SlideCommand) in
            guard let m = c.media else { throw CocoaError(.fileReadUnsupportedScheme) }
            return ServiceDrop(media: m)
        })
        ProxyRepresentation(importing: { (s: String) in
            guard let id = UUID(uuidString: s) else { throw CocoaError(.fileReadUnsupportedScheme) }
            return ServiceDrop(presentation: id)
        })
    }

    /// It as a new item of a service, or nil when the library no longer has it.
    @MainActor func item(_ store: Store) -> PlaylistItem? {
        if let presentation, store.presentation(presentation) != nil { return PlaylistItem(kind: .presentation(presentation)) }
        guard var m = media else { return nil }
        m.id = UUID()
        return PlaylistItem(kind: .media(m))
    }
}
