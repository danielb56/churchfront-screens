import SwiftUI

/// One layer of a screen that changes with a transition. It keeps the
/// pictures that are still on their way out and draws each one part way
/// through the change, from `Transition.look`, the same maths the video
/// outputs use. Opaque layers (media) leave the old picture whole underneath
/// while the new one comes in, so a dissolve never dips toward black;
/// see-through layers (text) mix the two evenly, so anything both share (a
/// theme background, a lower third bar) stays put.
struct LayerTransition<Item: Equatable, Content: View>: View {
    /// What identifies the picture: a change of key is a change on screen.
    var key: AnyHashable?
    var item: Item?
    var transition: Transition
    var opaque: Bool
    /// Seconds a leaving picture keeps playing its own way out (text build out), drawn whole meanwhile.
    var exitLength: (Item) -> Double = { _ in 0 }
    @ViewBuilder var content: (Item) -> Content

    @State private var history = LayerHistory<Item>()
    /// Counts finished changes, so the layer draws once more and its timeline rests.
    @State private var finished = 0

    var body: some View {
        let _ = finished
        // Taken in while drawing, not in `onChange`: an update SwiftUI skips there would leave the last slide's words up.
        let shown = history.take(key: key, item: item, transition: transition, exitLength: exitLength) { finished += 1 }
        TimelineView(.animation(minimumInterval: nil, paused: history.settled)) { ctx in
            ZStack(alignment: .topLeading) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { i, e in
                    if let it = e.item {
                        let next = i + 1 < shown.count ? shown[i + 1] : nil
                        let look = Transition.look(own: e.transition, enter: e.progress(ctx.date),
                                                   next: next?.transition, exit: next.map { $0.progress(ctx.date) },
                                                   nextIsEmpty: next.map { $0.item == nil } ?? false, opaque: opaque)
                        if let next, LayerHistory.exiting(it, next: next, at: ctx.date, exitLength) {
                            // Its words build out on their own; the transition waits for them.
                            content(it)
                                .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
                                .environment(\.buildEnd, next.start)
                        } else if look.visible {
                            content(it)
                                .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
                                .modifier(LookEffect(look: look))
                                // See-through layers add the two pictures in a dissolve: an even mix.
                                .blendMode(!opaque && i > 0 && next == nil && Self.mixes(e.transition) && look.opacity < 1 ? .plusLighter : .normal)
                        }
                    }
                }
            }
            .frame(width: canvasSize.width, height: canvasSize.height, alignment: .topLeading)
            .compositingGroup()
        }
    }

    static func mixes(_ t: Transition) -> Bool { t.kind == .dissolve || t.kind == .zoom }
}

/// The pictures one layer is showing: the live one last, and any still on their way out before it. The layer hands
/// it what is live each time it draws, so what is drawn always ends with the live picture.
final class LayerHistory<Item: Equatable> {
    struct Entry: Identifiable {
        let id = UUID()
        var key: AnyHashable?
        var item: Item?
        var start: Date
        var transition: Transition

        func progress(_ now: Date) -> Double {
            let d = transition.seconds
            return d < 0.01 ? 1 : now.timeIntervalSince(start) / d
        }
    }

    private(set) var entries: [Entry] = []
    /// Nothing is changing, so the layer needs no more frames.
    private(set) var settled = true

    /// The pictures to draw now that `item` is live. A new key starts a change from the last picture; the same key is
    /// the same picture edited in place (new words on the live slide), with no transition. `done` runs once the change is over.
    func take(key: AnyHashable?, item: Item?, transition t: Transition, exitLength: @escaping (Item) -> Double,
              done: @escaping () -> Void) -> [Entry] {
        guard let last = entries.indices.last else {
            // The first picture shows as it is.
            entries = [Entry(key: key, item: item, start: .distantPast, transition: t)]
            return entries
        }
        // Nothing to fade from (an empty layer staying empty) needs no change either.
        if entries[last].key == key || (entries[last].item == nil && item == nil) {
            entries[last].key = key
            entries[last].item = item
            return entries
        }
        let now = Date()
        entries.append(Entry(key: key, item: item, start: now, transition: t))
        prune(now, exitLength)
        let exit = entries.dropLast().compactMap(\.item).map(exitLength).max() ?? 0
        settled = t.seconds < 0.01 && exit <= 0
        let id = entries.last?.id
        if !settled {
            DispatchQueue.main.asyncAfter(deadline: .now() + max(t.seconds, exit) + 0.05) { [weak self] in
                guard let self, self.entries.last?.id == id else { return }     // a newer change finishes by itself
                self.entries.removeFirst(self.entries.count - 1)
                self.entries[0].start = .distantPast        // wholly in, whatever time the resting timeline holds
                self.settled = true
                done()
            }
        }
        return entries
    }

    static func exiting(_ it: Item, next: Entry, at now: Date, _ exitLength: (Item) -> Double) -> Bool {
        let len = exitLength(it)
        return len > 0 && now.timeIntervalSince(next.start) < len
    }

    /// Drops every picture that the newest finished one now covers.
    private func prune(_ now: Date, _ exitLength: (Item) -> Double) {
        guard var i = entries.lastIndex(where: { $0.progress(now) >= 1 }), i > 0 else { return }
        // Never drop a picture still building out.
        for j in 0..<i where j + 1 < entries.count {
            if let it = entries[j].item, Self.exiting(it, next: entries[j + 1], at: now, exitLength) { i = j; break }
        }
        if i > 0 { entries.removeFirst(i) }
    }
}

/// `Transition.Look` as view modifiers, on the 1920 by 1080 canvas.
struct LookEffect: ViewModifier {
    var look: Transition.Look

    func body(content: Content) -> some View {
        let w = canvasSize.width, h = canvasSize.height
        content
            .scaleEffect(look.scale)
            .offset(x: look.offset.dx * w, y: look.offset.dy * h)
            .mask(alignment: .topLeading) {
                if let r = look.reveal {
                    Rectangle().frame(width: max(0, r.width * w), height: max(0, r.height * h))
                        .offset(x: r.minX * w, y: r.minY * h)
                } else {
                    Rectangle()
                }
            }
            .opacity(look.opacity)
    }
}
