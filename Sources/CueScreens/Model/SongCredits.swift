import Foundation

/// Song credits on screen: a song's name and writers, who owns it, and the church's license numbers, as a
/// copyright license expects them shown with the words. Off until the operator turns it on, so an update
/// never puts new text on a screen by itself.
struct SongCredits: Codable, Hashable {
    /// Which of a song's slides carry the credit. Only slides with words count.
    enum Shows: String, Codable, CaseIterable {
        case off, first, firstAndLast, every
        var title: String {
            switch self {
            case .off: "Off"
            case .first: "First slide"
            case .firstAndLast: "First and last slide"
            case .every: "Every slide"
            }
        }
    }

    enum Position: String, Codable, CaseIterable {
        case bottomLeft, bottomCenter, bottomRight, topLeft, topCenter, topRight
        var title: String {
            switch self {
            case .bottomLeft: "Bottom left"
            case .bottomCenter: "Bottom middle"
            case .bottomRight: "Bottom right"
            case .topLeft: "Top left"
            case .topCenter: "Top middle"
            case .topRight: "Top right"
            }
        }
        var isBottom: Bool { self == .bottomLeft || self == .bottomCenter || self == .bottomRight }
        /// The same side, at the top.
        var atTop: Position {
            switch self {
            case .bottomLeft: .topLeft
            case .bottomCenter: .topCenter
            case .bottomRight: .topRight
            default: self
            }
        }
    }

    var shows: Shows = .off
    var license = ""              // the church's copyright license number, for screens in the room
    var streamingLicense = ""     // its streaming license number, for screens that go to a stream
    var position: Position = .bottomLeft
    var size: Double = 24         // points on the 1920 by 1080 canvas

    static let sizeRange: ClosedRange<Double> = 14...48
}

/// Whether a screen shows song credits, and with which of the church's license numbers.
enum ScreenCredits: String, Codable, CaseIterable {
    case license, streaming, off
    var title: String {
        switch self {
        case .license: "With the church license"
        case .streaming: "With the streaming license"
        case .off: "Off"
        }
    }
}

/// A song's credit as one screen draws it.
struct CreditLine: Equatable {
    var lines: [String]
    var position: SongCredits.Position
    var size: Double
    var font: String
    var color: RGBA
}

extension CCLIInfo {
    /// A song number as digits only ("CCLI #7068424" and "7068424" are the same song).
    var songDigits: String { songNumber.filter(\.isNumber) }

    /// True when there is something to credit.
    var hasDetails: Bool {
        ![author, publisher, songNumber].allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// The copyright owner without a leading "©", "(c)" or "Copyright", which an imported line often carries.
    var owner: String {
        var s = publisher.trimmingCharacters(in: .whitespacesAndNewlines)
        for mark in ["©", "(c)", "(C)", "Copyright", "copyright"] where s.hasPrefix(mark) {
            s = String(s.dropFirst(mark.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s
    }

    var isPublicDomain: Bool { publisher.localizedCaseInsensitiveContains("public domain") }
}

extension Presentation {
    /// The song's credit: its name and writers on one line, then its owner and the numbers. A public domain
    /// song says so and needs no numbers. nil when this isn't a song or it has no details to credit.
    /// `license` is the church's number for the screen, already labelled ("CCLI License #123"); empty leaves it out.
    func creditLines(license: String) -> [String]? {
        guard kind == .song, ccli.hasDetails else { return nil }
        let author = ccli.author.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines = ["“\(name)”" + (author.isEmpty ? "" : " by \(author)")]
        if ccli.isPublicDomain {
            lines.append("Public Domain")
            return lines
        }
        var rest: [String] = []
        let year = ccli.copyrightYear.trimmingCharacters(in: .whitespacesAndNewlines)
        // An imported owner line may start with its year already.
        let owner = ccli.owner, dated = !year.isEmpty && !owner.hasPrefix(year)
        let notice = [dated ? year : "", owner].filter { !$0.isEmpty }.joined(separator: " ")
        if !notice.isEmpty { rest.append("© " + notice) }
        if !ccli.songDigits.isEmpty { rest.append("CCLI Song #\(ccli.songDigits)") }
        if !license.isEmpty { rest.append(license) }
        if !rest.isEmpty { lines.append(rest.joined(separator: "  ·  ")) }
        return lines
    }

    /// Whether the slide at a play order index carries the credit. A blank slide never does, so a blank
    /// opening slide doesn't use up "first".
    func carriesCredit(at index: Int, _ shows: SongCredits.Shows) -> Bool {
        guard shows != .off else { return false }
        let o = ordered()
        func words(_ ps: PlaySlide) -> Bool { !ps.slide.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard o.indices.contains(index), words(o[index]) else { return false }
        switch shows {
        case .off: return false
        case .every: return true
        case .first: return o.firstIndex(where: words) == index
        case .firstAndLast: return o.firstIndex(where: words) == index || o.lastIndex(where: words) == index
        }
    }
}

extension SongCredits {
    /// The church's number for a screen, labelled, or "" when it has none to show.
    func licenseText(for screen: ScreenCredits) -> String {
        let n: String, label: String
        switch screen {
        case .license: (n, label) = (license, "CCLI License #")
        case .streaming: (n, label) = (streamingLicense, "CCLI Streaming License #")
        case .off: return ""
        }
        let t = n.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "" : label + t
    }

    /// The credit for a song's slide on a screen, or nil when there is none to draw: credits are off, the
    /// screen leaves them out, the song has no details, or this slide isn't one that carries it.
    /// `keyed`: the screen shows the words low over a camera (a lower third, or a look's own theme), so a
    /// bottom credit goes to the top, clear of them. `overPicture`: nothing of the theme is behind it, so it is
    /// white rather than the theme's color.
    func line(for p: Presentation, index: Int, screen: ScreenCredits, theme: Theme, keyed: Bool, overPicture: Bool) -> CreditLine? {
        guard shows != .off, screen != .off, p.carriesCredit(at: index, shows),
              let lines = p.creditLines(license: licenseText(for: screen)) else { return nil }
        return CreditLine(lines: lines, position: keyed ? position.atTop : position,
                          size: min(Self.sizeRange.upperBound, max(Self.sizeRange.lowerBound, size)),
                          font: theme.text.font, color: overPicture ? .white : theme.text.color)
    }
}

extension Store {
    /// The credit a screen draws with the live slide, in the theme the slide is drawn in.
    @MainActor func liveCredit(look: ScreenLook, theme: Theme) -> CreditLine? {
        guard show.credits.shows != .off, look.credits != .off,
              let cue = Live.shared.slide, let p = Live.shared.presentation(for: cue) else { return nil }
        return show.credits.line(for: p, index: cue.index, screen: look.credits, theme: theme,
                                 keyed: look.themeID != nil || look.lowerThirdID != nil, overPicture: look.lowerThirdID != nil)
    }
}
