// Development self-tests: compiled into debug builds only, never into a release.
#if DEBUG
import Foundation

/// Checks what a search puts first. All words here are made up for the test.
extension BugfixSelfTest {
    static func librarySearch(_ check: (String, Bool) -> Void) {
        func song(_ name: String, _ slides: String...) -> Presentation {
            Presentation(name: name, kind: .song, groups: [SlideGroup(name: "Verse", color: .white, slides: slides.map { .text($0) })])
        }
        let all = [
            song("A Morning Walk", "The river runs\nto the silver sea", "Bright lanterns glow"),
            song("Down by the Silver Sea", "Nothing here"),
            song("Lampposts", "Blue doors and green gates"),
            song("Silver Sea", "Words of its own"),
            song("Silver Seasons", "More words"),
            song("Zoe\u{2019}s Café Song", "A kettle sings"),
        ]
        func names(_ q: String) -> [String] { LibrarySearch.hits(all, q).map(\.presentation.name) }
        // The song of that name, then names that start with it, then names with it further in, then the words.
        check("search.titleFirst", names("silver sea") == ["Silver Sea", "Silver Seasons", "Down by the Silver Sea", "A Morning Walk"])
        let hits = LibrarySearch.hits(all, "silver sea")
        check("search.sayWhichLine", hits.last?.line == "to the silver sea" && hits.dropLast().allSatisfy { $0.line == nil })
        check("search.acrossLines", names("runs to the silver") == ["A Morning Walk"])
        check("search.halfRemembered", names("gates blue") == ["Lampposts"] && LibrarySearch.hits(all, "gates blue").first?.line == "Blue doors and green gates")
        check("search.spacesAndMarks", names("lamp posts") == ["Lampposts"] && names("zoes cafe") == ["Zoe\u{2019}s Café Song"] && names("zoe's café") == names("zoes cafe"))
        check("search.wordsAnyOrder", names("sea down").first == "Down by the Silver Sea")
        check("search.nothing", names("umbrella").isEmpty && names("  ").count == all.count && names("  ").first == "A Morning Walk")
        // Fast enough to follow typing in a big library.
        let many = (0..<1500).map { song("Song number \($0)", "Some words on a slide\nand a second line", "Another slide\nwith more on it", "One more \($0)") }
        let start = Date()
        _ = LibrarySearch.hits(many, "nowhere at all")
        check("search.quick", Date().timeIntervalSince(start) < 1)
    }
}
#endif
