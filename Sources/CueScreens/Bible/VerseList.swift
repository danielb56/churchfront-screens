import Foundation

/// A list of verses as it is sent: a reading on each line, with the translation it is to be read from beside it if
/// it names one. `Bible.passages` reads one reference; this finds the references in what was pasted.
enum VerseList {
    struct Line {
        /// The line without its bullet or number: what goes back in the box when it can't be read.
        var text: String
        var bible: Bible
        var passages: Result<[Bible.Passage], Error>

        var found: [Bible.Passage]? { if case .success(let p) = passages, !p.isEmpty { return p }; return nil }
        var problem: String? { if case .failure(let e) = passages { return e.localizedDescription }; return nil }
    }

    /// Every reading in the text, in order. A line that names no translation is read from the one named on a line
    /// of its own above it ("NLT"), or from `chosen`.
    static func read(_ text: String, chosen: Bible, among all: [String] = Bible.available()) -> [Line] {
        let short = all.sorted { $0.count > $1.count }
        var bibles: [String: Bible] = [:]
        func bible(_ name: String) -> Bible? {
            if let b = bibles[name] { return b }
            let b = Bible.named(name)
            bibles[name] = b
            return b
        }
        var above = chosen
        var out: [Line] = []
        for line in lines(text, among: short) {
            if let name = translation(alone: line, among: short) {
                if let b = bible(name) { above = b }
                continue
            }
            let (reference, named, missing) = parts(line, among: short)
            if let missing {
                let problem = Bible.Problem(message: "There's no \(missing) here. Try \(all.joined(separator: ", ")).")
                out.append(Line(text: line, bible: above, passages: .failure(problem)))
                continue
            }
            let b = named.flatMap(bible) ?? above
            out.append(Line(text: line, bible: b, passages: Result { try passages(reference, in: b) }))
        }
        return out
    }

