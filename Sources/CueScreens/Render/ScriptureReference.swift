import Foundation

/// Where a scripture slide's reference line ("John 3:16 KJV") is drawn.
///
/// A reading's slides keep the reference as the last line of their words, so the words read whole wherever
/// they go: the editor, the stage notes, an export. On screen that line is lifted out and set small in a
/// corner of the canvas, clear of the verse, unless the theme keeps it with the verse. Each theme chooses, so
/// a screen whose look uses another theme (a stream layout with a camera box in one corner) can put the
/// reference somewhere else.
enum ReferencePlace: String, Codable, CaseIterable, Identifiable {
    case bottomLeft, bottomRight, topLeft, topRight, withVerse

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .withVerse: "With the verse"
        }
    }

    var isBottom: Bool { self == .bottomLeft || self == .bottomRight }
    var isLeft: Bool { self == .bottomLeft || self == .topLeft }
}

enum ScriptureReference {
    /// The reference's size as a share of the verse's, and the smallest it is drawn.
    static let scale = 0.55
    static let smallest = 30.0
    /// How far the reference sits from the canvas's sides, and from its top or bottom.
    static let sideMargin = 110.0
    static let edgeMargin = 56.0
    /// The room kept between the reference and the verse.
    static let gap = 24.0
    static let width = 1200.0

    /// The verse and the reference of a slide's words, when the last line is the slide's own reference: the
    /// label followed by a translation's short name ("John 3:16 KJV"), or the label alone when it has a
    /// verse in it ("John 3:16"). `translation` is the name the Bible recorded, which can be more than a word.
    /// Nil for any other slide, so nothing but a scripture reference is moved.
    static func split(_ text: String, label: String, translation: String? = nil) -> (verse: String, reference: String)? {
        let label = label.trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty, label.contains(where: \.isNumber),
              let cut = text.lastIndex(of: "\n") else { return nil }
        let last = text[text.index(after: cut)...].trimmingCharacters(in: .whitespaces)
        let isReference: Bool
        if last == label {
            isReference = label.contains(":")
        } else if last.hasPrefix(label + " ") {
            let short = last.dropFirst(label.count + 1)
            isReference = !short.isEmpty && (short.count <= 12 && !short.contains(" ") || String(short) == translation)
        } else {
            isReference = false
        }
        guard isReference else { return nil }
        var verse = String(text[..<cut])
        while let c = verse.last, c.isWhitespace { verse.removeLast() }
        return verse.isEmpty ? nil : (verse, last)
    }

    /// The box the reference is drawn in for a place, tall enough for one line at `size`.
    static func box(_ place: ReferencePlace, size: Double) -> Box {
        let h = (size * 1.5).rounded()
        return Box(x: place.isLeft ? sideMargin : canvasSize.width - sideMargin - width,
                   y: place.isBottom ? canvasSize.height - edgeMargin - h : edgeMargin,
                   w: width, h: h)
    }

    /// The slide's elements as they are drawn with `theme`. A scripture slide's main words (the text that
    /// follows the theme's box) are drawn without their reference line, in a box that stops short of the
    /// reference, and the reference is drawn after them in its corner. Every other slide is as it is stored.
    /// A theme set to keeps the reference with the verse. So does one with no room to give up: a text box
    /// that is a band of the canvas (a lower third) which the reference would cut into, or any box that would
    /// lose more than half its height.
    static func elements(_ slide: Slide, theme: Theme) -> [SlideElement] {
        let place = theme.reference ?? .bottomLeft
        guard place != .withVerse,
              let i = slide.elements.firstIndex(where: { $0.kind == .text && $0.box == .safe }),
              let parts = split(slide.elements[i].text, label: slide.label, translation: slide.scripture?.translation) else { return slide.elements }
        let main = slide.elements[i]

        var style = main.textStyle(theme.text)
        style.size = max(smallest, style.size * scale)
        style.hAlign = place.isLeft ? .leading : .trailing
        style.vAlign = place.isBottom ? .bottom : .top
        style.shrinkToFit = true
        style.animation = nil
        style.scroll = nil
        style.list = .none
        let refBox = box(place, size: style.size)

        var verseBox = theme.textBox
        if place.isBottom {
            let bottom = min(verseBox.y + verseBox.h, refBox.y - gap)
            verseBox.h = bottom - verseBox.y
        } else {
            let top = max(verseBox.y, refBox.y + refBox.h + gap)
            verseBox.h = verseBox.y + verseBox.h - top
            verseBox.y = top
        }
        let squeezed = verseBox != theme.textBox
        if squeezed, theme.textBox.h < canvasSize.height / 3 || verseBox.h < theme.textBox.h / 2 { return slide.elements }

        var verse = main
        verse.text = parts.verse
        if squeezed { verse.box = verseBox }

        var reference = SlideElement(text: parts.reference, box: refBox, style: style)
        reference.id = referenceID(main.id)
        reference.name = "Reference"
        reference.opacity = main.opacity

        var out = slide.elements
        out[i] = verse
        out.insert(reference, at: i + 1)
        return out
    }

    /// The reference's own id, made from its verse's, so the drawn reference is the same view from one
    /// redraw to the next.
    private static func referenceID(_ id: UUID) -> UUID {
        var u = id.uuid
        u.15 ^= 0x5A
        return UUID(uuid: u)
    }
}
