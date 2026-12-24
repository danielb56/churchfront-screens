// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import Foundation

/// Checks folding a service's sections and moving them (`ServiceSections`).
/// Part of the main regression suite (`BugfixSelfTest`).
extension BugfixSelfTest {
    static func serviceSections(_ check: (String, Bool) -> Void) {
        let store = Store.shared, live = Live.shared, ui = UIState.shared
        let keepPlaylists = store.show.playlists, keepFolded = ui.foldedHeaders
        let keepUI = (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex)

        // Written as letters: a capital is a header, a small letter an item under it.
        var ids: [Character: UUID] = [:]
        func items(_ s: String) -> [PlaylistItem] {
            s.map { c in
                let id = ids[c] ?? UUID(); ids[c] = id
                return PlaylistItem(id: id, kind: c.isUppercase ? .header(String(c)) : .placeholder(String(c)))
            }
        }
        func letters(_ i: [PlaylistItem]) -> String {
            String(i.map { x in switch x.kind { case .header(let n), .placeholder(let n): Character(n); default: "?" } })
        }
        let all = items("xAabBcCde")
        func folded(_ s: String) -> Set<UUID> { Set(s.compactMap { ids[$0] }) }
        func shown(_ f: String) -> String { letters(ServiceSections.rows(all, folded: folded(f)).map { all[$0] }) }
        /// The service after the row holding `c` is dropped above the row holding `above` (nil: at the foot).
        func drag(_ c: Character, above: Character?, folded f: String = "", alone: Bool = false) -> String {
            let rows = shown(f).map { $0 }
            let from = rows.firstIndex(of: c)!, to = above.map { rows.firstIndex(of: $0)! } ?? rows.count
            return letters(ServiceSections.moved(all, folded: folded(f), from: IndexSet(integer: from), to: to, alone: alone))
        }

        check("sections.range", ServiceSections.section(at: 1, in: all) == 1..<4 && ServiceSections.section(at: 6, in: all) == 6..<9
              && ServiceSections.section(at: 2, in: all) == 2..<3)
        check("sections.fold", shown("") == "xAabBcCde" && shown("A") == "xABcCde" && shown("ABC") == "xABC")

        // A header brings its section, open or folded, and never splits another.
        check("sections.dragDown", drag("A", above: "C") == "xBcAabCde" && drag("A", above: nil) == "xBcCdeAab")
        check("sections.dragUp", drag("C", above: "A") == "xCdeAabBc" && drag("B", above: "A") == "xBcAabCde")
        check("sections.dragInto", drag("A", above: "c") == "xBcAabCde" && drag("C", above: "b") == "xCdeAabBc")
        check("sections.dragFolded", drag("A", above: "C", folded: "AB") == "xBcAabCde" && drag("C", above: "B", folded: "ABC") == "xAabCdeBc")
        check("sections.dragNowhere", drag("A", above: "a") == "xAabBcCde" && drag("A", above: "B") == "xAabBcCde" && drag("A", above: "x") == "xAabBcCde")
        // An item still moves by itself, and goes last in a folded section it is dropped under.
        check("sections.dragItem", drag("c", above: "b") == "xAacbBCde" && drag("d", above: "B", folded: "A") == "xAabdBcCe"
              && drag("x", above: nil, folded: "C") == "AabBcCdex")
        // With Option held a header moves alone, unless that would lose the items it hides.
        check("sections.dragAlone", drag("B", above: "b", alone: true) == "xAaBbcCde" && drag("A", above: "C", folded: "A", alone: true) == "xBcAabCde")

        func step(_ c: Character, _ later: Bool) -> String? { ServiceSections.moved(all, header: ids[c]!, later: later).map(letters) }
        check("sections.menu", step("A", true) == "xBcAabCde" && step("C", false) == "xAabCdeBc" && step("A", false) == nil && step("C", true) == nil)

        // In a real service: what is live and what is open keep their place when their section moves.
        let song = Presentation(name: "Sections Test Song", kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: [.text("one"), .text("two")])])
        store.update(song)
        let first = PlaylistItem(kind: .header("First")), a = PlaylistItem(kind: .placeholder("a"))
        let second = PlaylistItem(kind: .header("Second")), sung = PlaylistItem(kind: .presentation(song.id))
        let pl = Playlist(name: "Sections Test Service", items: [first, a, second, sung])
        store.editShow { $0.playlists.append(pl) }
        ui.playlistID = pl.id
        ui.presentationID = song.id
        ui.itemIndex = 3
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: 3, slide: 0), source: "test")
        store.editShow { s in
            if let k = s.playlists.firstIndex(where: { $0.id == pl.id }), let moved = ServiceSections.moved(s.playlists[k].items, header: second.id, later: false) {
                s.playlists[k].items = moved
            }
        }
        check("sections.liveFollows", live.slide?.itemIndex == 1 && ui.itemIndex == 1 && store.playlist(pl.id)?.items.map(\.id) == [second.id, sung.id, first.id, a.id])
        // Folding changes nothing that is live, and Next still goes into a folded section.
        ServiceSections.fold(second.id, true)
        live.perform(.next, source: "test")
        check("sections.nextInside", ui.foldedHeaders.contains(second.id) && live.slide?.index == 1)
        // Something added to a folded section opens it.
        ServiceItems.insert([PlaylistItem(kind: .placeholder("new"))], into: pl.id, after: sung.id)
        check("sections.addedShows", !ui.foldedHeaders.contains(second.id))
        ServiceSections.fold(second.id, true, all: true)
        let both = ui.foldedHeaders.isSuperset(of: [first.id, second.id])
        ServiceSections.fold(first.id, false, all: true)
        check("sections.all", both && ui.foldedHeaders.isDisjoint(with: [first.id, second.id]))

        // Claude moves a section by its header, never into another one, and folds by name.
        func tool(_ i: [String: Any]) -> Bool { (try? AssistantTools.editPlaylist(i.merging(["playlist": pl.id.uuidString]) { $1 })) != nil }
        func order() -> [UUID]? { store.playlist(pl.id)?.items.map(\.id).filter([first.id, a.id, second.id, sung.id].contains) }
        let moved = tool(["move": "First", "section": true, "before": "Second"]), front = order()
        let back = tool(["move": "First", "section": true, "after": "Second"]), end = order()
        check("sections.tool", moved && front == [first.id, a.id, second.id, sung.id] && back && end == [second.id, sung.id, first.id, a.id])
        check("sections.toolRefuses", !tool(["move": "a", "section": true, "before": "Second"]) && !tool(["fold": "a"]) && order() == end)
        let folds = tool(["fold": "First"]), one = ui.foldedHeaders.contains(first.id) && !ui.foldedHeaders.contains(second.id)
        let opens = tool(["unfold": "all"])
        check("sections.toolFolds", folds && one && opens && ui.foldedHeaders.isDisjoint(with: [first.id, second.id]) && order() == end)

        // The strip that says what runs by itself, and its drawer tab, show only when asked for.
        let keepBar = ui.clockBar, keepMode = ui.mode, keepBottom = ui.bottom
        ui.mode = .program; ui.clockBar = false
        let without = UIState.Bottom.visible.contains(.clock)
        ui.clockBar = true; ui.bottom = .clock; ui.clockPanel = true
        let with = UIState.Bottom.visible.contains(.clock)
        ui.clockBar = false
        check("clock.barHidden", !without && with && ui.bottom != .clock && !ui.clockPanel)
        ui.mode = keepMode; ui.clockBar = keepBar; ui.bottom = keepBottom

        live.perform(.clearAll, source: "test")
        ui.foldedHeaders = keepFolded
        store.delete(song.id)
        store.editShow { $0.playlists = keepPlaylists }
        (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex) = keepUI
    }
}
#endif
