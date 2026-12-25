import AppKit
import SwiftUI

// The sizing box every editor shares: an outline with eight handles. A theme's text box, an object on a slide, a
// picture in Edit media, a stage item and a screen on a canvas are all sized with it, so they all work the same way:
// the side or corner being pulled follows the pointer and the opposite one stays exactly where it is.

/// The eight sizing handles, and what a box becomes when one is dragged.
enum BoxHandle: CaseIterable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    var movesLeft: Bool { [.topLeft, .left, .bottomLeft].contains(self) }
    var movesRight: Bool { [.topRight, .right, .bottomRight].contains(self) }
    var movesTop: Bool { [.topLeft, .top, .topRight].contains(self) }
    var movesBottom: Bool { [.bottomLeft, .bottom, .bottomRight].contains(self) }
    var isCorner: Bool { (movesLeft || movesRight) && (movesTop || movesBottom) }

    func point(in b: Box) -> CGPoint {
        let x = movesLeft ? b.x : movesRight ? b.x + b.w : b.x + b.w / 2
        let y = movesTop ? b.y : movesBottom ? b.y + b.h : b.y + b.h / 2
        return CGPoint(x: x, y: y)
    }

    /// Where the handle is drawn, on screen: just outside the box's outline, so it does not sit on the words at the
    /// box's edge, and never off the canvas, so a box as big as the canvas can still be pulled.
    func place(in b: Box, scale: CGSize, area: CGSize, rotation: Double = 0) -> CGPoint {
        let p = point(in: b), out = 5.0, a = rotation * .pi / 180
        let midX = (b.x + b.w / 2) * scale.width, midY = (b.y + b.h / 2) * scale.height
        let ox = p.x * scale.width - midX + (movesLeft ? -out : movesRight ? out : 0)
        let oy = p.y * scale.height - midY + (movesTop ? -out : movesBottom ? out : 0)
        let x = midX + ox * cos(a) - oy * sin(a), y = midY + ox * sin(a) + oy * cos(a)
        let half = AdjustBox.dot / 2 + 1
        return CGPoint(x: min(max(x, half), max(half, area.width - half)), y: min(max(y, half), max(half, area.height - half)))
    }

    var cursor: NSCursor {
        if #available(macOS 15.0, *) {
            let at: NSCursor.FrameResizePosition = switch self {
            case .topLeft: .topLeft
            case .top: .top
            case .topRight: .topRight
            case .right: .right
            case .bottomRight: .bottomRight
            case .bottom: .bottom
            case .bottomLeft: .bottomLeft
            case .left: .left
            }
            return NSCursor.frameResize(position: at, directions: .all)
        }
        switch self {
        case .left, .right: return .resizeLeftRight
        case .top, .bottom: return .resizeUpDown
        default: return .crosshair
        }
    }

    /// What a drag has to keep to.
    struct Rules {
        /// Corners keep the box's shape.
        var keepShape = false
        var minSize = CGSize(width: 20, height: 20)
        var maxSize: CGSize? = nil
        /// A side that starts inside this can't be pulled past it. nil lets the box go anywhere.
        var limit: CGRect? = nil
        /// Lines a dragged side lands on when it comes within `within`.
        var snapper: Snapper? = nil
        var within = 0.0
        /// Off a line, a dragged side lands on whole steps of this many points.
        var step = 1.0
        /// The box's turn in degrees, about its own middle.
        var rotation = 0.0
    }

    struct Result: Equatable {
        var box: Box
        /// The lines the box has landed on.
        var guidesX: [Double] = []
        var guidesY: [Double] = []
    }

    /// The box after dragging this handle by (dx, dy) from `o`. The sides the handle doesn't move keep their exact
    /// place, also when the size stops at the smallest allowed, at a limit or on a line. A corner that keeps the
    /// shape grows the box along its diagonal.
    func resize(_ o: Box, dx: Double, dy: Double, rules r: Rules = Rules()) -> Result {
        if r.rotation != 0 { return Result(box: resizeTurned(o, dx: dx, dy: dy, rules: r)) }
        let right = o.x + o.w, bottom = o.y + o.h
        // How far each moving side may go: the limit counts only for a side that starts inside it.
        var maxW = r.maxSize.map { Double($0.width) } ?? .infinity, maxH = r.maxSize.map { Double($0.height) } ?? .infinity
        if let l = r.limit {
            if movesLeft, o.x >= l.minX - 0.5 { maxW = min(maxW, right - l.minX) }
            if movesRight, right <= l.maxX + 0.5 { maxW = min(maxW, l.maxX - o.x) }
            if movesTop, o.y >= l.minY - 0.5 { maxH = min(maxH, bottom - l.minY) }
            if movesBottom, bottom <= l.maxY + 0.5 { maxH = min(maxH, l.maxY - o.y) }
        }
        // A box that is already smaller than the smallest allowed doesn't jump when it is picked up.
        let minW = min(r.minSize.width, o.w), minH = min(r.minSize.height, o.h)
        let sideX = movesLeft ? -1.0 : movesRight ? 1.0 : 0.0
        let sideY = movesTop ? -1.0 : movesBottom ? 1.0 : 0.0
        var w = o.w + sideX * dx, h = o.h + sideY * dy
        var out = Result(box: o)

        func lineX(_ w: Double) -> (delta: Double, guide: Double)? {
            guard let s = r.snapper, sideX != 0 else { return nil }
            return Snapper.nearest([movesLeft ? right - w : o.x + w], s.xs, within: r.within)
        }
        func lineY(_ h: Double) -> (delta: Double, guide: Double)? {
            guard let s = r.snapper, sideY != 0 else { return nil }
            return Snapper.nearest([movesTop ? bottom - h : o.y + h], s.ys, within: r.within)
        }

        let keeps = r.keepShape && isCorner && o.w > 0 && o.h > 0
        if keeps {
            // Along the diagonal, so the size follows the pointer without jumping between width and height.
            var k = 1 + (sideX * dx * o.w + sideY * dy * o.h) / (o.w * o.w + o.h * o.h)
            let low = max(minW / o.w, minH / o.h), high = min(maxW / o.w, maxH / o.h)
            k = min(max(k, low), max(low, high))
            let nearX = lineX(o.w * k), nearY = lineY(o.h * k)
            // One line at a time, the nearer one: landing on both would change the shape.
            if let nearX, abs(nearX.delta) <= abs(nearY?.delta ?? .infinity) {
                let to = (o.w * k + sideX * nearX.delta) / o.w
                if to >= low, to <= high { k = to; out.guidesX = [nearX.guide] }
            } else if let nearY {
                let to = (o.h * k + sideY * nearY.delta) / o.h
                if to >= low, to <= high { k = to; out.guidesY = [nearY.guide] }
            }
            w = o.w * k; h = o.h * k
        } else {
            if let l = lineX(w) {
                let to = w + sideX * l.delta
                if to >= minW, to <= maxW { w = to; out.guidesX = [l.guide] }
            }
            if let l = lineY(h) {
                let to = h + sideY * l.delta
                if to >= minH, to <= maxH { h = to; out.guidesY = [l.guide] }
            }
            w = min(max(w, minW), max(minW, maxW))
            h = min(max(h, minH), max(minH, maxH))
        }
        // Only the moving sides are rounded. Rounding the place and the width apart makes the still side twitch.
        func land(_ v: Double, onLine: Bool, from low: Double, to high: Double) -> Double {
            let step = keeps || onLine ? 1 : max(1, r.step)
            let stepped = (v / step).rounded() * step
            return stepped >= low && stepped <= high ? stepped : v.rounded()
        }
        let onX = !out.guidesX.isEmpty, onY = !out.guidesY.isEmpty
        if movesLeft { let x = land(right - w, onLine: onX, from: right - maxW, to: right - minW); out.box.x = x; out.box.w = right - x }
        if movesRight { out.box.w = land(o.x + w, onLine: onX, from: o.x + minW, to: o.x + maxW) - o.x }
        if movesTop { let y = land(bottom - h, onLine: onY, from: bottom - maxH, to: bottom - minH); out.box.y = y; out.box.h = bottom - y }
        if movesBottom { out.box.h = land(o.y + h, onLine: onY, from: o.y + minH, to: o.y + maxH) - o.y }
        return out
    }

    /// A turned box: the drag is measured along the box's own sides, and the box is then moved so the side opposite
    /// stays put on the canvas (a box turns about its middle, which moves as it grows).
    private func resizeTurned(_ o: Box, dx: Double, dy: Double, rules r: Rules) -> Box {
        let a = r.rotation * .pi / 180
        let own = Rules(keepShape: r.keepShape, minSize: r.minSize, maxSize: r.maxSize)
        var b = resize(o, dx: dx * cos(a) + dy * sin(a), dy: dy * cos(a) - dx * sin(a), rules: own).box
        let oldX = o.x + o.w / 2, oldY = o.y + o.h / 2
        let mx = b.x + b.w / 2 - oldX, my = b.y + b.h / 2 - oldY
        b.x = oldX + mx * cos(a) - my * sin(a) - b.w / 2
        b.y = oldY + mx * sin(a) + my * cos(a) - b.h / 2
        return b
    }
}

