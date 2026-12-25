import SwiftUI
import AppKit

/// The Bible: pick a passage from lists or type its reference, see the verses, make slides, with no setup.
/// Each verse is a slide of its own.
struct BibleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var reference = ""
    @State private var verseNumbers = false
    @State private var note: String?
    @State private var translation = Bible.chosen
    /// How the passage is given, kept on this Mac: picked from lists, or typed.
    @AppStorage(BibleSheet.entryKey) private var entry = Entry.pick.rawValue
    @State private var pick = BibleSheet.lastPick
    /// The Service tab's + opened the window, so what is added goes under the item it was opened on
    /// (`ServiceItems.scriptureTarget`), and Return adds to the service.
    @State private var forService = ServiceItems.scriptureTarget != nil
    @FocusState private var focused: Bool
    var store = Store.shared

    enum Entry: String, CaseIterable {
        case pick, type
        var title: String { self == .pick ? "Pick" : "Type" }
    }
    static let entryKey = "bibleEntry"
    /// Where the lists were left, so the next reading starts from the last while the app is open.
    static var lastPick = BiblePick()

    /// The translation picked in this window. The pick is kept as the default for next time, for typed commands
    /// and for the assistant.
    private var bible: Bible { Bible.named(translation) ?? Bible.kjv }

    private var picking: Bool { entry != Entry.type.rawValue }

    private var lookup: Result<[Bible.Passage], Error> {
        if picking {
            guard let p = pick.passage(in: bible) else {
                return .failure(Bible.Problem(message: "The \(bible.abbreviation) leaves that out."))
            }
            return .success([p])
        }
        return Result { try bible.passages(reference) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Bible").font(Signal.heading)
                Text(bible.translation).font(Signal.bodySm).foregroundStyle(Signal.inkMuted)
                Spacer()
                Picker("Translation", selection: $translation) {
                    ForEach(Bible.available(), id: \.self) { short in Text(short).tag(short) }
                }
                .labelsHidden().fixedSize()
                .onChange(of: translation) { _, short in
                    Bible.choose(short)
                    pick.fit(to: bible)
                }
                Button("Add…") { addTranslation() }
                    .help("Open the Bibles folder")
            }
            if picking {
                BiblePickRow(pick: $pick, bible: bible)
            } else {
                TextField("John 3:16, Psalm 23, 1 Cor 13:4-7; Matthew 11:28-30", text: $reference)
                    .textFieldStyle(.roundedBorder).font(Signal.sans(16)).focused($focused)
                    .onSubmit { make(addToService: forService, show: false) }
            }
            HStack(spacing: 16) {
                Toggle("Verse numbers", isOn: $verseNumbers).toggleStyle(.checkbox)
            }
            .font(Signal.bodySm)

            preview.frame(minHeight: 260, maxHeight: 380)

            if let note { Text(note).font(Signal.bodySm).foregroundStyle(Signal.inkMuted) }
            HStack(spacing: 10) {
                Button("Close") { dismiss() }
                Picker("How the passage is given", selection: $entry) {
                    ForEach(Entry.allCases, id: \.rawValue) { e in Text(e.title).tag(e.rawValue) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                .help("Pick book, chapter and verses")
                .onChange(of: entry) { _, _ in focused = !picking }
                Spacer()
                if !UIState.shared.simpleEditing {
                    Button("Show now") { make(addToService: false, show: true) }.disabled(!ok)
                }
                // Opened from the service's +, Return adds to the service; otherwise it makes the slides.
                Button("Add to service") { make(addToService: true, show: false) }
                    .keyboardShortcut(returnKey(forService)).disabled(!ok)
                Button("Make slides") { make(addToService: false, show: false) }
                    .keyboardShortcut(returnKey(!forService)).disabled(!ok)
            }
        }
        .padding(20)
        .frame(width: 640)
        .onAppear {
            pick.fit(to: bible)
            focused = !picking
        }
        .onDisappear {
            BibleSheet.lastPick = pick
            ServiceItems.scriptureTarget = nil
        }
    }

    /// Return, for the one button it presses.
    private func returnKey(_ on: Bool) -> KeyboardShortcut? { on ? .defaultAction : nil }

    private var ok: Bool {
        guard case .success = lookup else { return false }
        return picking || !reference.trimmingCharacters(in: .whitespaces).isEmpty
    }

    @ViewBuilder private var preview: some View {
        if !picking, reference.trimmingCharacters(in: .whitespaces).isEmpty {
            Text("Type a reference, like jn 3:16; ps 23")
                .font(Signal.bodySm).foregroundStyle(Signal.inkSubtle)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            switch lookup {
            case .failure(let e):
                Text(e.localizedDescription).font(Signal.bodySm).foregroundStyle(Signal.warning)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            case .success(let passages):
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(Array(passages.enumerated()), id: \.offset) { _, p in
                            let slides = bible.slides(for: p, verseNumbers: verseNumbers)
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    LabelText(p.reference, size: 11).foregroundStyle(Signal.accent)
                                    Spacer()
                                    Text("\(slides.count) slide\(slides.count == 1 ? "" : "s"), a verse each")
                                        .font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
                                }
                                ForEach(Array(slides.enumerated()), id: \.offset) { i, s in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text("\(i + 1)").font(Signal.mono(11)).foregroundStyle(Signal.inkSubtle).frame(width: 18, alignment: .trailing)
                                        Text(s.text).font(Signal.sans(13)).fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                        }
                    }
                    .padding(12)
                }
                .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.surfaceSunken))
            }
        }
    }

    private func make(addToService: Bool, show: Bool) {
        guard ok, case .success(let passages) = lookup, DraftExit.allow() else { return }
        let p = bible.presentation(passages, verseNumbers: verseNumbers)
        let ui = UIState.shared
        let saved: Presentation
        var placedIn: String?
        if addToService, ServiceItems.scriptureTarget != nil, ui.allows(.editPlaylist) {
            // From the service's +: under the selected item, or under the reading added before this one.
            saved = BibleTools.save(p, addToService: false)
            placedIn = ServiceItems.placeScripture(saved.id)
        } else {
            saved = BibleTools.save(p, addToService: addToService)
            if addToService { placedIn = store.currentPlaylist?.name ?? "the service" }
        }
        if show { Live.shared.show(aside: saved.id) }
        ui.presentationID = saved.id
        let count = saved.groups.reduce(0) { $0 + $1.slides.count }
        note = "\(saved.name): \(count) slide\(count == 1 ? "" : "s")" + (placedIn.map { ", added to \($0)" } ?? "") + (show ? ", on screen" : "") + "."
        // Added to the service or put on screen, the window stays, ready for the next reading.
        if !show && !addToService { dismiss() }
    }

    /// Shows the library's Bibles folder and says what goes in it.
    private func addTranslation() {
        TranslationsSettings.openFolder()
        note = TranslationsSettings.how + " Then open this window again."
    }
}

