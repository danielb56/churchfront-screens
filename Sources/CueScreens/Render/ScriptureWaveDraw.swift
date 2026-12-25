import SwiftUI
import CoreText
import CoreGraphics

/// Where everything in the Wave bar sits, on the 1920 by 1080 picture, measured from the church's approved
/// design. The bar is 1696 wide, 72 above the bottom edge, 191 tall for up to two lines of full size words, and
/// grows upward from the same bottom edge when the words need more lines.
struct ScriptureWaveLayout {
    static let frame = CGSize(width: 1920, height: 1080)
    static let side = 112.0, bottom = 72.0, width = 1696.0, baseHeight = 191.0, radius = 15.0
    /// The reference's column on the left, with the fine rule that closes it.
    static let columnWidth = 316.0, ruleWidth = 2.0, ruleHeight = 120.0
    /// The verse starts this far past the rule; the logo sits at the right with this much room either side.
    static let verseGap = 44.0, logoWidth = 112.0, logoLead = 98.0, logoTrail = 49.0
    static var verseWidth: Double { width - columnWidth - verseGap - logoLead - logoWidth - logoTrail }
    /// The verse's full size, its line height as a multiple of its size, and its letter spacing.
    static let verseSize = 49.0, lineSpacing = 1.2, tracking = -1.0
    /// The tallest block of words the 191 bar holds; past it the bar grows by the difference.
    static let verseLimit = 156.0
    /// The bar never climbs past the picture's safe area (5% in from the top). Words that would need more
    /// are not shown at all: they are never cut off and never drawn smaller than their size.
    static let safeInset = 54.0
    static var tallest: Double { frame.height - bottom - safeInset }

    let content: ScriptureWave.Content
    let fontSize: Double
    let lineHeight: Double
    let lines: [CTLine]
    let verseHeight: Double
    /// The bar, in the picture, from its top left.
    let plate: CGRect
    let fits: Bool

