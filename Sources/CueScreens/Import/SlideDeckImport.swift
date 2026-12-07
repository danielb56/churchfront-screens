import AppKit

/// PowerPoint files and Google Slides decks as presentations, in one of two ways the operator chooses:
/// as pictures (each slide drawn as it was made) or as text (each slide's words, taking this library's look).
///
/// A .pptx is a zip of XML parts in the Office Open XML format, published as ECMA-376 and ISO/IEC 29500
/// (ecma-international.org/publications-and-standards/standards/ecma-376). The package's relationships name
/// the presentation part; its sldIdLst gives the slides in show order; each slide's words are the a:t runs in
/// the a:p paragraphs of its shapes, and its speaker notes are the body placeholder of its notes part.
///
/// Drawing a PowerPoint file is left to Keynote on this Mac, through the open, export and close commands of
/// its scripting dictionary. A Google Slides deck is fetched as a PDF or a .pptx from Google's own export
/// address for the deck, which answers for decks shared as anyone with the link.
enum SlideDeckImport {
    enum Mode: String, CaseIterable {
        case pictures, text
        var title: String { self == .pictures ? "Pictures" : "Text" }
    }

    /// Where the operator's choice is kept: on this Mac, not in the library.
    static let modeKey = "slideDeckImportMode"

    static var mode: Mode {
        get { Mode(rawValue: UserDefaults.standard.string(forKey: modeKey) ?? "") ?? .pictures }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: modeKey) }
    }

    struct Problem: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    static let powerPointExtensions: Set<String> = ["pptx", "pptm", "ppsx", "ppsm", "potx", "potm"]
    static let olderPowerPointExtensions: Set<String> = ["ppt", "pps", "pot"]

    static func isPowerPoint(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return powerPointExtensions.contains(ext) || olderPowerPointExtensions.contains(ext)
    }

    // MARK: PowerPoint

    /// A PowerPoint file on this Mac, as pictures or as text.
    static func powerPoint(_ url: URL, mode: Mode, media: URL) throws -> Presentation {
        let name = url.deletingPathExtension().lastPathComponent
        if olderPowerPointExtensions.contains(url.pathExtension.lowercased()) {
            throw Problem(message: "\(url.lastPathComponent) is in the older PowerPoint format. Open it in PowerPoint or Keynote, save it as .pptx, and import that.")
        }
        switch mode {
        case .text:
            return try presentation(named: name, slides: slides(inPowerPoint: url))
        case .pictures:
            let pdf = try pdf(fromPowerPoint: url, named: name)
            defer { try? FileManager.default.removeItem(at: pdf.deletingLastPathComponent()) }
            var p = try ImageImport.pdf(pdf, media: media)
            p.name = name
            if let words = try? slides(inPowerPoint: url) { annotate(&p, with: words) }
            return p
        }
    }

    /// One slide's words: its title, the text of its other shapes in the order they are drawn, and its notes.
    struct DeckSlide: Equatable {
        var title = ""
        var body: [String] = []
        var notes = ""

        var text: String { ([title] + body).filter { !$0.isEmpty }.joined(separator: "\n\n") }

        /// A short name for the slide: the start of its first line.
        var label: String {
            let first = text.split(separator: "\n").first.map(String.init) ?? ""
            return String(first.trimmingCharacters(in: .whitespaces).prefix(40))
        }
    }

    /// A text presentation from a deck's words. A slide without words stays in, blank, so the slides keep the
    /// numbers the speaker knows them by.
    static func presentation(named name: String, slides: [DeckSlide]) throws -> Presentation {
        guard slides.contains(where: { !$0.text.isEmpty }) else {
            throw Problem(message: "\(name) has no text on its slides. Import it as pictures instead.")
        }
        var group = SlideGroup(name: "Slides", color: SlideGroup.defaultColor(for: "Slides"))
        for (i, s) in slides.enumerated() {
            var slide = Slide.text(s.text)
            slide.label = s.label.isEmpty ? "Slide \(i + 1)" : s.label
            slide.notes = s.notes
            group.slides.append(slide)
        }
        var p = Presentation(name: name, kind: .message, groups: [group])
        p.themeID = nil   // follows its type's theme
        return p
    }

    /// Gives a deck of pictures the titles and speaker notes of the slides it was drawn from. Left alone when
    /// the two don't line up slide for slide.
    static func annotate(_ p: inout Presentation, with slides: [DeckSlide]) {
        guard p.groups.count == 1, p.groups[0].slides.count == slides.count else { return }
        for (i, s) in slides.enumerated() {
            p.groups[0].slides[i].notes = s.notes
            if !s.label.isEmpty { p.groups[0].slides[i].label = s.label }
        }
    }

    /// The slides of a .pptx in show order, hidden slides left out.
    static func slides(inPowerPoint url: URL) throws -> [DeckSlide] {
        let unreadable = Problem(message: "\(url.lastPathComponent) could not be read as a PowerPoint file.")
        guard let root = try? ImageImport.unzip(url) else { throw unreadable }
        defer { try? FileManager.default.removeItem(at: root) }

        // The package's own relationships name the presentation part; it is ppt/presentation.xml by habit.
        var main = root.appendingPathComponent("ppt/presentation.xml")
        let packageLinks = relationships(in: root.appendingPathComponent("_rels/.rels"), base: root, root: root)
        if let named = packageLinks.values.first(where: { $0.type.hasSuffix("/officeDocument") }) { main = named.target }

        var order: [String] = []
        let read = parse(main, start: { name, attributes in
            guard name == "sldId" else { return }
            if let id = attributes["r:id"] ?? attributes.first(where: { $0.key.hasSuffix(":id") })?.value { order.append(id) }
        })
        guard read, !order.isEmpty else { throw unreadable }

        let links = relationships(of: main, root: root)
        var out: [DeckSlide] = []
        for id in order {
            guard let link = links[id], link.type.hasSuffix("/slide"), let part = shapes(in: link.target) else { continue }
            if part.hidden { continue }
            var slide = DeckSlide()
            for shape in part.shapes where !furniture.contains(shape.kind) {
                if titles.contains(shape.kind) && slide.title.isEmpty { slide.title = shape.text } else { slide.body.append(shape.text) }
            }
            if let notes = relationships(of: link.target, root: root).values.first(where: { $0.type.hasSuffix("/notesSlide") }),
               let page = shapes(in: notes.target) {
                slide.notes = page.shapes.filter { $0.kind == "body" }.map(\.text).joined(separator: "\n\n")
            }
            out.append(slide)
        }
        guard !out.isEmpty else { throw unreadable }
        return out
    }

    /// Placeholder types that hold a slide's title.
    private static let titles: Set<String> = ["title", "ctrTitle"]
    /// Placeholder types that repeat on every slide: its number, the date, the footer, and the notes page's
    /// header and picture of the slide.
    private static let furniture: Set<String> = ["sldNum", "dt", "ftr", "hdr", "sldImg"]

    // MARK: Reading the parts

    private struct Link { var type: String; var target: URL }

    /// A part's relationships by id: `<folder>/_rels/<name>.rels` beside the part.
    private static func relationships(of part: URL, root: URL) -> [String: Link] {
        let folder = part.deletingLastPathComponent()
        return relationships(in: folder.appendingPathComponent("_rels/\(part.lastPathComponent).rels"), base: folder, root: root)
    }

    private static func relationships(in file: URL, base: URL, root: URL) -> [String: Link] {
        var out: [String: Link] = [:]
        _ = parse(file, start: { name, a in
            guard name == "Relationship", a["TargetMode"] != "External",
                  let id = a["Id"], let type = a["Type"], let target = a["Target"],
                  let url = resolve(target, base: base, root: root) else { return }
            out[id] = Link(type: type, target: url)
        })
        return out
    }

    /// A relationship's target as a file inside the unzipped package; nil for one that points outside it.
    private static func resolve(_ target: String, base: URL, root: URL) -> URL? {
        let path = target.removingPercentEncoding ?? target
        let url = (path.hasPrefix("/") ? root.appendingPathComponent(String(path.dropFirst())) : base.appendingPathComponent(path)).standardizedFileURL
        return url.path.hasPrefix(root.standardizedFileURL.path + "/") ? url : nil
    }

    /// The text of each shape in a slide part or a notes part, in the order drawn, with its placeholder type
    /// ("" for a text box or a table), and whether the slide is hidden. Nil when the part can't be read.
    private static func shapes(in part: URL) -> (shapes: [(kind: String, text: String)], hidden: Bool)? {
        var out: [(kind: String, text: String)] = []
        var hidden = false
        var fallback = 0                 // inside the copy kept for older apps, which repeats the shapes
        var kind: String?                // set while inside a shape or a table's frame
        var paragraphs: [String] = []
        var inBody = false
        var paragraph: String?
        var inRun = false
        var row: [String]?
        var cell: [String]?

        let read = parse(part, start: { name, a in
            if name == "Fallback" { fallback += 1 }
            guard fallback == 0 else { return }
            switch name {
            case "sld": hidden = a["show"] == "0" || a["show"] == "false"
            case "sp", "graphicFrame": kind = ""; paragraphs = []
            case "ph": if kind != nil { kind = a["type"] ?? "obj" }
            case "txBody": inBody = kind != nil
            case "tr": row = []
            case "tc": cell = []
            case "p": if inBody { paragraph = "" }
            case "br": if paragraph != nil { paragraph! += "\n" }
            case "t": inRun = paragraph != nil
            default: break
            }
        }, end: { name in
            if name == "Fallback" { fallback -= 1; return }
            guard fallback == 0 else { return }
            switch name {
            case "t": inRun = false
            case "p":
                guard inBody, let done = paragraph else { return }
                paragraph = nil
                if cell != nil { cell!.append(done) } else { paragraphs.append(done) }
            case "txBody": inBody = false
            case "tc":
                if let words = cell { row?.append(words.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)) }
                cell = nil
            case "tr":
                if let cells = row { paragraphs.append(cells.filter { !$0.isEmpty }.joined(separator: " | ")) }
                row = nil
            case "sp", "graphicFrame":
                let text = paragraphs.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let k = kind, !text.isEmpty { out.append((k, text)) }
                kind = nil; paragraphs = []
            default: break
            }
        }, characters: { s in
            if inRun, fallback == 0 { paragraph? += s }
        })
        guard read else { return nil }
        return (out, hidden)
    }

    /// Walks one XML part, element by element. Elements are named without their prefix (p:sp is "sp"), since
    /// the format's prefixes are a habit, not a rule; attributes keep theirs. False when the file is missing or
    /// isn't well formed.
    private static func parse(_ file: URL, start: @escaping (String, [String: String]) -> Void,
                              end: @escaping (String) -> Void = { _ in },
                              characters: @escaping (String) -> Void = { _ in }) -> Bool {
        guard let parser = XMLParser(contentsOf: file) else { return false }
        let walker = Walker(start: start, end: end, characters: characters)
        parser.delegate = walker
        // The parser doesn't keep its delegate alive.
        return withExtendedLifetime(walker) { parser.parse() }
    }

    private final class Walker: NSObject, XMLParserDelegate {
        let start: (String, [String: String]) -> Void
        let end: (String) -> Void
        let characters: (String) -> Void

        init(start: @escaping (String, [String: String]) -> Void, end: @escaping (String) -> Void,
             characters: @escaping (String) -> Void) {
            self.start = start; self.end = end; self.characters = characters
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            start(Self.local(elementName), attributeDict)
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            end(Self.local(elementName))
        }

        private static func local(_ name: String) -> String {
            name.lastIndex(of: ":").map { String(name[name.index(after: $0)...]) } ?? name
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { characters(string) }
    }

    // MARK: Drawing a PowerPoint file

    /// A fresh temporary folder, which the caller removes.
    private static func workFolder() throws -> URL {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("cuescreens-deck-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        return tmp
    }

    /// A deck's name as a file name.
    private static func fileName(_ name: String) -> String {
        let clean = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty || clean.hasPrefix(".") ? "Slides" : clean
    }

    private static var keynoteInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iWork.Keynote") != nil
            || FileManager.default.fileExists(atPath: "/Applications/Keynote.app")
    }

    /// Asks Keynote to open the file and export it as a PDF, one page per slide, then close it without
    /// saving. Keynote is left open only if it already was. The PDF is in a temporary folder of its own,
    /// which the caller removes.
    static func pdf(fromPowerPoint url: URL, named name: String) throws -> URL {
        let way = "Import it as text instead, or in PowerPoint choose File, Export, PDF and import the PDF."
        guard keynoteInstalled else {
            throw Problem(message: "Drawing \(url.lastPathComponent) as pictures needs Keynote, which is free from the App Store. " + way)
        }
        let tmp = try workFolder()
        let pdf = tmp.appendingPathComponent(fileName(name) + ".pdf")
        let script = tmp.appendingPathComponent("export.applescript")
        let source = """
        on run argv
        set inFile to POSIX file (item 1 of argv)
        set outFile to POSIX file (item 2 of argv)
        set wasOpen to application "Keynote" is running
        with timeout of 900 seconds
        tell application "Keynote"
        set theDeck to open inFile
        export theDeck to outFile as PDF
        close theDeck saving no
        if not wasOpen then quit
        end tell
        end timeout
        end run
        """
        do {
            try Data(source.utf8).write(to: script)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = [script.path, url.path, pdf.path]
            let errors = Pipe()
            p.standardOutput = FileHandle.nullDevice; p.standardError = errors
            try p.run()
            let said = String(data: errors.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            p.waitUntilExit()
            guard p.terminationStatus == 0, FileManager.default.fileExists(atPath: pdf.path) else {
                // -1743 is the system's answer when the operator hasn't allowed this app to use Keynote.
                if said.contains("-1743") {
                    let app = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "this app"
                    throw Problem(message: "\(app) isn't allowed to use Keynote yet. In System Settings, Privacy & Security, Automation, turn on Keynote under \(app), then import again.")
                }
                let why = said.trimmingCharacters(in: .whitespacesAndNewlines)
                throw Problem(message: "Keynote could not draw \(url.lastPathComponent)\(why.isEmpty ? "" : " (\(why))"). " + way)
            }
            return pdf
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            throw error
        }
    }

    // MARK: Google Slides

    /// The first Google link in some text, as an address `Importer.run` takes in place of a file.
    static func webURL(in text: String) -> URL? {
        GoogleDocs.refs(in: text).first.flatMap { URL(string: "https://docs.google.com/\($0.kind.rawValue)/d/\($0.id)") }
    }

    /// Google's export address for a deck, as "pdf" or "pptx".
    static func exportURL(_ ref: GoogleDocs.Ref, as format: String) -> URL? {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        guard ref.kind == .presentation, !ref.id.isEmpty, ref.id.unicodeScalars.allSatisfy(plain.contains) else { return nil }
        return URL(string: "https://docs.google.com/presentation/d/\(ref.id)/export/\(format)")
    }

    /// A deck from a docs.google.com link.
    static func google(link: String, mode: Mode, media: URL) async throws -> Presentation {
        guard let ref = GoogleDocs.refs(in: link).first else { throw Problem(message: "That is not a Google Slides link.") }
        return try await google(ref, named: nil, mode: mode, media: media)
    }

    /// A deck from the .gslides shortcut Google Drive leaves on the Mac.
    static func google(shortcut url: URL, mode: Mode, media: URL) async throws -> Presentation {
        guard let ref = GoogleDocs.ref(fromShortcut: url) else { throw ImportError.unreadable(url.lastPathComponent) }
        return try await google(ref, named: url.deletingPathExtension().lastPathComponent, mode: mode, media: media)
    }

    static func google(_ ref: GoogleDocs.Ref, named: String?, mode: Mode, media: URL) async throws -> Presentation {
        guard ref.kind == .presentation else {
            throw Problem(message: "That link is a \(ref.noun), not a Google Slides deck.")
        }
        let got = try await download(ref, as: mode == .pictures ? "pdf" : "pptx", named: named)
        defer { try? FileManager.default.removeItem(at: got.deletingLastPathComponent()) }
        let name = named ?? got.deletingPathExtension().lastPathComponent
        switch mode {
        case .text:
            return try presentation(named: name, slides: slides(inPowerPoint: got))
        case .pictures:
            var p = try ImageImport.pdf(got, media: media)
            p.name = name
            // The titles and speaker notes come from the deck's words, when Google hands those over too.
            if let deck = try? await download(ref, as: "pptx", named: name) {
                defer { try? FileManager.default.removeItem(at: deck.deletingLastPathComponent()) }
                if let words = try? slides(inPowerPoint: deck) { annotate(&p, with: words) }
            }
            return p
        }
    }

    /// Fetches the deck into a temporary folder of its own, which the caller removes. The file is named for
    /// the deck: the name given, or the one Google sends with the file.
    private static func download(_ ref: GoogleDocs.Ref, as format: String, named: String?) async throws -> URL {
        guard let address = exportURL(ref, as: format) else { throw Problem(message: "That is not a Google Slides link.") }
        var req = URLRequest(url: address)
        req.timeoutInterval = 120
        let (data, resp) = try await URLSession.shared.data(for: req)
        let http = resp as? HTTPURLResponse
        let type = http?.value(forHTTPHeaderField: "Content-Type") ?? ""
        // A private deck lands on Google's sign-in page (HTML) or a 401/403.
        if http?.url?.host?.contains("accounts.google.com") == true || type.contains("text/html") || [401, 403].contains(http?.statusCode ?? 0) {
            throw GoogleDocs.Failure.privateFile(ref.noun)
        }
        // A PDF starts %PDF; a .pptx, being a zip, starts PK.
        let opening = format == "pdf" ? Array("%PDF".utf8) : Array("PK".utf8)
        guard http?.statusCode == 200, data.starts(with: opening) else {
            throw GoogleDocs.Failure.failed("Google didn't return that \(ref.noun) (\(http?.statusCode ?? 0)).")
        }
        var name = named ?? ""
        if name.isEmpty, let sent = resp.suggestedFilename, sent.lowercased().hasSuffix("." + format) {
            name = String(sent.dropLast(format.count + 1))
        }
        let tmp = try workFolder()
        let file = tmp.appendingPathComponent(fileName(name.isEmpty ? "Google Slides" : name) + "." + format)
        do { try data.write(to: file) } catch {
            try? FileManager.default.removeItem(at: tmp)
            throw error
        }
        return file
    }
}