/// The Bible translations on hand, and the folder a church puts its own in.
struct TranslationsSettings: View {
    @State private var opened = false
    static let how = "Put the translation's .json file in the Bibles folder that just opened, named for its short name (NIV.json). Add only text your church has the right to show."

    /// Shows the library's Bibles folder, made on first use.
    static func openFolder() {
        let folder = Bible.libraryFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    var body: some View {
        LabeledContent("On this Mac") { Text(Bible.available().joined(separator: ", ")).foregroundStyle(.secondary).multilineTextAlignment(.trailing) }
        LabeledContent("Your own translation") { Button("Add a translation") { Self.openFolder(); opened = true } }
        if opened { Text(Self.how).font(Signal.sans(12)).foregroundStyle(.secondary) }
    }
}

/// The lists a passage is picked from: a book, the chapter and verse it starts at, and the chapter and verse it
/// runs to. Each offers only what the translation has, and the end only what comes at or after the start.
struct BiblePickRow: View {
    @Binding var pick: BiblePick
    var bible: Bible
    /// In a narrow column: the book on one line, and where it starts and ends on two more.
    var stacked = false

    var body: some View {
        Group {
            if stacked {
                VStack(alignment: .leading, spacing: 8) {
                    book
                    HStack(spacing: 6) { Text("From").foregroundStyle(Signal.inkMuted).frame(width: 40, alignment: .leading); start }
                    HStack(spacing: 6) { Text("To").foregroundStyle(Signal.inkMuted).frame(width: 40, alignment: .leading); end }
                }
            } else {
                HStack(spacing: 6) {
                    book.frame(width: 190)
                    start
                    Text("to").foregroundStyle(Signal.inkMuted).padding(.horizontal, 4)
                    end
                    Spacer()
                }
            }
        }
        .labelsHidden()
        .font(Signal.sans(14))
    }

    private var book: some View {
        Picker("Book", selection: Binding(get: { pick.book }, set: { pick.setBook($0, in: bible) })) {
            ForEach(Array(bible.books.enumerated()), id: \.offset) { i, book in Text(book.name).tag(i) }
        }
    }

    @ViewBuilder private var start: some View {
        Picker("Chapter", selection: Binding(get: { pick.chapter }, set: { pick.setChapter($0, in: bible) })) {
            ForEach(1...max(1, BiblePick.chapters(bible, pick.book)), id: \.self) { n in Text("\(n)").tag(n) }
        }
        .frame(width: 72)
        Text(":")
        Picker("Verse", selection: Binding(get: { pick.verse }, set: { pick.setVerse($0, in: bible) })) {
            ForEach(1...max(1, BiblePick.verses(bible, pick.book, pick.chapter)), id: \.self) { n in Text("\(n)").tag(n) }
        }
        .frame(width: 72)
    }