    init(_ content: ScriptureWave.Content) {
        self.content = content
        fontSize = (content.left ? 43.0 : Self.verseSize) * Double(content.percent) / 100
        lineHeight = fontSize * Self.lineSpacing
        // Give unusually long readings more room without taking over the speaker's half.
        var panelWidth = 692.0
        var wrapped = Self.breakLines(content.reading.body, size: fontSize, verseWidth: content.left ? panelWidth - 96 : Self.verseWidth)
        if content.left && content.percent == 85 {
            for wider in [764.0, 832.0, 864.0] {
                if 264 + Double(wrapped.count) * lineHeight <= Self.frame.height - 2 * Self.safeInset { break }
                panelWidth = wider
                wrapped = Self.breakLines(content.reading.body, size: fontSize, verseWidth: panelWidth - 96)
            }
        }
        lines = wrapped
        verseHeight = Double(lines.count) * lineHeight
        if content.left {
            let height = max(226, min(264, Self.frame.height - 2 * Self.safeInset - verseHeight)) + verseHeight
            plate = CGRect(x: 96, y: (Self.frame.height - height) / 2, width: panelWidth, height: height)
            fits = !lines.isEmpty && height <= Self.frame.height - 2 * Self.safeInset &&
                lines.allSatisfy { CTLineGetTypographicBounds($0, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth($0) <= panelWidth - 95 }
            return
        }
        let h = Self.baseHeight + max(0, verseHeight - Self.verseLimit)
        plate = CGRect(x: Self.side, y: Self.frame.height - Self.bottom - h, width: Self.width, height: h)
        fits = !lines.isEmpty && h <= Self.tallest + 0.5
    }

    /// How tall a block of words is at a size, as the bar would wrap it.
    static func verseHeight(of text: String, percent: Int) -> Double {
        let size = verseSize * Double(percent) / 100
        return Double(breakLines(text, size: size, balanced: false).count) * size * lineSpacing
    }

    /// How many lines the bar wraps words to at a size, without evening them out.
    static func lineCount(_ text: String, percent: Int) -> Int {
        breakLines(text, size: verseSize * Double(percent) / 100, balanced: false).count
    }

    static func verseFont(_ size: Double) -> CTFont { ScriptureWaveFonts.font("Manrope", size: size, weight: 660) }

    static func attributed(_ s: String, font: CTFont, tracking: Double, color: CGColor) -> CFAttributedString {
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTKernAttributeName as String): tracking,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ]
        return NSAttributedString(string: s, attributes: attrs)
    }

    /// The words wrapped to the verse's width. Line breaks in the slide are kept. A paragraph of two to six
    /// lines is evened out, as the design's balanced wrapping does: of every way to break it into that many
    /// lines, the one whose lines are closest to one length is used, so the last line isn't left with a word or
    /// two. Longer paragraphs fill each line in turn, as all do when not `balanced`; the number of lines is the same.
    static func breakLines(_ text: String, size: Double, verseWidth: Double = ScriptureWaveLayout.verseWidth, balanced: Bool = true) -> [CTLine] {
        let font = verseFont(size)
        var out: [CTLine] = []
        for raw in text.components(separatedBy: .newlines) {
            let para = raw.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
            guard !para.isEmpty else { continue }
            let string = attributed(para, font: font, tracking: tracking, color: ScriptureWaveRenderer.verseColor)
            let whole = CTLineCreateWithAttributedString(string)
            let ts = CTTypesetterCreateWithAttributedString(string)

            // The pieces a line can't be broken inside: words, and the halves of a word joined by a hyphen or dash.
            let units = Array(para.utf16)
            var pieces: [(start: Int, end: Int)] = []
            var start = 0
            for (i, u) in units.enumerated() {
                if u == 0x20 {
                    if i > start { pieces.append((start, i)) }
                    start = i + 1
                } else if u == 0x2D || u == 0x2013 || u == 0x2014, i + 1 < units.count, ![0x20, 0x22, 0x29, 0x2019, 0x201D].contains(units[i + 1]), i > start {
                    pieces.append((start, i + 1))
                    start = i + 1
                }
            }
            if units.count > start { pieces.append((start, units.count)) }
            guard !pieces.isEmpty else { continue }
            let from = pieces.map { Double(CTLineGetOffsetForStringIndex(whole, $0.start, nil)) }
            let to = pieces.map { Double(CTLineGetOffsetForStringIndex(whole, $0.end, nil)) }
            func width(_ a: Int, _ z: Int) -> Double { to[z] - from[a] }      // pieces a...z on one line

            // Each line filled in turn.
            var breaks: [Int] = [0]                   // the piece each line starts with
            for i in 1..<max(1, pieces.count) where width(breaks[breaks.count - 1], i) > verseWidth { breaks.append(i) }
            let count = breaks.count
            if balanced, count >= 2, count <= 6 {
                let n = pieces.count, far = Double.greatestFiniteMagnitude
                // best[l][j]: the least unevenness with the first j pieces on l lines.
                var best = Array(repeating: Array(repeating: far, count: n + 1), count: count + 1)
                var cut = Array(repeating: Array(repeating: 0, count: n + 1), count: count + 1)
                best[0][0] = 0
                for l in 1...count {
                    for j in l...n {
                        for i in (l - 1)..<j where best[l - 1][i] < far {
                            let w = width(i, j - 1)
                            guard w <= verseWidth || i == j - 1 else { continue }
                            let cost = best[l - 1][i] + (verseWidth - w) * (verseWidth - w)
                            if cost < best[l][j] { best[l][j] = cost; cut[l][j] = i }
                        }
                    }
                }
                if best[count][n] < far {
                    var even: [Int] = [], j = n
                    for l in stride(from: count, to: 0, by: -1) { j = cut[l][j]; even.insert(j, at: 0) }
                    breaks = even
                }
            }
            for (k, first) in breaks.enumerated() {
                let begin = pieces[first].start
                let end = k + 1 < breaks.count ? pieces[breaks[k + 1]].start : units.count
                out.append(CTTypesetterCreateLine(ts, CFRange(location: begin, length: end - begin)))
            }
        }
        return out
    }
}

