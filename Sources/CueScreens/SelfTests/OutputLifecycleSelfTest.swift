// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit
import Foundation

/// Checks for output window lifecycle, brand font registration, and elapsed time formatting. Part of the main
/// regression suite (`BugfixSelfTest`). Nothing is sent over NDI or the network, and no real display is taken over.
extension BugfixSelfTest {
    static func outputLifecycle(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared
        let showBefore = store.show
        let wasShowing = live.showScreens

        // Brand fonts registered at launch resolve to their own families, not a system fallback.
        check("lifecycle.brandFontsLoaded", ScriptureWaveFonts.loaded)

        // ElapsedText clamps negative intervals so a whole-second clock lagging behind a start never prints "-0:00".
        let base = Date(timeIntervalSinceReferenceDate: 1000)
        check("lifecycle.elapsed.nil", ElapsedText.format(nil, now: base) == "0:00")
        check("lifecycle.elapsed.clamped", ElapsedText.format(base, now: base.addingTimeInterval(-0.6)) == Live.format(seconds: 0))
        check("lifecycle.elapsed.positive", ElapsedText.format(base, now: base.addingTimeInterval(65)) == "1:05")

        // Three window screens in order [A, B, C]. For .window outputs, sync(force: true) calls orderFront on each
        // screen in list order, flipping an earlier window behind a later one; plain sync() leaves visible window
        // order alone. This distinguishes force from non-force without a real display, though it does not directly
        // exercise .display window recreation.
        let screenA = ScreenConfig(name: "Lifecycle Window A", role: .audience, output: .window, enabled: true)
        let screenB = ScreenConfig(name: "Lifecycle Window B", role: .audience, output: .window, enabled: true)
        let screenC = ScreenConfig(name: "Lifecycle Window C", role: .audience, output: .window, enabled: true)
        store.editShow { $0.screens += [screenA, screenB, screenC] }
        live.showScreens = true
        OutputWindows.shared.sync()

        func window(for id: UUID) -> NSWindow? {
            NSApp.windows.first { $0.frameAutosaveName == "Output-\(id.uuidString)" }
        }
        func isInFront(_ front: NSWindow?, _ back: NSWindow?) -> Bool {
            guard let front, let back else { return false }
            let ordered = NSApp.orderedWindows
            guard let i = ordered.firstIndex(of: front), let j = ordered.firstIndex(of: back) else { return false }
            return i < j
        }

        let winA = window(for: screenA.id)
        let winB = window(for: screenB.id)
        let winC = window(for: screenC.id)
        let opened = [winA, winB, winC].allSatisfy { $0?.isVisible == true }

        // Place A in front of B, then rename A through ObjectTools: A stays in front and keeps its NSWindow.
        winA?.orderFront(nil)
        let renamed = "Lifecycle Window A Renamed"
        let renameOrderReady = isInFront(winA, winB)
        let renameOK = (try? ObjectTools.set("screen", screenA.id.uuidString, ["name": renamed], replace: false)) != nil
        let winAAfterRename = window(for: screenA.id)
        let winBAfterRename = window(for: screenB.id)
        check("lifecycle.renameKeepsWindow", opened && renameOrderReady && renameOK
              && winAAfterRename === winA && winAAfterRename?.title == renamed && winAAfterRename?.isVisible == true
              && winBAfterRename === winB && winBAfterRename?.isVisible == true
              && isInFront(winAAfterRename, winBAfterRename))

        // Place B in front of C, then delete A through ObjectTools: A closes, B stays in front of C.
        winB?.orderFront(nil)
        let deleteOrderReady = isInFront(winB, winC)
        let deleteOK = (try? await ObjectTools.delete("screen", screenA.id.uuidString, confirm: { _ in true })) != nil
        let winBAfterDelete = window(for: screenB.id)
        let winCAfterDelete = window(for: screenC.id)
        check("lifecycle.deleteClosesOnlyTarget", opened && deleteOrderReady && deleteOK
              && winA?.isVisible == false
              && winBAfterDelete === winB && winBAfterDelete?.isVisible == true
              && winCAfterDelete === winC && winCAfterDelete?.isVisible == true
              && isInFront(winBAfterDelete, winCAfterDelete))

        // Put the library and output state back as they were.
        store.editShow { $0.screens = showBefore.screens }
        live.showScreens = wasShowing
        OutputWindows.shared.sync()
        check("lifecycle.cleanup", store.show.screens.map(\.id) == showBefore.screens.map(\.id)
              && winB?.isVisible == false && winC?.isVisible == false)
    }
}
#endif
