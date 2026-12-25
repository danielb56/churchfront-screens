import SwiftUI
import UniformTypeIdentifiers

extension Macro {
    /// Takes everything off the screens, itself or through a macro it runs.
    var blanksScreens: Bool { blanks(from: []) }

    private func blanks(from seen: Set<UUID>) -> Bool {
        guard !seen.contains(id) else { return false }     // macros that run each other
        return actions.contains { a in
            if case .macro(let next) = a {
                return Store.shared.show.macros.first { $0.id == next }?.blanks(from: seen.union([id])) ?? false
            }
            return a == .clearAll || a == .clearToLogo
        }
    }

    /// What it does, short enough for its button: every step in a few words, in order.
    @MainActor var inWords: String {
        let steps = actions.map(\.brief)
        guard let first = steps.first else { return "Does nothing yet" }
        return steps.dropFirst().reduce(first.prefix(1).uppercased() + first.dropFirst()) { $0 + ", " + $1 }
    }
}

extension Action {
    /// `sentence` in fewer words, for a button that lists several.
    @MainActor var brief: String {
        let s = Store.shared.show
        switch self {
        case .setLook(let id): return "\(s.looks.first { $0.id == id }?.name ?? "chosen") look"
        case .clear(.slide): return "words off"
        case .clear(let l): return "\(l.title.lowercased()) off"
        case .clearAll: return "everything off"
        case .clearToLogo: return "logo up"
        case .startTimer(let id): return "start \(s.timers.first { $0.id == id }?.name ?? "timer")"
        case .stopTimer(let id): return "stop \(s.timers.first { $0.id == id }?.name ?? "timer")"
        default: return sentence.prefix(1).lowercased() + sentence.dropFirst()
        }
    }
}

extension MediaRef {
    /// Its name as people say it: a file's without the ".mp4".
    var shortName: String { path.hasPrefix("/") ? (name as NSString).deletingPathExtension : name }
}

/// Makes a macro in one go: a name, and one thing for it to do. The commonest is whatever is on the screens now, so
/// that comes first and is picked already.
struct NewMacroSheet: View {
    /// Opens the full editor on the new macro, for one with several steps.
    var change: (UUID) -> Void
    var store = Store.shared
    var live = Live.shared
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var pick: Choice?
    @FocusState private var typing: Bool

    struct Choice: Hashable { var title: String; var actions: [Action] }

    /// What is on now, as something to put up again: the live slide's song or reading from that slide, or the
    /// picture, video or sound. It goes by the item itself and not its place in the service, which moves.
    @MainActor static func onNow() -> Choice? {
        let live = Live.shared
        if let cue = live.slide ?? live.announcement, let p = live.presentation(for: cue) {
            return Choice(title: p.name, actions: [.triggerSlide(presentation: p.id, index: cue.index)])
        }
        if let m = live.media ?? live.audio { return Choice(title: m.shortName, actions: [.playMedia(m)]) }
        return nil
    }

    /// Everything in the open service, in its order, each once.
    @MainActor static func inService(_ pl: Playlist?) -> [Choice] {
        var seen = Set<Choice>()
        return (pl?.items ?? []).compactMap { item -> Choice? in
            switch item.kind {
            case .presentation(let id):
                guard let p = Store.shared.presentation(id) else { return nil }
                return Choice(title: p.name, actions: [.triggerSlide(presentation: id, index: 0)])
            case .media(let m): return Choice(title: item.label ?? m.shortName, actions: [.playMedia(m)])
            default: return nil
            }
        }.filter { seen.insert($0).inserted }
    }

    private var finalName: String {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? pick?.title ?? "" : typed
    }

    var body: some View {
        let now = Self.onNow(), service = Self.inService(store.playlist(UIState.shared.playlistID) ?? store.currentPlaylist)
        VStack(alignment: .leading, spacing: 16) {
            Text("New macro").font(Signal.subheading)
            VStack(alignment: .leading, spacing: 6) {
                Text("What should it put up?").font(Signal.sans(13, .semibold))
                if let now { row(now, "On now: \(now.title)", "dot.radiowaves.left.and.right") }
                Menu {
                    ForEach(service, id: \.self) { c in Button(c.title) { pick = c } }
                } label: {
                    label(service.contains { $0 == pick } && pick != now ? pick?.title ?? "" : "Something in this service", "list.bullet",
                          on: pick != nil && pick != now && service.contains { $0 == pick })
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).disabled(service.isEmpty)
                Button(action: choose) {
                    let own = pick.map { $0 != now && !service.contains($0) && $0.actions != [.clearAll] } ?? false
                    label(own ? pick?.title ?? "" : "A picture, video or sound on this Mac", "photo", on: own)
                }
                .buttonStyle(.plain)
                row(Choice(title: "Clear the screens", actions: [.clearAll]), "Nothing: clear the screens", "xmark.circle")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Name on the button").font(Signal.sans(13, .semibold))
                TextField(pick?.title ?? "Name", text: $name).textFieldStyle(.plain).font(Signal.sans(14)).focused($typing)
                    .padding(.horizontal, 12).frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(Signal.surfaceRaised.opacity(0.6)))
                    .overlay(RoundedRectangle(cornerRadius: Signal.rMD).stroke(typing ? Signal.accent : Signal.line))
            }
            HStack(spacing: 10) {
                Button("Add more steps…") { if let id = make() { dismiss(); DispatchQueue.main.async { change(id) } } }
                    .disabled(finalName.isEmpty)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Make it") { if make() != nil { dismiss() } }
                    .buttonStyle(.borderedProminent).tint(Signal.action)
                    .keyboardShortcut(.defaultAction).disabled(pick == nil || finalName.isEmpty)
            }
            .controlSize(.large)
        }
        .padding(20).frame(width: 440)
        .onAppear { pick = now }
    }

    private func make() -> UUID? {
        finalName.isEmpty ? nil : OperatorPanel.make(finalName, pick?.actions ?? [])
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .movie, .audio]
        panel.message = "Choose a picture, video or sound"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let m = MediaRef.from(url: url) else { NSSound.beep(); return }
        pick = Choice(title: m.shortName, actions: [.playMedia(m)])
    }

    private func row(_ c: Choice, _ title: String, _ icon: String) -> some View {
        Button { pick = c } label: { label(title, icon, on: pick == c) }.buttonStyle(.plain)
    }

    private func label(_ title: String, _ icon: String, on: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 13)).frame(width: 20)
            Text(title).font(Signal.sans(13)).lineLimit(1)
            Spacer(minLength: 0)
            if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)) }
        }
        .foregroundStyle(on ? Signal.accent : Signal.ink)
        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 40)
        .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(on ? Signal.accentSoft : Signal.surfaceRaised.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: Signal.rMD).stroke(on ? Signal.accent : Signal.line))
        .contentShape(Rectangle())
    }
}