/// The outline and its handles, laid over a canvas and as big as it. Clicks go through it everywhere but the handles.
/// Moving the box by its middle is each editor's own.
///
/// An editor whose changes go straight to the library shows the new box from a draft and saves it in `onEnd`: saving
/// at every step of a drag redraws the whole app, which makes the box lag behind the pointer.
struct AdjustBox: View {
    var box: Box
    /// Points on screen for each point of the canvas.
    var scale: CGSize
    /// The canvas's size on screen.
    var area: CGSize
    var rotation = 0.0
    var tint: Color = Signal.accent
    /// Read at every step, so Shift and Command count while dragging.
    var rules: (BoxHandle) -> BoxHandle.Rules
    var onResize: (BoxHandle, BoxHandle.Result) -> Void
    var onEnd: () -> Void

    @State private var start: Box?

    static let dot = 10.0
    /// How near a line pulls, in points on screen.
    static let pull = 6.0

    var body: some View {
        let w = box.w * scale.width, h = box.h * scale.height
        ZStack(alignment: .topLeading) {
            Rectangle().stroke(tint, lineWidth: 1.5)
                .frame(width: max(1, w), height: max(1, h))
                .rotationEffect(.degrees(rotation))
                .position(x: (box.x + box.w / 2) * scale.width, y: (box.y + box.h / 2) * scale.height)
                .allowsHitTesting(false)
            ForEach(BoxHandle.allCases, id: \.self) { hd in
                // On a small box the middle handles would cover the corners.
                if hd.isCorner || (hd.movesLeft || hd.movesRight ? h : w) >= Self.dot * 3 {
                    let p = hd.place(in: box, scale: scale, area: area, rotation: rotation)
                    RoundedRectangle(cornerRadius: 2).fill(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 2).stroke(tint, lineWidth: 1.5))
                        .frame(width: Self.dot, height: Self.dot)
                        .contentShape(Rectangle().inset(by: -4))
                        .onHover { inside in if start == nil { (inside ? hd.cursor : NSCursor.arrow).set() } }
                        // Before .position, or each handle covers the whole canvas.
                        .highPriorityGesture(drag(hd))
                        .position(x: p.x, y: p.y)
                }
            }
        }
        .frame(width: area.width, height: area.height, alignment: .topLeading)
    }

    /// Measured in the window: measured on the handle, which moves with the drag, the distance would feed back on
    /// itself and the box would shake.
    private func drag(_ hd: BoxHandle) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { v in
                // A click, even a shaky one, changes nothing.
                if start == nil, abs(v.translation.width) + abs(v.translation.height) < 2 { return }
                guard scale.width > 0, scale.height > 0 else { return }
                let o = start ?? box
                if start == nil { start = o }
                var r = rules(hd); r.rotation = rotation
                onResize(hd, hd.resize(o, dx: v.translation.width / scale.width, dy: v.translation.height / scale.height, rules: r))
            }
            .onEnded { _ in
                guard start != nil else { return }
                start = nil
                NSCursor.arrow.set()
                onEnd()
            }
    }
}

/// The lines a box has landed on, drawn while it is dragged.
struct SnapGuides: View {
    var xs: [Double]
    var ys: [Double]
    var scale: CGSize
    var area: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(xs, id: \.self) { x in
                Rectangle().fill(Color.pink).frame(width: 1, height: area.height).position(x: x * scale.width, y: area.height / 2)
            }
            ForEach(ys, id: \.self) { y in
                Rectangle().fill(Color.pink).frame(width: area.width, height: 1).position(x: area.width / 2, y: y * scale.height)
            }
        }
        .frame(width: area.width, height: area.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

extension Snapper {
    /// Command or Option held places a box freely.
    @MainActor static var off: Bool { !NSEvent.modifierFlags.isDisjoint(with: [.command, .option]) }

    /// Lines at the edges and the middle of a canvas of any size.
    init(edgesOf size: CGSize) {
        self.init(others: [])
        xs = [0, size.width / 2, size.width]; ys = [0, size.height / 2, size.height]
    }
}
