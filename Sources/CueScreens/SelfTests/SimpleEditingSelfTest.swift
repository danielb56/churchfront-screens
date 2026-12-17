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
        ui.allEditingTools = true
        check("editing.full", !ui.simpleEditing && UIState().allEditingTools)
        ui.allEditingTools = false
        ui.mode = .operate
        check("editing.showIsSeparate", !ui.simpleEditing)
    }
}
#endif
