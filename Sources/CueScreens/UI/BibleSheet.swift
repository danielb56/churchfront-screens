import SwiftUI
import AppKit

/// The Bible: type a reference, see the verses, make
/// slides, with no setup.
struct BibleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var reference = ""
    @State private var verseNumbers = false
    @State private var maxChars = 220.0
    @State private var note: String?
    @State private var translation = Bible.chosen
    @FocusState private var focused: Bool
    var store = Store.shared

    /// The translation picked in this window. The pick is kept as the default for next time, for typed commands
    /// and for the assistant.
    private var bible: Bible { Bible.named(translation) ?? Bible.kjv }

    private var lookup: Result<[Bible.Passage], Error> {
        Result { try bible.passages(reference) }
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
                .onChange(of: translation) { _, short in Bible.choose(short) }
                Button("Add…") { addTranslation() }
                    .help("Opens the Bibles folder in your library. Put a translation's file there and it appears in this list.")
            }
            TextField("John 3:16, Psalm 23, 1 Cor 13:4-7; Matthew 11:28-30", text: $reference)
                .textFieldStyle(.roundedBorder).font(Signal.sans(16)).focused($focused)
                .onSubmit { make(addToService: false, show: false) }
            HStack(spacing: 16) {
                Toggle("Verse numbers", isOn: $verseNumbers).toggleStyle(.checkbox)
                HStack(spacing: 6) {
                    Text("Words a slide")
                    Slider(value: $maxChars, in: 100...420, step: 20).frame(width: 140)
                    Text(maxChars < 180 ? "Fewer" : (maxChars > 300 ? "More" : "Standard")).foregroundStyle(Signal.inkMuted)
                }
            }
            .font(Signal.bodySm)

            preview.frame(minHeight: 260, maxHeight: 380)

            if let note { Text(note).font(Signal.bodySm).foregroundStyle(Signal.inkMuted) }
            HStack(spacing: 10) {
                Button("Close") { dismiss() }
                Spacer()
                Button("Show now") { make(addToService: false, show: true) }.disabled(!ok)
                Button("Add to service") { make(addToService: true, show: false) }.disabled(!ok)
                Button("Make slides") { make(addToService: false, show: false) }.keyboardShortcut(.defaultAction).disabled(!ok)
            }
        }
        .padding(20)
        .frame(width: 640)
        .onAppear { focused = true }
    }

    private var ok: Bool { if case .success = lookup, !reference.trimmingCharacters(in: .whitespaces).isEmpty { return true } else { return false } }

    @ViewBuilder private var preview: some View {
        if reference.trimmingCharacters(in: .whitespaces).isEmpty {
            Text("Type a reference. Book names can be short (jn, ps, 1 cor), and several passages go together with a semicolon.")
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
                            let slides = bible.slides(for: p, maxChars: Int(maxChars), verseNumbers: verseNumbers)
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    LabelText(p.reference, size: 11).foregroundStyle(Signal.accent)
                                    Spacer()
                                    Text("\(p.verses.count) verse\(p.verses.count == 1 ? "" : "s"), \(slides.count) slide\(slides.count == 1 ? "" : "s")")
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
        guard case .success(let passages) = lookup else { return }
        let p = bible.presentation(passages, maxChars: Int(maxChars), verseNumbers: verseNumbers)
        let saved = BibleTools.save(p, addToService: addToService)
        if show { Live.shared.perform(.triggerSlide(presentation: saved.id, index: 0)) }
        UIState.shared.presentationID = saved.id
        note = "\(saved.name): \(saved.groups.reduce(0) { $0 + $1.slides.count }) slides" + (addToService ? ", added to \(store.currentPlaylist?.name ?? "the service")" : "") + (show ? ", on screen" : "") + "."
        if !show { dismiss() }
    }

    /// Shows the library's Bibles folder, made on first use, and says what goes in it.
    private func addTranslation() {
        let folder = Bible.libraryFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
        note = "Put a translation's .json file in the Bibles folder that just opened, named for its short name (NIV.json), then open this window again. Add only text your church has the right to show."
    }
}

/// Scripture for the assistant, text commands and the sheet.
@MainActor
enum BibleTools {
    typealias Outcome = AssistantTools.Outcome

    /// Saves a scripture presentation, reusing one with the same name.
    static func save(_ p: Presentation, addToService: Bool) -> Presentation {
        let store = Store.shared
        var p = p
        if let existing = store.presentations.first(where: { $0.name == p.name }) { p.id = existing.id }
        store.update(p)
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
            (a slide per screenful, the reference on each), optionally added to the upcoming service or shown now. \
            Both use the default unless translation names another. For a translation that isn't on hand the church \
            provides the text.
            """,
        "input_schema": ["type": "object", "properties": [
            "action": ["type": "string", "enum": ["lookup", "slides", "translations"]],
            "reference": ["type": "string"],
            "translation": ["type": "string", "description": "Short name, such as KJV, BSB or WEB; the operator's default when left out"],
            "name": ["type": "string", "description": "Presentation name; defaults to the reference"],
            "verse_numbers": ["type": "boolean"],
            "max_chars": ["type": "integer", "description": "About how many characters a slide holds; 220 by default"],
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
            let p = bible.presentation(passages, name: input["name"] as? String, maxChars: input["max_chars"] as? Int ?? 220,
                                           verseNumbers: input["verse_numbers"] as? Bool ?? false)
            let saved = save(p, addToService: input["add_to_service"] as? Bool ?? false)
            if input["show"] as? Bool ?? false { Live.shared.perform(.triggerSlide(presentation: saved.id, index: 0), source: "assistant") }
            let n = saved.groups.reduce(0) { $0 + $1.slides.count }
            return Outcome(text: "Made \(saved.name), \(n) slides.", summary: "Scripture: \(passages.map(\.reference).joined(separator: "; "))")
        }
        let text = passages.map { p in p.reference + " (\(bible.abbreviation))\n" + p.verses.map { "\($0.verse) \($0.text)" }.joined(separator: " ") }
        return Outcome(text: text.joined(separator: "\n\n"))
    }
}
