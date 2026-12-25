import SwiftUI

/// The stage layout, arranged by hand: drag an item to
/// move it, drag a side or corner to size it. Edges snap to the canvas, its centre
/// and the other items, with a guide line showing what they lined up with.
/// The selected item's settings sit beside the canvas.
struct StageLayoutEditor: View {
    @Binding var layout: StageLayout
    var store = Store.shared
    @State private var selection: UUID?
    @GestureState private var dragPreview: DragPreview?
    /// The item being sized and its box so far. The layout takes it when the drag ends.
    @State private var sizing: DragPreview?
    private var preview: DragPreview? { sizing ?? dragPreview }

    private struct DragPreview {
        var itemID: UUID
        var box: Box
        var guides: [Guide]
    }

    struct Guide: Hashable { var vertical: Bool; var at: Double }

    /// Opens with an item picked when one is given.
    init(layout: Binding<StageLayout>, selection: UUID? = nil) {
        _layout = layout
        _selection = State(initialValue: selection)
    }

    private static let canvasSpace = "stageLayoutCanvas"
    private let snap = 14.0          // canvas pixels
    private let grid = 10.0

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                canvas
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .frame(minWidth: 360, maxWidth: .infinity)
                HStack(spacing: 8) {
                    Menu("Add item") {
                        ForEach(StageItemKind.allCases, id: \.self) { k in
                            Button(k.title) { add(k) }
                        }
                    }
                    .fixedSize()
                    ColorPicker("Background", selection: Binding(get: { layout.background.color }, set: { layout.background = RGBA($0) }))
                    Spacer()
                }
            }
            inspector.frame(width: 250)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Canvas

    private var canvas: some View {
        GeometryReader { geo in
            let s = geo.size.width / canvasSize.width
            ZStack(alignment: .topLeading) {
                layout.background.color
                    .contentShape(Rectangle())
                    .onTapGesture { selection = nil }
                ForEach(layout.items) { item in
                    itemView(item, scale: s)
                }
                ForEach(preview?.guides ?? [], id: \.self) { g in
                    Rectangle().fill(Signal.accent)
                        .frame(width: g.vertical ? 1 : geo.size.width, height: g.vertical ? geo.size.height : 1)
                        .offset(x: g.vertical ? g.at * s : 0, y: g.vertical ? 0 : g.at * s)
                        .allowsHitTesting(false)
                }
                if let picked = layout.items.first(where: { $0.id == selection }), geo.size.width > 0 {
                    AdjustBox(box: shownBox(picked), scale: CGSize(width: s, height: s), area: geo.size,
                              rules: { _ in sizeRules(picked.id) },
                              onResize: { _, r in
                                  sizing = DragPreview(itemID: picked.id, box: r.box, guides: r.guidesX.map { Guide(vertical: true, at: $0) }
                                                       + r.guidesY.map { Guide(vertical: false, at: $0) })
                              },
                              onEnd: { commitSize() })
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .coordinateSpace(name: Self.canvasSpace)
            .clipped()
            .overlay(RoundedRectangle(cornerRadius: Signal.rSM).stroke(Signal.lineStrong))
        }
        .onChange(of: layout.id) { _, _ in sizing = nil }
    }

    private func itemView(_ item: StageItem, scale s: Double) -> some View {
        var previewItem = item
        previewItem.box = shownBox(item)
        let box = previewItem.box
        let selected = selection == item.id
        return CanvasFit(canvas: CGSize(width: box.w, height: box.h), background: .clear) {
            StageItemView(item: previewItem)
        }
        .frame(width: box.w * s, height: box.h * s)
        .overlay(alignment: .topLeading) {
            LabelText(item.kind.title, size: 9)
                .foregroundStyle(selected ? Signal.accent : Signal.inkSubtle)
                .padding(.horizontal, 4).padding(.vertical, 2)
                .background(Signal.surfaceSunken.opacity(0.85))
        }
        // The picked item's outline comes with its handles.
        .overlay(Rectangle().stroke(selected ? Color.clear : Signal.inkSubtle.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        .contentShape(Rectangle())
        .gesture(boxDrag(item, scale: s))
        .simultaneousGesture(TapGesture().onEnded { selection = item.id })
        .offset(x: box.x * s, y: box.y * s)
    }

    // MARK: Moving and sizing

    private func shownBox(_ item: StageItem) -> Box { preview.flatMap { $0.itemID == item.id ? $0.box : nil } ?? item.box }

    private func sizeRules(_ id: UUID) -> BoxHandle.Rules {
        var lines = Snapper(others: [])
        lines.xs = targets(vertical: true, excluding: id); lines.ys = targets(vertical: false, excluding: id)
        return BoxHandle.Rules(keepShape: NSEvent.modifierFlags.contains(.shift), minSize: CGSize(width: 60, height: 40),
                               snapper: Snapper.off ? nil : lines, within: snap, step: Snapper.off ? 1 : grid)
    }

    private func commitSize() {
        if let d = sizing, let i = layout.items.firstIndex(where: { $0.id == d.itemID }), layout.items[i].box != d.box { layout.items[i].box = d.box }
        sizing = nil
    }

    private func boxDrag(_ item: StageItem, scale: Double) -> some Gesture {
        // Track the pointer against the fixed canvas and keep show updates for drop.
        DragGesture(minimumDistance: 1, coordinateSpace: .named(Self.canvasSpace))
            .updating($dragPreview) { value, preview, _ in
                preview = placement(of: item, by: value.translation, scale: scale)
            }
            .onChanged { _ in
                if selection != item.id { selection = item.id }
            }
            .onEnded { value in
                let result = placement(of: item, by: value.translation, scale: scale)
                guard let index = layout.items.firstIndex(where: { $0.id == item.id }),
                      layout.items[index].box != result.box else { return }
                layout.items[index].box = result.box
            }
    }

    private func placement(of item: StageItem, by translation: CGSize, scale: Double) -> DragPreview {
        var box = item.box
        var guides: [Guide] = []
        let dx = translation.width / scale
        let dy = translation.height / scale
        box.x += dx
        box.y += dy
        if !Snapper.off {
            box.x = snapped(box.x, box.w, vertical: true, id: item.id, guides: &guides)
            box.y = snapped(box.y, box.h, vertical: false, id: item.id, guides: &guides)
        }
        box.x = min(max(box.x, -box.w + 40), canvasSize.width - 40)
        box.y = min(max(box.y, -box.h + 40), canvasSize.height - 40)
        return DragPreview(itemID: item.id, box: box, guides: guides)
    }

    /// Where edges can land: the canvas edges and centre, and every other
    /// item's edges and centre.
    private func targets(vertical: Bool, excluding id: UUID) -> [Double] {
        let full = Double(vertical ? canvasSize.width : canvasSize.height)
        var t: [Double] = [0, full / 2, full]
        for other in layout.items where other.id != id {
            let a = vertical ? other.box.x : other.box.y
            let len = vertical ? other.box.w : other.box.h
            t += [a, a + len / 2, a + len]
        }
        return t
    }

    /// The item's start, moved so its start, centre or end meets a target.
    private func snapped(_ start: Double, _ len: Double, vertical: Bool, id: UUID, guides: inout [Guide]) -> Double {
        let ts = targets(vertical: vertical, excluding: id)
        var best: (delta: Double, at: Double)?
        for edge in [start, start + len / 2, start + len] {
            for t in ts where abs(t - edge) < snap && abs(t - edge) < abs(best?.delta ?? .infinity) {
                best = (t - edge, t)
            }
        }
        if let best { guides.append(Guide(vertical: vertical, at: best.at)); return start + best.delta }
        return (start / grid).rounded() * grid
    }

    // MARK: Items

    private func add(_ kind: StageItemKind) {
        let size: Double = [.clock, .timer, .groupName, .nextGroup, .playlistItem, .videoCountdown].contains(kind) ? 70 : 60
        let w: Double = [.currentText, .nextText, .notes, .currentSlide, .nextSlide, .stageMessage, .screen].contains(kind) ? 900 : 480
        let h: Double = kind == .screen ? 506 : [.currentText, .nextText, .notes, .currentSlide, .nextSlide].contains(kind) ? 420 : 140
        var item = StageItem(kind: kind, box: Box(x: (canvasSize.width - w) / 2, y: (canvasSize.height - h) / 2, w: w, h: h),
                             size: size, timerID: kind == .timer ? store.show.timers.first?.id : nil)
        if kind == .screen { item.screenID = store.show.screens.first { $0.role == .audience }?.id }
        layout.items.append(item)
        selection = item.id
    }

    static func itemBinding(for item: StageItem, in layout: Binding<StageLayout>) -> Binding<StageItem> {
        Binding(get: {
            // A control can read its binding while SwiftUI removes it from the inspector.
            layout.wrappedValue.items.first { $0.id == item.id } ?? item
        }, set: { updated in
            guard let index = layout.wrappedValue.items.firstIndex(where: { $0.id == item.id }) else { return }
            layout.wrappedValue.items[index] = updated
        })
    }

    @ViewBuilder private var inspector: some View {
        if let selected = layout.items.first(where: { $0.id == selection }) {
            let item = Self.itemBinding(for: selected, in: $layout)
            VStack(alignment: .leading, spacing: 10) {
                Caps("Item")
                Picker("", selection: item.kind) {
                    ForEach(StageItemKind.allCases, id: \.self) { Text($0.title).tag($0) }
                }.labelsHidden()
                if item.wrappedValue.kind == .timer {
                    Picker("Timer", selection: item.timerID) {
                        ForEach(store.show.timers) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
                if item.wrappedValue.kind == .screen {
                    Picker("Screen", selection: item.screenID) {
                        ForEach(store.show.screens.filter { $0.role == .audience }) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
                if item.wrappedValue.kind == .currentText || item.wrappedValue.kind == .nextText {
                    Toggle("Chords above the words", isOn: item.showChords).toggleStyle(.checkbox)
                    Toggle("Nashville numbers", isOn: item.numbers).toggleStyle(.checkbox)
                }
                HStack {
                    Text("Text size")
                    TextField("", value: item.size, format: .number).frame(width: 56)
                    Stepper("", value: item.size, in: 10...400, step: 4).labelsHidden()
                    ColorPicker("", selection: Binding(get: { item.wrappedValue.color.color }, set: { item.wrappedValue.color = RGBA($0) })).labelsHidden()
                }
                Caps("Position")
                BoxEditor(box: item.box)
                HStack(spacing: 6) {
                    PillButton(title: "Centre") { item.wrappedValue.box.x = (canvasSize.width - item.wrappedValue.box.w) / 2 }
                    PillButton(title: "Full width") { item.wrappedValue.box.x = 40; item.wrappedValue.box.w = canvasSize.width - 80 }
                }
                HStack(spacing: 6) {
                    PillButton(title: "To front") {
                        guard let i = layout.items.firstIndex(where: { $0.id == selected.id }) else { return }
                        let moved = layout.items.remove(at: i)
                        layout.items.append(moved)
                    }
                    PillButton(title: "To back") {
                        guard let i = layout.items.firstIndex(where: { $0.id == selected.id }) else { return }
                        let moved = layout.items.remove(at: i)
                        layout.items.insert(moved, at: 0)
                    }
                }
                HStack(spacing: 6) {
                    PillButton(title: "Duplicate") {
                        guard var c = layout.items.first(where: { $0.id == selected.id }) else { return }
                        c.id = UUID(); c.box.x += 40; c.box.y += 40
                        layout.items.append(c); selection = c.id
                    }
                    PillButton(title: "Delete", quiet: true) {
                        if selection == selected.id { selection = nil }
                        layout.items.removeAll { $0.id == selected.id }
                    }
                }
            }
            .font(Signal.bodySm)
            .id(selected.id)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Caps("Items")
                ForEach(layout.items) { it in
                    Button { selection = it.id } label: {
                        HStack { Text(it.kind.title); Spacer() }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).font(Signal.bodySm)
                }
            }
        }
    }
}
