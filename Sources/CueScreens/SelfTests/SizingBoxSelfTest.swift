// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit
import SwiftUI

/// The sizing box every editor shares: the sums behind it, then each editor dragged with real mouse events.
extension BugfixSelfTest {
    static func sizingBox(_ check: (String, Bool) -> Void) async {
        sizingSums(check)
        await sizingByMouse(check)
        await editorLetGo(check)
        rowsReadable(check)
    }

    /// The slide editor holds on to nothing when it closes. Its slide is handed to it through an object, which can only go once
    /// everything holding the editor has.
    private static func editorLetGo(_ check: (String, Bool) -> Void) async {
        final class Kept { var slide = Slide(elements: [SlideElement(text: "Practice")]) }
        final class Gone { weak var it: Kept? }
        let size = CGSize(width: 480, height: 270)
        var left: [Gone] = []
        for _ in 1...3 {
            let gone = Gone()
            do {
                let kept = Kept(); gone.it = kept
                let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
                w.isReleasedWhenClosed = false
                w.contentView = NSHostingView(rootView: AnyView(SlideCanvasEditor(slide: Binding(get: { kept.slide }, set: { kept.slide = $0 }), theme: Theme(name: "Practice"),
                                                                                 selection: .constant([kept.slide.elements[0].id])).frame(width: size.width, height: size.height)))
                w.orderBack(nil)
                try? await Task.sleep(nanoseconds: 200_000_000)
                w.contentView = NSView()
                w.close()
            }
            left.append(gone)
        }
        for _ in 0..<30 where left.contains(where: { $0.it != nil }) { try? await Task.sleep(nanoseconds: 100_000_000) }
        check("editor.letGo", left.allSatisfy { $0.it == nil })
    }

    /// On the strong highlight macOS gives the picked row of a list with the keyboard, words are its own white, never the
    /// app's blue; elsewhere they keep their colour.
    private static func rowsReadable(_ check: (String, Bool) -> Void) {
        func colour(_ ground: BackgroundProminence) -> NSColor? {
            let r = ImageRenderer(content: Rectangle().frame(width: 8, height: 8).rowInk(Signal.accent).environment(\.backgroundProminence, ground))
            return r.cgImage.flatMap { NSBitmapImageRep(cgImage: $0).colorAt(x: 4, y: 4)?.usingColorSpace(.sRGB) }
        }
        let strong = colour(.increased), plain = colour(.standard)
        check("rows.readable", strong.map { min($0.redComponent, $0.greenComponent, $0.blueComponent) > 0.95 } == true)
        check("rows.keepColour", plain.map { $0.redComponent < 0.5 && $0.blueComponent > 0.9 } == true)
    }

