import SwiftUI

/// Slides being changed and not yet saved. What is in a slide (its words, its boxes, how they look, what
/// goes with it) is changed in the editor or the slide panel and then kept with Save. Until then the library
/// holds each slide as it was, so the screens, the stream and everything else that reads the library show
/// the saved slides.
///
/// Changes wait across the slides of one presentation: moving to another slide, or adding one, leaves what
/// is waiting where it is, and Save keeps all of it at once. Leaving the presentation (closing its editor,
/// opening another, switching to Show mode) asks first, wherever it is being edited. A change to anything else (a slide
/// moved, the name, the look) is saved as it is made. So is a new slide, so that it can be worked on, but it
/// counts as not saved: Revert, or leaving without Save, takes it out again.
struct HeldSlides: Equatable {
    var presentation: UUID
    var slides: [UUID: Slide]
    /// Slides added since the last Save.
    var added: Set<UUID> = []

    /// Every slide Save would keep: the changed ones and the new ones.
    var all: Set<UUID> { Set(slides.keys).union(added) }

    /// A remote update or undo may have removed the presentation or one of its slides.
    /// A partial save would silently lose the missing slides.
    func canSave(in p: Presentation) -> Bool {
        // A blank slide that was added and then taken back has nothing to save, so it doesn't stand in the way.
        !Store.readOnly && p.id == presentation && slides.keys.allSatisfy { Store.place(of: $0, in: p) != nil }
    }

    /// What the Save bar says for this many waiting slides.
    static func label(_ count: Int) -> String { count > 1 ? "\(count) slides not saved" : "Not saved" }
}

/// Resolve changes before changing the selection. In particular, Save needs the *old* service
/// item to decide whether to make a separate version, even when both items use the same slides.
@MainActor
enum DraftExit {
    enum Choice { case save, discard, cancel }
    #if DEBUG
    static var testChoice: Choice?
    #endif
    private static var asking = false

    /// Words typed in Edit as text that haven't been made into slides, and what makes them.
    struct Typed {
        var presentation: UUID
        var apply: () -> Void
    }
    static var typed: Typed?

    /// Something would be lost by leaving.
    static var waiting: Bool { Store.shared.heldSlides != nil || typed != nil }

    /// A different slide of the same item keeps the draft open.
    static func allowSelection(_ presentation: UUID?, playlist: UUID?, item: Int?) -> Bool {
        let ui = UIState.shared
        if presentation == ui.presentationID, playlist == ui.playlistID, item == ui.itemIndex { return true }
        return allow()
    }

    /// Opening another presentation. The one being changed can be opened again without asking.
    static func allow(opening presentation: UUID?) -> Bool {
        let of = [Store.shared.heldSlides?.presentation, typed?.presentation].compactMap { $0 }
        return of.allSatisfy { $0 == presentation } || allow()
    }

    static func allow() -> Bool {
        let store = Store.shared
        let held = store.heldSlides, text = typed
        guard held != nil || text != nil else { return true }
        // A remote command cannot answer for the operator or save an item under the wrong name.
        guard !asking, !Store.connectorActing else { return false }
        asking = true
        defer { asking = false }
        let p = store.presentation(held?.presentation ?? text?.presentation)
        let canSave = p.map { p in held?.canSave(in: p) ?? !Store.readOnly } ?? false
        let choice = ask(p?.name ?? "this presentation", held, canSave: canSave)
        // An open dialog runs a nested event loop. Don't act on a different draft.
        guard held == store.heldSlides, text?.presentation == typed?.presentation else { return false }
        switch choice {
        case .save:
            guard canSave else { return false }
            if let text {
                typed = nil
                text.apply()
                // A change to one slide waits like any other, so it is kept with the rest.
                if store.heldSlides != nil { return store.saveHeldSlides() }
                return true
            }
            return store.saveHeldSlides()
        case .discard: typed = nil; store.dropHeldSlides(); return true
        case .cancel: return false
        }
    }

    /// What the question says: the slides that would be lost, and what Save does with them.
    static func words(_ name: String, count: Int, hint: String?, canSave: Bool) -> (title: String, detail: String) {
        let changed = count == 0 ? "The words you typed for “\(name)” haven’t been saved."
            : count == 1 ? "You changed a slide in “\(name)” and haven’t saved it."
            : "You changed \(count) slides in “\(name)” and haven’t saved them."
        return ("Leave without saving?", canSave ? [changed, hint].compactMap { $0 }.joined(separator: " ")
                : "\(changed) The library can’t save this now. Keep editing, or discard the changes.")
    }

