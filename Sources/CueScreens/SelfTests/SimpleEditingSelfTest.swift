#if DEBUG
import Foundation

extension BugfixSelfTest {
    static func editingTools(_ check: (String, Bool) -> Void) {
        let ui = UIState.shared
        let old = (ui.mode, ui.allEditingTools, ui.sidebar)
        defer { ui.allEditingTools = old.1; ui.mode = old.0; ui.sidebar = old.2 }
        ui.mode = .program
        ui.allEditingTools = false
        check("editing.simple", ui.simpleEditing && !UIState().allEditingTools)
        let names = ["Also do this", "Automatic timing", "Empty slot", "Fill empty slot", "Add to service", "Show all editing tools"]
        check("editing.shortNames", names.allSatisfy(HoverName.fits))
        let savedDock = (ui.browserOff, ui.bottom)
        check("editing.tabs", UIState.SidebarMode.visible == [.playlists, .library])
        check("editing.quiet", !ui.monitorsVisible && !ui.serviceVisible && !ui.browserVisible)
        ui.toggleBrowser(.media)
        check("editing.media", ui.browserVisible && ui.browserOff == savedDock.0 && ui.bottom == savedDock.1)
        ui.toggleBrowser(.media)
        ui.allEditingTools = true
        check("editing.fullTabs", UIState.SidebarMode.visible == UIState.SidebarMode.allCases)
        check("editing.full", !ui.simpleEditing && UIState().allEditingTools)
        ui.allEditingTools = false
        let slot = PlaylistItem(kind: .placeholder("Reading"))
        let end = PlaylistItem(kind: .header("End"))
        let pl = Playlist(name: "Test service", items: [slot, end])
        let store = Store.shared
        store.editShow { $0.playlists.append(pl) }
        let pic = PlaylistItem(kind: .media(MediaRef(path: "sample.png", kind: .image)))
        let placed = ServiceItems.insert([pic], into: pl.id, after: nil, filling: slot.id)
        let items = store.playlist(pl.id)?.items
        check("editing.fill", placed == [slot.id] && items?.first?.kind == pic.kind && items?.last == end && items?.count == 2)
        check("editing.slotChanged", ServiceItems.insert([pic], into: pl.id, after: nil, filling: slot.id).isEmpty)
        store.editShow { $0.playlists.removeAll { $0.id == pl.id } }
        let oldLive = Live.shared.slide
        ItemKeys.step(forward: true)
        check("editing.noLiveStep", Live.shared.slide == oldLive)
        let grid = SlideArea()
        ui.sidebar = .library
        check("editing.libraryGrid", !grid.inPlaylist(pl))
        ui.sidebar = .playlists
        check("editing.serviceGrid", grid.inPlaylist(pl))
        ui.mode = .operate
        check("editing.showIsSeparate", !ui.simpleEditing)
    }
}
#endif
