// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit

/// Checks turning a screen off and deleting one: what the question says, that Undo brings the screen back as it was
/// and Redo takes it away again, and that undoing anything else still never touches a screen. Part of the main
/// regression suite (`BugfixSelfTest`). Nothing is sent anywhere: the screens are set to a display that isn't there.
extension BugfixSelfTest {
    static func screenOff(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, keepShow = store.show
        defer { store.withoutUndo { store.editShow { $0 = keepShow } }; store.undoManager.removeAllActions() }

        func settle() async {
            if let e = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
                NSApp.postEvent(e, atStart: false)
            }
            for _ in 0..<60 {
                try? await Task.sleep(for: .milliseconds(10))
                if store.undoManager.groupingLevel == 0 { return }
            }
        }
        func act(_ body: () -> Void) async { Store.withTestActing(body); await settle() }
        func undo() async { store.undo(); await settle() }
        func redo() async { store.redo(); await settle() }

        let gone = OutputTarget.display("Test Projector"), moved = OutputTarget.display("Other Projector")
        var room = ScreenConfig(name: "Test Room"); room.output = gone; room.enabled = true
        var side = ScreenConfig(name: "Test Side"); side.output = moved; side.enabled = true
        // Add a screen, on the page all the screens are on: a name of its own, on, and going nowhere until a display is
        // chosen. A feed for OBS is offered only while there isn't one.
        store.withoutUndo { store.editShow { $0.screens = [] } }
        let made = ScreensPage.NewScreen.room.add(), again = ScreensPage.NewScreen.room.add(), band = ScreensPage.NewScreen.stage.add()
        check("screens.add", made != nil && again != nil && band != nil && store.show.screens.map(\.name) == ["Screen", "Screen 2", "Stage"]
              && store.show.screens.allSatisfy { $0.enabled && $0.output == .none } && store.show.screens.last?.role == .stage)
        var verses = ScreenConfig(name: "Test Verses"); verses.content = .scriptureWave; verses.output = gone
        let versesOn = WhatWeUse.on(.verses), before = ScreensPage.NewScreen.offered
        store.withoutUndo { store.editShow { $0.screens = [verses] } }
        check("screens.addOnce", before.contains(.room) && before.contains(.verses) == versesOn && !ScreensPage.NewScreen.offered.contains(.verses))
        store.withoutUndo { store.editShow { $0.screens = [room, side] } }
        store.undoManager.removeAllActions()
        func now(_ s: ScreenConfig) -> ScreenConfig? { store.show.screens.first { $0.id == s.id } }

        // The question names the screen, says what happens, and says when the room is looking at it.
        let off = ScreenOff.question(.off, room, onAir: false), del = ScreenOff.question(.delete, room, onAir: true)
        check("screenOff.asks", off.title == "Turn off Test Room?" && off.text.contains("settings kept") && off.text.contains("at the bottom") && !off.text.contains("showing something now"))
        check("screenOff.asksNowhere", ScreenOff.question(.nowhere, room, onAir: false).title == "Stop sending Test Room?")
        check("screenOff.asksDelete", del.title == "Delete Test Room?" && del.text.hasPrefix("It is showing something now.") && del.button == "Delete")

        // Turned off, and back.
        ScreenOff.perform(.off, room.id); await settle()
        check("screenOff.off", now(room)?.enabled == false && now(room)?.output == gone && store.screenUndoWords == "turned off Test Room")
        await undo()
        check("screenOff.undoOff", now(room) == room && now(side) == side && store.screenUndoWords == nil)
        await redo()
        check("screenOff.redoOff", now(room)?.enabled == false && now(side) == side)
        await undo()
        check("screenOff.undoAgain", now(room) == room)

        // Deleted, and back in its place with where it went.
        ScreenOff.perform(.delete, room.id); await settle()
        check("screenOff.deleted", now(room) == nil && store.screenUndoWords == "deleted the screen Test Room")
        await undo()
        check("screenOff.undoDelete", store.show.screens == [room, side])
        await redo()
        check("screenOff.redoDelete", store.show.screens == [side])
        await undo()