    private static func ask(_ name: String, _ held: HeldSlides?, canSave: Bool) -> Choice {
        #if DEBUG
        if let testChoice { return testChoice }
        #endif
        let alert = NSAlert()
        let says = words(name, count: held?.all.count ?? 0, hint: held.flatMap { Versions.versionHint($0.presentation) }, canSave: canSave)
        alert.messageText = says.title
        alert.informativeText = says.detail
        alert.addButton(withTitle: "Save").isEnabled = canSave
        alert.addButton(withTitle: "Discard Changes").hasDestructiveAction = true
        alert.addButton(withTitle: "Keep Editing").keyEquivalent = "\u{1b}"
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .save
        case .alertSecondButtonReturn: return .discard
        default: return .cancel
        }
    }
}

extension Store {
    // MARK: What the editor shows

    /// A presentation as its editor shows it: with the slides that wait as they stand.
    func shown(_ p: Presentation) -> Presentation {
        guard let h = heldSlides, h.presentation == p.id, !h.slides.isEmpty else { return p }
        var q = p
        for gi in q.groups.indices {
            for si in q.groups[gi].slides.indices {
                if let waiting = h.slides[q.groups[gi].slides[si].id] { q.groups[gi].slides[si] = waiting }
            }
        }
        return q
    }

    func shown(_ id: UUID?) -> Presentation? { presentation(id).map { shown($0) } }

    /// True while this slide has changes that Save would keep.
    func holds(_ slide: UUID, in presentation: UUID) -> Bool {
        guard let h = heldSlides, h.presentation == presentation else { return false }
        return h.all.contains(slide)
    }

    /// How many slides of this presentation have changes that Save would keep.
    func heldCount(in presentation: UUID) -> Int {
        guard let h = heldSlides, h.presentation == presentation else { return 0 }
        return h.all.count
    }

    // MARK: Changing

    /// Takes a change from the editor or the slide panel. `new` is the presentation as they showed it, with
    /// the change made; `focus` is the slide they are working on. A change to what is in that one slide waits
    /// for Save, beside any others already waiting. Anything else is saved now: the slides that wait stay
    /// waiting, unless the change was made from one of them (a slide split in two, say), which is saved
    /// along with it.
    func edit(_ new: Presentation, slide focus: UUID?) {
        guard let saved = presentation(new.id) else { return }
        let before = shown(saved)
        guard new != before else { return }
        // A grid command on another item is saved independently. A stale editor binding cannot
        // replace the current draft after the operator has moved to a different presentation.
        if let held = heldSlides, held.presentation != new.id {
            if focus == nil { update(new) }
            return
        }
        let held = heldSlides
        let waiting: [UUID: Slide] = held?.slides ?? [:]
        let added: Set<UUID> = held?.added ?? []
        if let s = Self.oneSlideChanged(from: before, to: new), s.id == focus || waiting[s.id] != nil {
            let was = Self.place(of: s.id, in: saved).map { saved.groups[$0.group].slides[$0.slide] }
            var next = waiting
            // Typed back to what was saved, it no longer waits.
            if was == s { next.removeValue(forKey: s.id) } else { next[s.id] = s }
            hold(new.id, next, added)
            return
        }
        var out = new
        var still: [UUID: Slide] = [:]
        for (id, slide) in waiting {
            guard let at = Self.place(of: id, in: new), new.groups[at.group].slides[at.slide] == slide,
                  let old = Self.place(of: id, in: saved) else { continue }
            out.groups[at.group].slides[at.slide] = saved.groups[old.group].slides[old.slide]
            still[id] = slide
        }
        // When all the change did was add slides, they are new, and stay new until Save. (A slide split in
        // two, or anything else that also changed what was there, is simply saved.)
        let had: Set<UUID> = Set(before.groups.flatMap { $0.slides.map(\.id) })
        let now: Set<UUID> = Set(new.groups.flatMap { $0.slides.map(\.id) })
        var rest: Presentation = new
        for gi in rest.groups.indices { rest.groups[gi].slides.removeAll { !had.contains($0.id) } }
        let fresh: Set<UUID> = rest == before ? now.subtracting(had) : []
        hold(new.id, still, added.union(fresh).intersection(now))
        update(out)
    }

