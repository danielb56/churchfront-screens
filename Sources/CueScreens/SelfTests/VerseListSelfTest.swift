#if DEBUG
import AppKit
import SwiftUI

/// Checks a pasted list of verses, from the text to the items in the service, and the controls that only show with the
/// full set of buttons. Part of the main regression suite (`BugfixSelfTest`).
extension BugfixSelfTest {
    static func verseList(_ check: (String, Bool) -> Void) async {
        let hand = ["KJV", "BSB", "WEB"]
        func read(_ t: String) -> [String] {
            VerseList.read(t, chosen: .kjv, among: hand).map { l in l.found.map { "\($0.map(\.reference).joined(separator: "; ")) \(l.bible.abbreviation)" } ?? "? \(l.text)" }
        }

        // One line, one reading, with its own translation however it is written.
        check("verses.list", read("Genesis 49:5-7 BSB\nPsalm 103:8 (WEB)\nJames 1:19–20 - bsb\nPsalm 37:8\n\n  Prov 15:1, KJV.")
              == ["Genesis 49:5–7 BSB", "Psalm 103:8 WEB", "James 1:19–20 BSB", "Psalm 37:8 KJV", "Proverbs 15:1 KJV"])
        check("verses.names", read("WEB Genesis 4:8\nBSB: Psalm 23:1\nJohn 3:16 King James Version\nJohn 3:16BSB\n1 John 4:8 World English Bible")
              == ["Genesis 4:8 WEB", "Psalm 23:1 BSB", "John 3:16 KJV", "John 3:16 BSB", "1 John 4:8 WEB"])
        // A longer name that ends in a shorter one is not taken for it.
        check("verses.longName", VerseList.parts("John 3:16 NKJV", among: ["NKJV", "KJV"]).translation == "NKJV"
              && VerseList.parts("John 3:16 NKJV", among: ["KJV"]) == ("John 3:16", nil, "NKJV"))
        // A translation on a line of its own is for the lines under it that name none.
        check("verses.heading", read("WEB:\nGenesis 4:8\nPsalm 23:1 BSB\nPsalm 24:1") == ["Genesis 4:8 WEB", "Psalm 23:1 BSB", "Psalm 24:1 WEB"])
        // Bullets, numbers, tabs, hard spaces and marks that don't show, as they come from messages and documents.
        check("verses.bullets", read("• Genesis 4:8\r\n-\tPsalm 23:1\r\n\u{200E}* John\u{00A0}3:16\u{2028}3) James 1:19") == ["Genesis 4:8 KJV", "Psalm 23:1 KJV", "John 3:16 KJV", "James 1:19 KJV"])
        check("verses.numbered", read("1. Genesis 4:8\n2. 1 John 4:8\n3. Psalm 23:1") == ["Genesis 4:8 KJV", "1 John 4:8 KJV", "Psalm 23:1 KJV"]
              && read("1 John 4:8\n2 John 1:3") == ["1 John 4:8 KJV", "2 John 1:3 KJV"] && read("1. John 4:8") == ["1 John 4:8 KJV"] && read("1. Joel 2:1") == ["Joel 2:1 KJV"])
        check("verses.words", read("Genesis chapter 4 verses 8 to 10\nPsalm 23 v 1\nJohn 3 vs. 16b\nJohn 3:16 and 18\nps 23 1")
              == ["Genesis 4:8–10 KJV", "Psalm 23:1 KJV", "John 3:16 KJV", "John 3:16; John 3:18 KJV", "Psalm 23:1 KJV"])
        // Several on one line: apart when each names its translation, one reading when they don't.
        check("verses.oneLine", read("Gen 4:8 BSB, Ps 37:8 WEB; John 3:16") == ["Genesis 4:8 BSB", "Psalm 37:8 WEB", "John 3:16 KJV"]
              && read("John 3:16; Rom 5:8 WEB") == ["John 3:16; Romans 5:8 WEB"])
        // What can't be read says so and stops nothing else.
        let odd = VerseList.read("Provebs 15:1 BSB\nJohn 3:16 TPT\nSunday morning\nJohn 3:16", chosen: .kjv, among: hand)
        check("verses.unread", odd.map { $0.found != nil } == [false, false, false, true] && odd[0].problem?.contains("Provebs") == true
              && odd[1].problem == "There's no TPT here. Try KJV, BSB, WEB." && odd[2].problem != nil && VerseList.read(" \n ", chosen: .kjv, among: hand).isEmpty)
        // One verse typed in Show, with its version after it
        let many = ["AMP", "ASV", "BSB", "ESV", "KJV", "NASB", "NIV", "NKJV", "NLT", "WEB"]
        func asked(_ s: String) -> String { let a = VerseList.asked(s, among: many); return a.hint ?? "\(a.reference)|\(a.version ?? "-")" }
        let typed = ["john 5:6 AMP": "john 5:6|AMP", "john 5:6 amp": "john 5:6|AMP", "jn 5 6 nkjv": "jn 5 6|NKJV", "john 5:6 (AMP)": "john 5:6|AMP", "john 5:6, amp": "john 5:6|AMP",
                     "AMP john 5:6": "john 5:6|AMP", "john 5:6AMP": "john 5:6|AMP", "john 5 amp": "john 5|AMP", "1 john 4 8 niv": "1 john 4 8|NIV", "john 5:6 new living translation": "john 5:6|NLT",
                     "john 5:6 am": "john 5:6|AMP", "john 5:6 NK": "john 5:6|NKJV", "john 5:6 a": "Which version: AMP or ASV?", "john 5:6 n": "Which version: NASB, NIV, NKJV or NLT?",
                     "john 5:6 TPT": "There's no TPT on this Mac. It has \(many.joined(separator: ", ")).", "john 5:6": "john 5:6|-", "john": "john|-", "1 cor": "1 cor|-", "3 john": "3 john|-", "": "|-",
                     "john 5:6b": "john 5:6b|-", "jn 3 16 to": "jn 3 16 to|-", "jn 3 16 t": "jn 3 16 t|-", "jn 3:16; ps 1 1": "jn 3:16; ps 1 1|-", "jn 3:16; 2 pe": "jn 3:16; 2 pe|-", "jn 3:16; 1 k": "jn 3:16; 1 k|-",
                     "jn 3:16; ps": "jn 3:16; ps|-", "jn 3:16, ps": "jn 3:16, ps|-", "jn 3:16, 18 esv": "jn 3:16, 18|ESV", "xyz amp": "xyz amp|-"]
        let unlike = typed.filter { asked($0.key) != $0.value }
        if !unlike.isEmpty { print("verses.asked: \(unlike.map { "\($0.key) gave \(asked($0.key))" })") }
        check("verses.asked", unlike.isEmpty)
        func plain(_ s: String) -> String { (try? VerseList.passages(s, in: .kjv)).map { $0.map(\.reference).joined(separator: "; ") } ?? "-" }
        check("verses.typedInWords", plain("john 5 verse 6") == "John 5:6" && plain("john 3:16b") == "John 3:16" && plain("1 ch 4 10") == "1 Chronicles 4:10" && plain("1 ch 4 v 10") == "1 Chronicles 4:10"
              && plain("john chapter 3 verses 16 to 18") == "John 3:16–18" && plain("xyz 3 16") == "-")

        check("verses.title", EditBible.addTitle(1, of: 1) == "Add to the service" && EditBible.addTitle(4, of: 5) == "Add 4 verses"
              && EditBible.addTitle(1, of: 3) == "Add 1 verse" && EditBible.addTitle(0, of: 3) == "Add to the service")

        let store = Store.shared, ui = UIState.shared
        let keep = (ui.mode, ui.allEditingTools, ui.sidebar, ui.playlistID, ui.presentationID, ui.itemIndex, ui.itemPanel, ui.addTarget)
        let keepExtras = ui.showExtras, keepMonitors = ui.monitorsOff, keepService = ui.serviceOff, keepChoice = UserDefaults.standard.string(forKey: Bible.choiceKey)
        let there = Set(store.presentations.map(\.id))
        Bible.choose("KJV")
        ui.mode = .program; ui.allEditingTools = false; ui.sidebar = .playlists; ui.editing = false; ui.itemPanel = nil; ui.addTarget = nil
        let heading = PlaylistItem(kind: .header("Verses")), closing = PlaylistItem(kind: .header("Closing"))
        let pl = Playlist(name: "Verse List Service", items: [heading, closing])
        store.editShow { $0.playlists.append(pl) }
        ui.playlistID = pl.id; ui.itemIndex = nil; ui.addTarget = heading.id
        /// Waits for the click or key to be over, which is when Undo counts what it did as a step.
        func settle() async {
            if let e = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) {
                NSApp.postEvent(e, atStart: false)
            }
            for _ in 0..<60 {
                try? await Task.sleep(for: .milliseconds(10))
                if store.undoManager.groupingLevel == 0 { return }
            }
        }
        await settle()
        func names() -> [String] { store.playlist(pl.id)?.items.map { store.itemName($0) } ?? [] }