        // Several in a hurry are a step each, not one: Undo brings the last back first.
        ScreenOff.perform(.off, room.id); await settle()
        ScreenOff.perform(.off, side.id); await settle()
        check("screenOff.two", store.screenUndoWords == "turned off Test Side")
        await undo()
        check("screenOff.oneAtATime", now(side) == side && now(room)?.enabled == false && store.screenUndoWords == "turned off Test Room")
        await undo()
        check("screenOff.both", store.show.screens == [room, side])

        // Left with nowhere to go counts too.
        await act { store.editShow { $0.screens[0].output = .none } }
        await undo()
        check("screenOff.undoNone", now(room) == room)

        // Off, it waits at the bottom with its switch, which puts it back as it was. One with nowhere to go isn't there.
        store.withoutUndo { store.editShow { $0.screens = [room, side] } }
        check("screenOff.noneWaiting", ScreenOff.waiting(store.show.screens).isEmpty && store.show.screens.allSatisfy(ScreensPage.used))
        ScreenOff.perform(.off, room.id); await settle()
        var spare = ScreenConfig(name: "Test Spare"); spare.enabled = false; spare.output = .none
        check("screenOff.waits", ScreenOff.waiting(store.show.screens + [spare]).map(\.id) == [room.id] && store.show.screens.filter(ScreensPage.used).map(\.id) == [side.id])
        ScreenOff.turnOn(room.id); await settle()
        check("screenOff.switchedBack", store.show.screens == [room, side] && ScreenOff.waiting(store.show.screens).isEmpty && store.screenUndoWords == nil)
        // Flicked on and off again at once, the last flick is a step of its own.
        ScreenOff.perform(.off, room.id); await settle()
        ScreenOff.turnOn(room.id); await settle()
        ScreenOff.perform(.off, room.id); await settle()
        await undo()
        check("screenOff.flicked", now(room) == room)
        // Ready turns it on by itself, with no window to find it in.
        ScreenOff.perform(.off, room.id); await settle()
        let offLine = ReadyCheck.screens(store.show.screens.filter { $0.id == room.id }, connected: { _ in true }, heldBack: { _ in false }).first { $0.id == "room" }
        check("screenOff.readyOffers", offLine?.fix == .screenOn(room.id) && offLine?.button == "Turn it on")
        if let fix = offLine?.fix { ReadyCheck.apply(fix) }; await settle()
        check("screenOff.readyTurnsOn", now(room) == room)
        store.withoutUndo { store.editShow { $0.screens = [room, side] } }
        store.endTyping()       // a step of its own, not part of the one above

        // Sent somewhere else since: it comes back on, but stays where it was sent.
        ScreenOff.perform(.off, room.id); await settle()
        store.editShow { $0.screens[0].output = moved }
        await undo()
        check("screenOff.staysSent", now(room)?.enabled == true && now(room)?.output == moved)
        store.withoutUndo { store.editShow { $0.screens = [room, side] } }

        // Put back on by hand since: the notice has nothing left to undo, so it goes.
        ScreenOff.perform(.off, room.id); await settle()
        store.editShow { $0.screens[0].enabled = true }
        check("screenOff.noticeGoes", store.screenUndoWords == nil)
        store.withoutUndo { store.editShow { $0.screens = [side, room] } }

        // One sent to another's display takes it over: Undo puts both back, and Redo does both again.
        store.endTyping()       // a step of its own, not part of the one above
        await act { store.editShow { $0.screens[1].output = .none; $0.screens[0].output = gone } }
        check("screenOff.moveIsNotOff", store.screenUndoWords == nil)
        await undo()
        check("screenOff.undoMove", store.show.screens == [side, room])
        await redo()
        check("screenOff.redoMove", now(side)?.output == gone && now(room)?.output == OutputTarget.none)
        await undo()
        store.withoutUndo { store.editShow { $0.screens = [room, side] } }

