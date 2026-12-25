import SwiftUI

/// Carries a service on to its next date. The service itself stays, with its name, so whatever opens it by name or
/// number still finds it; last time's is kept beside it as a copy, dated and folded away.
@MainActor
enum NextWeek {
    /// The folder services already held go in.
    nonisolated static let folder = "Past services"

    /// The kinds of thing a service is made of, each kept or left behind as a whole.
    enum Part: String, CaseIterable, Identifiable {
        case headings, media, songs, readings, notes, slides, slots
        var id: String { rawValue }
        var title: String {
            switch self {
            case .headings: "Headings"
            case .media: "Pictures, videos and sounds"
            case .songs: "Songs"
            case .readings: "Bible readings"
            case .notes: "Sermon notes"
            case .slides: "Other slides"
            case .slots: "Empty slots"
            }
        }
        var one: String {
            switch self {
            case .headings: "heading"
            case .media: "item"
            case .songs: "song"
            case .readings: "reading"
            case .notes: "set"
            case .slides: "set"
            case .slots: "slot"
            }
        }
    }

    /// What most weeks have in common.
    static let usual: Set<Part> = [.headings, .media, .slides, .slots]

    static func part(of item: PlaylistItem) -> Part {
        switch item.kind {
        case .header: return .headings
        case .media: return .media
        case .placeholder: return .slots
        case .presentation(let id):
            switch Store.shared.presentation(id)?.kind {
            case .song: return .songs
            case .scripture: return .readings
            case .message: return .notes
            default: return .slides
            }
        }
    }

    /// The kinds this service has, and a line about each.
    static func parts(of pl: Playlist) -> [(part: Part, detail: String)] {
        Part.allCases.compactMap { part in
            let mine = pl.items.filter { Self.part(of: $0) == part }
            guard !mine.isEmpty else { return nil }
            if part == .headings {
                return (part, mine.compactMap { if case .header(let n) = $0.kind { return tidy(n) } else { return nil } }.joined(separator: ", "))
            }
            var detail = ReadyCheck.count(mine.count, part.one)
            if part == .media, let i = pl.items.firstIndex(where: { if case .media(let m) = $0.kind { return ReadyCheck.dayNamed(m.shortName) != nil } else { return false } }),
               case .media(let m) = pl.items[i].kind { detail += ". Swap the graphic \(m.shortName) for the new one" }
            return (part, detail)
        }
    }

    /// A heading as words: the letters of one spaced out ("W O R S H I P") are closed up, and capitals calmed down.
    static func tidy(_ s: String) -> String {
        guard let run = try? NSRegularExpression(pattern: #"(?<!\S)(?:\p{L} ){2,}\p{L}(?!\S)"#) else { return s }
        var t = s
        for m in run.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
            if let r = Range(m.range, in: t) { t.replaceSubrange(r, with: t[r].filter { $0 != " " }) }
        }
        t = t.replacingOccurrences(of: " - ", with: " ").trimmingCharacters(in: .whitespaces)
        return t == t.uppercased() ? t.capitalized : t
    }

    static func dayText(_ d: Date) -> String {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate(Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year) ? "EEEdMMM" : "EEEdMMMyyyy")
        return f.string(from: d)
    }

    /// The next of the service's weekday after both today and its own date, or today when it is that weekday and the
    /// service is still last time's.
    static func date(after pl: Playlist, today: Date = Date()) -> Date {
        let cal = Calendar.current
        if let own = pl.date, own < cal.startOfDay(for: today), cal.component(.weekday, from: own) == cal.component(.weekday, from: today) { return cal.startOfDay(for: today) }
        let from = max(cal.startOfDay(for: today), pl.date.map(cal.startOfDay) ?? .distantPast)
        // A service called Sunday is on a Sunday, whichever day it was made.
        let named = cal.weekdaySymbols.firstIndex { pl.name.localizedCaseInsensitiveContains($0) }.map { $0 + 1 }
        let day = named ?? cal.component(.weekday, from: pl.date ?? today)
        return cal.nextDate(after: from, matching: DateComponents(weekday: day), matchingPolicy: .nextTime) ?? from.addingTimeInterval(7 * 86400)
    }

    private static func longDate(_ d: Date) -> String { let f = DateFormatter(); f.dateStyle = .long; return f.string(from: d) }

    /// What last time's is kept as: "Wednesday 23 Dec".
    static func keptName(_ pl: Playlist, taken: Set<String>) -> String {
        let d = pl.date ?? Date()
        // A service named by its date says it already.
        guard pl.name != longDate(d) else { return LibraryBundle.unique(pl.name, taken: taken) }
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate(Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year) ? "dMMM" : "dMMMyyyy")
        return LibraryBundle.unique("\(pl.name) \(f.string(from: d))", taken: taken)
    }

    /// Something from this service is on the screens, so it can't be changed under the operator.
    static func isOn(_ pl: Playlist) -> Bool { Live.shared.onNow?.place?.playlist == pl.id || Live.shared.kept?.place?.playlist == pl.id && Live.shared.onNow != nil }

    /// Keeps last time's as a copy and moves the service on, as one change that one Undo takes back. Returns the copy's
    /// id, or nil when the service is on the screens or gone.
    @discardableResult static func start(_ id: UUID, on date: Date, keep: Set<Part>) -> UUID? {
        let store = Store.shared
        guard let pl = store.playlist(id), !isOn(pl) else { return nil }
        var old = pl
        old.id = UUID(); old.directorSetlistID = nil
        old.date = pl.date ?? Calendar.current.startOfDay(for: Date())
        old.name = keptName(pl, taken: Set(store.show.playlists.filter { $0.id != id }.map { $0.name.lowercased() }))
        old.items = old.items.map { var i = $0; i.id = UUID(); return i }
        var opened: UUID?
        // Before its items go: what was on is known by its place in the service, and there would be none left.
        Live.shared.forget(service: id)
        let names = Set((store.show.playlists.filter { $0.id != id } + [old]).map { $0.name.lowercased() })
        store.editShow { s in
            guard let i = s.playlists.firstIndex(where: { $0.id == id }) else { return }
            if let d = pl.date, pl.name == longDate(d) { s.playlists[i].name = LibraryBundle.unique(longDate(date), taken: names) }
            s.playlists[i].date = Calendar.current.startOfDay(for: date)
            s.playlists[i].items.removeAll { !keep.contains(part(of: $0)) }
            // First in the list, so the services in use keep the numbers other apps call them by.
            s.playlists.insert(old, at: 0)
            if let f = s.playlistFolders.firstIndex(where: { $0.name == folder }) { s.playlistFolders[f].items.insert(old.id, at: 0) }
            else { let f = ItemCollection(name: folder, items: [old.id]); s.playlistFolders.append(f); opened = f.id }
        }
        // A folder made here starts closed.
        if let opened {
            let key = "playlistFoldersClosed", was = UserDefaults.standard.string(forKey: key) ?? ""
            UserDefaults.standard.set((was.split(separator: ",").map(String.init) + [opened.uuidString]).joined(separator: ","), forKey: key)
        }
        Live.shared.forget(service: id)
        Live.shared.log("\(old.name) kept; \(pl.name) starts again for \(dayText(date))")
        return old.id
    }
}

