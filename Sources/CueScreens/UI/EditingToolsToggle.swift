import SwiftUI

/// The View menu and General settings always show the same choice.
struct EditingToolsToggle: View {
    @Bindable var ui = UIState.shared

    var body: some View {
        Toggle("Show all editing tools", isOn: $ui.allEditingTools)
            .help("Show all editing tools")
    }
}