        // Undoing anything else leaves the screens as they are: off stays off, and one put back on stays on.
        store.undoManager.removeAllActions()
        await act { store.editShow { $0.screens[1].name = "Test Side B" } }
        store.editShow { $0.screens[0].enabled = false }
        await undo()
        check("screenOff.othersAlone", now(room)?.enabled == false && now(side)?.name == "Test Side")
        store.withoutUndo { store.editShow { $0.screens = [room, side] } }

        // One that Claude turned off or deleted comes back the same way.
        for remove in [false, true] {
            let before = store.snapshot()
            store.editShow { s in if remove { s.screens.removeAll { $0.id == room.id } } else { s.screens[0].enabled = false } }
            store.registerConnectorUndo(before, name: "Test change")
            await undo()
            check(remove ? "screenOff.claudeDeleted" : "screenOff.claudeOff", store.show.screens == [room, side])
        }

        // Turned off by hand while Claude was working: undoing Claude's change leaves it off.
        store.withoutUndo { store.editShow { $0.screens = [room, side] } }
        let start = store.snapshot()
        try? await Task.sleep(for: .milliseconds(20))
        ScreenOff.perform(.off, room.id); await settle()
        store.editShow { $0.screens[1].name = "Claude's name" }
        store.registerConnectorUndo(start, name: "Test change")
        await undo()
        check("screenOff.byHandStaysOff", now(room)?.enabled == false && now(side)?.name == "Test Side")

        // Taken back from the list of changes, it is on again; Undo of that turns it off again.
        store.withoutUndo { store.editShow { $0.screens = [room, side] } }
        ScreenOff.perform(.off, room.id); await settle()
        if let e = store.changes.last { store.revert(e) }
        check("screenOff.takeBack", now(room) == room)
        await undo()
        check("screenOff.undoTakeBack", now(room)?.enabled == false)

        // Undo goes back through the operator's changes and Claude's in the order they were made.
        store.withoutUndo { store.editShow { $0.screens = [room, side] } }
        store.undoManager.removeAllActions()
        await act { store.editShow { $0.screens[0].name = "First" } }
        let mid = store.snapshot()
        store.editShow { $0.screens[1].name = "Second" }
        store.registerConnectorUndo(mid, name: "Test change")
        await act { store.editShow { $0.screens[0].name = "Third" } }
        await undo()
        check("undo.order.operator", now(room)?.name == "First" && now(side)?.name == "Second")
        await undo()
        check("undo.order.claude", now(room)?.name == "First" && now(side)?.name == "Test Side")
        await undo()
        check("undo.order.first", now(room)?.name == "Test Room" && now(side)?.name == "Test Side")

        // Redo waits while a newer change of Claude's is in the library, and works again once that is undone.
        store.withoutUndo { store.editShow { $0.screens = [room, side] } }
        await act { store.editShow { $0.screens[0].name = "Mine" } }
        await undo()
        let since = store.snapshot()
        store.editShow { $0.screens[1].name = "Claude's" }
        store.registerConnectorUndo(since, name: "Test change")
        check("undo.redoWaits", !store.canRedo)
        await undo()
        check("undo.redoAgain", store.canRedo)

        // A box still open on a screen that has gone writes to nothing, least of all the screen that took its place.
        store.withoutUndo { store.editShow { $0.screens = [room, side] } }
        let first = store.item(\.screens, 0), last = store.item(\.screens, 1)
        store.withoutUndo { store.editShow { $0.screens = [side] } }
        first.wrappedValue.name = "Test Late"
        check("screenOff.lateWrite", store.show.screens == [side])
        last.wrappedValue.name = "Test Moved"
        check("screenOff.movedWrite", store.show.screens.map(\.name) == ["Test Moved"])
    }
}
#endif
