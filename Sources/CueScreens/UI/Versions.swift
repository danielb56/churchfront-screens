import Foundation

/// Versions of a presentation. Duplicating an item in a service puts the same presentation in again: nothing
/// new appears in the library, and a fix to the song shows in both. The duplicate becomes a presentation of
/// its own, under a numbered name, the first time it is changed through that item. So the library only ever
/// lists things that differ.
///
/// What counts as a change is what people see and sing: the name, the slides, the theme, the build and the
/// rest. The arrangement a service item plays, the key the band plays in and the timing a playback app
/// records are not: they are kept per item or follow the song.
@MainActor
enum Versions {
    private static let blank = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!

    /// A presentation with everything set aside that doesn't make it a different one. With `strict`, only its
    /// id, name, date and chosen arrangement are set aside: what must match before a copy can be thrown away.
    static func content(_ p: Presentation, strict: Bool = false) -> Presentation {
        var c = p
        c.id = blank
        c.modified = .distantPast
        c.arrangementID = nil
        if strict {
            c.name = ""
            return c
        }
        c.arrangements = []
        c.playKey = nil
        c.timeline = []
        c.timelineFromMap = false
        c.timingSource = nil
        c.loudness = nil
        c.reviewNote = nil
        c.otherTimings = [:]
        return c
    }

    static func same(_ a: Presentation, _ b: Presentation, strict: Bool = false) -> Bool {
        content(a, strict: strict) == content(b, strict: strict)
    }

    /// The next free numbered name: "Amazing Grace 2", then 3. A name that is already a numbered version of
    /// another in the library counts on from the plain name.
    static func numbered(_ name: String, among names: [String]) -> String {
        let taken = Set(names.map { $0.lowercased() })
        var base = name
        if let r = name.range(of: #" \d+$"#, options: .regularExpression), taken.contains(name[..<r.lowerBound].lowercased()) {
            base = String(name[..<r.lowerBound])
        }
        var n = 2
        while taken.contains("\(base) \(n)".lowercased()) { n += 1 }
        return "\(base) \(n)"
    }

    // MARK: A duplicate becomes its own version

    /// The presentation that was just split from another, while the window that made the change may still
    /// hold the original's id. Main thread only, like the rest of the library.
    nonisolated(unsafe) private static var split: (from: UUID, to: UUID, at: Date)?

    /// Asked by `Store.update` before it saves. Nil saves `p` as usual. When the change is being made through
    /// a service item that is a duplicate of another in the same service, it returns the presentation to
    /// save instead: a new one holding the change, which the item now points at, leaving the original as it
    /// was.
    nonisolated static func ownVersion(of p: Presentation, in store: Store) -> Presentation? {
        guard Thread.isMainThread else { return nil }
        var own: Presentation?
        MainActor.assumeIsolated { own = fork(p, store) }
        return own
    }

    private static func fork(_ p: Presentation, _ store: Store) -> Presentation? {
        // Only the operator's own changes: not the connector's, not undo putting something back.
        guard !Store.connectorActing, !store.undoManager.isUndoing, !store.undoManager.isRedoing,
              let old = store.presentation(p.id), !same(old, p) else { return nil }
        let ui = UIState.shared
        guard let (pl, item) = duplicate(showing: p.id, store) else { return nil }
        var own = p
        own.id = UUID()
        if own.name == old.name { own.name = numbered(old.name, among: store.presentations.map(\.name)) }
        store.editShow { s in
            guard let a = s.playlists.firstIndex(where: { $0.id == pl.id }),
                  let b = s.playlists[a].items.firstIndex(where: { $0.id == item.id }) else { return }
            s.playlists[a].items[b].kind = .presentation(own.id)
            s.playlists[a].items[b].forksOnEdit = nil
        }
        split = (p.id, own.id, Date())
        // A slide of it with unsaved changes goes with the new version.
        if store.heldSlides?.presentation == p.id { store.heldSlides?.presentation = own.id }
        ui.presentationID = own.id
        return own
    }

