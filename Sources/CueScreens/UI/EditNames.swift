import SwiftUI

// What things are called in Edit: an item of a service, the kind of thing it is, and what Undo would take back.

extension Store {
    /// The name a service item goes by, wherever a list draws it. The name given to it for this service comes
    /// first. Without one, a picture or video goes by its file's name, less the ending, and the rest by their own.
    func itemName(_ item: PlaylistItem) -> String {
        if let own = item.label?.trimmingCharacters(in: .whitespaces), !own.isEmpty { return own }
        switch item.kind {
        case .header(let name), .placeholder(let name): return name
        case .presentation(let id): return presentation(id)?.name ?? "Missing presentation"
        case .media(let m): return m.shortName
        }
    }
}

extension Live {
    /// A service's picture, video or sound by the name the service gives it, or its file's name without the ending.
    func name(_ m: MediaRef, at place: Place?) -> String {
        guard let place, let item = store.playlist(place.playlist)?.items[safe: place.index], item.label != nil else { return m.shortName }
        return store.itemName(item)
    }
}

/// The words after "Undo:", such as "removed a song": what the operator did last, in the past tense. Empty when
/// there is no good name for it, and then the button says only Undo. Worked out from the library before and after
/// the change, so every way of making a change is named the same.
enum UndoWords {
    /// A presentation as a thing: "a song", "a reading".
    static func thing(_ kind: PresentationKind) -> String {
        switch kind {
        case .song: "a song"
        case .message: "notes"
        case .announcement: "an announcement"
        case .scripture: "a reading"
        case .other: "slides"
        }
    }

    static func thing(_ kind: MediaKind) -> String {
        switch kind {
        case .image: "a picture"
        case .audio: "a sound"
        case .video: "a video"
        default: "an input"
        }
    }

    static func thing(_ item: PlaylistItem, _ presentations: [Presentation]) -> String {
        switch item.kind {
        case .header: "a heading"
        case .placeholder: "an empty slot"
        case .media(let m): thing(m.kind)
        case .presentation(let id): presentations.first { $0.id == id }.map { thing($0.kind) } ?? "an item"
        }
    }

    // MARK: A presentation

    static func change(from old: Presentation, to new: Presentation) -> String {
        if old.name != new.name { return "renamed \(thing(new.kind))" }
        if old.kind != new.kind { return "changed the type" }
        if old.themeID != new.themeID { return "changed the theme" }
        if old.groups != new.groups { return slides(old, new) }
        if old.arrangements != new.arrangements || old.arrangementID != new.arrangementID { return "changed the order" }
        return ""
    }

    private static func slides(_ old: Presentation, _ new: Presentation) -> String {
        let was = old.groups.flatMap(\.slides), now = new.groups.flatMap(\.slides)
        let wasIDs = was.map(\.id), nowIDs = now.map(\.id)
        let a = Set(wasIDs), b = Set(nowIDs)
        let added = b.subtracting(a).count, gone = a.subtracting(b).count
        if added > 0, gone == 0 { return added == 1 ? "added a slide" : "added \(added) slides" }
        if gone > 0, added == 0 { return gone == 1 ? "deleted a slide" : "deleted \(gone) slides" }
        if added > 0 { return "changed the slides" }
        if wasIDs != nowIDs || old.groups.map({ $0.slides.map(\.id) }) != new.groups.map({ $0.slides.map(\.id) }) { return "moved a slide" }
        let changed = zip(was, now).filter { $0 != $1 }
        guard let (x, y) = changed.first else { return "changed a slide’s heading" }
        if changed.allSatisfy({ $0.plainText != $1.plainText }) { return "changed the words" }
        if x.enabled != y.enabled { return y.enabled ? "showed a slide" : "hid a slide" }
        if x.media != y.media || x.background != y.background { return "changed a slide’s background" }
        if x.actions != y.actions { return "changed what a slide does" }
        if x.notes != y.notes { return "changed a slide’s notes" }
        return "changed how a slide looks"
    }

    // MARK: The services and the rest

    static func change(from old: ShowConfig, to new: ShowConfig, _ presentations: [Presentation]) -> String {
        if old.playlists != new.playlists { return services(old, new, presentations) }
        if old.playlistFolders != new.playlistFolders { return "changed the folders" }
        if old.media != new.media { return bin(old.media, new.media) }
        if old.themes != new.themes || old.typeThemes != new.typeThemes { return "changed a theme" }
        if old.looks != new.looks { return "changed a look" }
        if old.macros != new.macros { return "changed a macro" }
        if old.messages != new.messages { return "changed a message" }
        if old.timers != new.timers { return "changed a timer" }
        if old.screens != new.screens { return screens(old, new) }
        return ""
    }

    private static let turnedOff = "turned off ", deletedScreen = "deleted the screen "

