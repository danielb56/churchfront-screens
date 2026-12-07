import Foundation

/// A passage chosen from lists instead of typed: a book, where it starts, and where it ends. The end stays on
/// the start until it is set by hand, so one verse takes three choices. Every change keeps the pick inside the
/// translation and the end at or after the start.
struct BiblePick: Equatable {
    var book = 0
    var chapter = 1
    var verse = 1
    var toChapter = 1
    var toVerse = 1
    /// The end has not been set by hand, so it moves with the start.
    var endFollows = true

    static func chapters(_ bible: Bible, _ book: Int) -> Int {
        bible.books.indices.contains(book) ? bible.books[book].chapters.count : 0
    }

    static func verses(_ bible: Bible, _ book: Int, _ chapter: Int) -> Int {
        guard bible.books.indices.contains(book), bible.books[book].chapters.indices.contains(chapter - 1) else { return 0 }
        return bible.books[book].chapters[chapter - 1].count
    }

    /// The chapters the end can be in: the start's, or a later one of the same book.
    func endChapters(in bible: Bible) -> ClosedRange<Int> { chapter...max(chapter, Self.chapters(bible, book)) }

    /// The verses the end can be on: from the start's verse in the start's chapter, from the first in a later one.
    func endVerses(in bible: Bible) -> ClosedRange<Int> {
        let first = toChapter == chapter ? verse : 1
        return first...max(first, Self.verses(bible, book, toChapter))
    }

    /// A new book or a new starting chapter begins at its first verse, and the end follows the start again.
    mutating func setBook(_ b: Int, in bible: Bible) {
        book = b; chapter = 1; verse = 1; endFollows = true
        fit(to: bible)
    }

    mutating func setChapter(_ c: Int, in bible: Bible) {
        chapter = c; verse = 1; endFollows = true
        fit(to: bible)
    }

    /// A new starting verse leaves an end set by hand where it is, unless the start has passed it.
    mutating func setVerse(_ v: Int, in bible: Bible) {
        verse = v
        fit(to: bible)
    }

    /// The end moved to another chapter starts at that chapter's first verse.
    mutating func setToChapter(_ c: Int, in bible: Bible) {
        endFollows = false
        toChapter = c
        toVerse = c == chapter ? verse : 1
        fit(to: bible)
    }

    mutating func setToVerse(_ v: Int, in bible: Bible) {
        endFollows = false
        toVerse = v
        fit(to: bible)
    }

    /// Brings the pick inside this translation, the end onto the start while it follows, and never before it.
    mutating func fit(to bible: Bible) {
        guard !bible.books.isEmpty else { return }
        book = min(max(book, 0), bible.books.count - 1)
        chapter = min(max(chapter, 1), max(1, Self.chapters(bible, book)))
        verse = min(max(verse, 1), max(1, Self.verses(bible, book, chapter)))
        if endFollows {
            toChapter = chapter
            toVerse = verse
            return
        }
        toChapter = min(max(toChapter, chapter), max(chapter, Self.chapters(bible, book)))
        let first = toChapter == chapter ? verse : 1
        toVerse = min(max(toVerse, first), max(first, Self.verses(bible, book, toChapter)))
    }

    /// The verses picked, or nil when this translation leaves every one of them out.
    func passage(in bible: Bible) -> Bible.Passage? {
        guard bible.books.indices.contains(book) else { return nil }
        let bk = bible.books[book]
        guard toChapter >= chapter, bk.chapters.indices.contains(chapter - 1), bk.chapters.indices.contains(toChapter - 1) else { return nil }
        var verses: [Bible.Verse] = []
        for c in chapter...toChapter {
            let ch = bk.chapters[c - 1]
            let from = c == chapter ? verse : 1
            let to = c == toChapter ? min(toVerse, ch.count) : ch.count
            guard from >= 1, from <= to else { continue }
            for v in from...to where !ch[v - 1].isEmpty {
                verses.append(Bible.Verse(book: book, chapter: c, verse: v, text: ch[v - 1]))
            }
        }
        return verses.isEmpty ? nil : Bible.Passage(reference: bible.reference(bk.name, verses), verses: verses)
    }
}
