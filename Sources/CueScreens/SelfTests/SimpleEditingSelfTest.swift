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
        ui.mode = .operate
        check("editing.showIsSeparate", !ui.simpleEditing)
    }
}
#endif