/// The church's two typefaces at the exact weights the design names. Both are variable fonts in the app's
/// Brand folder, registered when the app starts.
enum ScriptureWaveFonts {
    private static func axis(_ tag: String) -> NSNumber {
        NSNumber(value: tag.unicodeScalars.reduce(UInt32(0)) { ($0 << 8) | $1.value })
    }

    static func font(_ family: String, size: Double, weight: Double, opticalSize: Double? = nil) -> CTFont {
        let base = CTFontCreateWithName(family as CFString, size, nil)
        var variation: [NSNumber: NSNumber] = [axis("wght"): NSNumber(value: weight)]
        if let o = opticalSize { variation[axis("opsz")] = NSNumber(value: o) }
        let desc = CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(base), [kCTFontVariationAttribute: variation] as CFDictionary)
        return CTFontCreateWithFontDescriptor(desc, size, nil)
    }

    /// False when a typeface didn't load and the system's stood in for it, for the Screens page to say so.
    static var loaded: Bool {
        ["Manrope", "Fraunces"].allSatisfy { (CTFontCopyFamilyName(CTFontCreateWithName($0 as CFString, 20, nil)) as String) == $0 }
    }
}

/// Draws the Wave bar with Core Graphics and Core Text, the same for an output's frame and for a preview. Drawn
/// straight into a bitmap that was cleared first, so a picture with no scripture is clear to the last pixel.
enum ScriptureWaveRenderer {
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static func rgb(_ hex: UInt32, _ alpha: Double = 1) -> CGColor {
        CGColor(colorSpace: space, components: [CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255, CGFloat(hex & 255) / 255, alpha])!
    }
    static let verseColor = rgb(0xfffdf9)
    private static let gold = rgb(0xf3c776), bookColor = rgb(0xffffff), translationColor = rgb(0xc2d5ef)

    /// The picture at `scale` (1 is 1920 by 1080), clear wherever the bar isn't.
    static func image(_ content: ScriptureWave.Content, scale: CGFloat) -> CGImage? {
        guard let ctx = canvas(scale) else { return nil }
        let layout = ScriptureWaveLayout(content)
        if layout.fits {
            // The kept sheet's pixels are copied in as they are, then the words go on top, so the picture is the
            // same to the last pixel as one drawn from the start.
            if let sheet = sheet(layout, scale: scale), let from = sheet.data, let to = ctx.data, sheet.bytesPerRow == ctx.bytesPerRow {
                memcpy(to, from, ctx.bytesPerRow * ctx.height)
            } else {
                drawSheet(layout, in: ctx)
            }
            drawWords(layout, in: ctx)
        }
        return ctx.makeImage()
    }

