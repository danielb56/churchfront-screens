// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import AppKit
import CoreTransferable
import SwiftUI

/// Every screen shows the slide that is live, however quickly the slides come, and what is dragged stays in the app.
extension BugfixSelfTest {
    /// Puts a slide live from inside a drawing pass, as a click on a slide does.
    @Observable @MainActor final class SlideAsk { var slide = 0; var turn = 0 }

    private struct AsksWhileDrawing: View {
        var ask: SlideAsk
        var go: (Int) -> Void
        var body: some View { Color.clear.frame(width: 1, height: 1).onChange(of: ask.turn) { _, _ in go(ask.slide) } }
    }

    /// A plain screen, a stream that draws the words with a lower third theme, and a stage screen, beside each other. Each
    /// slide is a longer row of letters, so its width says which one a screen is showing.
    static func screensKeepUp(rounds: Int = 2, _ check: (String, Bool) -> Void) async {
        let store = Store.shared, live = Live.shared
        let before = store.show
        live.perform(.clearAll, source: "test")
        let words = StageLayout(name: "Made-up stage", items: [StageItem(kind: .currentText, box: Box(x: 100, y: 100, w: 1720, h: 800), size: 90)])
        let side = ScreenConfig(name: "Made-up side"), stream = ScreenConfig(name: "Made-up stream")
        let stage = ScreenConfig(name: "Made-up stage", role: .stage, stageLayoutID: words.id)
        let screens = [side.id, stream.id, stage.id]
        var look = Look(name: "Made-up service")
        look.screens[side.id] = ScreenLook(layers: [.media, .slide, .announcements, .messages])
        look.screens[stream.id] = ScreenLook(layers: [.slide], themeID: Defaults.lowerThirdThemeID)
        store.editShow { $0.screens += [side, stream, stage]; $0.stageLayouts.append(words); $0.looks.append(look); $0.lookID = look.id }
        let count = 8
        let song = Presentation(name: "Practice letters", kind: .song, groups: [
            SlideGroup(name: "Verse 1", color: .white, slides: (1...count).map { .text(String(repeating: "M", count: $0)) })])
        store.update(song)
        // The same words are the same picture, so drawing a screen again is not a change of slide.
        check("screens.wordsKeepIdentity", song.groups[0].slides[0].flattened == song.groups[0].slides[0].flattened)

        func go(_ n: Int) { live.perform(.triggerSlide(presentation: song.id, index: n), source: "test") }
        let ask = SlideAsk(), size = CGSize(width: 480, height: 270)
        let w = NSWindow(contentRect: NSRect(x: 40, y: 40, width: size.width, height: size.height * 3), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: VStack(spacing: 0) {
            ForEach(screens, id: \.self) { ScreenComposite(screenID: $0).frame(width: size.width, height: size.height) }
        }.background { AsksWhileDrawing(ask: ask, go: go) })
        w.orderBack(nil)       // behind everything: nobody needs to see it

        func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
        // How wide the words are on each screen, top to bottom, as a part of the screen.
        func widths() -> [Double] {
            guard let v = w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return [0, 0, 0] }
            v.cacheDisplay(in: v.bounds, to: rep)
            return screens.indices.map { n in
                var x0 = Int.max, x1 = -1
                for y in stride(from: rep.pixelsHigh * n / 3, to: rep.pixelsHigh * (n + 1) / 3, by: 4) {
                    for x in stride(from: 0, to: rep.pixelsWide, by: 3) where (rep.colorAt(x: x, y: y)?.brightnessComponent ?? 0) > 0.5 {
                        x0 = min(x0, x); x1 = max(x1, x)
                    }
                }
                return x1 < 0 ? 0 : Double(x1 - x0) / Double(rep.pixelsWide)
            }
        }
        // What each slide looks like once it has settled, taken from cleared screens.
        var known: [[Double]] = []
        for n in 0..<count {
            live.perform(.clear(.slide), source: "test")
            await wait(0.5)
            go(n)
            await wait(0.6)
            known.append(widths())
        }
        let apart = screens.indices.allSatisfy { s in (1..<count).allSatisfy { known[$0][s] > known[$0 - 1][s] + 0.01 } }
        check("screens.slidesTellApart", apart)
        if !apart { print("screens: slide widths \(known)") }

        // Each way of changing slides: how many, the seconds between them, and the seconds the app is busy after each.
        let paces: [(name: String, steps: Int, gap: Double, busy: Double, drawing: Bool)] = [
            ("sameMoment", 2, 0, 0, false), ("nextTurn", 2, 0.001, 0, false), ("oneFrame", 3, 0.016, 0, false),
            ("duringTheFade", 4, 0.12, 0, false), ("atTheFadesEnd", 3, 0.44, 0, false), ("whileBusy", 3, 0.01, 0.15, false),
            ("whileDrawing", 1, 0, 0, true), ("whileDrawingQuickly", 3, 0.016, 0, true),
        ]
        var at = 0
        for pace in paces {
            var wrong: [String] = []
            for round in 0..<rounds {
                for step in 0..<pace.steps {
                    // Forward, then back one, as when an operator corrects a slide.
                    at = (at + (round % 2 == 1 && step == pace.steps - 1 ? count - 1 : 1)) % count
                    if pace.drawing { ask.slide = at; ask.turn += 1 } else { go(at) }
                    if pace.busy > 0 { Thread.sleep(forTimeInterval: pace.busy) }
                    if pace.gap > 0 { await wait(pace.gap) }
                }
                await wait(0.7)
                let now = widths()
                let s = screens.indices.map { s in known.indices.min { abs(known[$0][s] - now[s]) < abs(known[$1][s] - now[s]) } ?? -1 }
                if s != [at, at, at] { wrong.append("live \(at), side \(s[0]), stream \(s[1]), stage \(s[2])") }
            }
            if !wrong.isEmpty { print("screens.\(pace.name): \(wrong)") }
            check("screens.\(pace.name)", wrong.isEmpty)
        }
        live.perform(.clear(.slide), source: "test")
        await wait(0.7)
        check("screens.clear", widths() == [0, 0, 0])

        w.close()
        live.perform(.clearAll, source: "test")
        store.delete(song.id)
        store.editShow { $0 = before }
    }

    /// Media, a macro or a song section let go of over the desktop: other apps are offered nothing (Finder saved a file),
    /// and a drop in the app still reads it.
    static func dragsStayInApp(_ check: (String, Bool) -> Void) async {
        let c = SlideCommand(title: "Practice", media: MediaRef(path: "#112233", kind: .color)), s = SectionDrag(groupID: UUID(), from: 2)
        if #available(macOS 15.2, *) {
            check("drag.nothingForOtherApps", c.exportedContentTypes(.all).isEmpty && s.exportedContentTypes(.all).isEmpty)
        }
        func back<T: Transferable>(_ item: T) async -> T? {
            let p = NSItemProvider()
            p.register(item)
            return await withCheckedContinuation { done in _ = p.loadTransferable(type: T.self) { done.resume(returning: try? $0.get()) } }
        }
        let c2 = await back(c), s2 = await back(s)
        check("drag.readsInApp", c2?.media?.path == "#112233" && s2?.groupID == s.groupID && s2?.from == 2)
    }
}
#endif
