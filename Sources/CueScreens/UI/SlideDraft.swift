import SwiftUI

/// A slide being changed and not yet saved. What is in a slide (its words, its boxes, how they look, what
/// goes with it) is changed in the editor or the slide panel and then kept with Save. Until then the library
/// holds the slide as it was, so the screens, the stream and everything else that reads the library show
/// the saved slide, and clicking off the slide puts it back as it was: the held slide is let go.
///
/// Only one slide is held at a time. A change to anything else (a slide added or moved, the name, the look)
/// is saved as it is made.
struct HeldSlide: Equatable {
    var presentation: UUID
    var slide: Slide
}

extension Store {
    // MARK: What the editor shows

    /// A presentation as its editor shows it: with the held slide as it stands.
    func shown(_ p: Presentation) -> Presentation {
        guard let h = heldSlide, h.presentation == p.id, let at = Self.place(of: h.slide.id, in: p) else { return p }
        var q = p
        q.groups[at.group].slides[at.slide] = h.slide
        return q
    }

    func shown(_ id: UUID?) -> Presentation? { presentation(id).map { shown($0) } }

    /// True while this slide has changes that Save would keep.
    func holds(_ slide: UUID, in presentation: UUID) -> Bool {
        heldSlide?.presentation == presentation && heldSlide?.slide.id == slide
    }

    // MARK: Changing

    /// Takes a change from the editor or the slide panel. `new` is the presentation as they showed it, with
    /// the change made; `focus` is the slide they are working on. A change to what is in that one slide is
    /// held for Save. Anything else is saved now, leaving a held slide held unless the change was made from
    /// it (a slide split in two, say), in which case it is saved along with it.
    func edit(_ new: Presentation, slide focus: UUID?) {
        guard let saved = presentation(new.id) else { return }
        let before = shown(saved)
        guard new != before else { return }
        if let s = Self.oneSlideChanged(from: before, to: new), s.id == focus || holds(s.id, in: new.id) {
            let was = Self.place(of: s.id, in: saved).map { saved.groups[$0.group].slides[$0.slide] }
            heldSlide = was == s ? nil : HeldSlide(presentation: new.id, slide: s)
            return
        }
        var out = new
        if let h = heldSlide, h.presentation == new.id {
            if let at = Self.place(of: h.slide.id, in: new), new.groups[at.group].slides[at.slide] == h.slide,
               let old = Self.place(of: h.slide.id, in: saved) {
                out.groups[at.group].slides[at.slide] = saved.groups[old.group].slides[old.slide]
            } else {
                heldSlide = nil
            }
        }
        update(out)
    }

    /// Save: the held slide goes into the library. False when nothing was held.
    @discardableResult
    func saveHeldSlide() -> Bool {
        guard let h = heldSlide else { return false }
        heldSlide = nil
        guard var p = presentation(h.presentation), let at = Self.place(of: h.slide.id, in: p) else { return false }
        p.groups[at.group].slides[at.slide] = h.slide
        update(p)
        return true
    }

    /// Lets the held slide go, so it is as it was saved. With `unless`, a slide with that id stays held.
    func dropHeldSlide(unless slide: UUID? = nil) {
        guard let h = heldSlide else { return }
        if let slide, h.slide.id == slide { return }
        heldSlide = nil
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

/// Save and Revert for the slide being changed, shown while it has changes that aren't saved.
struct HeldSlideBar: View {
    var slide: UUID
    var presentation: UUID
    var store = Store.shared

    var body: some View {
        if store.holds(slide, in: presentation) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Circle().fill(Signal.warning).frame(width: 7, height: 7)
                    Text("Not saved").font(Signal.sans(12, .semibold)).foregroundStyle(Signal.ink)
                    Spacer()
                    PillButton(title: "Revert") { store.dropHeldSlide() }
                        .help("Put the slide back as it was")
                    PillButton(title: "Save", prominent: true) { store.saveHeldSlide() }
                        .help("Keep these changes (Command-S). The screens show them once they are saved.")
                }
                Text("The screens still show the slide as it was. Clicking another slide without saving puts it back.")
                    .font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.surfaceRaised))
            .overlay(RoundedRectangle(cornerRadius: Signal.rSM).stroke(Signal.warning.opacity(0.6)))
        }
    }
}
