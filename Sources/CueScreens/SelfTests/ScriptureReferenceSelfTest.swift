// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import Foundation

/// Checks for the reference line of a scripture slide, drawn apart from its verse (`ScriptureReference`).
/// Part of the main regression suite (`BugfixSelfTest`). The words here are from the King James Version.
extension BugfixSelfTest {
    static func scriptureReference(_ check: (String, Bool) -> Void) {
        let verse = "For God so loved the world, that he gave his only begotten Son"
        let slide = Slide.text(verse + "\nJohn 3:16 KJV", label: "John 3:16")

        // Only a reference line is lifted out: the slide's label, with or without a translation's short name.
        let parts = ScriptureReference.split(verse + "\nJohn 3:16 KJV", label: "John 3:16")
        check("reference.split", parts?.verse == verse && parts?.reference == "John 3:16 KJV")
        check("reference.split.noTranslation", ScriptureReference.split(verse + "\nJohn 3:16", label: "John 3:16")?.reference == "John 3:16")
        check("reference.split.range", ScriptureReference.split("a\nb\nJohn 3:16–17 NASB1995", label: "John 3:16–17")?.verse == "a\nb")
        check("reference.split.notOneLine", ScriptureReference.split("John 3:16 KJV", label: "John 3:16") == nil)
        check("reference.split.otherLastLine", ScriptureReference.split(verse + "\nAmen", label: "John 3:16") == nil)
        check("reference.split.wordsAfter", ScriptureReference.split(verse + "\nJohn 3:16 is the verse", label: "John 3:16") == nil)
        check("reference.split.noLabel", ScriptureReference.split(verse + "\nJohn 3:16 KJV", label: "") == nil)
        check("reference.split.plainLabel", ScriptureReference.split("Welcome\nWelcome home", label: "Welcome") == nil
              && ScriptureReference.split("One\nPoint 1", label: "Point 1") == nil)

        // Never set, a theme draws the reference small in the bottom left corner, and the verse stops short of it.
        let theme = Theme(name: "Reference check")
        let drawn = ScriptureReference.elements(slide, theme: theme)
        let ref = drawn.count == 2 ? drawn[1] : nil
        check("reference.drawnApart", drawn.count == 2 && drawn[0].text == verse && ref?.text == "John 3:16 KJV")
        check("reference.bottomLeft", ref.map { $0.box.x == ScriptureReference.sideMargin
            && $0.box.y + $0.box.h == canvasSize.height - ScriptureReference.edgeMargin && $0.style?.hAlign == .leading && $0.style?.vAlign == .bottom } ?? false)
        check("reference.smaller", ref.map { ($0.style?.size ?? 0) == theme.text.size * ScriptureReference.scale } ?? false)
        check("reference.verseClear", ref.map { drawn[0].box.y + drawn[0].box.h <= $0.box.y - ScriptureReference.gap } ?? false)
        check("reference.sameEachDraw", ScriptureReference.elements(slide, theme: theme).map(\.id) == drawn.map(\.id))
        check("reference.storedAsItWas", slide.elements.count == 1 && slide.elements[0].text == verse + "\nJohn 3:16 KJV")

        // Each theme chooses the place, so a stream layout can keep it out of the camera's corner.
        var right = theme
        right.reference = .bottomRight
        let r = ScriptureReference.elements(slide, theme: right)
        check("reference.bottomRight", r.count == 2 && r[1].box.x + r[1].box.w == canvasSize.width - ScriptureReference.sideMargin && r[1].style?.hAlign == .trailing)
        var top = theme
        top.reference = .topLeft
        let t = ScriptureReference.elements(slide, theme: top)
        check("reference.topLeft", t.count == 2 && t[1].box.y == ScriptureReference.edgeMargin && t[0].box.y >= t[1].box.y + t[1].box.h + ScriptureReference.gap)
        var with = theme
        with.reference = .withVerse
        check("reference.withVerse", ScriptureReference.elements(slide, theme: with) == slide.elements)

        // A lower third has no room to give up: its words keep the reference as their last line.
        var lower = theme
        lower.textBox = .lowerThird
        check("reference.lowerThirdKeepsIt", ScriptureReference.elements(slide, theme: lower) == slide.elements)

        // A slide that isn't a reading, and words in a box of their own, are drawn as they are stored.
        let lyric = Slide.text("Amazing grace how sweet the sound\nThat saved a wretch like me", label: "Verse 1")
        check("reference.lyricsUntouched", ScriptureReference.elements(lyric, theme: theme) == lyric.elements)
        var placed = slide
        placed.elements[0].box = Box(x: 200, y: 200, w: 800, h: 400)
        check("reference.ownBoxUntouched", ScriptureReference.elements(placed, theme: theme) == placed.elements)

        // The place is kept with the theme, and a theme saved before it had one still loads.
        let saved = (try? JSONEncoder().encode(right)).flatMap { try? JSONDecoder().decode(Theme.self, from: $0) }
        check("reference.saved", saved?.reference == .bottomRight)
        let older = try? JSONDecoder().decode(Theme.self, from: Data(#"{"name":"Older"}"#.utf8))
        check("reference.olderTheme", older != nil && older?.reference == nil)

        // A reading made by the app is drawn this way: a slide per verse, each with its own reference.
        if let p = (try? Bible.kjv.passages("John 3:16-17")).map({ Bible.kjv.presentation($0) }) {
            let slides = p.groups.flatMap(\.slides)
            check("reference.readings", slides.count == 2 && slides.allSatisfy { s in
                let d = ScriptureReference.elements(s, theme: theme)
                return d.count == 2 && d[1].text == s.label + " KJV" && !d[0].text.contains(s.label)
            })
        } else {
            check("reference.readings", false)
        }
    }
}
#endif
