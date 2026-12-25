import SwiftUI
import AppKit

/// A verse asked for in the middle of a service: type "jn 3 16", see it, and Return puts it up. What is typed and
/// found is here, apart from the views, because the top bar draws the box once for every width it can take.
@MainActor
@Observable
final class VerseEntry {
    static let shared = VerseEntry()

    var typed = "" { didSet { if typed != oldValue { note = nil; reading = VerseList.asked(typed) } } }
    /// What is typed, with a version named beside it ("john 5:6 AMP") taken apart from the verse.
    private(set) var reading = VerseList.Asked(reference: "")
    /// The box has the keyboard.
    var open = false
    /// Where the box is across the window, for the card under it.
    var x: CGFloat = 0
    /// What was just done, in words.
    var note: String?
    private(set) var translation = Bible.chosen

    /// The version it will go up in: the one typed with the verse, for this verse only, or the one picked.
    var showing: String { reading.version ?? translation }

    var bible: Bible { Bible.named(showing) ?? Bible.kjv }

    /// The pick is the default from then on, as it is in the Bible window. It takes the place of a version that was typed.
    func choose(_ short: String) {
        if reading.version != nil { typed = reading.reference }
        translation = short; Bible.choose(short); note = nil
    }

    /// Counts each time the box is asked for, so one that is open already takes the keyboard again.
    private(set) var asked = 0

    func start() { translation = Bible.chosen; open = true; asked += 1 }

    func close() { typed = ""; open = false; note = nil }

    enum Found {
        case nothing
        /// Not a reference yet, and what to type next.
        case more(String)
        case passages([Bible.Passage])

        var passages: [Bible.Passage] { if case .passages(let p) = self { return p }; return [] }
    }

    var found: Found { reading.hint.map(Found.more) ?? Self.find(reading.reference, in: bible) }

    static func find(_ typed: String, in bible: Bible) -> Found {
        let text = typed.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return .nothing }
        do { return .passages(try VerseList.passages(text, in: bible)) } catch {
            // Still typing the book: a number has yet to come, apart from the one a book can start with.
            let book = text.drop { $0.isNumber || $0 == " " }
            guard !book.contains(where: \.isNumber) else { return .more(error.localizedDescription) }
            guard let i = bible.bookIndex(text) else { return .more("Type a book, a chapter and a verse, like jn 3 16. Add a version if you want one: jn 3 16 \(bible.abbreviation).") }
            return .more("\(bible.books[i].name): now the chapter and verse, like 3 16.")
        }
    }

    /// The church's own slides for these verses, when the library has them already.
    static func own(_ passages: [Bible.Passage], in bible: Bible) -> Presentation? {
        let name = passages.map(\.reference).joined(separator: "; ") + " (\(bible.abbreviation))"
        return Store.shared.presentations.first { $0.name == name && $0.kind == .scripture && $0.ordered().contains { $0.slide.enabled } }
    }

    /// The words that will go up, a slide each: the church's own where they changed them, or the Bible's.
    static func words(_ passages: [Bible.Passage], in bible: Bible) -> [String] {
        if let own = Self.own(passages, in: bible), ScriptureItem.changedByHand(own) {
            return own.ordered().filter { $0.slide.enabled }.map { $0.slide.plainText }
        }
        return passages.flatMap(\.verses).map(\.text)
    }

    /// The slides for what is typed: the church's own if the library has that reading already, looking as they made
    /// it, or new ones. A verse too long for the bar on the stream is made into as many slides as it needs.
    static func slides(for passages: [Bible.Passage], in bible: Bible) -> Presentation {
        let store = Store.shared
        var p = bible.presentation(passages)
        if let own = Self.own(passages, in: bible) { return own }
        if let wave = store.show.screens.first(where: { $0.enabled && $0.content == .scriptureWave }) {
            let left = wave.waveLeft == true, lines = left ? wave.waveSideLines : wave.waveLines
            for f in ScriptureWave.check([p], lines: lines, left: left).findings where f.mustFix {
                if let made = ScriptureWave.splitting(slide: f.slideID, in: p, lines: lines, left: left) { p = made }
            }
        }
        store.update(p)
        return p
    }

    /// Puts it on the screens. It isn't part of the service, so the service's place is kept for Back and Next.
    @discardableResult func putUp() -> Bool {
        let passages = found.passages
        guard !passages.isEmpty else { NSSound.beep(); return false }
        guard UIState.shared.allows(.fireSlides), DraftExit.allow() else { return false }
        let p = Self.slides(for: passages, in: bible)
        Live.shared.show(aside: p.id)
        UIState.shared.presentationID = p.id
        close()
        return true
    }

    /// Adds it to the open service, after its last reading, or at the end when it has none.
    func addToService() {
        let passages = found.passages, ui = UIState.shared
        guard !passages.isEmpty, let pl = Store.shared.playlist(ui.playlistID) ?? Store.shared.currentPlaylist,
              ui.allows(.editPlaylist) else { return }
        let p = Self.slides(for: passages, in: bible)
        let after = Self.lastReading(in: pl)
        let placed = ServiceItems.insert([PlaylistItem(kind: .presentation(p.id))], into: pl.id, after: after?.id)
        note = placed.isEmpty ? "It's in \(pl.name) already." : "Added to \(pl.name)" + (after.flatMap(Self.name).map { ", after \($0)." } ?? ", at the end.")
    }

    static func lastReading(in pl: Playlist) -> PlaylistItem? {
        pl.items.last { if case .presentation(let id) = $0.kind { return Store.shared.presentation(id)?.kind == .scripture } else { return false } }
    }

    private static func name(_ item: PlaylistItem) -> String? {
        if case .presentation(let id) = item.kind { return item.label ?? Store.shared.presentation(id)?.name }
        return nil
    }
}

