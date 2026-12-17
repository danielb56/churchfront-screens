#if DEBUG
import SwiftUI

extension BugfixSelfTest {
    static func simpleEditor(_ check: (String, Bool) -> Void) {
        var tools = SimpleEditorTools()
        let closed = EditorFit(height: 700, showPanels: false)
        check("simpleEditor.closed", tools.tab == .slides && tools.drawerHeight(in: 700) == 0 && !closed.panels)
        tools.open = true
        let fits = [CGFloat(330), 420, 700].allSatisfy { height in
            let drawer = tools.drawerHeight(in: height)
            let fit = EditorFit(height: height - drawer, showPanels: false)
            return drawer > 0 && !fit.panels && fit.slide + EditorFit.strip + EditorFit.pad * 3 + drawer <= height
        }
        check("simpleEditor.drawerFits", fits)
        tools.tab = .words
        check("simpleEditor.words", tools.drawerHeight(in: 700) == 0)
        let names = SimpleEditorTools.Panel.allCases.map(\.rawValue) + SimpleEditorTools.Tab.allCases.map(\.rawValue)
        check("simpleEditor.labels", names.allSatisfy(HoverName.fits))

        var animation = TextAnimation.presets[0].1
        animation.buildOut = true
        check("simpleEditor.animationWords", animation.description(simple: true).contains("Animates")
              && animation.sentence.contains("Builds out"))

        // Duplicates share box IDs. An edit in a second box must stay on that slide alone.
        let store = Store.shared
        let original = store.heldSlides
        store.heldSlides = nil
        var box = SlideElement(text: "Go")
        box.spans = [TextSpan(text: "Go", look: RunLook(bold: true))]
        let a = Slide(elements: [SlideElement(text: "Title"), box], notes: "Remember", autoAdvance: 12)
        var b = a
        b.id = UUID()
        let p = Presentation(name: "Word field check", groups: [SlideGroup(name: "A", color: .white, slides: [a, b])])
        store.update(p)
        defer {
            store.dropHeldSlides()
            store.delete(p.id)
            store.heldSlides = original
        }
        let first = WordField(slide: a.id, box: box.id).binding(in: p.id, store: store)
        let second = WordField(slide: b.id, box: box.id).binding(in: p.id, store: store)
        second.wrappedValue = "Go again"
        check("simpleEditor.sharedIDs", first.wrappedValue == "Go" && second.wrappedValue == "Go again")
        first.wrappedValue = "Start\n\nNow"
        check("simpleEditor.waitForSave", store.heldCount(in: p.id) == 2 && store.presentation(p.id)?.groups == p.groups)
        store.dropHeldSlides()
        check("simpleEditor.revert", first.wrappedValue == "Go" && second.wrappedValue == "Go")
        first.wrappedValue = "Start\n\nNow"
        second.wrappedValue = "Go again"
        store.saveHeldSlides()
        let slides = store.presentation(p.id)?.groups.first?.slides ?? []
        let saved = slides.last
        check("simpleEditor.keepsLayout", slides.count == 2 && slides.first?.plainText == "Title\nStart\n\nNow"
              && saved?.notes == "Remember" && saved?.autoAdvance == 12 && saved?.plainText == "Title\nGo again")
        let spans = saved?.elements.last?.spans
        check("simpleEditor.keepsFormatting", spans?.first?.bold == true && spans?.map(\.text).joined() == "Go again")
    }
}
#endif