    /// The service item the window is on, when it is a duplicate of another item in its service that shows
    /// this presentation: the one a change would split off.
    private static func duplicate(showing presentation: UUID, _ store: Store) -> (Playlist, PlaylistItem)? {
        let ui = UIState.shared
        guard ui.sidebar == .playlists, ui.presentationID == presentation, let i = ui.itemIndex,
              let pl = store.playlist(ui.playlistID) ?? store.currentPlaylist, pl.items.indices.contains(i) else { return nil }
        let item = pl.items[i]
        guard item.forksOnEdit == true, uses(item, presentation),
              pl.items.contains(where: { $0.id != item.id && uses($0, presentation) }) else { return nil }
        return (pl, item)
    }

    /// The name a change made now would be saved under as a version of its own, for telling the operator
    /// before they save. Nil when a change would go to the presentation itself.
    static func nameIfChanged(_ presentation: UUID, in store: Store = .shared) -> String? {
        guard let p = store.presentation(presentation), duplicate(showing: presentation, store) != nil else { return nil }
        return numbered(p.name, among: store.presentations.map(\.name))
    }

    /// What the words box says under itself, only for a duplicate: the name a saved change goes under.
    static func saveHint(_ presentation: UUID, in store: Store = .shared) -> String? {
        nameIfChanged(presentation, in: store).map { "Saves as \($0)" }
    }

    /// A service duplicate still shares its slides until its first change.
    static func versionHint(_ presentation: UUID) -> String? {
        nameIfChanged(presentation).map { "Saving creates a separate version called “\($0)”. The original stays unchanged." }
    }

    private static func uses(_ item: PlaylistItem, _ presentation: UUID) -> Bool {
        if case .presentation(let id) = item.kind { return id == presentation }
        return false
    }

    /// The id an editor's binding should read. Right after a split, an editor still open on the original
    /// reads the new version, so the rest of what it writes in that moment lands there and not on the
    /// original.
    nonisolated static func current(_ id: UUID) -> UUID {
        guard let s = split, s.from == id, Thread.isMainThread else { return id }
        var showing: UUID?
        MainActor.assumeIsolated { showing = UIState.shared.presentationID }
        guard showing == s.to, Date().timeIntervalSince(s.at) < 1.5 else {
            split = nil
            return id
        }
        return s.to
    }

    // MARK: Copies from before

    /// Copies made when Duplicate made one every time: a presentation named "… copy" that matches the one it
    /// was copied from in everything but its name goes to the Trash, and the service items that used it use
    /// the original as duplicates. A copy that was changed is left alone. Returns how many went.
    @discardableResult
    static func tidyCopies() -> Int {
        let store = Store.shared, live = Live.shared
        guard !Store.readOnly else { return 0 }
        var gone = 0
        store.withoutUndo {
            for copy in store.presentations where copy.name.hasSuffix(" copy") {
                guard live.slide?.presentationID != copy.id, live.announcement?.presentationID != copy.id else { continue }
                // "Song copy copy" may be a copy of "Song copy" or of "Song".
                var name = copy.name
                var original: Presentation?
                while original == nil, name.hasSuffix(" copy") {
                    name.removeLast(5)
                    original = store.presentations.first { $0.id != copy.id && $0.name == name && same($0, copy, strict: true) }
                }
                guard let original else { continue }
                store.editShow { s in
                    for a in s.playlists.indices {
                        for b in s.playlists[a].items.indices where uses(s.playlists[a].items[b], copy.id) {
                            s.playlists[a].items[b].kind = .presentation(original.id)
                            s.playlists[a].items[b].forksOnEdit = true
                        }
                    }
                }
                if UIState.shared.presentationID == copy.id { UIState.shared.presentationID = original.id }
                store.delete(copy.id)
                gone += 1
            }
        }
        if gone > 0 { live.log("Tidied \(gone) unchanged cop\(gone == 1 ? "y" : "ies") out of the library (in the Trash)") }
        return gone
    }
}
