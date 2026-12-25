// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit

/// Checks that a panel or a question open over a window doesn't stop the app quitting, and that the operator window's
/// close button asks before the window goes (`Quitting`).
/// Part of the main regression suite (`BugfixSelfTest`).
extension BugfixSelfTest {
    static func quitting(_ check: (String, Bool) -> Void) async {
        let ui = UIState.shared
        func settles(_ done: () -> Bool) async -> Bool {
            for _ in 0..<60 { if done() { return true }; try? await Task.sleep(nanoseconds: 50_000_000) }
            return done()
        }
        /// A window with a panel on it that would let the app quit.
        func free() -> Bool {
            let panels = NSApp.windows.flatMap(\.sheets)
            return !panels.isEmpty && panels.allSatisfy { !$0.preventsApplicationTerminationWhenModal }
        }
        check("quit.noPanel", !Quitting.panelOpen)
        ui.showImport = true
        check("quit.panelOpen", await settles { Quitting.panelOpen && free() })
        ui.showImport = false
        check("quit.panelClosed", await settles { !Quitting.panelOpen })

        // A question asked over the window, and a second one over the first.
        guard let window = NSApp.windows.first(where: { $0.title == "Churchfront Screens" && $0.isVisible }) else { return check("quit.question", false) }
        let close = window.standardWindowButton(.closeButton)
        check("quit.closeAsksFirst", close?.target === CloseAnswer.shared && close?.action == #selector(CloseAnswer.quit)
              && !AppDelegate().applicationShouldTerminateAfterLastWindowClosed(NSApp))
        let first = NSAlert(), second = NSAlert()
        first.messageText = "A practice question"; second.messageText = "And another"
        first.beginSheetModal(for: window) { _ in }
        _ = await settles { window.attachedSheet === first.window }
        second.beginSheetModal(for: first.window) { _ in }
        check("quit.question", await settles { first.window.attachedSheet === second.window && !first.window.preventsApplicationTerminationWhenModal
            && !second.window.preventsApplicationTerminationWhenModal })
        first.window.endSheet(second.window); window.endSheet(first.window)
        check("quit.questionGone", await settles { !Quitting.panelOpen })
    }
}
#endif