    private static func screens(_ old: ShowConfig, _ new: ShowConfig) -> String {
        let lost = Store.lost(from: old, to: new)
        guard lost.count == 1, let s = old.screens.first(where: { lost.contains($0.id) }) else { return "changed the screens" }
        // Another screen took its display: that is a move, not a turning off.
        if new.screens.contains(where: { n in n.id != s.id && old.screens.first { $0.id == n.id }?.output != n.output }) { return "changed the screens" }
        return (new.screens.contains { $0.id == s.id } ? turnedOff : deletedScreen) + s.name
    }

    /// The step took a screen away, turned off or deleted, and it hasn't been put back on since.
    static func isScreenGone(_ words: String, in show: ShowConfig) -> Bool {
        guard let start = [turnedOff, deletedScreen].first(where: { words.hasPrefix($0) }) else { return false }
        let name = String(words.dropFirst(start.count))
        return !show.screens.contains { $0.name == name && $0.enabled && $0.output != .none }
    }

    private static func bin(_ old: [MediaRef], _ new: [MediaRef]) -> String {
        let a = Set(old.map(\.path)), b = Set(new.map(\.path))
        let added = new.filter { !a.contains($0.path) }, gone = old.filter { !b.contains($0.path) }
        if added.count == 1, gone.isEmpty { return "added \(thing(added[0].kind))" }
        if gone.count == 1, added.isEmpty { return "removed \(thing(gone[0].kind))" }
        return "changed the pictures and videos"
    }

    private static func services(_ old: ShowConfig, _ new: ShowConfig, _ presentations: [Presentation]) -> String {
        let a = Set(old.playlists.map(\.id)), b = Set(new.playlists.map(\.id))
        if b.subtracting(a).count > 0 { return "added a service" }
        if a.subtracting(b).count > 0 { return "removed a service" }
        guard let now = new.playlists.first(where: { pl in old.playlists.first { $0.id == pl.id } != pl }),
              let was = old.playlists.first(where: { $0.id == now.id }) else { return "moved a service" }
        if was.items != now.items { return items(was.items, now.items, presentations) }
        if was.name != now.name { return "renamed the service" }
        return was.date != now.date ? "changed the service’s date" : "changed the service"
    }

    private static func items(_ was: [PlaylistItem], _ now: [PlaylistItem], _ presentations: [Presentation]) -> String {
        let a = Set(was.map(\.id)), b = Set(now.map(\.id))
        let added = now.filter { !a.contains($0.id) }, gone = was.filter { !b.contains($0.id) }
        if !added.isEmpty, !gone.isEmpty { return "changed the service" }
        if !added.isEmpty { return added.count == 1 ? "added \(thing(added[0], presentations))" : "added \(added.count) items" }
        if !gone.isEmpty { return gone.count == 1 ? "removed \(thing(gone[0], presentations))" : "removed \(gone.count) items" }
        let order = now.map(\.id)
        if was.map(\.id) != order { return moved(was, order, presentations) }
        let pairs = zip(was, now).filter { $0 != $1 }
        guard pairs.count == 1, let (x, y) = pairs.first else { return "changed the service" }
        return item(x, y, presentations)
    }

    /// One thing dragged somewhere else is that thing; more than one is a section, or just items.
    private static func moved(_ was: [PlaylistItem], _ order: [UUID], _ presentations: [Presentation]) -> String {
        guard let i = was.indices.first(where: { was[$0].id != order[$0] }) else { return "moved an item" }
        let ids = was.map(\.id)
        for id in [ids[i], order[i]] where ids.filter({ $0 != id }) == order.filter({ $0 != id }) {
            if let item = was.first(where: { $0.id == id }) { return "moved \(thing(item, presentations))" }
        }
        return "moved a section"
    }

    private static func item(_ x: PlaylistItem, _ y: PlaylistItem, _ presentations: [Presentation]) -> String {
        let what = thing(y, presentations)
        switch (x.kind, y.kind) {
        case (.placeholder, .placeholder), (.header, .header):
            return x.kind != y.kind ? "renamed \(what)" : "changed a heading’s colour"
        case (.placeholder, _): return "filled an empty slot"
        case (.media(let m), .media(let n)):
            if m.path != n.path { return "swapped \(thing(m.kind))" }
            if x.label != y.label { return "renamed \(what)" }
            if m.muted != n.muted { return n.muted ? "turned a video’s sound off" : "turned a video’s sound on" }
            if m.endBehavior != n.endBehavior { return "changed how a video ends" }
            if (m.adjust?.volume ?? 1) != (n.adjust?.volume ?? 1) { return "changed a video’s volume" }
            return "changed how \(what) looks"
        default:
            if x.kind != y.kind { return "swapped \(thing(x, presentations))" }
            if x.label != y.label { return "renamed \(what)" }
            return x.arrangementID != y.arrangementID ? "changed the order" : "changed \(what)"
        }
    }
}