    /// Whatever is pulled, however far, the opposite side or corner stays exactly where it was, and a slow steady pull
    /// never makes the box jump.
    private static func sizingSums(_ check: (String, Bool) -> Void) {
        let boxes = [Box(x: 480, y: 270, w: 960, h: 540), Box(x: 120.5, y: 90.25, w: 333.3, h: 701.7)]
        let limit = CGRect(origin: .zero, size: canvasSize), lines = Snapper(others: [Box(x: 300, y: 200, w: 500, h: 400)])
        let rules: [BoxHandle.Rules] = [
            .init(), .init(keepShape: true), .init(minSize: CGSize(width: 100, height: 60), limit: limit),
            .init(limit: limit, snapper: lines, within: 12), .init(keepShape: true, limit: limit, snapper: lines, within: 12),
            .init(limit: limit, snapper: lines, within: 14, step: 10), .init(keepShape: true, maxSize: CGSize(width: 1200, height: 1200), limit: limit),
        ]
        let pulls: [(Double, Double)] = [(0.4, 0.4), (37, -21), (-250, 410), (5000, 5000), (-5000, -5000), (5000, -5000)]
        var moved: [String] = [], outside: [String] = [], shape: [String] = []
        for o in boxes { for hd in BoxHandle.allCases { for (n, r) in rules.enumerated() { for (dx, dy) in pulls {
            let b = hd.resize(o, dx: dx, dy: dy, rules: r).box
            let what = "\(hd) rules \(n) by \(dx), \(dy): \(b)"
            if !hd.movesLeft, abs(b.x - o.x) > 0.001 { moved.append(what) }
            if !hd.movesRight, abs(b.x + b.w - o.x - o.w) > 0.001 { moved.append(what) }
            if !hd.movesTop, abs(b.y - o.y) > 0.001 { moved.append(what) }
            if !hd.movesBottom, abs(b.y + b.h - o.y - o.h) > 0.001 { moved.append(what) }
            if b.w < 19 || b.h < 19 { outside.append(what) }
            if r.limit != nil, b.x < -0.5 || b.y < -0.5 || b.x + b.w > 1920.5 || b.y + b.h > 1080.5 { outside.append(what) }
            if let m = r.maxSize, b.w > m.width + 0.5 || b.h > m.height + 0.5 { outside.append(what) }
            // Whole points on the moving sides bend the shape by about a point.
            if r.keepShape, hd.isCorner, abs(b.w * o.h / o.w - b.h) > 2.5 { shape.append(what) }
        } } } }
        if !(moved + outside + shape).isEmpty { print("sizing: moved \(moved) outside \(outside) shape \(shape)") }
        check("sizing.oppositeSideStays", moved.isEmpty)
        check("sizing.staysInLimits", outside.isEmpty)
        check("sizing.keepsShape", shape.isEmpty)

        // Half a point at a time in every direction, also those where the width and the height disagree.
        var steady = true
        for keep in [false, true] { for hd in BoxHandle.allCases { for turn in stride(from: 0.0, to: 360, by: 30) {
            var last = boxes[0]
            for i in 1...300 {
                let d = Double(i) * 0.5, a = turn * .pi / 180
                let b = hd.resize(boxes[0], dx: d * cos(a), dy: d * sin(a), rules: .init(keepShape: keep)).box
                if abs(b.w - last.w) > 2.01 || abs(b.h - last.h) > 2.01 { steady = false }
                last = b
            }
        } } }
        check("sizing.noJumps", steady)

        // A side lands on a line near it and says which; off the lines a stage item lands on tens.
        let onLine = BoxHandle.right.resize(boxes[0], dx: 355, dy: 0, rules: .init(snapper: Snapper(others: []), within: 10))
        check("sizing.lines", onLine.guidesX == [Box.safe.x + Box.safe.w] && onLine.box.x + onLine.box.w == Box.safe.x + Box.safe.w && onLine.box.x == 480)
        check("sizing.steps", BoxHandle.right.resize(boxes[0], dx: 33, dy: 0, rules: .init(step: 10)).box.w == 990)

        // A turned box: the corner opposite stays put on the canvas.
        func corner(_ hd: BoxHandle, _ b: Box, _ turn: Double) -> CGPoint {
            let a = turn * .pi / 180, p = hd.point(in: b), mx = b.x + b.w / 2, my = b.y + b.h / 2
            return CGPoint(x: mx + (p.x - mx) * cos(a) - (p.y - my) * sin(a), y: my + (p.x - mx) * sin(a) + (p.y - my) * cos(a))
        }
        let turned = Box(x: 900, y: 700, w: 600, h: 300)
        let after = BoxHandle.bottomRight.resize(turned, dx: 80, dy: 60, rules: .init(rotation: 30)).box
        let was = corner(.topLeft, turned, 30), now = corner(.topLeft, after, 30)
        check("sizing.turned", after.w > turned.w && abs(was.x - now.x) < 0.01 && abs(was.y - now.y) < 0.01)

        // Every handle of a box as big as the canvas is inside the canvas, where it can be reached.
        let small = CGSize(width: 960, height: 540)
        check("sizing.reachable", BoxHandle.allCases.allSatisfy { hd in
            let p = hd.place(in: Box(x: 0, y: 0, w: 1920, h: 1080), scale: CGSize(width: 0.5, height: 0.5), area: small)
            return p.x >= 5 && p.y >= 5 && p.x <= small.width - 5 && p.y <= small.height - 5
        })

        // Edit media: a corner keeps the picture's shape, a side stretches it, and neither goes past what Custom allows.
        let wide = CGSize(width: 1920, height: 1080)
        func media(_ hd: BoxHandle, _ dx: Double, _ dy: Double, zoom: Double = 1) -> Box {
            hd.resize(boxes[0], dx: dx, dy: dy, rules: MediaEditorSheet.sizeRules(hd, frame: wide, zoom: zoom, free: true, within: 0)).box
        }
        let grown = media(.bottomRight, 96, 54), wider = media(.left, -100, 0), most = media(.bottomRight, 9000, 9000), zoomed = media(.right, 9000, 0, zoom: 0.5)
        check("sizing.media", grown == Box(x: 480, y: 270, w: 1056, h: 594) && wider == Box(x: 380, y: 270, w: 1060, h: 540)
              && most == Box(x: 480, y: 270, w: 3840, h: 2160) && zoomed.w == 1920)
    }