/// The box in Show mode's top bar.
struct VerseBox: View {
    var width: CGFloat = 200
    @Bindable private var entry = VerseEntry.shared
    @FocusState private var focused: Bool

    private var hint: String { width < 150 ? "Verse" : "Put up a verse: jn 3 16 \(entry.translation)" }

    var body: some View {
        Group {
            // There is no field to type in until it is asked for: a window gives its first field the keyboard as it
            // opens, and then Space would type instead of being Next.
            if entry.open {
                look {
                    TextField("", text: $entry.typed, prompt: Text(hint).foregroundStyle(Signal.inkSubtle))
                        .textFieldStyle(.plain).font(Signal.sans(12.5)).focused($focused)
                        .onAppear { focused = true }
                        .onChange(of: entry.asked) { focused = true }
                        .onSubmit { entry.putUp() }
                        .onExitCommand { entry.close() }
                        // Closed, not drawn again in a bar of another width.
                        .onDisappear { if !entry.open { NSApp.keyWindow?.makeFirstResponder(nil) } }
                        .accessibilityLabel("Put up a verse")
                }
            } else {
                Button { entry.start() } label: {
                    look { Text(hint).font(Signal.sans(12.5)).foregroundStyle(Signal.inkMuted).lineLimit(1); Spacer(minLength: 0) }
                }
                .buttonStyle(.plain).accessibilityLabel("Put up a verse")
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minX } action: { entry.x = $0 }
        // Left with nothing typed, by a click somewhere else.
        .onChange(of: focused) { was, on in if was, !on, entry.typed.isEmpty { entry.close() } }
        .help("Type a verse, with a version after it if you want one, and press Return (Command B)")
    }

    private func look(@ViewBuilder _ inside: () -> some View) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "book").font(.system(size: 11)).foregroundStyle(entry.open ? Signal.warning : Signal.inkMuted)
            inside()
        }
        .padding(.horizontal, 9).frame(width: width, height: 28)
        .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.surface))
        .overlay(RoundedRectangle(cornerRadius: Signal.rSM).stroke(entry.open ? Signal.warning : Signal.lineStrong, lineWidth: entry.open ? 1.5 : 1))
        .contentShape(Rectangle())
    }
}

/// What was found, under the box: the words as they will read, the translation, and the two things to do with it.
struct VerseCard: View {
    @Bindable private var entry = VerseEntry.shared
    var live = Live.shared
    static let width: CGFloat = 380

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch entry.found {
            case .nothing: EmptyView()
            case .more(let hint): Text(hint).font(Signal.sans(13)).foregroundStyle(Signal.inkMuted).fixedSize(horizontal: false, vertical: true)
            case .passages(let passages): card(passages)
            }
        }
        .padding(16).frame(width: Self.width, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(Signal.surfaceHeader))
        .overlay(RoundedRectangle(cornerRadius: Signal.rMD).stroke(Signal.lineStrong, lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
    }

    @ViewBuilder private func card(_ passages: [Bible.Passage]) -> some View {
        let words = VerseEntry.words(passages, in: entry.bible)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(passages.map(\.reference).joined(separator: "; ")).font(Signal.display(20)).lineLimit(1)
            Text(entry.bible.abbreviation + (words.count > 1 ? ", \(words.count) slides" : "")).font(Signal.sans(12)).foregroundStyle(Signal.inkMuted)
        }
        Text(words.prefix(4).joined(separator: " ")).font(Signal.sans(14)).lineLimit(7).lineSpacing(2)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 62), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(Bible.available(), id: \.self) { short in
                PillButton(title: short, active: short == entry.showing, height: 26, fill: true) { entry.choose(short) }
            }
        }
        HStack(spacing: 8) {
            PrimaryButton(title: "Put it up", icon: "return", height: 32) { entry.putUp() }
            if UIState.shared.gate(.editPlaylist) == .open {
                PillButton(title: "Add to the service", height: 32) { entry.addToService() }
            }
        }
        if let note = entry.note ?? kept { Text(note).font(Signal.sans(12)).foregroundStyle(Signal.inkMuted).fixedSize(horizontal: false, vertical: true) }
    }

    /// What Back will return to, said before the verse takes its place.
    private var kept: String? {
        guard let on = live.onNow else { return nil }
        return "Your place is kept. Back returns to \(live.name(of: on))."
    }
}
