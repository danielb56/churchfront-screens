import SwiftUI

/// Every button of Show mode, or only what runs a service.
struct ShowExtrasToggle: View {
    @Bindable var ui = UIState.shared
    var body: some View {
        Toggle("Show every button in Show mode", isOn: $ui.showExtras)
            .help("Overlays, Messages, the cue lists, song settings and the pane buttons")
    }
}

/// Every editing tool, or the simple Edit.
struct EditingToolsToggle: View {
    @Bindable var ui = UIState.shared

    var body: some View {
        Toggle("Show all editing tools", isOn: Binding(
            get: { ui.allEditingTools },
            set: { next in
                guard DraftExit.allow() else { return }
                ui.simpleMediaOpen = false
                ui.allEditingTools = next
            }))
            .help("Show all editing tools")
    }
}