    /// A clear bitmap at `scale`, set to the picture's own coordinates: from the top left, y running down.
    static func canvas(_ scale: CGFloat) -> CGContext? {
        let w = Int((ScriptureWaveLayout.frame.width * scale).rounded()), h = Int((ScriptureWaveLayout.frame.height * scale).rounded())
        guard w > 0, h > 0,
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: scale, y: -scale)
        return ctx
    }

    /// The bar, its wave and the logo are the same for every verse that needs a bar of that size, and are most of
    /// the work of a picture, so the last few are kept drawn. A verse change then only draws its words.
    private struct SheetKey: Equatable { var left: Bool, opacity: Double, plate: CGRect, scale: CGFloat }
    private static let sheetLock = NSLock()
    private static var sheets: [(key: SheetKey, picture: CGContext)] = []
    private static let sheetsKept = 4

    private static func sheet(_ layout: ScriptureWaveLayout, scale: CGFloat) -> CGContext? {
        let key = SheetKey(left: layout.content.left, opacity: layout.content.opacity, plate: layout.plate, scale: scale)
        sheetLock.lock(); defer { sheetLock.unlock() }
        if let i = sheets.firstIndex(where: { $0.key == key }) {
            let hit = sheets.remove(at: i)
            sheets.append(hit)
            return hit.picture
        }
        guard let ctx = canvas(scale) else { return nil }
        drawSheet(layout, in: ctx)
        ctx.flush()
        sheets.append((key, ctx))
        if sheets.count > sheetsKept { sheets.removeFirst() }
        return ctx
    }

    /// Draws into a context already set to the picture's coordinates (1920 by 1080 from the top left, y down).
    static func draw(_ content: ScriptureWave.Content, in ctx: CGContext) {
        let layout = ScriptureWaveLayout(content)
        guard layout.fits else { return }
        drawSheet(layout, in: ctx)
        drawWords(layout, in: ctx)
    }

    /// Where the reference and the logo sit: along the left panel's top, or down the whole bar.
    private static func header(_ layout: ScriptureWaveLayout) -> CGRect {
        let p = layout.plate
        return layout.content.left ? CGRect(x: p.minX, y: p.minY, width: p.width, height: 182) : p
    }

    static func quality(_ ctx: CGContext) {
        ctx.setShouldAntialias(true)
        ctx.setAllowsAntialiasing(true)
        ctx.interpolationQuality = .high
        // The Mac's font smoothing, as the browser drew the approved preview: the lettering a touch heavier.
        // In a picture with transparency it stays shades of grey, so no coloured edges go into the key.
        ctx.setAllowsFontSmoothing(true)
        ctx.setShouldSmoothFonts(true)
    }

    /// Everything but the words. Nothing here may depend on the reading itself.
    private static func drawSheet(_ layout: ScriptureWaveLayout, in ctx: CGContext) {
        let content = layout.content, p = layout.plate, header = header(layout)
        ctx.saveGState()
        quality(ctx)
        // The background, the wave and the rule are one sheet, faded together.
        ctx.saveGState()
        ctx.setAlpha(content.opacity)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        let rounded = CGPath(roundedRect: p, cornerWidth: ScriptureWaveLayout.radius, cornerHeight: ScriptureWaveLayout.radius, transform: nil)
        ctx.saveGState()
        shadow(ctx, x: 0, y: 8, blur: 25, color: rgb(0x000000, 0.2))
        ctx.addPath(rounded); ctx.setFillColor(rgb(0x07172d)); ctx.fillPath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(rounded); ctx.clip()
        background(ctx, in: p)
        if content.left {
            ctx.saveGState()
            ctx.clip(to: header)
            wave(ctx, in: CGRect(x: p.maxX - 1390, y: p.minY, width: 1390, height: header.height))
            ctx.restoreGState()
            ctx.setFillColor(rgb(0xdceafe, 0.32))
            ctx.fill(CGRect(x: p.minX, y: header.maxY, width: p.width, height: 2))
        } else {
            wave(ctx, in: p)
            ctx.setFillColor(rgb(0xdceafe, Double(0x47) / 255))
            ctx.fill(CGRect(x: p.minX + ScriptureWaveLayout.columnWidth - ScriptureWaveLayout.ruleWidth, y: p.midY - ScriptureWaveLayout.ruleHeight / 2,
                            width: ScriptureWaveLayout.ruleWidth, height: ScriptureWaveLayout.ruleHeight))
        }
        ctx.restoreGState()
        ctx.endTransparencyLayer()
        ctx.restoreGState()
        logo(in: header, ctx: ctx)
        ctx.restoreGState()
    }

    private static func drawWords(_ layout: ScriptureWaveLayout, in ctx: CGContext) {
        let content = layout.content
        ctx.saveGState()
        quality(ctx)
        // The lettering and the logo stay at full strength, each with a soft dark edge so they read over
        // whatever shows through. A fainter sheet gets a heavier edge.
        let faint = content.opacity <= 0.3
        let edges: [(x: Double, y: Double, blur: Double, alpha: Double)] = faint
            ? [(0, 0, 12, Double(0xbb) / 255), (0, 0, 3, 1), (0, 2, 5, 1)]
            : [(0, 0, 2, Double(0x88) / 255), (0, 2, 5, Double(0xbb) / 255)]
        reference(content.reading, in: header(layout), ctx: ctx, edges: edges)
        verse(layout, ctx: ctx, edges: edges)
        ctx.restoreGState()
    }

    // MARK: The sheet

    /// The design's 102 degree gradient: from the top left's blue through near black and back toward blue.
    static func background(_ ctx: CGContext, in p: CGRect) {
        let angle = 102 * Double.pi / 180
        let dir = CGPoint(x: sin(angle), y: -cos(angle))
        let length = abs(p.width * dir.x) + abs(p.height * dir.y)
        let colors = [rgb(0x002e70), rgb(0x07172d), rgb(0x020d1d), rgb(0x041c3e)] as CFArray
        guard let g = CGGradient(colorsSpace: space, colors: colors, locations: [0, 0.21, 0.8, 1]) else { return }
        ctx.drawLinearGradient(g, start: CGPoint(x: p.midX - dir.x * length / 2, y: p.midY - dir.y * length / 2),
                               end: CGPoint(x: p.midX + dir.x * length / 2, y: p.midY + dir.y * length / 2),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    /// The wave at the bar's right end: the design's five shapes, drawn on its 1696 by 191 sheet and stretched
    /// to the bar's height when the bar grows.
    static func wave(_ ctx: CGContext, in p: CGRect) {
        ctx.saveGState()
        ctx.translateBy(x: p.minX, y: p.minY)
        ctx.scaleBy(x: p.width / ScriptureWaveLayout.width, y: p.height / ScriptureWaveLayout.baseHeight)

        let back = CGMutablePath()
        back.move(to: CGPoint(x: 1232, y: 201))
        back.addCurve(to: CGPoint(x: 1654, y: -21), control1: CGPoint(x: 1509, y: 172), control2: CGPoint(x: 1410, y: -17))
        back.addLine(to: CGPoint(x: 1710, y: -32)); back.addLine(to: CGPoint(x: 1710, y: 219)); back.closeSubpath()
        ctx.addPath(back); ctx.setFillColor(rgb(0x0b3c7a)); ctx.fillPath()

        // The crest, lit from its lower left. Its gradient runs across the shape's own bounds.
        let crest = CGMutablePath()
        crest.move(to: CGPoint(x: 1298, y: 201))
        crest.addCurve(to: CGPoint(x: 1699, y: -5), control1: CGPoint(x: 1560, y: 166), control2: CGPoint(x: 1465, y: -18))
        crest.addLine(to: CGPoint(x: 1699, y: 212)); crest.closeSubpath()
        if let g = CGGradient(colorsSpace: space, colors: [rgb(0x087ffa), rgb(0x0054cc), rgb(0x003989)] as CFArray, locations: [0, 0.56, 1]) {
            let b = crest.boundingBoxOfPath
            ctx.saveGState()
            ctx.addPath(crest); ctx.clip()
            ctx.translateBy(x: b.minX, y: b.minY); ctx.scaleBy(x: b.width, y: b.height)
            ctx.drawLinearGradient(g, start: CGPoint(x: 0.25, y: 1), end: CGPoint(x: 1, y: 0.15), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            ctx.restoreGState()
        }

        // The foam line, fading in from the left.
        let foam = CGMutablePath()
        foam.move(to: CGPoint(x: 1220, y: 203))
        foam.addCurve(to: CGPoint(x: 1679, y: -11), control1: CGPoint(x: 1540, y: 173), control2: CGPoint(x: 1394, y: -16))
        if let g = CGGradient(colorsSpace: space, colors: [rgb(0x1783ff, 0), rgb(0x88c3ff)] as CFArray, locations: [0, 1]) {
            let b = foam.boundingBoxOfPath
            ctx.saveGState()
            ctx.addPath(foam); ctx.setLineWidth(4); ctx.replacePathWithStrokedPath(); ctx.clip()
            ctx.drawLinearGradient(g, start: CGPoint(x: b.minX, y: b.midY), end: CGPoint(x: b.maxX, y: b.midY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            ctx.restoreGState()
        }

        let line = CGMutablePath()
        line.move(to: CGPoint(x: 1340, y: 200))
        line.addCurve(to: CGPoint(x: 1740, y: 5), control1: CGPoint(x: 1613, y: 163), control2: CGPoint(x: 1473, y: -27))
        ctx.addPath(line); ctx.setLineWidth(3); ctx.setStrokeColor(rgb(0xf6ca81)); ctx.strokePath()

        let swell = CGMutablePath()
        swell.move(to: CGPoint(x: 1477, y: 203))
        swell.addQuadCurve(to: CGPoint(x: 1701, y: 90), control: CGPoint(x: 1604, y: 166))
        swell.addLine(to: CGPoint(x: 1701, y: 203)); swell.closeSubpath()
        ctx.addPath(swell); ctx.setFillColor(rgb(0x052c73, 0.36)); ctx.fillPath()
        ctx.restoreGState()
    }

    // MARK: The lettering

    /// The book in capitals, the chapter and verse in gold, and the translation, centred in the left column.
    private static func reference(_ r: ScriptureWave.Reading, in p: CGRect, ctx: CGContext, edges: [(x: Double, y: Double, blur: Double, alpha: Double)]) {
        struct Row { var text: String; var font: (Double) -> CTFont; var size: Double; var box: Double; var tracking: Double; var color: CGColor; var gapAbove: Double }
        var rows = [
            Row(text: r.book.uppercased(), font: { ScriptureWaveFonts.font("Manrope", size: $0, weight: 750) }, size: 25, box: 27.5, tracking: 3, color: bookColor, gapAbove: 0),
        ]
        if !r.passage.isEmpty {
            rows.append(Row(text: r.passage, font: { numerals(ScriptureWaveFonts.font("Fraunces", size: $0, weight: 560, opticalSize: min(144, max(9, $0)))) },
                            size: 60, box: 63.6, tracking: -1, color: gold, gapAbove: 3))
        }
        if !r.translation.isEmpty {
            rows.append(Row(text: r.translation, font: { ScriptureWaveFonts.font("Manrope", size: $0, weight: 780) }, size: 21, box: 23.52, tracking: 4, color: translationColor, gapAbove: 6))
        }
        let total = rows.reduce(0) { $0 + $1.box + $1.gapAbove }
        let inner = ScriptureWaveLayout.columnWidth - ScriptureWaveLayout.ruleWidth
        let room = inner - 14                         // a long book or range is drawn smaller to stay inside the column
        var top = p.midY - total / 2
        for row in rows {
            top += row.gapAbove
            var size = row.size
            var line = CTLineCreateWithAttributedString(ScriptureWaveLayout.attributed(row.text, font: row.font(size), tracking: row.tracking, color: row.color))
            var width = CTLineGetTypographicBounds(line, nil, nil, nil)
            if width > room {
                size = max(row.size * 0.5, row.size * room / width)
                line = CTLineCreateWithAttributedString(ScriptureWaveLayout.attributed(row.text, font: row.font(size), tracking: row.tracking * size / row.size, color: row.color))
                width = CTLineGetTypographicBounds(line, nil, nil, nil)
            }
            let font = row.font(size)
            let ascent = CTFontGetAscent(font), descent = CTFontGetDescent(font)
            let baseline = top + (row.box - (ascent + descent)) / 2 + ascent
            text(line, at: CGPoint(x: p.minX + inner / 2 - width / 2, y: baseline), ctx: ctx, edges: edges)
            top += row.box
        }
    }

    /// Fraunces draws old-style figures unless asked for lining ones, as the design asks.
    static func numerals(_ font: CTFont) -> CTFont {
        let feature: [CFString: Any] = [kCTFontOpenTypeFeatureTag: "lnum", kCTFontOpenTypeFeatureValue: 1]
        let desc = CTFontDescriptorCreateCopyWithAttributes(CTFontCopyFontDescriptor(font), [kCTFontFeatureSettingsAttribute: [feature]] as CFDictionary)
        return CTFontCreateWithFontDescriptor(desc, CTFontGetSize(font), nil)
    }

    private static func verse(_ layout: ScriptureWaveLayout, ctx: CGContext, edges: [(x: Double, y: Double, blur: Double, alpha: Double)]) {
        let font = ScriptureWaveLayout.verseFont(layout.fontSize)
        let ascent = CTFontGetAscent(font), descent = CTFontGetDescent(font)
        let x = layout.plate.minX + (layout.content.left ? 48 : ScriptureWaveLayout.columnWidth + ScriptureWaveLayout.verseGap)
        var top = layout.content.left ? layout.plate.midY + 91 - layout.verseHeight / 2 : layout.plate.midY - layout.verseHeight / 2
        for line in layout.lines {
            text(line, at: CGPoint(x: x, y: top + (layout.lineHeight - (ascent + descent)) / 2 + ascent), ctx: ctx, edges: edges)
            top += layout.lineHeight
        }
    }

    /// One line with its dark edges under it. Each edge is drawn as a shadow alone, by drawing the line far off
    /// to the side with its shadow thrown back, so the letters themselves are laid down once and stay crisp.
    private static func text(_ line: CTLine, at point: CGPoint, ctx: CGContext, edges: [(x: Double, y: Double, blur: Double, alpha: Double)]) {
        let away = 6000.0
        for e in edges {
            ctx.saveGState()
            shadow(ctx, x: e.x + away, y: e.y, blur: e.blur, color: rgb(0x000000, e.alpha))
            place(line, at: CGPoint(x: point.x - away, y: point.y), ctx: ctx)
            ctx.restoreGState()
        }
        place(line, at: point, ctx: ctx)
    }

    private static func place(_ line: CTLine, at point: CGPoint, ctx: CGContext) {
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)      // upright in a picture whose y runs down
        ctx.textPosition = point
        CTLineDraw(line, ctx)
    }

    private static func logo(in p: CGRect, ctx: CGContext) {
        self.mark(right: p.maxX - ScriptureWaveLayout.logoTrail, middle: p.midY, width: ScriptureWaveLayout.logoWidth, ctx: ctx)
    }

    /// The church's mark, its right edge and its middle placed.
    static func mark(right: Double, middle: Double, width w: Double, ctx: CGContext) {
        guard let mark = HSHWBrand.mark?.cgImage(forProposedRect: nil, context: nil, hints: nil), mark.width > 0 else { return }
        let h = w * Double(mark.height) / Double(mark.width)
        let r = CGRect(x: right - w, y: middle - h / 2, width: w, height: h)
        ctx.saveGState()
        shadow(ctx, x: 0, y: 2, blur: 4, color: rgb(0x000000, 0.6))
        ctx.translateBy(x: r.minX, y: r.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(mark, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.restoreGState()
    }

    /// A shadow given in the picture's own units and directions. Core Graphics takes shadows in the bitmap's
    /// pixels whatever the drawing is scaled or flipped to, so the offset and blur are carried through.
    private static func shadow(_ ctx: CGContext, x: Double, y: Double, blur: Double, color: CGColor) {
        let m = ctx.ctm
        let offset = CGSize(width: x * m.a + y * m.c, height: x * m.b + y * m.d)
        let scale = sqrt(abs(m.a * m.d - m.b * m.c))
        ctx.setShadow(offset: offset, blur: blur * scale, color: color)
    }
}

/// The Wave bar on the 1920 by 1080 canvas, for previews and on-screen windows. Clear when there is no content.
/// Equatable, so an edit elsewhere in the library doesn't draw the same bar again.
struct ScriptureWaveView: View, Equatable {
    var content: ScriptureWave.Content?

    static func == (a: Self, b: Self) -> Bool { a.content == b.content }

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: false) { ctx, size in
            guard let content else { return }
            ctx.withCGContext { cg in
                cg.scaleBy(x: size.width / ScriptureWaveLayout.frame.width, y: size.height / ScriptureWaveLayout.frame.height)
                ScriptureWaveRenderer.draw(content, in: cg)
            }
        }
        .frame(width: canvasSize.width, height: canvasSize.height)
    }
}

/// What a Scripture Wave screen shows now, drawn for a preview, a window or a display.
struct ScriptureWaveScreen: View {
    var screenID: UUID
    @State private var live = Live.shared
    @State private var store = Store.shared

    var body: some View {
        let state = store.show.screens.first { $0.id == screenID }.map { ScriptureWave.liveState(for: $0) }
        // Read here so a change to the live slide or its words redraws the bar.
        let _ = live.slide
        let _ = store.presentations
        ScriptureWaveView(content: state?.content).equatable()
    }
}