    private func hold(_ presentation: UUID, _ slides: [UUID: Slide], _ added: Set<UUID>) {
        let nothing: Bool = slides.isEmpty && added.isEmpty
        heldSlides = nothing ? nil : HeldSlides(presentation: presentation, slides: slides, added: added)
    }

    /// Slides about to be taken out, by Delete or by Undo, take the changes waiting in them along. What puts such a
    /// slide back then puts those back too, and nothing is left waiting without a slide to be saved in.
    func settleHeld(_ going: Set<UUID>, in id: UUID) {
        guard var h = heldSlides, h.presentation == id, !h.all.isDisjoint(with: going),
              let i = presentations.firstIndex(where: { $0.id == id }) else { return }
        for slide in going {
            if let waiting = h.slides.removeValue(forKey: slide), let at = Self.place(of: slide, in: presentations[i]) {
                presentations[i].groups[at.group].slides[at.slide] = waiting
            }
            h.added.remove(slide)
        }
        hold(id, h.slides, h.added)
    }

    /// Save: every waiting slide goes into the library. False when nothing was waiting.
    @discardableResult
    func saveHeldSlides() -> Bool {
        guard let h = heldSlides, var p = presentation(h.presentation), h.canSave(in: p) else { return false }
        heldSlides = nil
        var any = false
        for gi in p.groups.indices {
            for si in p.groups[gi].slides.indices {
                if let waiting = h.slides[p.groups[gi].slides[si].id] {
                    p.groups[gi].slides[si] = waiting
                    any = true
                }
            }
        }
        // New slides are in the library already; Save only stops counting them as new.
        guard any else { return !h.added.isEmpty }
        update(p)
        return true
    }

    /// Lets every waiting slide go, so each is as it was saved, and takes out the slides added since then.
    func dropHeldSlides() {
        guard let h = heldSlides else { return }
        heldSlides = nil
        guard !h.added.isEmpty, var p = presentation(h.presentation) else { return }
        for gi in p.groups.indices { p.groups[gi].slides.removeAll { h.added.contains($0.id) } }
        update(p)
    }

    // MARK: Telling what changed

    static func place(of slide: UUID, in p: Presentation) -> (group: Int, slide: Int)? {
        for gi in p.groups.indices {
            if let si = p.groups[gi].slides.firstIndex(where: { $0.id == slide }) { return (gi, si) }
        }
        return nil
    }

    /// The slide of `b` that differs from `a`, when what is in that one slide is all that differs.
    static func oneSlideChanged(from a: Presentation, to b: Presentation) -> Slide? {
        guard a.groups.count == b.groups.count else { return nil }
        var at: (group: Int, slide: Int)?
        for gi in a.groups.indices {
            let x = a.groups[gi].slides, y = b.groups[gi].slides
            guard x.count == y.count else { return nil }
            for si in x.indices where x[si] != y[si] {
                guard at == nil, x[si].id == y[si].id else { return nil }
                at = (gi, si)
            }
        }
        guard let at else { return nil }
        let changed = b.groups[at.group].slides[at.slide]
        var c = a
        c.groups[at.group].slides[at.slide] = changed
        return c == b ? changed : nil
    }
}

/// Save and Revert for the open presentation, shown while any of its slides has changes that aren't saved.
struct HeldSlideBar: View {
    var slide: UUID
    var presentation: UUID
    var store = Store.shared

    private func status(_ count: Int) -> some View {
        HStack(spacing: 6) {
            Circle().fill(Signal.warning).frame(width: 7, height: 7)
            Text(HeldSlides.label(count)).font(Signal.sans(12, .semibold)).foregroundStyle(Signal.ink)
        }.fixedSize()
    }

    private func buttons(_ count: Int) -> some View {
        HStack(spacing: 8) {
            PillButton(title: "Revert") { store.dropHeldSlides() }
                .help(count > 1 ? "Revert every slide" : "Revert this slide")
            PillButton(title: "Save", prominent: true) { store.saveHeldSlides() }
                .help("Save (Command-S)")
        }.fixedSize()
    }

    var body: some View {
        let count = store.heldCount(in: presentation)
        if count > 0 {
            VStack(alignment: .leading, spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { status(count); Spacer(); buttons(count) }
                    VStack(alignment: .leading, spacing: 8) { status(count); buttons(count) }
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.surfaceRaised))
            .overlay(RoundedRectangle(cornerRadius: Signal.rSM).stroke(Signal.warning.opacity(0.6)))
        }
    }
}
