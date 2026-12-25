import SwiftUI

/// A service's sections: a header and the items under it, up to the next header. The service list folds a section
/// to its header, and a header dragged takes its section with it. Folding is only how the list looks on this Mac:
/// Next, the slides beside it and the service itself are the same either way.
enum ServiceSections {
    /// The items of the section a header starts, itself first. Just the item for anything else.
    static func section(at i: Int, in items: [PlaylistItem]) -> Range<Int> {
        guard items.indices.contains(i), items[i].isHeader else { return i..<(i + 1) }
        return i..<(items.indices.first { $0 > i && items[$0].isHeader } ?? items.count)
    }

    /// The rows the list shows, by their place in the service: every header, and the items of open sections. Items
    /// above the first header always show.
    static func rows(_ items: [PlaylistItem], folded: Set<UUID>) -> [Int] {
        var hidden = false
        return items.indices.filter { i in
            if items[i].isHeader { hidden = folded.contains(items[i].id); return true }
            return !hidden
        }
    }

    /// The service after rows were dragged. `to` is the row they were dropped above, counted in the rows shown.
    ///
    /// A header takes its section along, and never lands inside another one: dropped among a section's items, it
    /// goes past that section, the way it was dragged. An item dropped under a folded header goes last in it.
    /// `alone` moves a header without its items, when they are showing.
    static func moved(_ items: [PlaylistItem], folded: Set<UUID>, from: IndexSet, to: Int, alone: Bool = false) -> [PlaylistItem] {
        let rows = rows(items, folded: folded)
        let picked = from.filter { rows.indices.contains($0) }.map { rows[$0] }
        guard let first = picked.first else { return items }
        var target = rows.indices.contains(to) ? rows[to] : items.count
        var taken = IndexSet(picked)
        if picked.contains(where: { items[$0].isHeader && !(alone && !folded.contains(items[$0].id)) }) {
            for i in picked { taken.insert(integersIn: section(at: i, in: items)) }
            let edges = items.indices.filter { items[$0].isHeader } + [items.count]
            target = (target > first ? edges.first { $0 >= target } : edges.last { $0 <= target }) ?? edges[0]
        }
        var out = items
        out.move(fromOffsets: taken, toOffset: target)
        return out
    }

    /// The service with a header's section one section earlier or later. Nil at the ends.
    static func moved(_ items: [PlaylistItem], header: UUID, later: Bool) -> [PlaylistItem]? {
        guard let i = items.firstIndex(where: { $0.id == header }), items[i].isHeader else { return nil }
        let own = section(at: i, in: items)
        let target: Int
        if later {
            guard own.upperBound < items.count else { return nil }
            target = section(at: own.upperBound, in: items).upperBound
        } else {
            guard let before = items.indices.last(where: { $0 < i && items[$0].isHeader }) else { return nil }
            target = before
        }
        var out = items
        out.move(fromOffsets: IndexSet(own), toOffset: target)
        return out
    }

    // MARK: Folding

    /// Folds a header's section, or opens it. `all` does every header of its service.
    @MainActor static func fold(_ header: UUID, _ on: Bool, all: Bool = false) {
        let ui = UIState.shared, services = Store.shared.show.playlists
        let headers = Set(services.flatMap { $0.items.filter(\.isHeader).map(\.id) })
        let own = all ? Set(services.first { $0.items.contains { $0.id == header } }?.items.filter(\.isHeader).map(\.id) ?? []) : [header]
        // Headers that are gone from every service are forgotten.
        ui.foldedHeaders = (on ? ui.foldedHeaders.union(own) : ui.foldedHeaders.subtracting(own)).intersection(headers)
    }

    /// Opens the sections that hold these items, so what was just put in a service is seen.
    @MainActor static func reveal(_ ids: [UUID], in playlist: UUID) {
        guard !UIState.shared.foldedHeaders.isEmpty, let items = Store.shared.playlist(playlist)?.items else { return }
        for id in ids {
            guard let i = items.firstIndex(where: { $0.id == id }), !items[i].isHeader,
                  let h = items[..<i].last(where: \.isHeader), UIState.shared.foldedHeaders.contains(h.id) else { continue }
            fold(h.id, false)
        }
    }
}