    /// The text's lines with something on them, without the bullets and numbers of a list. Readings run together
    /// on one line, each with its translation ("Gen 4 NLT, Ps 37:8 AMP"), are a line each.
    static func lines(_ text: String, among short: [String]) -> [String] {
        var t = text.replacingOccurrences(of: "\r\n", with: "\n")
        t = String(String.UnicodeScalarView(t.unicodeScalars.compactMap { c -> Unicode.Scalar? in
            switch c.value {
            case 0x0D, 0x0B, 0x0C, 0x2028, 0x2029: return "\n"
            case 0x09, 0xA0, 0x2000...0x200A, 0x202F, 0x3000: return " "
            case 0x2010...0x2015, 0x2212: return "-"
            case 0x200B...0x200F, 0x202A...0x202E, 0x2060...0x2069, 0xFEFF: return nil     // marks that don't show
            default: return c
            }
        }))
        let names = short.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        if !names.isEmpty { t = t.replacing(#"(?i)(?<![A-Za-z])("# + names + #")([)\]]?)[ ]*[;,][ ]*"#, with: "$1$2\n") }
        var out = t.components(separatedBy: "\n")
            .map { $0.replacing(#"^[\s•·▪◦●‣○■□*✓✔>-]+"#, with: "").trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        // "1." starts a numbered line only when the numbers run 1, 2, 3 down the list: "1. John" may be a book.
        let numbered = out.indices.filter { out[$0].range(of: #"^\d{1,3}\.\s*[A-Za-z1-3]"#, options: .regularExpression) != nil }
        let numbers = numbered.compactMap { Int(out[$0].prefix { $0.isNumber }) }
        if numbers.count > 1, numbers == Array(1...numbers.count) { for i in numbered { out[i] = out[i].replacing(#"^\d{1,3}\.\s*"#, with: "") } }
        return out.map { $0.replacing(#"^\(?\d{1,3}\)\s*"#, with: "") }.filter { !$0.isEmpty }
    }

    /// A line's reference, the translation on hand it names, and a translation it names that isn't on hand.
    static func parts(_ line: String, among short: [String]) -> (reference: String, translation: String?, missing: String?) {
        let edges = CharacterSet(charactersIn: " .,;:()[]{}\"'“”‘’-/|")
        let t = line.trimmingCharacters(in: edges)
        let numbered = { (s: Substring) in s.contains(where: \.isNumber) }
        // The longest name first, so NKJV is never taken for KJV.
        for name in short {
            if let r = t.range(of: name, options: [.caseInsensitive, .backwards, .anchored]), numbered(t[..<r.lowerBound]),
               t[..<r.lowerBound].last?.isLetter != true { return (t[..<r.lowerBound].trimmingCharacters(in: edges), name, nil) }
            if let r = t.range(of: name, options: [.caseInsensitive, .anchored]), numbered(t[r.upperBound...]),
               t[r.upperBound...].first.map({ $0.isLetter || $0.isNumber }) == false { return (t[r.upperBound...].trimmingCharacters(in: edges), name, nil) }
        }
        guard let digit = t.lastIndex(where: \.isNumber) else { return (t, nil, nil) }
        let head = String(t[...digit]), tail = t[t.index(after: digit)...].trimmingCharacters(in: edges)
        if let known = fullNames[key(tail)] {
            if let name = short.first(where: { $0.caseInsensitiveCompare(known) == .orderedSame }) { return (head, name, nil) }
            return (head, nil, known)
        }
        if (2...6).contains(tail.count), tail.allSatisfy({ $0.isLetter && $0.isUppercase }) { return (head, nil, tail) }
        return (t, nil, nil)
    }

    /// One reference typed by hand, with the version it is to be read from after it or before it: "john 5:6 AMP".
    struct Asked {
        var reference: String
        /// The version named, or nil for the one that is chosen.
        var version: String?
        /// Why it can't be read yet, when it is the version that is unfinished or not on this Mac.
        var hint: String?
    }

    /// Reads it as it is being typed. The start of a version is enough once only one on hand begins that way ("nk" is
    /// NKJV). The letter of a part of a verse ("16b") and the start of a second reading ("; 2 pe") are not versions.
    static func asked(_ text: String, among all: [String] = Bible.available()) -> Asked {
        let typed = text.trimmingCharacters(in: .whitespaces)
        let (reference, named, _) = parts(typed, among: all.sorted { $0.count > $1.count })
        if let named { return Asked(reference: reference, version: named) }
        guard let digit = typed.lastIndex(where: \.isNumber), typed[..<digit].contains(where: \.isLetter) else { return Asked(reference: typed) }
        let head = String(typed[...digit]), rest = typed[typed.index(after: digit)...]
        let tail = rest.trimmingCharacters(in: CharacterSet(charactersIn: " .,:()[]-"))
        guard !tail.isEmpty, tail.allSatisfy({ $0.isLetter || $0 == " " }), tail.count > 1 || rest.first?.isLetter == false else { return Asked(reference: typed) }
        let number = String(head.reversed().prefix { $0.isNumber }.reversed())
        let before = head.dropLast(number.count).last { $0 != " " }
        if before == ";" || before == ",", Bible.kjv.bookIndex(number + tail) != nil { return Asked(reference: typed) }
        let starts = all.filter { $0.lowercased().hasPrefix(tail.lowercased()) }
        if starts.count == 1 { return Asked(reference: head, version: starts[0]) }
        if starts.count > 1 { return Asked(reference: head, hint: "Which version: \(starts.dropLast().joined(separator: ", ")) or \(starts[starts.count - 1])?") }
        // Still on the way to another number ("16 to 18", "16, ps 1"), or a slip in the reference itself.
        let joins = ["to", "through", "and", "v", "vs", "vv", "verse", "verses", "ch", "chapter"]
        guard !rest.contains(","), !joins.contains(where: { $0.hasPrefix(tail.lowercased()) }) else { return Asked(reference: typed) }
        return Asked(reference: head, hint: "There's no \(tail) on this Mac. It has \(all.joined(separator: ", ")).")
    }

    /// The verses asked for, and the Bible they are read from: the one named with them, or the operator's choice.
    static func asked(for text: String) throws -> (bible: Bible, passages: [Bible.Passage]) {
        let a = asked(text)
        if let hint = a.hint { throw Bible.Problem(message: hint) }
        let bible = a.version.flatMap(Bible.named) ?? .current
        return (bible, try passages(a.reference, in: bible))
    }

    /// The passages as they are typed, or, when they can't be read that way, with their words turned into marks.
    static func passages(_ reference: String, in bible: Bible) throws -> [Bible.Passage] {
        do { return try bible.passages(reference) } catch {
            let marks = tidied(reference)
            if marks != reference, let found = try? bible.passages(marks) { return found }
            throw error
        }
    }

    /// The translation a line names when that is all it says.
    private static func translation(alone line: String, among short: [String]) -> String? {
        guard !line.contains(where: \.isNumber) else { return nil }
        let k = key(line)
        return short.first { key($0) == k } ?? fullNames[k].flatMap { known in short.first { $0.caseInsensitiveCompare(known) == .orderedSame } }
    }

    private static func key(_ s: String) -> String { s.lowercased().filter(\.isLetter) }

    /// Translations written out in full, by their short names.
    private static let fullNames: [String: String] = [
        "amplified": "AMP", "amplifiedbible": "AMP", "newlivingtranslation": "NLT", "newliving": "NLT", "newinternationalversion": "NIV",
        "newinternational": "NIV", "newkingjamesversion": "NKJV", "newkingjames": "NKJV", "kingjamesversion": "KJV", "kingjames": "KJV",
        "englishstandardversion": "ESV", "englishstandard": "ESV", "themessage": "MSG", "message": "MSG", "newamericanstandardbible": "NASB",
        "newamericanstandard": "NASB", "americanstandardversion": "ASV", "americanstandard": "ASV", "worldenglishbible": "WEB", "bereanstandardbible": "BSB",
    ]

    /// A reference written out in words, with the marks `Bible.passages` reads: "Genesis chapter 4 verses 8 to 10"
    /// is Genesis 4:8-10. The letter of a part of a verse ("16b") goes: a slide holds the whole verse.
    static func tidied(_ reference: String) -> String {
        // "1. John" is 1 John, but "1. Genesis" is a number from a list.
        reference.replacing(#"(?i)^([1-3])\.\s*(?=(?:sa|sm|ki|kg|ch|co|th|ti|tm|pe|pt|joh|jn|jo\b))"#, with: "$1 ")
            .replacing(#"^\d{1,3}\.\s*(?=[A-Za-z])"#, with: "")
            .replacing(#"(?i)(?<!^[1-3]\s)\bch(?:apter|ap)?\.?\s*(?=\d)"#, with: "")     // but "1 ch" is a book
            .replacing(#"(?i)(\d)\s*,?\s*(?:verses|verse|vv|vs|v)\.?\s*(?=\d)"#, with: "$1:")
            .replacing(#"(?i)(\d)[a-c]\b"#, with: "$1")
            .replacing(#"(?i)(\d)\s+(?:to|through)\s+(?=\d)"#, with: "$1-")
            .replacing(#"(?i)(\d)\s*(?:&|\band\b)\s*(?=\d+\s*(?:$|[,;-]))"#, with: "$1,")
    }
}

private extension String {
    func replacing(_ pattern: String, with template: String) -> String {
        replacingOccurrences(of: pattern, with: template, options: .regularExpression)
    }
}
