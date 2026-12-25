import SwiftUI
import AppKit

/// Turning one screen off or on, or deleting it, from any window. Either takes the screen off the lists and stops what it was
/// showing, so it asks first, and Undo brings the screen back with where it went. Hiding every screen at once (Command 1)
/// never asks: it has to work straight away.
@MainActor
enum ScreenOff {
    enum Step { case off, nowhere, delete }

    /// What the question says. Worked out from what is passed in, so it can be checked without a window.
    static func question(_ step: Step, _ s: ScreenConfig, onAir: Bool) -> (title: String, text: String, button: String) {
        let name = ScreensPage.title(s), now = onAir ? "It is showing something now. " : ""
        switch step {
        case .off: return ("Turn off \(name)?", now + "It moves to Turned off, at the bottom, with its settings kept. Its switch there turns it back on.", "Turn it off")
        case .nowhere: return ("Stop sending \(name)?", now + "It goes nowhere until you choose an output again. Undo puts it back.", "Stop sending it")
        case .delete: return ("Delete \(name)?", now + "The screen and its settings are deleted. Undo brings it back. To stop using it for now, turn it off instead.", "Delete")
        }
    }

    /// Asks over the window it was pressed in, and does it on a yes. `then` runs just before (a sheet about the screen closes).
    static func ask(_ step: Step, _ id: UUID, then: @escaping () -> Void = {}) {
        guard let s = Store.shared.show.screens.first(where: { $0.id == id }) else { return }
        let q = question(step, s, onAir: ScreenUse.onAir(s, ScreenUse.of(s)))
        let a = NSAlert()
        a.messageText = q.title
        a.informativeText = q.text
        let yes = a.addButton(withTitle: q.button)
        yes.hasDestructiveAction = true
        yes.keyEquivalent = ""      // Return, pressed by habit, isn't a yes
        a.addButton(withTitle: "Cancel")
        let answer: (NSApplication.ModalResponse) -> Void = { r in
            guard r == .alertFirstButtonReturn else { return }
            then()
            perform(step, id)
        }
        if let w = NSApp.keyWindow ?? NSApp.mainWindow { a.beginSheetModal(for: w, completionHandler: answer) } else { answer(a.runModal()) }
    }

    /// Without asking: after a yes.
    static func perform(_ step: Step, _ id: UUID) {
        Store.shared.endTyping()        // off and on again in a hurry are a step each for Undo
        Store.byHand {
            Store.shared.editShow { show in
                switch step {
                case .off: if let i = show.screens.firstIndex(where: { $0.id == id }) { show.screens[i].enabled = false }
                case .nowhere: if let i = show.screens.firstIndex(where: { $0.id == id }) { show.screens[i].output = .none }
                case .delete: show.screens.removeAll { $0.id == id }
                }
            }
        }
        OutputWindows.shared.sync()
    }

    /// Back on, where it went before. Never asks: it is how a slip is put right.
    static func turnOn(_ id: UUID) {
        Store.shared.endTyping()
        Store.byHand {
            Store.shared.editShow { show in if let i = show.screens.firstIndex(where: { $0.id == id }) { show.screens[i].enabled = true } }
        }
        OutputWindows.shared.sync()
    }

    /// The ones that are off and only need their switch: they have somewhere to go.
    static func waiting(_ all: [ScreenConfig]) -> [ScreenConfig] { all.filter { !$0.enabled && $0.output != .none } }
}

/// The screens that are turned off, at the bottom of the list and never folded away, each with its switch.
struct TurnedOffList: View {
    var screens: [ScreenConfig]
    var more: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Turned off").font(Signal.sans(17, .bold)).accessibilityAddTraits(.isHeader)
            ForEach(screens) { s in
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(ScreensPage.title(s)).font(Signal.sans(15, .semibold)).lineLimit(1)
                        Text(ScreensPage.about(s)).font(Signal.sans(13)).foregroundStyle(Signal.inkMuted).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button("More") { more(s.id) }.buttonStyle(.plain).font(Signal.sans(13, .semibold)).foregroundStyle(Signal.accent)
                        .help("Everything else about this screen")
                    SignalSwitch(label: "Off", isOn: Binding(get: { false }, set: { if $0 { ScreenOff.turnOn(s.id) } }))
                        .help("Turn \(ScreensPage.title(s)) back on").accessibilityLabel("Turn on \(ScreensPage.title(s))")
                }
                .frame(minHeight: 58)
                .overlay(alignment: .bottom) { Hairline() }
            }
        }
    }
}

/// "You turned off Stage", with Undo, where the screens are listed. There while that is what Undo would take back.
struct ScreenUndoStrip: View {
    var store = Store.shared

    var body: some View {
        let _ = store.undoTurn
        if let did = store.screenUndoWords {
            HStack(spacing: 12) {
                Image(systemName: "arrow.uturn.backward").font(.system(size: 13, weight: .semibold)).foregroundStyle(Signal.accent)
                Text("You \(did).").font(Signal.sans(14, .semibold)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 12)
                PillButton(title: "Undo", height: 28) { store.undo() }.accessibilityLabel("Undo: \(did)")
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(Signal.surface))
            .overlay(RoundedRectangle(cornerRadius: Signal.rMD).stroke(Signal.lineStrong))
        }
    }
}
