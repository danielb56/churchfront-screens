#if DEBUG
import Foundation

extension BugfixSelfTest {
    /// Drive the real navigation setters and service actions, substituting only the dialog answer.
    static func draftNavigation(_ check: (String, Bool) -> Void) {
        let store = Store.shared, ui = UIState.shared
        let prior = (ui.mode, ui.allEditingTools, ui.sidebar, ui.playlistID, ui.presentationID,
                     ui.itemIndex, ui.selectedSlideID, ui.editing, ui.itemPanel)
        let a = Slide.text("First line"), b = Slide.text("Second line")
        let song = Presentation(name: "Draft check", kind: .song,
                                groups: [SlideGroup(name: "Verse", color: .white, slides: [a, b])])
        let first = PlaylistItem(kind: .presentation(song.id))
        let pl = Playlist(name: "Draft service", items: [first])
        store.update(song)
        store.editShow { $0.playlists.append(pl) }
        var version: UUID?
        defer {
            store.dropHeldSlides()
            DraftExit.testChoice = nil
            store.editShow { $0.playlists.removeAll { $0.id == pl.id } }
            if let version, version != song.id { store.delete(version) }
            store.delete(song.id)
            (ui.mode, ui.allEditingTools, ui.sidebar, ui.playlistID, ui.presentationID,
             ui.itemIndex, ui.selectedSlideID, ui.editing, ui.itemPanel) = prior
        }

        ui.mode = .program
        ui.allEditingTools = false
        ui.sidebar = .playlists
        ServiceItems.duplicate(first.id, in: pl.id)
        ServiceItems.edit(song.id, in: pl.id, at: 1)
        ui.selectedSlideID = a.id
        func type(_ slide: UUID, _ text: String) {
            store.editSlide(slide, in: song.id, held: true) { $0.elements[0].text = text }
        }
        func words(_ id: UUID?) -> [String]? { store.presentation(id)?.groups.first?.slides.map(\.plainText) }
        DraftExit.testChoice = .cancel
        type(a.id, "One")
        ui.selectedSlideID = b.id
        type(b.id, "Two")
        let held = store.heldSlides
        check("draft.sameItem", held?.all == Set([a.id, b.id]) &&
              DraftExit.allowSelection(song.id, playlist: pl.id, item: 1))
        ui.editing = false
        ui.mode = .operate
        ui.presentationID = nil
        ui.playlistID = nil
        ui.sidebar = .library
        let switched = ServiceItems.edit(song.id, in: pl.id, at: 0)
        let opened = ServiceItems.openPanel(first.id, in: pl.id)
        check("draft.cancel", !switched && !opened && ui.editing && ui.mode == .program && ui.sidebar == .playlists
              && ui.presentationID == song.id && ui.playlistID == pl.id && ui.itemIndex == 1
              && ui.selectedSlideID == b.id && ui.itemPanel == nil && held == store.heldSlides)
        let hint = Versions.versionHint(song.id)
        DraftExit.testChoice = .save
        let moved = ServiceItems.edit(song.id, in: pl.id, at: 0)
        if let last = store.playlist(pl.id)?.items.last, case .presentation(let id) = last.kind { version = id }
        check("draft.saveDuplicate", moved && ui.itemIndex == 0 && ui.presentationID == song.id
              && hint?.contains("Draft check 2") == true && version != song.id && words(version) == ["One", "Two"]
              && words(song.id) == ["First line", "Second line"] && store.heldSlides == nil)
        type(a.id, "Changed")
        ui.editing = false
        check("draft.saveOnDone", !ui.editing && words(song.id)?.first == "Changed" && store.heldSlides == nil)
        type(b.id, "Unwanted")
        if let version {
            store.editSlide(a.id, in: version) { $0.notes = "Another item" }
            check("draft.otherItemCommand", store.holds(b.id, in: song.id) &&
                  store.presentation(version)?.groups.first?.slides.first?.notes == "Another item")
        } else { check("draft.otherItemCommand", false) }
        let before = store.heldSlides
        store.heldSlides?.added.insert(UUID())
        let refused = !store.saveHeldSlides() && !DraftExit.allow()
        check("draft.noPartialSave", refused && store.holds(b.id, in: song.id) && words(song.id)?.last == "Second line")
        store.heldSlides = before
        DraftExit.testChoice = .discard
        ui.mode = .operate
        check("draft.discardForShow", ui.mode == .operate && store.heldSlides == nil && words(song.id)?.last == "Second line")
    }
}
#endif