struct NextWeekSheet: View {
    var playlist: UUID
    var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var keep = NextWeek.usual

    var body: some View {
        if let pl = store.playlist(playlist) {
            let on = NextWeek.isOn(pl), past = ReadyCheck.pastIDs(store.show).contains(pl.id)
            let early = pl.date.map { date < (Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: $0)) ?? $0) } ?? false
            VStack(alignment: .leading, spacing: 18) {
                Text("Start next \(pl.name)").font(Signal.display(26)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 14) {
                    Text("Date").font(Signal.sans(14, .semibold))
                    DatePicker("Date", selection: $date, displayedComponents: .date).labelsHidden().datePickerStyle(.stepperField)
                    Text(NextWeek.dayText(date)).font(Signal.sans(14)).foregroundStyle(Signal.inkMuted)
                }
                Text("Keep from \(pl.date.map(NextWeek.dayText) ?? "this one")").font(Signal.sans(14, .semibold))
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(NextWeek.parts(of: pl), id: \.part) { part, detail in
                        Toggle(isOn: Binding(get: { keep.contains(part) }, set: { if $0 { keep.insert(part) } else { keep.remove(part) } })) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(part.title).font(Signal.sans(14, .semibold))
                                Text(detail).font(Signal.sans(12)).foregroundStyle(Signal.inkMuted).fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.leading, 6)
                        }
                        .toggleStyle(.checkbox)
                    }
                }
                Text(past ? "\(pl.name) is a past service. Open the one in use, and start the next from that."
                        : on ? "Something from \(pl.name) is on the screens. Clear it, then start the next one."
                        : early ? "Choose a date after \(pl.date.map(NextWeek.dayText) ?? "this one")."
                        : "Everything as it is now is kept as \u{201C}\(NextWeek.keptName(pl, taken: Set(store.show.playlists.filter { $0.id != pl.id }.map { $0.name.lowercased() })))\u{201D}, in \(NextWeek.folder). Slides in both are the same slides: to change them for next week only, duplicate them first. Nothing leaves the library, and one Undo puts it all back.")
                    .font(Signal.sans(12.5)).foregroundStyle(past || on || early ? Signal.warning : Signal.inkMuted).fixedSize(horizontal: false, vertical: true)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(past || on || early ? Signal.warningSoft : Signal.surfaceHeader))
                HStack(spacing: 10) {
                    Spacer()
                    PillButton(title: "Cancel", height: 32) { dismiss() }.keyboardShortcut(.cancelAction)
                    PrimaryButton(title: "Start it", height: 32) {
                        guard UIState.shared.allows(.editPlaylist), DraftExit.allow() else { return }
                        let ui = UIState.shared
                        if NextWeek.start(playlist, on: date, keep: keep) != nil {
                            ui.playlistID = playlist; ui.itemIndex = nil; ui.itemPanel = nil; ui.presentationID = nil
                            dismiss()
                        }
                    }
                    .keyboardShortcut(.defaultAction).disabled(past || on || early)
                }
            }
            .padding(24).frame(width: 480)
            .background(Signal.surface).foregroundStyle(Signal.ink)
            .onAppear { date = NextWeek.date(after: pl) }
        }
    }
}
