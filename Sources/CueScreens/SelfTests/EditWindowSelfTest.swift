// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit
import SwiftUI

/// Checks the simple form of the Edit window: where things are added, names, typing a slide's words, what is held
/// while it is on the screens, the slide buttons, swapping a picture or video, and the words on Undo. All words here
/// are made up for the test. Part of the main regression suite (`BugfixSelfTest`).
extension BugfixSelfTest {
    static func editWindow(_ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared, ui = UIState.shared
        let keepShow = store.show, keepMode = ui.mode, keepTools = ui.allEditingTools, keepSidebar = ui.sidebar, keepTab = ui.addTab, keepFolded = ui.foldedHeaders
        let keepUI = (ui.presentationID, ui.selectedSlideID, ui.playlistID, ui.itemIndex)
        let wasThere = Set(store.presentations.map(\.id))
        live.perform(.clearAll, source: "test")
        store.dropHeldSlides()
        ui.mode = .program; ui.allEditingTools = false; ui.sidebar = .playlists; ui.editing = false; ui.itemPanel = nil; ui.addTarget = nil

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
        /// Something the operator does, as a step of its own for Undo.
        func act(_ body: () -> Void) async { Store.withTestActing(body); await settle() }
        func undo() async { store.undoManager.undo(); await settle() }
        func words(_ id: UUID) -> [String] { store.presentation(id)?.groups.flatMap(\.slides).map(\.plainText) ?? [] }

        let first = Presentation(name: "Edit Test Song", kind: .song, groups: [
            SlideGroup(name: "Verse 1", color: .white, slides: [.text("tra la\nla tra")]),
            SlideGroup(name: "Chorus", color: .white, slides: [.text("oh la la"), .text("la la oh")]),
        ])
        let second = Presentation(name: "Edit Test Other Song", kind: .song, groups: [SlideGroup(name: "Verse 1", color: .white, slides: [.text("dum de dum")])])
        let third = Presentation(name: "Edit Test Third Song", kind: .song, groups: [SlideGroup(name: "Verse 1", color: .white, slides: [.text("hum")])])
        for p in [first, second, third] { store.update(p) }
        let before = PlaylistItem(kind: .header("Before")), worship = PlaylistItem(kind: .header("Worship")), closing = PlaylistItem(kind: .header("Closing"))
        var clip = MediaRef(path: "/tmp/edit-test/made up clip.mov", kind: .video)
        clip.loop = false; clip.muted = true
        let video = PlaylistItem(kind: .media(clip)), one = PlaylistItem(kind: .presentation(first.id)), two = PlaylistItem(kind: .presentation(second.id))
        let slot = PlaylistItem(kind: .placeholder("Reading"))
        let pl = Playlist(name: "Edit Test Service", items: [before, video, worship, one, two, closing, slot])
        store.editShow { $0.playlists.append(pl) }
        ui.playlistID = pl.id; ui.itemIndex = nil
        func order() -> [UUID] { store.playlist(pl.id)?.items.map(\.id) ?? [] }
        func item(_ id: UUID) -> PlaylistItem? { store.playlist(pl.id)?.items.first { $0.id == id } }

        // Where a + puts things, and the line that says so.
        ui.foldedHeaders = []
        check("edit.add.spaced", EditAdd.joined("C L O S I N G") == "CLOSING" && EditAdd.joined("O P E N - A I R with everyone") == "OPEN-AIR with everyone"
              && EditAdd.joined("Part A B") == "Part A B" && EditAdd.joined("Closing") == "Closing")
        check("edit.add.end", EditAdd.spot()?.after == slot.id && EditAdd.line(EditAdd.spot()) == "Adds to the end of Closing, or drag it where you want it")
        EditItems.open(one.id, in: pl.id)
        check("edit.add.under", EditAdd.spot()?.after == one.id && EditAdd.spot()?.name == nil
              && EditAdd.line(EditAdd.spot()) == "Adds under “Edit Test Song”, or drag it where you want it")
        // One after another under the same item, in the order they were added; picking an item starts again from it.
        let added = EditAdd.add([PlaylistItem(kind: .presentation(third.id))])
        let nextSpot = EditAdd.spot()
        let more = EditAdd.add([PlaylistItem(kind: .presentation(second.id))])
        check("edit.add.placed", added.count == 1 && nextSpot?.after == added.first && nextSpot?.under == "Edit Test Third Song"
              && order() == [before.id, video.id, worship.id, one.id, added.first, more.first, two.id, closing.id, slot.id] && ui.itemIndex == 3)
        EditItems.open(two.id, in: pl.id)
        let another = EditAdd.spot()?.after
        EditItems.open(one.id, in: pl.id)
        check("edit.add.again", another == two.id && EditAdd.spot()?.after == one.id)
        // The end of the service, whatever is picked: its last heading, or the service itself when it has none.
        ui.addTarget = pl.id
        check("edit.add.serviceEnd", EditAdd.end(of: store.playlist(pl.id)!) == closing.id && EditAdd.spot()?.after == slot.id
              && EditAdd.end(of: Playlist(name: "Bare", items: [one])) != one.id)
        ui.addTarget = nil
        store.editShow { s in
            guard let i = s.playlists.firstIndex(where: { $0.id == pl.id }) else { return }
            s.playlists[i].items.removeAll { $0.id == more.first || $0.id == added.first }
            s.playlists[i].items.insert(PlaylistItem(id: added[0], kind: .presentation(third.id)), at: 5)
        }
        ui.addTarget = before.id
        check("edit.add.heading", EditAdd.spot()?.after == video.id && EditAdd.spot()?.name == "Before")
        ui.addTarget = slot.id
        let filled = EditAdd.line(EditAdd.spot())
        let inSlot = EditAdd.add([PlaylistItem(kind: .presentation(third.id))])
        check("edit.add.slot", filled == "Fills the empty slot “Reading”" && inSlot == [slot.id] && item(slot.id)?.kind == .presentation(third.id) && ui.addTarget == closing.id)
        ui.addTarget = nil; ui.itemIndex = nil; ui.itemPanel = nil
        ui.foldedHeaders = [before.id, closing.id]
        check("edit.add.openSection", EditAdd.spot()?.name == "Worship" && EditAdd.spot()?.after == added.first)
        ui.foldedHeaders = []
        // Dropped between two rows, it goes between them. A drop from Finder leaves no click for Undo to go by, so this
        // is not marked as the operator's here.
        await settle()
        store.endTyping()
        let undropped = order()
        let dropped = EditAdd.drop([ServiceDrop(presentation: second.id)], at: 4, in: pl.id)
        check("edit.drop", dropped.count == 1 && order().firstIndex(of: dropped.first ?? UUID()) == 4)
        await settle()
        await undo()
        check("edit.drop.undo", order() == undropped)

        // A name for the list. The file keeps its own, and clearing the name goes back to it.
        let own = store.itemName(video)
        await act { EditItems.rename(video.id, in: pl.id, to: "Welcome video") }
        let named = item(video.id).map(store.itemName), said = store.undoWords
        check("edit.name", own == "made up clip" && named == "Welcome video" && item(video.id)?.kind == video.kind)
        check("edit.name.undoWords", said == "renamed a video" && UndoButton.title(said) == "Undo: renamed a video" && UndoButton.title("") == "Undo")
        EditItems.rename(video.id, in: pl.id, to: "  ")
        check("edit.name.cleared", item(video.id)?.label == nil && item(video.id).map(store.itemName) == "made up clip")
        EditItems.rename(video.id, in: pl.id, to: "Welcome video")

        // How a video plays: its ending and its sound.
        EditItems.setEnding(video.id, in: pl.id, .loop)
        let looped = media(item(video.id)).map { $0.endBehavior == .loop && EditServiceRow.ending($0) == "Loops" }
        EditItems.setEnding(video.id, in: pl.id, .clear)
        let blacked = media(item(video.id))?.endBehavior == .clear
        EditItems.setEnding(video.id, in: pl.id, .hold)
        let held = media(item(video.id)).map { $0.endBehavior == .hold && $0.adjust == nil && EditServiceRow.ending($0) == "Plays once" }
        check("edit.video.ending", looped == true && blacked && held == true)
        // Swapped: the place, the name, the sound and the ending stay. The file goes in the bin.
        let next = MediaRef(path: "/tmp/edit-test/another clip.mov", kind: .video)
        let spotBefore = order().firstIndex(of: video.id)
        EditItems.open(video.id, in: pl.id)
        check("edit.swap.open", EditItems.openMedia?.item == video.id && EditItems.openMedia?.name == "Welcome video")
        let swapped = EditItems.swap(video.id, in: pl.id, to: next)
        let after = media(item(video.id))
        check("edit.swap", swapped && order().firstIndex(of: video.id) == spotBefore && item(video.id)?.label == "Welcome video"
              && after?.path == next.path && after?.muted == true && after?.endBehavior == .hold && store.show.media.contains { $0.path == next.path })
        let picture = MediaRef(path: "/tmp/edit-test/picture.png", kind: .image)
        EditItems.swap(video.id, in: pl.id, to: picture)
        // One that is on the screens stays there as it is, whatever is changed or swapped here.
        live.perform(.triggerPlaylistItem(playlist: pl.id, item: spotBefore ?? 1, slide: 0), source: "test")
        let showing = live.media
        EditItems.setMedia(video.id, in: pl.id) { var a = MediaAdjust(); a.zoom = 2; $0.adjust = a }
        EditItems.swap(video.id, in: pl.id, to: MediaRef(path: "/tmp/edit-test/third.png", kind: .image))
        check("edit.swap.live", showing?.path == picture.path && live.media == showing)
        live.perform(.clearAll, source: "test")
        EditItems.swap(video.id, in: pl.id, to: picture)
        check("edit.swap.picture", media(item(video.id))?.kind == .image && item(video.id).map(store.itemName) == "Welcome video" && EditServiceRow.ending(picture) == nil)
        check("edit.pictures.newestFirst", EditPicturesList.matches([clip, next, picture], query: "").map(\.path) == [picture, next, clip].map(\.path)
              && EditPicturesList.matches([clip, next, picture], query: "another").count == 1)

        // Typing saves by itself. A spell of it in one box is one step for Undo, and another box is another step.
        EditItems.open(one.id, in: pl.id)
        let slides = first.groups.flatMap(\.slides)
        func box(_ i: Int) -> WordField { WordField(slide: slides[i].id, box: slides[i].elements[0].id) }
        for t in ["tra la la", "tra la la l", "tra la la lee"] { await act { EditSlides.type(t, in: box(0), of: first.id) } }
        await act { EditSlides.type("oh dear", in: box(1), of: first.id) }
        let typedIn = words(first.id), wordsSaid = store.undoWords
        await undo()
        let backOne = words(first.id)
        await undo()
        check("edit.typing.saves", typedIn == ["tra la la lee", "oh dear", "la la oh"] && store.heldSlides == nil && wordsSaid == "changed the words")
        check("edit.typing.undo", backOne == ["tra la la lee", "oh la la", "la la oh"] && words(first.id) == ["tra la\nla tra", "oh la la", "la la oh"])

        // The same through the page itself: the cursor in a box, keys, and the picture beside it.
        let page = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 900, height: 900), styleMask: [.titled], backing: .buffered, defer: false)
        page.isReleasedWhenClosed = false
        page.contentView = NSHostingView(rootView: EditPage(target: EditPageTarget(presentation: first.id, playlist: pl.id, item: one.id)).frame(width: 900, height: 900))
        page.contentView?.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .milliseconds(150))
        func boxes(_ v: NSView?) -> [WordsTextView] { (v.map { ($0 as? WordsTextView).map { [$0] } ?? $0.subviews.flatMap(boxes) }) ?? [] }
        let found = boxes(page.contentView)
        let typed = found.first { $0.string == "tra la\nla tra" }
        check("edit.page.boxes", found.count == 3 && typed != nil && typed?.allowsUndo == false)
        if let typed {
            page.makeFirstResponder(typed)
            typed.setSelectedRange(NSRange(location: 0, length: 0))
            for letter in ["h", "e", "y"] { await act { typed.insertText(letter, replacementRange: typed.selectedRange()) } }
            check("edit.page.typing", words(first.id).first == "heytra la\nla tra" && typed.string == "heytra la\nla tra" && typed.selectedRange().location == 3)
            await undo()
            try? await Task.sleep(for: .milliseconds(50))
            check("edit.page.undo", words(first.id).first == "tra la\nla tra" && typed.string == "tra la\nla tra")
        }
        page.contentView = nil
        page.close()
        check("edit.box.grows", WordsBox.height("a\nb\nc\nd", width: 300, size: 16) > WordsBox.height("a", width: 300, size: 16) + 40
              && WordsBox.height("a\n", width: 300, size: 16) > WordsBox.height("a", width: 300, size: 16))

        // The buttons under a slide. Nothing is asked: Undo puts a deleted slide back.
        store.endTyping()
        var copy: UUID?, blank: UUID?
        await act { copy = EditSlides.duplicate(slides[0].id, in: first.id) }
        let doubled = words(first.id), copied = store.undoWords
        check("edit.duplicate", copy != nil && doubled == ["tra la\nla tra", "tra la\nla tra", "oh la la", "la la oh"] && copied == "added a slide")
        await act { EditSlides.delete(copy ?? UUID(), in: first.id) }
        check("edit.delete", words(first.id).count == 3 && store.undoWords == "deleted a slide")
        await undo()
        check("edit.delete.undo", words(first.id) == doubled)
        await undo()
        await act { EditSlides.hide(slides[1].id, true, in: first.id) }
        let hidden = store.presentation(first.id)?.groups.flatMap(\.slides).first { $0.id == slides[1].id }?.enabled == false, hidWords = store.undoWords
        await undo()
        check("edit.hide", hidden && hidWords == "hid a slide" && store.presentation(first.id)?.groups.flatMap(\.slides).allSatisfy(\.enabled) == true)
        await act { blank = EditSlides.add(after: slides[1].id, in: first.id) }
        check("edit.addSlide", store.presentation(first.id)?.groups[1].slides.map(\.id) == [slides[1].id, blank ?? UUID(), slides[2].id])
        await undo()
        let moved = store.presentation(first.id).flatMap { EditSlides.moved(slides[0].id, later: true, in: $0) }
        check("edit.move", moved?.groups.map(\.name) == ["Chorus", "Verse 1"] && store.presentation(first.id).flatMap { EditSlides.moved(slides[0].id, later: false, in: $0) } == nil)
        let rows = EditPage.rows(first)
        check("edit.rows", rows.map(\.number) == [1, 2, 3] && rows.map(\.name) == ["Verse 1", "Chorus", "Chorus"] && EditPage.picked(rows, nil) == slides[0].id)

        // On the screens now: what is typed waits for Save, and the slide the room sees can't be hidden or deleted.
        live.perform(.triggerSlide(presentation: first.id, index: 0), source: "test")
        let seen = live.playSlide(live.slide)?.slide.plainText
        Store.withTestActing { EditSlides.type("not for the room yet", in: box(0), of: first.id) }
        check("edit.live.held", EditSlides.onScreens(first.id) && words(first.id).first == "tra la\nla tra" && store.heldCount(in: first.id) == 1
              && live.playSlide(live.slide)?.slide.plainText == seen && store.shown(first.id)?.groups[0].slides[0].plainText == "not for the room yet")
        let board = NSPasteboard(name: NSPasteboard.Name("edit-test"))
        check("edit.live.copy", SlideClipboard.copy([slides[0].id], from: first.id, pasteboard: board)
              && SlideClipboard.slidesOnPasteboard(board)?.first?.plainText == "not for the room yet")
        EditSlides.hide(slides[0].id, true, in: first.id)
        let stays = EditSlides.delete(slides[0].id, in: first.id)
        check("edit.live.kept", stays == slides[0].id && words(first.id).count == 3 && store.shown(first.id)?.groups[0].slides[0].enabled == true)
        // Its other slides can still be changed, and wait beside it.
        Store.withTestActing { EditSlides.type("a later slide", in: box(2), of: first.id) }
        check("edit.live.others", store.heldCount(in: first.id) == 2 && words(first.id).last == "la la oh")
        // A slide added and taken out again while others wait leaves nothing behind to save.
        let extra = EditSlides.add(after: slides[2].id, in: first.id)
        let wasExtra = store.shown(first.id)?.groups[1].slides.count == 3
        if let extra { EditSlides.delete(extra, in: first.id) }
        // A picture dropped on the live slide waits too.
        let film = MediaRef(path: "/tmp/edit-test/behind.png", kind: .image)
        let landed = EditSlides.drop([SlideCommand(title: "behind", media: film)], on: slides[0].id, in: first.id)
        check("edit.live.drop", wasExtra && landed && live.playSlide(live.slide)?.slide.media == nil && store.shown(first.id)?.groups[0].slides[0].media?.path == film.path)
        let saved = EditSlides.save()
        check("edit.live.save", saved && words(first.id) == ["not for the room yet", "oh la la", "a later slide"] && store.heldSlides == nil)
        // A slide added while it is live counts as not saved, so Put it back takes it out again.
        let countBefore = words(first.id).count
        EditSlides.add(after: slides[0].id, in: first.id)
        let counted = store.heldCount(in: first.id) == 1 && words(first.id).count == countBefore + 1
        store.dropHeldSlides()
        check("edit.live.addedBack", counted && words(first.id).count == countBefore)
        // One taken out by Undo takes the words waiting in it along, and Save still saves the rest.
        await settle()
        store.endTyping()
        Store.withTestActing { EditSlides.type("still typing", in: box(1), of: first.id) }
        var late: UUID?
        await act { late = EditSlides.add(after: slides[2].id, in: first.id) }
        if let late, let e = store.presentation(first.id).flatMap({ p in Store.place(of: late, in: p).map { p.groups[$0.group].slides[$0.slide].elements[0].id } }) {
            Store.withTestActing { EditSlides.type("in the new one", in: WordField(slide: late, box: e), of: first.id) }
        }
        await undo()
        check("edit.live.undoAdded", EditSlides.save() && words(first.id) == ["not for the room yet", "still typing", "a later slide"])
        // Deleted with words waiting in it, then undone: the words come back too.
        await settle()
        store.endTyping()
        Store.withTestActing { EditSlides.type("typed, then deleted", in: box(2), of: first.id) }
        await act { EditSlides.delete(slides[2].id, in: first.id) }
        let without = words(first.id).count == 2
        await undo()
        check("edit.live.deleteUndo", without && store.shown(first.id)?.groups[1].slides.last?.plainText == "typed, then deleted")
        // Undo of something typed before it went live waits for Save, as typing does: the room doesn't change.
        store.dropHeldSlides()
        live.perform(.clearAll, source: "test")
        await act { EditSlides.type("typed before", in: box(0), of: first.id) }
        store.endTyping()
        live.perform(.triggerSlide(presentation: first.id, index: 0), source: "test")
        await undo()
        check("edit.live.undoWaits", live.playSlide(live.slide)?.slide.plainText == "typed before"
              && store.shown(first.id)?.groups[0].slides[0].plainText == "not for the room yet" && store.heldCount(in: first.id) == 1)
        store.dropHeldSlides()
        live.perform(.clearAll, source: "test")

        // Verses: the reading the library already has is used again, not written over.
        if let passages = try? Bible.kjv.passages("jn 11 35") {
            let a = EditAdd.reading(passages, bible: Bible.kjv, verseNumbers: false), b = EditAdd.reading(passages, bible: Bible.kjv, verseNumbers: false)
            let c = EditAdd.reading(passages, bible: Bible.kjv, verseNumbers: true)
            check("edit.bible", a == b && c != a && store.presentation(a)?.kind == .scripture && store.presentation(a)?.name != store.presentation(c)?.name)
        } else { check("edit.bible", false) }

        // Notes from pasted words: a heading, its points, and a blank line before the next.
        let pasted = "First thing\n- one point\n- two point\n\nSecond thing\n\nA line of its own under it.\n\nA last line with no heading over it."
        let made = EditAdd.noteSlides(pasted, name: "Talk")
        check("edit.notes.parse", made.map { $0["heading"] as? String } == ["First thing", "Second thing", "Talk"] && (made[0]["points"] as? [String])?.count == 2
              && EditAdd.noteSlides("  \n\n", name: "").isEmpty)
        ui.addTarget = closing.id
        let notes = (try? EditAdd.notes(pasted, name: "Talk")) ?? nil
        let last = store.playlist(pl.id)?.items.last
        check("edit.notes.made", notes != nil && last?.kind == .presentation(notes ?? UUID()) && store.presentation(notes ?? UUID())?.kind == .message && ui.presentationID == notes)

        // Out of the service: the one after it opens, the song stays in the library, and Undo puts it back.
        await settle()
        store.endTyping()
        EditItems.open(one.id, in: pl.id)
        let whole = order()
        await act { EditItems.remove(one.id, from: pl.id) }
        check("edit.remove", !order().contains(one.id) && store.presentation(first.id) != nil && ui.presentationID == second.id && store.undoWords == "removed a song")
        await undo()
        check("edit.remove.undo", order() == whole)

        // A song taken out is not what NEXT puts up, even when a picture is the page that is open.
        live.perform(.triggerSlide(presentation: second.id, index: 0), source: "test")
        EditItems.open(one.id, in: pl.id); EditItems.open(video.id, in: pl.id)
        await act { EditItems.remove(one.id, from: pl.id) }
        let after1: UUID? = if case .slide(let c)? = live.nextPress { c.presentationID } else { nil }
        check("edit.remove.next", ui.presentationID != first.id && after1 != first.id)
        await undo()
        live.perform(.clearAll, source: "test")

        // Dropped on an empty slot: all of them go in, the files are kept, and Undo empties it again.
        let gap = PlaylistItem(kind: .placeholder("Gap"))
        store.editShow { s in if let i = s.playlists.firstIndex(where: { $0.id == pl.id }) { s.playlists[i].items.append(gap) } }
        await settle()
        let gapBefore = order()
        let filledGap = EditAdd.fill([ServiceDrop(media: MediaRef(path: "/tmp/edit-test/gap a.png", kind: .image)),
                                      ServiceDrop(media: MediaRef(path: "/tmp/edit-test/gap b.png", kind: .image))], slot: gap.id, in: pl.id)
        await settle()
        let gapAfter = order().count, gapKept = store.show.media.filter { $0.path.hasPrefix("/tmp/edit-test/gap") }.count
        await undo()
        check("edit.slot.drop", filledGap && gapAfter == gapBefore.count + 1 && gapKept == 2 && order() == gapBefore && item(gap.id)?.isPlaceholder == true)

        // Two quick presses of a + are two steps.
        store.endTyping()
        let quick = order().count
        await act { EditAdd.add([PlaylistItem(kind: .presentation(third.id))]) }
        await act { EditAdd.add([PlaylistItem(kind: .presentation(third.id))]) }
        await undo()
        let oneBack = order().count
        await undo()
        check("edit.add.quickUndo", oneBack == quick + 1 && order().count == quick)

        check("edit.file.unusable", EditItems.unusable(["a.png", "b.svg", "c.mov", "d.mkv"].map { URL(fileURLWithPath: "/tmp/edit-test/" + $0) }) == ["b.svg", "d.mkv"])

        // Swapped while it plays, a video still goes on from its own place when the service has it again later.
        var onward = MediaRef(path: "/tmp/edit-test/twice.mov", kind: .video)
        onward.loop = false; onward.adjust = MediaAdjust(); onward.adjust?.end = .next
        let firstOn = EditAdd.item(onward), lastOn = EditAdd.item(onward)
        let twice = Playlist(name: "Edit Test Twice", items: [firstOn, PlaylistItem(kind: .presentation(first.id)), lastOn, PlaylistItem(kind: .presentation(second.id))])
        store.editShow { $0.playlists.append(twice) }
        live.perform(.triggerPlaylistItem(playlist: twice.id, item: 0, slide: 0), source: "test")
        ServiceItems.swap(firstOn.id, in: twice.id, toMedia: picture)
        check("edit.swap.goesOn", live.itemAfter(onward)?.index == 1)
        live.perform(.clearAll, source: "test")

        EditItems.open(video.id, in: pl.id)
        ui.addTarget = closing.id
        let addsNow = EditItems.openMedia == nil
        ui.addTarget = UUID()     // a heading that is gone
        check("edit.swap.goneHeading", addsNow && EditItems.openMedia?.item == video.id)
        ui.addTarget = nil

        let bare = Playlist(name: "Edit Test Bare", items: [PlaylistItem(kind: .placeholder("Gap")), PlaylistItem(kind: .presentation(first.id))])
        store.editShow { $0.playlists.append(bare) }
        ui.playlistID = bare.id; ui.itemIndex = nil; ui.itemPanel = nil; ui.addTarget = bare.items[0].id
        EditAdd.open(.songs, for: nil)
        check("edit.add.endNoHeadings", EditAdd.spot()?.slot == nil && EditAdd.spot()?.after == bare.items[1].id)
        ui.playlistID = pl.id

        // The full form and Show are left as they were.
        ui.allEditingTools = true
        check("edit.fullForm", !ui.simpleEditing && EditItems.openMedia == nil)
        ui.allEditingTools = false

        live.perform(.clearAll, source: "test")
        store.dropHeldSlides()
        ui.itemPanel = nil; ui.addTarget = nil; ui.foldedHeaders = keepFolded
        store.withoutUndo {
            for p in store.presentations where !wasThere.contains(p.id) { store.delete(p.id) }
            store.editShow { $0 = keepShow }
        }
        ui.presentationID = keepUI.0; ui.selectedSlideID = keepUI.1; ui.playlistID = keepUI.2; ui.itemIndex = keepUI.3
        ui.addTab = keepTab; ui.sidebar = keepSidebar; ui.allEditingTools = keepTools; ui.mode = keepMode
    }

    private static func media(_ item: PlaylistItem?) -> MediaRef? {
        if case .media(let m)? = item?.kind { return m }
        return nil
    }
}
#endif