    @ViewBuilder private var end: some View {
        Picker("To chapter", selection: Binding(get: { pick.toChapter }, set: { pick.setToChapter($0, in: bible) })) {
            ForEach(pick.endChapters(in: bible), id: \.self) { n in Text("\(n)").tag(n) }
        }
        .frame(width: 72)
        Text(":")
        Picker("To verse", selection: Binding(get: { pick.toVerse }, set: { pick.setToVerse($0, in: bible) })) {
            ForEach(pick.endVerses(in: bible), id: \.self) { n in Text("\(n)").tag(n) }
        }
        .frame(width: 72)
    }
}

/// Scripture for the assistant, text commands and the sheet.
@MainActor
enum BibleTools {
    typealias Outcome = AssistantTools.Outcome

    /// Saves a scripture presentation, reusing one with the same name. One that already says the same is used as it
    /// is, and one changed by hand is left alone: the new one is numbered.
    static func save(_ p: Presentation, addToService: Bool) -> Presentation {
        let store = Store.shared
        var p = p
        let name = p.name, words = ScriptureItem.texts(p)
        if let same = store.presentations.first(where: { q in
            q.kind == .scripture && (q.name == name || q.name.hasPrefix(name + " ")) && ScriptureItem.texts(q) == words
        }) {
            p = same
        } else {
            if let existing = store.presentations.first(where: { $0.name == name }) {
                if existing.kind == .scripture, !ScriptureItem.changedByHand(existing) { p.id = existing.id }
                else { p.name = Versions.numbered(name, among: store.presentations.map(\.name)) }
            }
            store.update(p)
        }
        if addToService, let pl = store.currentPlaylist,
           !pl.items.contains(where: { if case .presentation(let id) = $0.kind { return id == p.id } else { return false } }) {
            store.editShow { s in
                if let i = s.playlists.firstIndex(where: { $0.id == pl.id }) { s.playlists[i].items.append(PlaylistItem(kind: .presentation(p.id))) }
            }
        }
        return p
    }

    nonisolated(unsafe) static let definitions: [[String: Any]] = [[
        "name": "bible", "eager_input_streaming": true,
        "description": """
            Scripture from the translations on hand: the King James Version, the Berean Standard Bible and the World \
            English Bible are built in, and the church can add its own. translations lists them by short name and says \
            which one the operator chose as the default. lookup returns the verses for a reference \
            ("John 3:16", "Psalm 23", "1 Cor 13:4-7; Matthew 11:28-30"). slides makes a scripture presentation \
            (a slide per verse, the reference on each), optionally added to the upcoming service or shown now: beside the service, which keeps its place. \
            Both use the default unless translation names another. For a translation that isn't on hand the church \
            provides the text.
            """,
        "input_schema": ["type": "object", "properties": [
            "action": ["type": "string", "enum": ["lookup", "slides", "translations"]],
            "reference": ["type": "string"],
            "translation": ["type": "string", "description": "Short name, such as KJV, BSB or WEB; the operator's default when left out"],
            "name": ["type": "string", "description": "Presentation name; defaults to the reference"],
            "verse_numbers": ["type": "boolean"],
            "max_chars": ["type": "integer", "description": "Leave out for a slide per verse. Given, verses are gathered or split so a slide holds about this many characters"],
            "add_to_service": ["type": "boolean"],
            "show": ["type": "boolean"],
        ], "required": ["action"]],
    ]]

    static func run(_ input: [String: Any]) throws -> Outcome {
        if input["action"] as? String == "translations" {
            let onHand: [String: Any] = ["translations": Bible.available(), "default": Bible.chosen]
            return Outcome(text: AssistantTools.json(onHand))
        }
        var bible = Bible.current
        if let short = (input["translation"] as? String)?.trimmingCharacters(in: .whitespaces), !short.isEmpty {
            guard let named = Bible.named(short) else {
                throw Bible.Problem(message: "There's no translation called \(short) here. On hand: \(Bible.available().joined(separator: ", ")).")
            }
            bible = named
        }
        let ref = input["reference"] as? String ?? ""
        let passages = try bible.passages(ref)
        if input["action"] as? String == "slides" {
            let p = bible.presentation(passages, name: input["name"] as? String, maxChars: input["max_chars"] as? Int,
                                           verseNumbers: input["verse_numbers"] as? Bool ?? false)
            let saved = save(p, addToService: input["add_to_service"] as? Bool ?? false)
            if input["show"] as? Bool ?? false {
                // Added in the same call, it goes on from its place there. Otherwise the service keeps the place it is at.
                if input["add_to_service"] as? Bool ?? false { Live.shared.perform(.triggerSlide(presentation: saved.id, index: 0), source: "assistant") }
                else { Live.shared.show(aside: saved.id, source: "assistant") }
            }
            let n = saved.groups.reduce(0) { $0 + $1.slides.count }
            return Outcome(text: "Made \(saved.name), \(n) slides.", summary: "Scripture: \(passages.map(\.reference).joined(separator: "; "))")
        }
        let text = passages.map { p in p.reference + " (\(bible.abbreviation))\n" + p.verses.map { "\($0.verse) \($0.text)" }.joined(separator: " ") }
        return Outcome(text: text.joined(separator: "\n\n"))
    }
}