        // The whole list goes in under the heading in its order, and comes out again in one Undo.
        let list = VerseList.read("Genesis 4:8 BSB\nPsalm 23:1 WEB\nnot a verse\nJohn 11:35", chosen: .kjv)
        Store.withTestActing { EditAdd.verses(list, verseNumbers: false) }
        await settle()
        check("verses.added", names() == ["Verses", "Genesis 4:8 (BSB)", "Psalm 23:1 (WEB)", "John 11:35 (KJV)", "Closing"] && Bible.chosen == "KJV")
        store.undoManager.undo()
        await settle()
        if names() != ["Verses", "Closing"] { print("verses.undo", names()) }
        check("verses.undo", names() == ["Verses", "Closing"])

        // A list pasted into the box itself keeps its lines, and Return adds it. The operator's clipboard isn't used.
        let board = NSPasteboard(name: NSPasteboard.Name("verse-list-test"))
        board.clearContents(); board.setString("Genesis 4:8 BSB\nPsalm 23:1 WEB\nProvebs 15:1\nJohn 11:35", forType: .string)
        let w = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 360, height: 620), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: EditBible(foot: { b in AnyView(b.padding(14).frame(maxWidth: .infinity, alignment: .leading)) }).background(Signal.surface))
        w.orderFront(nil)
        func picture(_ name: String) {
            guard let dir = ProcessInfo.processInfo.environment["CUESCREENS_VERSEPICS"], let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".png"))
        }
        try? await Task.sleep(for: .milliseconds(300))
        func fields(_ v: NSView) -> [NSTextField] { v.subviews.flatMap { ($0 as? NSTextField).map { [$0] } ?? fields($0) }.filter(\.isEditable) }
        picture("verse-empty")
        if let box = w.contentView.map(fields)?.first, w.makeFirstResponder(box), let editor = box.currentEditor() as? NSTextView {
            editor.selectAll(nil)
            let read = editor.readSelection(from: board, type: .string)
            try? await Task.sleep(for: .milliseconds(400))
            picture("verse-list")
            check("verses.paste", read && box.stringValue.components(separatedBy: .newlines).count == 4)
            let height = box.frame.height
            Store.withTestActing { editor.insertNewline(nil) }
            try? await Task.sleep(for: .milliseconds(400))
            picture("verse-after")
            check("verses.pasteAdds", names() == ["Verses", "Genesis 4:8 (BSB)", "Psalm 23:1 (WEB)", "John 11:35 (KJV)", "Closing"] && height > 40)
            check("verses.pasteLeaves", w.contentView.map(fields)?.first?.stringValue == "Provebs 15:1")
        } else { check("verses.paste", false) }
        w.close()
        board.releaseGlobally()

        // The panes and fades of the full window: in the menu and under the slides only with every button, or while open.
        ui.showExtras = false; ui.monitorsOff = true; ui.serviceOff = true
        ui.mode = .operate
        let plain = PaneMenuItems.items(ui), plainFades = SlideSizeBar.showsFades(ui)
        ui.monitorsOff = false
        let open = PaneMenuItems.items(ui)
        ui.monitorsOff = true; ui.showExtras = true
        check("show.leftovers", plain.isEmpty && !plainFades && open == [.monitors] && PaneMenuItems.items(ui) == PaneMenuItems.Item.allCases && SlideSizeBar.showsFades(ui))

        ui.showExtras = keepExtras; ui.monitorsOff = keepMonitors; ui.serviceOff = keepService
        UserDefaults.standard.set(keepChoice, forKey: Bible.choiceKey)
        store.editShow { $0.playlists.removeAll { $0.id == pl.id } }
        for p in store.presentations where !there.contains(p.id) { store.delete(p.id) }
        (ui.mode, ui.allEditingTools, ui.sidebar, ui.playlistID, ui.presentationID, ui.itemIndex, ui.itemPanel, ui.addTarget) = keep
    }
}
#endif
