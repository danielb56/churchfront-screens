import Foundation

/// Scripture built in: the King James Version, public
/// domain, bundled with the app, and the other translations on hand (Translations.swift). Look up any reference people actually type
/// ("John 3:16", "jn 3:16-18", "1 Cor 13:4–7", "Psalm 23", "Luke 10:38-42;
/// Matthew 11:28-30") and turn it into slides.
final class Bible: @unchecked Sendable {
    static let kjv = Bible(resource: "KJV")

    struct Book: Decodable { var name: String; var chapters: [[String]] }
    private struct File: Decodable { var translation: String; var abbreviation: String; var books: [Book] }

    let translation: String
    let abbreviation: String
    let books: [Book]

    init(resource: String) {
        var url = Bundle.main.url(forResource: resource, withExtension: "json", subdirectory: "Bibles")
        #if DEBUG
        if url == nil {
            // A development build runs from .build, next to the project's Resources. Debug only, so a release
            // binary doesn't carry the path of the folder it was built in.
            let here = URL(fileURLWithPath: #filePath)
            url = here.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Resources/Bibles/\(resource).json")
        }
        #endif
        if let url, let data = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(File.self, from: data) {
            translation = f.translation; abbreviation = f.abbreviation
            // The source sets a space before some punctuation ("the LORD , all").
            let rx = try? NSRegularExpression(pattern: #"\s+([,;:.?!])"#)
            books = f.books.map { b in
                Book(name: b.name, chapters: b.chapters.map { ch in ch.map { v in
                    rx.map { $0.stringByReplacingMatches(in: v, range: NSRange(v.startIndex..., in: v), withTemplate: "$1") } ?? v
                } })
            }
        } else {
            translation = "King James Version"; abbreviation = "KJV"; books = []
        }
    }

    /// A translation from a file laid out like the built in ones, such as one the church put in its library's
    /// Bibles folder. A file with only its books still loads: the names fall back to the file's own name.
    init(file url: URL) {
        struct Loose: Decodable { var translation: String?; var abbreviation: String?; var books: [Book] }
        let name = url.deletingPathExtension().lastPathComponent
        if let data = try? Data(contentsOf: url), let f = try? JSONDecoder().decode(Loose.self, from: data) {
            translation = f.translation ?? name; abbreviation = f.abbreviation ?? name; books = f.books
        } else {
            translation = name; abbreviation = name; books = []
        }
    }

    // MARK: References

    struct Verse: Hashable { var book: Int; var chapter: Int; var verse: Int; var text: String }

    struct Passage {
        var reference: String           // as it should print: "1 Corinthians 13:4–7"
        var verses: [Verse]
    }

    struct Problem: LocalizedError { var message: String; var errorDescription: String? { message } }

    /// Common short forms, beyond any unique start of a book's name.
    private static let aliases: [String: String] = [
        "gen": "Genesis", "ex": "Exodus", "exo": "Exodus", "lev": "Leviticus", "num": "Numbers", "deut": "Deuteronomy", "dt": "Deuteronomy",
        "josh": "Joshua", "judg": "Judges", "jdg": "Judges", "ps": "Psalms", "psa": "Psalms", "psalm": "Psalms", "pss": "Psalms",
        "prov": "Proverbs", "prv": "Proverbs", "eccl": "Ecclesiastes", "ecc": "Ecclesiastes", "qoh": "Ecclesiastes",
        "song": "Song of Solomon", "sos": "Song of Solomon", "songofsongs": "Song of Solomon", "canticles": "Song of Solomon",
        "isa": "Isaiah", "jer": "Jeremiah", "lam": "Lamentations", "ezek": "Ezekiel", "eze": "Ezekiel", "dan": "Daniel",
        "hos": "Hosea", "obad": "Obadiah", "jon": "Jonah", "mic": "Micah", "nah": "Nahum", "hab": "Habakkuk", "zeph": "Zephaniah",
        "hag": "Haggai", "zech": "Zechariah", "mal": "Malachi", "mt": "Matthew", "matt": "Matthew", "mk": "Mark", "mrk": "Mark",
        "lk": "Luke", "jn": "John", "jhn": "John", "rom": "Romans", "gal": "Galatians", "eph": "Ephesians", "phil": "Philippians",
        "php": "Philippians", "col": "Colossians", "tit": "Titus", "philem": "Philemon", "phm": "Philemon", "heb": "Hebrews",
        "jas": "James", "jude": "Jude", "rev": "Revelation", "revelations": "Revelation", "apoc": "Revelation",
        "1sam": "1 Samuel", "2sam": "2 Samuel", "1kgs": "1 Kings", "2kgs": "2 Kings", "1chr": "1 Chronicles", "2chr": "2 Chronicles",
        "1cor": "1 Corinthians", "2cor": "2 Corinthians", "1thess": "1 Thessalonians", "2thess": "2 Thessalonians",
        "1tim": "1 Timothy", "2tim": "2 Timothy", "1pet": "1 Peter", "2pet": "2 Peter", "1jn": "1 John", "2jn": "2 John", "3jn": "3 John",
    ]

    private static func key(_ s: String) -> String {
        var t = s.lowercased()
        for (roman, n) in [("iii ", "3"), ("ii ", "2"), ("i ", "1"), ("first ", "1"), ("second ", "2"), ("third ", "3")] where t.hasPrefix(roman) {
            t = n + t.dropFirst(roman.count)
        }
        return t.filter { $0.isLetter || $0.isNumber }
    }

    func bookIndex(_ name: String) -> Int? {
        let k = Self.key(name)
        guard !k.isEmpty else { return nil }
        if let a = Self.aliases[k], let i = books.firstIndex(where: { $0.name == a }) { return i }
        if let i = books.firstIndex(where: { Self.key($0.name) == k }) { return i }
        let starts = books.indices.filter { Self.key(books[$0].name).hasPrefix(k) }
        return starts.count == 1 ? starts[0] : (starts.first { books[$0].name == "Psalms" && k.hasPrefix("ps") })
    }

    /// A reference typed with spaces for its marks, as people do in a hurry: "jn 3 16" is John 3:16, and "1 cor 13 4 7"
    /// is 1 Corinthians 13:4-7. Anything else is given back as it is.
    static func loosened(_ part: String) -> String {
        let pattern = #"^\s*((?:[1-3]\s*)?[A-Za-z][A-Za-z .]*?)\.?\s*(\d+)[\s.]+(\d+)(?:\s*(?:-|to|\s)\s*(\d+))?\s*$"#
        guard let m = try? NSRegularExpression(pattern: pattern).firstMatch(in: part, range: NSRange(part.startIndex..., in: part)) else { return part }
        func g(_ i: Int) -> String { Range(m.range(at: i), in: part).map { String(part[$0]) } ?? "" }
        return "\(g(1)) \(g(2)):\(g(3))" + (g(4).isEmpty ? "" : "-\(g(4))")
    }

    /// A part with commas, as the parts it stands for: "John 3:16, 18" is "John 3:16" and "18", and "jn 3, 16" is
    /// John 3:16. A comma before anything but a number is left as it is.
    static func listed(_ part: String) -> [String] {
        var bits = part.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard bits.count > 1, bits.dropFirst().allSatisfy({ $0.first?.isNumber == true }) else { return [part] }
        if bits[0].range(of: #"^(?:[1-3]\s*)?[A-Za-z][A-Za-z .]*\d+$"#, options: .regularExpression) != nil {
            let verse = bits.remove(at: 1)
            bits[0] += ":" + verse
        }
        return bits
    }

    /// One or more passages, separated by semicolons or commas. "11:28-30" after a
    /// passage keeps its book; "28-30" keeps its book and chapter.
    func passages(_ text: String) throws -> [Passage] {
        guard !books.isEmpty else { throw Problem(message: "The \(abbreviation) text isn't in this build of the app.") }
        let cleaned = text.replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: #"\s*:\s*"#, with: ":", options: .regularExpression)
            .replacingOccurrences(of: #"\.\s*(?=[;,]|$)"#, with: "", options: .regularExpression)
        var out: [Passage] = []
        var lastBook: Int?
        var lastChapter: Int?
        for part in cleaned.split(separator: ";").flatMap({ Self.listed(String($0)) }).map({ Self.loosened($0.trimmingCharacters(in: .whitespaces)) }) where !part.isEmpty {
            // Split "1 Corinthians 13:4-7" into the book words and the numbers.
            let pattern = #"^\s*((?:[1-3]\s*)?[A-Za-z][A-Za-z .]*?)?\s*(\d+)(?::(\d+))?(?:\s*-\s*(\d+)(?::(\d+))?)?\s*(?:[,]\s*(.*))?$"#
            guard let rx = try? NSRegularExpression(pattern: pattern),
                  let m = rx.firstMatch(in: part, range: NSRange(part.startIndex..., in: part)) else {
                throw Problem(message: "I couldn't read \"\(part)\" as a reference. Try \"John 3:16\" or \"Psalm 23\".")
            }
            func g(_ i: Int) -> String? {
                guard let r = Range(m.range(at: i), in: part) else { return nil }
                let s = part[r].trimmingCharacters(in: .whitespaces)
                return s.isEmpty ? nil : s
            }
            var book = lastBook
            if let name = g(1) {
                guard let b = bookIndex(name) else { throw Problem(message: "There's no book called \(name).") }
                book = b
            }
            guard let b = book else { throw Problem(message: "\"\(part)\" needs a book name.") }
            let n1 = Int(g(2) ?? "") ?? 1
            var chapter: Int, from: Int?, toChapter: Int?, to: Int?
            if let v = g(3).flatMap(Int.init) {
                chapter = n1; from = v
                if let a = g(4).flatMap(Int.init) {
                    if let b2 = g(5).flatMap(Int.init) { toChapter = a; to = b2 } else { to = a }
                }
            } else if g(1) == nil, let c = lastChapter {
                // "28-30" after "Matthew 11:25": verses in the same chapter.
                chapter = c; from = n1; to = g(4).flatMap(Int.init)
            } else if books[b].chapters.count == 1 {
                // A one-chapter book (Jude, Obadiah, Philemon): "Jude 3" is verse 3.
                chapter = 1; from = n1; to = g(4).flatMap(Int.init)
            } else {
                chapter = n1; from = nil
                if let a = g(4).flatMap(Int.init) { toChapter = a }
            }
            let bk = books[b]
            guard bk.chapters.indices.contains(chapter - 1) else {
                throw Problem(message: "\(bk.name) has \(bk.chapters.count) chapter\(bk.chapters.count == 1 ? "" : "s").")
            }
            if let last = toChapter, last < chapter { throw Problem(message: "Chapter \(last) comes before chapter \(chapter).") }
            if toChapter ?? chapter == chapter, let from, let to, to < from { throw Problem(message: "Verse \(to) comes before verse \(from).") }
            var verses: [Verse] = []
            let lastCh = min(toChapter ?? chapter, bk.chapters.count)
            for c in chapter...max(chapter, lastCh) {
                let ch = bk.chapters[c - 1]
                let start = c == chapter ? (from ?? 1) : 1
                // "John 3:16" is one verse; "John 3" (or 3-4) is whole chapters.
                let end = c == lastCh ? min(to ?? (from != nil && toChapter == nil ? start : ch.count), ch.count) : ch.count
                guard start >= 1, start <= ch.count else {
                    throw Problem(message: "\(bk.name) \(c) has \(ch.count) verses.")
                }
                // A verse this translation leaves out is empty in its file, and is passed over.
                for v in start...max(start, end) where !ch[v - 1].isEmpty { verses.append(Verse(book: b, chapter: c, verse: v, text: ch[v - 1])) }
            }
            guard !verses.isEmpty else { throw Problem(message: "The \(abbreviation) leaves that verse out.") }
            out.append(Passage(reference: reference(bk.name, verses), verses: verses))
            lastBook = b
            lastChapter = verses.last?.chapter
        }
        guard !out.isEmpty else { throw Problem(message: "Give a reference, like John 3:16.") }
        return out
    }

    /// "John 3:16", "John 3:16–18", "Psalm 23", "Psalm 23:1–24:2".
    func reference(_ book: String, _ verses: [Verse]) -> String {
        guard let a = verses.first, let z = verses.last else { return book }
        let name = book == "Psalms" && a.chapter == z.chapter ? "Psalm" : book
        if a.chapter == z.chapter {
            // The chapter's last verse with words: some translations leave its final verse out.
            let chapter = books[a.book].chapters[a.chapter - 1]
            let whole = a.verse == 1 && z.verse == (chapter.lastIndex(where: { !$0.isEmpty }) ?? chapter.count - 1) + 1
            if whole { return "\(name) \(a.chapter)" }
            return a.verse == z.verse ? "\(name) \(a.chapter):\(a.verse)" : "\(name) \(a.chapter):\(a.verse)–\(z.verse)"
        }
        return "\(name) \(a.chapter):\(a.verse)–\(z.chapter):\(z.verse)"
    }

    // MARK: Slides

    /// Verses onto slides. With no `maxChars`, a slide per verse, however long the verse (the theme sizes the
    /// words to fit). With one, whole verses gathered so a slide fills to about that many characters, and a
    /// verse too long for one slide split at a sentence or clause. Each slide's label is the reference it covers.
    func slides(for p: Passage, maxChars: Int? = nil, verseNumbers: Bool = false) -> [(text: String, label: String)] {
        slideTexts(for: p, maxChars: maxChars, verseNumbers: verseNumbers).map { ($0.text, $0.label) }
    }

    /// One slide's words, its label, and where the words came from.
    struct SlideText { var text: String; var label: String; var source: ScriptureSource }

    /// `slides(for:)` with each slide's source: its reference and translation, the word count of the whole of
    /// what it was made from (every piece of a divided verse carries the whole verse's count, so the pieces are
    /// drawn at one size), and the verse numbers written into its words.
    func slideTexts(for p: Passage, maxChars: Int? = nil, verseNumbers: Bool = false) -> [SlideText] {
        func count(_ s: String) -> Int { s.split(whereSeparator: \.isWhitespace).count }
        func source(_ label: String, _ verses: [Verse]) -> ScriptureSource {
            ScriptureSource(reference: label, translation: abbreviation, words: verses.reduce(0) { $0 + count($1.text) },
                            numbers: verseNumbers ? verses.map(\.verse) : nil)
        }
        guard let maxChars else {
            return p.verses.map { v in
                let label = reference(books[v.book].name, [v])
                return SlideText(text: verseNumbers ? "\(v.verse) \(v.text)" : v.text, label: label, source: source(label, [v]))
            }
        }
        var out: [SlideText] = []
        var cur: [String] = [], curVerses: [Verse] = []
        func flush() {
            guard !cur.isEmpty else { return }
            let label = reference(books[curVerses[0].book].name, curVerses)
            out.append(SlideText(text: cur.joined(separator: " "), label: label, source: source(label, curVerses)))
            cur = []; curVerses = []
        }
        for v in p.verses {
            let shown = verseNumbers ? "\(v.verse) \(v.text)" : v.text
            if shown.count > maxChars {
                flush()
                let label = reference(books[v.book].name, [v])
                let pieces = Self.split(shown, maxChars)
                let id = UUID()
                for (i, piece) in pieces.enumerated() {
                    var src = source(label, [v])
                    if i > 0 { src.numbers = nil }            // the number is written once, at the verse's start
                    if pieces.count > 1 { src.split = id; src.part = i + 1; src.parts = pieces.count }
                    out.append(SlideText(text: piece, label: label, source: src))
                }
                continue
            }
            if cur.joined(separator: " ").count + shown.count + 1 > maxChars { flush() }
            cur.append(shown); curVerses.append(v)
        }
        flush()
        return out
    }

    private static func split(_ s: String, _ max: Int) -> [String] {
        var parts: [String] = []
        var rest = Substring(s)
        while rest.count > max {
            let window = rest.prefix(max)
            let cut = window.lastIndex(where: { ".;:?!".contains($0) }) ?? window.lastIndex(of: ",") ?? window.lastIndex(of: " ") ?? window.endIndex
            let end = cut == window.endIndex ? cut : rest.index(after: cut)
            parts.append(rest[..<end].trimmingCharacters(in: .whitespaces))
            rest = rest[end...]
        }
        let tail = rest.trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { parts.append(tail) }
        return parts
    }

    /// A scripture presentation: a group per passage, a slide per verse (or per
    /// screenful, when `maxChars` is given),
    /// the reference on each slide's label and, for the stage, the whole
    /// passage in the first slide's notes.
    @MainActor
    func presentation(_ passages: [Passage], name: String? = nil, maxChars: Int? = nil, verseNumbers: Bool = false) -> Presentation {
        var p = Presentation(name: name ?? passages.map(\.reference).joined(separator: "; ") + " (\(abbreviation))", kind: .scripture)
        for passage in passages {
            var g = SlideGroup(name: passage.reference, color: SlideGroup.defaultColor(for: "Scripture"))
            for (i, s) in slideTexts(for: passage, maxChars: maxChars, verseNumbers: verseNumbers).enumerated() {
                var slide = Slide.text(s.text + "\n" + s.label + " " + abbreviation, label: s.label)
                slide.scripture = s.source
                if i == 0 { slide.notes = passage.verses.map { "\($0.verse) \($0.text)" }.joined(separator: " ") }
                g.slides.append(slide)
            }
            p.groups.append(g)
        }
        p.themeID = nil   // follows the Scripture theme
        return p
    }
}