    /// Takes a press while its window is behind others. macOS would use the first press only to bring the window forward.
    private final class PressableView: NSHostingView<AnyView> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    /// Shows a view, drags from one place to another in steps, and lets go. Places are in the view, from its top left.
    static func dragged(_ v: some View, _ size: CGSize, from a: CGPoint, by d: CGSize, during: () -> Void = {}) async {
        let w = NSWindow(contentRect: NSRect(x: 80, y: 80, width: size.width, height: size.height), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = PressableView(rootView: AnyView(v.frame(width: size.width, height: size.height)))
        w.orderBack(nil)
        try? await Task.sleep(nanoseconds: 300_000_000)
        func send(_ type: NSEvent.EventType, _ part: Double) async {
            if let e = NSEvent.mouseEvent(with: type, location: NSPoint(x: a.x + d.width * part, y: size.height - a.y - d.height * part), modifierFlags: [],
                                          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0,
                                          clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) { w.sendEvent(e) }
            try? await Task.sleep(nanoseconds: 16_000_000)
        }
        await send(.leftMouseDown, 0)
        for i in 1...12 { await send(.leftMouseDragged, Double(i) / 12) }
        during()
        await send(.leftMouseUp, 1)
        try? await Task.sleep(nanoseconds: 120_000_000)
        w.close()
    }

    /// Every editor, by its handles and by the middle of the box. What isn't pulled must not move, and an editor whose
    /// changes go straight to the library must save once, at the end.
    private static func sizingByMouse(_ check: (String, Bool) -> Void) async {
        final class Held<T> { var it: T { didSet { saves += 1 } }; var saves = 0; init(_ v: T) { it = v }
            var binding: Binding<T> { Binding(get: { self.it }, set: { self.it = $0 }) } }
        let size = CGSize(width: 960, height: 540), start = Box(x: 480, y: 270, w: 800, h: 540)
        func place(_ hd: BoxHandle, _ b: Box = Box(x: 480, y: 270, w: 800, h: 540)) -> CGPoint { hd.place(in: b, scale: CGSize(width: 0.5, height: 0.5), area: size) }
        func near(_ a: Box, _ b: Box) -> Bool { abs(a.x - b.x) <= 2 && abs(a.y - b.y) <= 2 && abs(a.w - b.w) <= 2 && abs(a.h - b.h) <= 2 }
        var wrong: [String] = []
        func say(_ what: String, _ got: Box, _ want: Box) -> Bool { let ok = near(got, want); if !ok { wrong.append("\(what): \(got), not \(want)") }; return ok }

        // The theme editor.
        var theme = Theme(name: "Practice"); theme.textBox = start
        let t = Held(theme); var during = -1
        await dragged(ThemeCanvas(theme: t.binding, sample: .song), size, from: place(.right), by: CGSize(width: 60, height: 0)) { during = t.saves }
        check("sizing.theme.side", say("theme side", t.it.textBox, Box(x: 480, y: 270, w: 920, h: 540)))
        check("sizing.theme.savedOnce", during == 0 && t.saves == 1)
        t.it.textBox = start; t.saves = 0
        await dragged(ThemeCanvas(theme: t.binding, sample: .song), size, from: place(.topLeft), by: CGSize(width: 40, height: 30))
        check("sizing.theme.corner", say("theme corner", t.it.textBox, Box(x: 560, y: 330, w: 720, h: 480)))
        t.it.textBox = start; t.saves = 0
        await dragged(ThemeCanvas(theme: t.binding, sample: .song), size, from: CGPoint(x: 440, y: 270), by: CGSize(width: -30, height: 20)) { during = t.saves }
        check("sizing.theme.move", say("theme move", t.it.textBox, Box(x: 420, y: 310, w: 800, h: 540)) && during == 0 && t.saves == 1)

        // The slide editor, straight and turned.
        let words = SlideElement(text: "Practice", box: start)
        let s = Held(Slide(elements: [words]))
        await dragged(SlideCanvasEditor(slide: s.binding, theme: theme, selection: .constant([words.id]), snapping: false), size, from: place(.left), by: CGSize(width: -50, height: 0))
        check("sizing.slide.side", say("slide side", s.it.elements[0].box, Box(x: 380, y: 270, w: 900, h: 540)))
        s.it.elements[0].box = start
        await dragged(SlideCanvasEditor(slide: s.binding, theme: theme, selection: .constant([words.id]), snapping: false), size, from: CGPoint(x: 440, y: 270), by: CGSize(width: 30, height: 20))
        check("sizing.slide.move", say("slide move", s.it.elements[0].box, Box(x: 540, y: 310, w: 800, h: 540)))
        var shape = SlideElement(kind: .shape, box: start); shape.rotation = 90
        let q = Held(Slide(elements: [shape]))
        // Turned a quarter, its right side faces down.
        await dragged(SlideCanvasEditor(slide: q.binding, theme: theme, selection: .constant([shape.id]), snapping: false), size,
                      from: BoxHandle.right.place(in: start, scale: CGSize(width: 0.5, height: 0.5), area: size, rotation: 90), by: CGSize(width: 0, height: 25))
        check("sizing.slide.turned", say("slide turned", q.it.elements[0].box, Box(x: 455, y: 295, w: 850, h: 540)))
        s.it.elements[0].box = start; s.it.elements[0].locked = true
        await dragged(SlideCanvasEditor(slide: s.binding, theme: theme, selection: .constant([words.id]), snapping: false), size, from: place(.right), by: CGSize(width: 50, height: 0))
        check("sizing.slide.locked", s.it.elements[0].box == start)

        // A stage layout: its canvas is as wide as the editor less the column beside it.
        let item = StageItem(kind: .clock, box: Box(x: 400, y: 300, w: 600, h: 200), size: 60)
        let l = Held(StageLayout(name: "Practice", items: [item]))
        let k = 0.5, stage = CGSize(width: 960 + 18 + 250, height: 620)
        await dragged(StageLayoutEditor(layout: l.binding, selection: item.id).frame(maxHeight: .infinity, alignment: .top), stage, from: CGPoint(x: 1000 * k + 5, y: 400 * k), by: CGSize(width: 45, height: 0)) { during = l.saves }
        check("sizing.stage.side", say("stage side", l.it.items[0].box, Box(x: 400, y: 300, w: 690, h: 200)) && during == 0 && l.saves == 1)
        l.it.items[0].box = item.box; l.saves = 0
        await dragged(StageLayoutEditor(layout: l.binding, selection: item.id).frame(maxHeight: .infinity, alignment: .top), stage, from: CGPoint(x: 700 * k, y: 400 * k), by: CGSize(width: 45, height: 30)) { during = l.saves }
        check("sizing.stage.move", say("stage move", l.it.items[0].box, Box(x: 490, y: 360, w: 600, h: 200)) && during == 0 && l.saves == 1)

        // A screen on a canvas.
        let store = Store.shared, ui = UIState.shared, before = store.show, picked = ui.canvasScreenID
        let canvas = MediaCanvas(name: "Practice wall", width: 1920, height: 1080)
        var wall = ScreenConfig(name: "Practice panel"); wall.canvasID = canvas.id; wall.canvasPart = CanvasPart(x: 0.25, y: 0.25, w: 0.5, h: 0.5)
        store.editShow { $0.canvases.append(canvas); $0.screens.append(wall) }
        ui.canvasScreenID = wall.id
        func part() -> Box { let p = store.show.screens.first { $0.id == wall.id }?.canvasPart ?? CanvasPart(); return Box(x: p.x * 1920, y: p.y * 1080, w: p.w * 1920, h: p.h * 1080) }
        let panel = Box(x: 480, y: 270, w: 960, h: 540); var midway = panel
        await dragged(CanvasStage(canvasID: canvas.id), size, from: place(.bottomRight, panel), by: CGSize(width: 40, height: 20)) { midway = part() }
        check("sizing.canvas.corner", say("canvas corner", part(), Box(x: 480, y: 270, w: 1040, h: 580)) && midway == panel)
        ui.canvasScreenID = picked
        store.editShow { $0 = before }
        if !wrong.isEmpty { print("screens sizing: \(wrong)") }
    }
}
#endif
