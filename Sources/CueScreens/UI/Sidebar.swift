import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct Sidebar: View {
    @Bindable var ui = UIState.shared
    @FocusState private var searchFocused: Bool
    var store = Store.shared
    var live = Live.shared

    var body: some View {
        VStack(spacing: 0) {
            if ui.simpleEditing {
                // Edit opens on the service. The whole library, to tidy it, is a press away, with a way back.
                if ui.sidebar != .playlists { backToService }
            } else {
                Segments(items: UIState.SidebarMode.visible.map { ($0, $0.rawValue) }, selection: $ui.sidebar,
                         spacing: UIState.SidebarMode.visible.count > 2 ? 10 : 20, size: UIState.SidebarMode.visible.count > 2 ? 10 : 11)
                    .padding(.horizontal, UIState.SidebarMode.visible.count > 2 ? 12 : 16).padding(.top, 4)
                    .background(Signal.surfaceHeader)
            }
            GateChips(gates: [.serviceTab, .libraryTab])

            // The CueStack panel shares the column, below a switch.
            if ui.simpleEditing { content } else if ui.cuesShown {
                VSplitView {
                    content.frame(minHeight: 150)
                    CueStackPanel().frame(minHeight: 240, idealHeight: 460)
                }
            } else {
                content
                if ui.showExtras, WhatWeUse.on(.services) { CueStackBar() }
            }
        }
        .background(Brand.panel)
        .onChange(of: ui.serviceRequest) { _, request in
            guard let request else { return }
            ui.serviceRequest = nil
            lastAdded = nil
            filling = ui.simpleEditing ? EditAdd.spot()?.slot : nil
            switch request {
            case .pick(let kind): addRequest = kind
            case .scripture: addScripture()
            case .files: addNew { ui.showImport = true }
            case .new(let kind): addNew { NewItems.presentation(kind) }
            }
        }
        .alert("Rename playlist", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") {
                let v = renameText.trimmingCharacters(in: .whitespaces)
                if let id = renaming?.id, !v.isEmpty {
                    store.editShow { s in if let i = s.playlists.firstIndex(where: { $0.id == id }) { s.playlists[i].name = v } }
                }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .confirmationDialog("Delete \(deleting?.name ?? "this playlist")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete playlist", role: .destructive) {
                if let id = deleting?.id, ui.playlistID != id || DraftExit.allow() {
                    store.editShow { $0.playlists.removeAll { $0.id == id } }
                    if ui.playlistID == id { ui.playlistID = nil; ui.itemIndex = nil; ui.presentationID = nil }
                }
                deleting = nil
            }
        } message: { Text("Its songs and slides stay in the Library.") }
        .confirmationDialog("Delete \(bulkDelete.map(describe) ?? "")?",
                            isPresented: Binding(get: { bulkDelete != nil }, set: { if !$0 { bulkDelete = nil } })) {
            Button("Delete", role: .destructive) {
                if let items = bulkDelete { deleteAll(items) }
                bulkDelete = nil
            }
        } message: {
            let (pls, ps) = bulkDelete.map(ids) ?? ([], [])
            Text([pls.isEmpty ? nil : "Songs and slides in the playlists stay in the Library.",
                  ps.isEmpty ? nil : "Presentations move to the Trash and come out of any playlist they are in."]
                .compactMap { $0 }.joined(separator: " "))
        }
        .alert("Churchfront Screens", isPresented: Binding(get: { report != nil }, set: { if !$0 { report = nil } })) {
            Button("OK") { report = nil }
        } message: { Text(report ?? "") }
        .confirmationDialog("Delete \(deletingPresentation?.name ?? "this presentation")?",
                            isPresented: Binding(get: { deletingPresentation != nil }, set: { if !$0 { deletingPresentation = nil } })) {
            Button("Delete", role: .destructive) {
                if let id = deletingPresentation?.id, ui.presentationID != id || DraftExit.allow() {
                    if ui.presentationID == id { ui.presentationID = nil }
                    store.delete(id)
                }
                deletingPresentation = nil
            }
        } message: {
            let inside = deletingPresentation.map { p in
                store.show.playlists.filter { pl in pl.items.contains { if case .presentation(p.id) = $0.kind { return true }; return false } }.map(\.name)
            } ?? []
            Text(inside.isEmpty ? "It moves to the Trash."
                 : "It moves to the Trash and comes out of \(inside.count == 1 ? "the service" : "these services"): \(inside.joined(separator: ", ")).")
        }
    }

    private var backToService: some View {
        HStack {
            EditButton("Back to the service", icon: "chevron.left", height: 30, quiet: true) { ui.sidebar = .playlists }
            Spacer()
            Text("Library").font(Signal.sans(13, .bold)).foregroundStyle(Signal.inkMuted)
        }
        .padding(.horizontal, 10).frame(height: 44)
        .background(Signal.surfaceHeader)
    }

    @ViewBuilder private var content: some View {
        switch ui.sidebar {
        case .library: library
        case .playlists: playlists
        case .looks: LooksSidebar()
        case .canvases: CanvasSidebar()
        }
    }

    // MARK: Library

    private var filtered: [Presentation] {
        let q = ui.search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return store.presentations }
        return LibrarySearch.hits(store.presentations, q).map(\.presentation)
    }

    private var filteredPlaylists: [Playlist] {
        let q = ui.search.trimmingCharacters(in: .whitespaces)
        let all = store.numberedPlaylists                       // newest first, numbered
        return q.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    /// A Library section folds away; which are folded is kept between launches.
    private func expanded(_ key: String) -> Binding<Bool> {
        Binding(get: { !ui.collapsed.contains(key) || !ui.search.isEmpty },
                set: { open in if open { ui.collapsed.remove(key) } else { ui.collapsed.insert(key) } })
    }

    private typealias Pick = LibraryPick

    private var library: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Brand.dim)
                TextField("Search playlists, songs and text", text: $ui.search).textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onChange(of: ui.focusSearch) { searchFocused = true }
                    .onAppear { if ui.focusSearch > 0 { DispatchQueue.main.async { searchFocused = true } } }
                    .onExitCommand { ui.search = ""; searchFocused = false }
            }
            .font(Signal.body)
            .padding(.horizontal, 12).frame(height: Signal.controlMD)
            .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.surfaceRaised))
            .overlay(RoundedRectangle(cornerRadius: Signal.rSM).stroke(Signal.lineStrong))
            .padding(16)

            // Several can be picked with Command or Shift, to export, delete
            // or change them together. A click on a presentation opens it; a click on a
            // playlist only selects it, and a double-click or Return runs it.
            List(selection: Binding<Set<Pick>>(
                get: { picks },
                set: { new in
                    if new.count == 1, case .presentation(let id) = new.first,
                       NSEvent.modifierFlags.intersection([.command, .shift]).isEmpty {
                        guard select(id, playlist: nil, item: nil) else { return }
                    }
                    picks = new
                })) {
                // Every playlist built, so any of them can be looked at or run.
                let playlists = filteredPlaylists
                if !playlists.isEmpty || ui.search.isEmpty {
                    Section(isExpanded: expanded("playlists")) {
                        ForEach(playlists) { pl in
                            playlistLibraryRow(pl).tag(Pick.playlist(pl.id))
                        }
                    } header: {
                        sectionHeader("Playlists", count: ui.search.isEmpty ? store.show.playlists.count : playlists.count, kind: nil)
                    }
                }
                ForEach(PresentationKind.allCases, id: \.self) { kind in
                    let items = filtered.filter { $0.kind == kind }
                    if !items.isEmpty || ui.search.isEmpty {
                        Section(isExpanded: expanded(kind.rawValue)) {
                            ForEach(items) { p in
                                row(p).tag(Pick.presentation(p.id))
                                    .draggable(p.id.uuidString)
                            }
                        } header: {
                            sectionHeader(kind.plural, count: ui.search.isEmpty ? store.presentations.filter { $0.kind == kind }.count : items.count, kind: kind)
                        }
                    }
                }
                // A search that finds nothing says so, instead of an empty pane.
                if !ui.search.trimmingCharacters(in: .whitespaces).isEmpty, playlists.isEmpty, filtered.isEmpty {
                    Text("No matches for \"\(ui.search.trimmingCharacters(in: .whitespaces))\"")
                        .font(Signal.sans(12)).foregroundStyle(Signal.inkMuted)
                        .padding(.vertical, 8)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .contextMenu(forSelectionType: Pick.self) { items in pickMenu(items) } primaryAction: { items in
                if items.count == 1, case .playlist(let id) = items.first { runPlaylist(id) }
                // A double-click on a song or presentation renames it in place.
                if items.count == 1, case .presentation(let id) = items.first, ui.allows(.editLibrary) { renamingPresentation = id }
            }
            .onDeleteCommand { if !picks.isEmpty, ui.allows(.editLibrary) { bulkDelete = picks } }
            .onChange(of: ui.presentationID, initial: true) { _, id in
                // Follows what is open elsewhere, unless several are picked here.
                if picks.count <= 1 { picks = id.map { [.presentation($0)] } ?? [] }
            }
            .onChange(of: store.presentations.count) { prunePicks() }
            .onChange(of: store.show.playlists.count) { prunePicks() }
            .dropDestination(for: URL.self) { urls, _ in
                guard ui.allows(.editLibrary) else { return false }
                Task { @MainActor in
                    let r = await Importer.run(urls)
                    // Open what came in, and say so when something did not.
                    if let first = r.addedIDs.first { select(first, playlist: nil, item: nil) }
                    if !r.failed.isEmpty || !r.notes.isEmpty || (r.added.isEmpty && r.playlists.isEmpty) {
                        report = Importer.summary(r) + ((r.failed + r.notes).isEmpty ? "" : "\n\n" + (r.failed + r.notes).joined(separator: "\n"))
                    } else if !r.playlists.isEmpty {
                        report = Importer.summary(r)
                    }
                }
                return true
            }
            .showGate(.editLibrary, disables: false)

            HStack {
                Menu {
                    ForEach(PresentationKind.allCases, id: \.self) { k in
                        Button { newPresentation(k) } label: { Label("New \(k.title)", systemImage: k.icon) }
                    }
                    Divider()
                    Button("New playlist") { newPlaylist() }
                } label: { Image(systemName: "plus") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("New")
                Button { if ui.allows(.editLibrary) { ui.showImport = true } } label: { Image(systemName: "square.and.arrow.down") }
                    .help("Import")
                Button { export(picks) } label: { Image(systemName: "square.and.arrow.up") }
                    .disabled(picks.isEmpty)
                    .help("Export")
                Spacer()
                Text("\(store.presentations.count)").font(Brand.font(11)).foregroundStyle(Brand.dim)
            }
            .buttonStyle(.borderless)
            .padding(10)
        }
    }

    /// A section's name, its count, and for a type its theme and a + to make one.
    private func sectionHeader(_ title: String, count: Int, kind: PresentationKind?) -> some View {
        HStack(spacing: 6) {
            Text(title)
            Text("\(count)").font(Signal.mono(10)).foregroundStyle(Signal.inkSubtle)
            Spacer()
            if let kind {
                Menu {
                    Picker("Theme for \(kind.plural.lowercased())", selection: Binding(
                        get: { store.show.typeThemes?[kind.rawValue] },
                        set: { v in if ui.allows(.editLibrary) { store.setTypeTheme(kind, v) } })) {
                        ForEach(store.show.themes) { Text($0.name).tag(Optional($0.id)) }
                    }
                    .pickerStyle(.inline)
                    Divider()
                    Button("Edit themes…") { DesignWindow.open(.themes(store.typeTheme(kind)?.id)) }
                } label: {
                    Text(store.typeTheme(kind)?.name ?? "No theme").font(Signal.sans(10)).foregroundStyle(Signal.inkSubtle).lineLimit(1)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .help("\(kind.plural) theme")
            }
            Button { kind.map(newPresentation) ?? newPlaylist() } label: { Image(systemName: "plus").font(.system(size: 10, weight: .semibold)) }
                .buttonStyle(.plain).foregroundStyle(Signal.inkMuted)
                .help(kind.map { "New \($0.title.lowercased())" } ?? "New playlist")
        }
    }

    private func row(_ p: Presentation) -> some View {
        HStack(spacing: 8) {
            Circle().fill(live.slide?.presentationID == p.id || live.announcement?.presentationID == p.id ? Brand.refresh : .clear).frame(width: 6, height: 6)
            // Double-click the name (or right-click, Rename) to rename it.
            RenamableName(id: p.id, name: p.name, font: Brand.font(13, .medium),
                          editing: Binding(get: { renamingPresentation == p.id },
                                           set: { renamingPresentation = $0 ? p.id : nil }))
                // The list's own double-click action doesn't reach a presentation (its first click opens it and the
                // list redraws), so the name takes the double-click itself, alongside the list's single click.
                .simultaneousGesture(TapGesture(count: 2).onEnded {
                    if renamingPresentation != p.id, ui.allows(.editLibrary) { renamingPresentation = p.id }
                })
            Spacer()
            if p.themeID != nil {
                Image(systemName: "paintbrush").font(.system(size: 9)).foregroundStyle(Signal.inkSubtle)
                    .help("Its own theme: \(store.theme(for: p).name)")
            }
        }
    }

    private func playlistLibraryRow(_ pl: Playlist) -> some View {
        let running = (ui.playlistID ?? store.currentPlaylist?.id) == pl.id
        let onAir = live.slide?.playlistID == pl.id || (running && live.mediaItemIndex(in: pl) != nil)
        return HStack(spacing: 8) {
            Circle().fill(onAir ? Signal.program : .clear).frame(width: 6, height: 6)
            Text("\(store.playlistNumber(pl.id) ?? 0)").font(Signal.mono(10)).foregroundStyle(Signal.inkSubtle)
                .frame(minWidth: 14, alignment: .trailing)
                .help("Playlist number \(store.playlistNumber(pl.id) ?? 0)")
            Image(systemName: "list.bullet.rectangle").font(.system(size: 11)).foregroundStyle(running ? Signal.accent : Signal.inkSubtle)
            Text(pl.name).font(Brand.font(13, running ? .semibold : .medium)).lineLimit(1)
                .foregroundStyle(running ? Signal.accent : Signal.ink)
            Spacer()
            if let d = pl.date { Text(d, format: .dateTime.month(.abbreviated).day()).font(Signal.mono(10)).foregroundStyle(Signal.inkSubtle) }
            Text("\(pl.items.filter { !$0.isHeader }.count)").font(Signal.mono(10)).foregroundStyle(Signal.inkSubtle)
        }
        .help(running ? "Running in Service" : "Double-click to run")
    }

    /// Makes a playlist the one Service and the timeline run, and shows it.
    private func runPlaylist(_ id: UUID) {
        guard ui.playlistID != id || ui.sidebar != .playlists else { return }
        guard ui.allows(.switchPlaylist), DraftExit.allow() else { return }
        ui.playlistID = id; ui.itemIndex = nil
        ui.sidebar = .playlists
    }

    @State private var picks: Set<Pick> = []
    @State private var bulkDelete: Set<Pick>?
    @State private var report: String?
    @State private var renaming: Playlist?
    @State private var renameText = ""
    @State private var renamingPresentation: UUID?
    @State private var deleting: Playlist?
    @State private var deletingPresentation: Presentation?

    @ViewBuilder private func playlistMenu(_ pl: Playlist) -> some View {
        Button("Run in Service") { runPlaylist(pl.id) }
        Button("Rename…") { if ui.allows(.editLibrary) { renameText = pl.name; renaming = pl } }
        Button("Start next week…") { ui.nextWeek = pl.id }
        Button("Duplicate") {
            guard ui.allows(.editLibrary) else { return }
            var c = pl; c.id = UUID(); c.name += " copy"; c.directorSetlistID = nil
            c.items = c.items.map { var i = $0; i.id = UUID(); return i }
            store.editShow { $0.playlists.append(c) }
        }
        Button("Export…") { export([.playlist(pl.id)]) }
        Divider()
        Button("Delete…", role: .destructive) { if ui.allows(.editLibrary) { deleting = pl } }
    }

    @ViewBuilder private func libraryMenu(_ p: Presentation) -> some View {
        Button("Rename") { if ui.allows(.editLibrary) { renamingPresentation = p.id } }
        Menu("Add to playlist") {
            ForEach(store.show.playlists) { pl in
                Button(pl.name) {
                    guard ui.allows(.editPlaylist) else { return }
                    store.editShow { s in
                        if let i = s.playlists.firstIndex(where: { $0.id == pl.id }) {
                            s.playlists[i].items.append(PlaylistItem(kind: .presentation(p.id)))
                        }
                    }
                }
            }
        }
        typeMenu(p)
        Button("Duplicate") {
            guard ui.allows(.editLibrary) else { return }
            var c = p; c.id = UUID(); c.name = Versions.numbered(p.name, among: store.presentations.map(\.name))
            store.update(c)
        }
        Button("Export…") { export([.presentation(p.id)]) }
        Divider()
        Button("Delete…", role: .destructive) {
            guard ui.allows(.editLibrary) else { return }
            deletingPresentation = p
        }
    }

    // MARK: Several at once

    private func ids(_ items: Set<Pick>) -> (playlists: [Playlist], presentations: [Presentation]) { LibraryPicks.resolve(items) }

    private func count(_ n: Int, _ one: String) -> String { n == 1 ? "1 \(one)" : "\(n) \(one)s" }

    private func describe(_ items: Set<Pick>) -> String {
        let (pls, ps) = ids(items)
        return [pls.isEmpty ? nil : count(pls.count, "playlist"), ps.isEmpty ? nil : count(ps.count, "presentation")]
            .compactMap { $0 }.joined(separator: " and ")
    }

    @ViewBuilder private func pickMenu(_ items: Set<Pick>) -> some View {
        if items.count == 1, let only = items.first {
            switch only {
            case .playlist(let id): if let pl = store.playlist(id) { playlistMenu(pl) }
            case .presentation(let id): if let p = store.presentation(id) { libraryMenu(p) }
            }
        } else if !items.isEmpty {
            let (pls, ps) = ids(items)
            if !ps.isEmpty {
                Menu("Add \(count(ps.count, "presentation")) to playlist") {
                    ForEach(store.show.playlists) { pl in
                        Button(pl.name) {
                            guard ui.allows(.editPlaylist) else { return }
                            store.editShow { s in
                                if let i = s.playlists.firstIndex(where: { $0.id == pl.id }) {
                                    s.playlists[i].items += ps.map { PlaylistItem(kind: .presentation($0.id)) }
                                }
                            }
                        }
                    }
                }
                Menu("Type") {
                    ForEach(PresentationKind.allCases, id: \.self) { k in
                        Button { ps.forEach { setType($0.id, k) } } label: {
                            if ps.allSatisfy({ $0.kind == k }) { Label(k.title, systemImage: "checkmark") } else { Text(k.title) }
                        }
                    }
                }
            }
            if !pls.isEmpty {
                Button("Duplicate \(count(pls.count, "playlist"))") { duplicate(pls) }
                if pls.count > 1 {
                    Button("Combine into one playlist") { combine(pls) }
                }
            }
            Button("Export \(describe(items))…") { export(items) }
            Divider()
            Button("Delete \(describe(items))…", role: .destructive) { if ui.allows(.editLibrary) { bulkDelete = items } }
        }
    }

    private func duplicate(_ pls: [Playlist]) {
        guard ui.allows(.editLibrary) else { return }
        LibraryPicks.duplicate(pls)
    }

    private func combine(_ pls: [Playlist]) {
        guard ui.allows(.editLibrary) else { return }
        picks = [.playlist(LibraryPicks.combine(pls))]
    }

    private func deleteAll(_ items: Set<Pick>) {
        guard ui.allows(.editLibrary) else { return }
        LibraryPicks.delete(items)
        picks = []
    }

    private func prunePicks() {
        let keep = picks.filter {
            switch $0 {
            case .playlist(let id): store.playlist(id) != nil
            case .presentation(let id): store.presentation(id) != nil
            }
        }
        if keep != picks { picks = keep }
    }

    /// Saves the picked playlists and presentations, with every song a playlist
    /// uses and all their media, as one .cuescreens file.
    private func export(_ items: Set<Pick>) {
        let (pls, ps) = ids(items)
        guard !pls.isEmpty || !ps.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: LibraryBundle.fileExtension) ?? .zip]
        panel.nameFieldStringValue = (pls.count + ps.count == 1 ? (pls.first?.name ?? ps.first?.name ?? "Churchfront Screens") : "Churchfront Screens export")
            + "." + LibraryBundle.fileExtension
        panel.message = "Open this file in Churchfront Screens on another Mac: drop it on the Library, or use Import."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let r = try LibraryBundle.export(playlists: pls, presentations: ps, to: url)
            var text = "Saved \(url.lastPathComponent): " + [r.playlists.isEmpty ? nil : count(r.playlists.count, "playlist"),
                                                             count(r.added.count, "presentation")].compactMap { $0 }.joined(separator: " and ") + "."
            if !r.missing.isEmpty {
                text += "\n\nThese files were missing and are not in it:\n" + r.missing.map { ($0 as NSString).lastPathComponent }.joined(separator: "\n")
            }
            if !r.notes.isEmpty {
                text += "\n\nCheck on the other Mac before the service:\n" + r.notes.joined(separator: "\n")
            }
            report = text
        } catch {
            report = "Could not export: \(error.localizedDescription)"
        }
    }

    /// Change type, from the Library or the Service list. An announcement
    /// plays on the Announcements layer; the rest on the Slide layer.
    @ViewBuilder func typeMenu(_ p: Presentation) -> some View {
        Menu("Type") {
            ForEach(PresentationKind.allCases, id: \.self) { k in
                Button { setType(p.id, k) } label: {
                    if p.kind == k { Label(k.title, systemImage: "checkmark") } else { Text(k.title) }
                }
            }
        }
    }

    private func setType(_ id: UUID, _ k: PresentationKind) {
        guard ui.allows(.editLibrary), var c = store.presentation(id), c.kind != k else { return }
        c.kind = k
        if k == .announcement, ui.clockBar { c.loops = true }
        store.update(c)
    }

    private func newPresentation(_ kind: PresentationKind) { NewItems.presentation(kind) }
    private func newPlaylist() { NewItems.playlist() }

    @discardableResult
    func select(_ id: UUID?, playlist: UUID?, item: Int?) -> Bool {
        guard DraftExit.allowSelection(id, playlist: playlist ?? ui.playlistID, item: item) else { return false }
        if id != ui.presentationID { ui.editing = false }
        ui.presentationID = id
        ui.playlistID = playlist ?? ui.playlistID
        ui.itemIndex = item
        return true
    }

    // MARK: Playlists

    @State private var openPlaylist: UUID?

    private var playlists: some View {
        VStack(spacing: 0) {
            // In Edit the service's name is in the top bar, and opens the list of services.
            if !ui.simpleEditing {
                ServiceHeader(current: currentPlaylist,
                              pick: { v in if ui.allows(.switchPlaylist), DraftExit.allow() { ui.playlistID = v; ui.itemIndex = nil } })
                    .showGate(.switchPlaylist, compact: true)
                    .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 14)   // room to breathe
            }
            if ui.playlistBinOpen, !ui.simpleEditing {
                PlaylistBin(current: currentPlaylist?.id,
                            pick: { v in if ui.allows(.switchPlaylist), DraftExit.allow() { ui.playlistID = v; ui.itemIndex = nil } },
                            addHeader: { editPlaylist { $0.items.append(PlaylistItem(kind: .header("Header"))) } },
                            addPlaceholder: { editPlaylist { $0.items.append(PlaylistItem(kind: .placeholder("Placeholder"))) } },
                            delete: { pl in if ui.allows(.editLibrary) { deleting = pl } })
                    .transition(.opacity)
            }
            if !ui.simpleEditing { Hairline() }

            if let pl = currentPlaylist {
                // Native selection, not a tap handler: in a reorderable list a
                // tap can be taken for the start of a drag and lost.
                ScrollViewReader { list in
                List(selection: Binding<UUID?>(
                    get: { Self.selectedItem(in: pl, ui) },
                    set: { id in
                        guard let i = pl.items.firstIndex(where: { $0.id == id }) else { return }
                        tapItem(pl, i, pl.items[i])
                    })) {
                    let rows = ForEach(ServiceSections.rows(pl.items, folded: ui.foldedHeaders).map { (offset: $0, element: pl.items[$0]) }, id: \.element.id) { i, item in
                        // No numbers; sections as a coloured dot and caps, items with a type icon.
                        playlistRow(pl, i, item)
                        .padding(.top, item.isHeader && !ui.simpleEditing ? 8 : 0)
                        .listRowBackground(rowGround(pl, i, item))
                            .tag(item.id)
                            .contextMenu {
                                if case .header = item.kind {
                                    let folded = ui.foldedHeaders.contains(item.id)
                                    Button(folded ? "Expand" : "Collapse") { ServiceSections.fold(item.id, !folded) }
                                    Button("Collapse all") { ServiceSections.fold(item.id, true, all: true) }
                                    Button("Expand all") { ServiceSections.fold(item.id, false, all: true) }
                                    Divider()
                                    Button("Move section up") { moveSection(item.id, later: false) }
                                        .disabled(ServiceSections.moved(pl.items, header: item.id, later: false) == nil)
                                    Button("Move section down") { moveSection(item.id, later: true) }
                                        .disabled(ServiceSections.moved(pl.items, header: item.id, later: true) == nil)
                                    Divider()
                                    Menu("Header color") {
                                        ForEach(HeaderColors.presets, id: \.0) { name, c in
                                            Button { editItem(item.id) { $0.color = c } } label: {
                                                Label { Text(name) } icon: { Image(nsImage: ColorSwatch.image(c)) }
                                            }
                                        }
                                        Divider()
                                        Button {
                                            let id = item.id
                                            HeaderColorPanel.open(item.color ?? HeaderColors.fallback) { c in
                                                editPlaylist { pl in if let j = pl.items.firstIndex(where: { $0.id == id }) { pl.items[j].color = c } }
                                            }
                                        } label: { Label("Custom color…", systemImage: "paintpalette") }
                                        Button { editItem(item.id) { $0.color = nil } } label: {
                                            Label { Text("No color") } icon: { Image(nsImage: ColorSwatch.image(nil)) }
                                        }
                                    }
                                    Divider()
                                }
                                if ServiceItems.hasPanel(item), ServiceItems.pencilShows(ui) {
                                    Button("Swap or edit…") { ServiceItems.openPanel(item.id, in: pl.id) }
                                    Divider()
                                }
                                if case .presentation(let pid) = item.kind, let p = store.presentation(pid) { typeMenu(p) }
                                // A video in the service loops unless it is told to go on when it ends (a countdown).
                                if case .media(let m) = item.kind, m.kind == .video {
                                    Toggle("Go to the next item when it ends", isOn: Binding(
                                        get: { m.endBehavior == .next },
                                        set: { on in editItem(item.id) { ServiceItems.goesOn(&$0, on) } }))
                                    Divider()
                                }
                                Button("Duplicate") {
                                    if ui.allows(.editPlaylist), ui.allows(.editLibrary) { ServiceItems.duplicate(item.id, in: pl.id) }
                                }
                                Button("Remove from service", role: .destructive) {
                                    if ui.simpleEditing { EditItems.remove(item.id, from: pl.id); return }
                                    let picked = ui.itemIndex == i
                                    guard ui.allows(.editPlaylist), !picked || DraftExit.allow() else { return }
                                    let id = item.id
                                    // What was under a header taken out is under the one before it now, and shows.
                                    let under = ServiceSections.section(at: i, in: pl.items).dropFirst().map { pl.items[$0].id }
                                    editPlaylist { $0.items.removeAll { $0.id == id } }
                                    ServiceSections.reveal(under, in: pl.id)
                                    if picked { ui.itemIndex = nil }
                                    ServiceItems.letGo(item, of: pl.id)
                                }
                            }
                    }
                    // A header takes its section with it. With Option held it moves alone.
                    .onMove { from, to in
                        let folded = ui.foldedHeaders, alone = NSEvent.modifierFlags.contains(.option)
                        withAnimation(.easeOut(duration: 0.15)) {
                            editPlaylist { $0.items = ServiceSections.moved($0.items, folded: folded, from: from, to: to, alone: alone) }
                        }
                    }
                    // In Edit a song, picture or video from the right goes in where it is let go.
                    if ui.simpleEditing {
                        rows.dropDestination(for: ServiceDrop.self) { dropped, row in EditAdd.drop(dropped, at: row, in: pl.id) }
                    } else { rows }
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
                .contentMargins(.top, 8, for: .scrollContent)
                .showGate(.editPlaylist, disables: false)
                .modifier(DropsAtEnd(on: !ui.simpleEditing) { strings in
                    guard ui.allows(.editPlaylist) else { return false }
                    let ids = strings.compactMap(UUID.init(uuidString:)).filter { store.presentation($0) != nil }
                    let new = ids.map { PlaylistItem(kind: .presentation($0)) }
                    editPlaylist { $0.items += new }
                    ServiceSections.reveal(new.map(\.id), in: pl.id)
                    return !ids.isEmpty
                })
                .onChange(of: ui.serviceScroll) { _, id in
                    guard let id else { return }
                    withAnimation { list.scrollTo(id, anchor: .center) }
                    ui.serviceScroll = nil
                }
                }
                if pl.items.isEmpty, !ui.simpleEditing {
                    Text("Drag songs here from the Library").font(Brand.font(11)).foregroundStyle(Brand.dim).padding(8)
                }
            } else {
                Spacer()
            }
            if ui.simpleEditing { editFoot }
            if !ui.simpleEditing && ServiceItems.addShows(in: ui.mode, gate: ui.gate(.editPlaylist)) { serviceBar }
        }
        .background {
            if ui.simpleEditing {
                Color.clear.popover(item: Binding(get: { addAt == nil ? addRequest : nil }, set: { addRequest = $0 }), arrowEdge: .trailing) { addPopover($0) }
            }
        }
        .onAppear { if ui.playlistID == nil { ui.playlistID = store.currentPlaylist?.id } }
        // What the + started is put in the service when its sheet closes.
        .onChange(of: ui.showLyricPaste) { _, open in if !open { finishAdding() } }
        .onChange(of: ui.showBible) { _, open in if !open { finishAdding() } }
        .onChange(of: ui.showImport) { _, open in if !open { finishAdding() } }
    }

    /// Under the service while editing: a + that adds to this service, below the selected item, or at the end
    /// when nothing is selected. A song and slides are picked from what the library has, with a way to make a
    /// new one; scripture opens the Bible window; a picture or video is picked from the media bin or from
    /// disk; a header and a placeholder are named first.
    private var serviceBar: some View {
        HStack {
            Menu {
                if currentPlaylist != nil {
                    Button { addRequest = .song } label: { Label("Add song…", systemImage: "music.note") }
                    Button { addRequest = .slides } label: { Label("Add slides…", systemImage: "rectangle.on.rectangle") }
                    Button { addScripture() } label: { Label("Add scripture…", systemImage: "book") }
                    Button { addRequest = .media } label: { Label("Add media…", systemImage: "photo") }
                    Divider()
                    Button { addRequest = .header } label: { Label("Add header…", systemImage: "rectangle.topthird.inset.filled") }
                    Button { addRequest = .placeholder } label: { Label("Add placeholder…", systemImage: "rectangle.dashed") }
                    Divider()
                    Button { addNew { ui.showImport = true } } label: { Label("Import files…", systemImage: "square.and.arrow.down") }
                    Divider()
                }
                Button("New playlist") { newPlaylist() }
            } label: { Image(systemName: "plus") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Add to this service")
            .popover(item: $addRequest, arrowEdge: .trailing) { what in addPopover(what) }
            Spacer()
            if let pl = currentPlaylist {
                Text("\(pl.items.filter { !$0.isHeader }.count)").font(Brand.font(11)).foregroundStyle(Brand.dim)
            }
        }
        .buttonStyle(.borderless)
        .padding(10)
        .onChange(of: addRequest) { _, _ in lastAdded = nil }
    }

    /// What the + is asking for, shown beside it.
    @State private var addRequest: ServiceAdd?
    /// The service item under the pointer, which shows its pencil.
    @State private var hoveredItem: UUID?

    /// A row's pencil, at its right while the pointer is over it. `on` marks the one whose panel is open.
    private func pencil(_ help: String, on: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "pencil").font(.system(size: 12)).frame(width: 20, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(on ? Signal.accent : Signal.inkMuted).help(help).accessibilityLabel(help)
    }

    private func hover(_ id: UUID, _ inside: Bool) {
        if inside { hoveredItem = id } else if hoveredItem == id { hoveredItem = nil }
    }

    /// The last item put in while the picker is open, so the next one goes under it and they stay in order.
    @State private var lastAdded: UUID?
    @State private var filling: UUID?

    /// The heading whose + asked for a name, so the box to type it in opens beside it.
    @State private var addAt: UUID?

    /// What can go under a heading, or at the end of the service. The first four open the right column on what there
    /// is; the rest are made here.
    @ViewBuilder private func addMenu(to heading: UUID?) -> some View {
        Button("Song…", systemImage: "music.note") { EditAdd.open(.songs, for: heading) }
        Button("Reading…", systemImage: "book") { EditAdd.open(.bible, for: heading) }
        Button("Picture or video…", systemImage: "photo") { EditAdd.open(.pictures, for: heading) }
        Button("Notes or slides…", systemImage: "rectangle.on.rectangle") { EditAdd.open(.notes, for: heading) }
        Divider()
        Button("Heading…", systemImage: "rectangle.topthird.inset.filled") { ask(.header, at: heading) }
        Button("Empty slot…", systemImage: "rectangle.dashed") { ask(.placeholder, at: heading) }
        Divider()
        Button("Import files…", systemImage: "square.and.arrow.down") {
            ui.addTarget = heading
            lastAdded = nil
            filling = nil
            addNew { ui.showImport = true }
        }
    }

    private func ask(_ what: ServiceAdd, at heading: UUID?) {
        ui.addTarget = heading
        lastAdded = nil
        // Asked beside the heading; for the end of a service with no headings, under the list.
        addAt = heading == currentPlaylist?.id ? nil : heading
        addRequest = what
    }

    /// Under the list in Edit: a + for the end of the service, which also starts one with nothing in it, and the way
    /// back to every item's slides in one scroll.
    private var editFoot: some View {
        HStack(spacing: 4) {
            Menu { if let pl = currentPlaylist { addMenu(to: EditAdd.end(of: pl)) } else { Button("New service") { newPlaylist() } } } label: {
                EditButtonFace(title: currentPlaylist == nil ? "New service" : "Add to the end", icon: "plus", height: 30, quiet: true)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            Spacer(minLength: 0)
            if let pl = currentPlaylist, Self.selectedItem(in: pl, ui) != nil {
                EditButton("Whole service", icon: "list.bullet.below.rectangle", height: 30, quiet: true) {
                    guard DraftExit.allow() else { return }
                    ui.editing = false
                    ui.itemPanel = nil
                    ui.itemIndex = nil
                    ui.addTarget = nil
                }
                .help("Every slide in this service")
            }
        }
        .padding(.horizontal, 8).frame(height: 44)
        .overlay(alignment: .top) { Hairline() }
    }

    private func rowGround(_ pl: Playlist, _ i: Int, _ item: PlaylistItem) -> AnyView? {
        let on = isLive(pl, i) || foldedMark(pl, i) == .live
        if ui.simpleEditing {
            let picked = item.isHeader || item.isPlaceholder ? ui.addTarget == item.id : Self.selectedItem(in: pl, ui) == item.id
            return AnyView(EditRowGround(picked: picked && !item.isHeader, live: on))
        }
        return on ? AnyView(RoundedRectangle(cornerRadius: Signal.rSM).fill(ScreenUse.liveInk.opacity(0.16)).padding(.horizontal, 6)) : nil
    }

    /// A row of the list while editing: what it is, its name, and for a video how it ends. A click opens its page.
    private func editRow(_ pl: Playlist, _ i: Int, _ item: PlaylistItem) -> some View {
        var media: MediaRef?, p: Presentation?
        if case .media(let m) = item.kind { media = m }
        if case .presentation(let id) = item.kind { p = store.presentation(id) }
        let on = isLive(pl, i)
        let cue = on ? live.slide ?? live.announcement : nil
        return EditServiceRow(name: store.itemName(item), icon: media.map { Self.icon($0.kind) } ?? Self.icon(p), media: media,
                              picked: Self.selectedItem(in: pl, ui) == item.id, mark: on ? .live : nextItem(pl) == i ? .next : nil,
                              count: ScreenUse.unseen() ? nil : p.flatMap { p in cue.map { "\($0.index + 1)/\(p.ordered().count)" } })
    }

    @ViewBuilder private func addPopover(_ what: ServiceAdd) -> some View {
        let inService = Set((currentPlaylist?.items ?? []).compactMap { item -> UUID? in
            if case .presentation(let id) = item.kind { return id }
            return nil
        })
        switch what {
        case .song, .slides:
            ServiceAddPicker(what: what, inService: inService, add: addExisting,
                             makeNew: { kind in addRequest = nil; addNew { NewItems.presentation(kind) } },
                             edit: { p in addRequest = nil; editFromLibrary(p) },
                             done: { addRequest = nil })
        case .media:
            ServiceMediaPicker(add: addMedia, chooseFile: { addRequest = nil; chooseMedia() }, done: { addRequest = nil })
        case .header, .placeholder:
            ServiceNamePrompt(what: what, suggestions: what == .header ? ServiceItems.headerNames(in: store.show.playlists) : [],
                              add: { name in
                                  addRequest = nil
                                  addItem(what == .header ? .header(name) : .placeholder(name))
                              },
                              cancel: { addRequest = nil })
        }
    }

    /// Opens the Bible window for this service: what is added there goes under the selected item, and each
    /// reading after it under the one before.
    private func addScripture(filling slot: UUID? = nil) {
        guard let pl = currentPlaylist, ui.allows(.editPlaylist), ui.allows(.editLibrary) else { return }
        ServiceItems.scriptureTarget = (pl.id, selectedItem)
        ServiceItems.scriptureSlot = slot
        ui.showBible = true
    }

    /// Puts a picture or video in the service as an item of its own: clicked, it shows on the media layer.
    private func addMedia(_ m: MediaRef) {
        guard let pl = currentPlaylist, ui.allows(.editPlaylist) else { return }
        let placed = ServiceItems.insert([PlaylistItem(kind: .media(m))], into: pl.id, after: lastAdded ?? selectedItem, filling: filling)
        if let id = placed.last { filling = nil; lastAdded = id }
    }

    /// Pictures and videos chosen from disk go in the media bin, then in the service.
    private func chooseMedia() {
        guard currentPlaylist != nil, ui.allows(.editPlaylist) else { return }
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image, .movie]
        guard panel.runModal() == .OK else { return }
        let refs = panel.urls.compactMap { MediaLibrary.ref($0.path) }
        let fresh = refs.filter { r in !store.show.media.contains { $0.path == r.path } }
        if !fresh.isEmpty { store.editShow { $0.media += fresh } }
        for m in refs { addMedia(m) }
    }

    /// Opens a presentation from the picker in the editor, as the library's own: no service item is selected,
    /// so the change is to the presentation itself, wherever it is used.
    private func editFromLibrary(_ p: Presentation) {
        guard ui.allows(.editSlides), ui.allows(.editLibrary),
              DraftExit.allowSelection(p.id, playlist: ui.playlistID, item: nil) else { return }
        if p.id != ui.presentationID { ui.editing = false }
        ui.itemIndex = nil
        ui.presentationID = p.id
        ui.editing = true
    }

    /// Puts a presentation the library already has in the service. The same one can go in more than once (a
    /// song sung again).
    private func addExisting(_ p: Presentation) {
        guard let pl = currentPlaylist, ui.allows(.editPlaylist) else { return }
        let placed = ServiceItems.insert([PlaylistItem(kind: .presentation(p.id))], into: pl.id, after: lastAdded ?? selectedItem, skipExisting: false, filling: filling)
        if let id = placed.last { filling = nil; lastAdded = id }
    }

    /// What the + is making, until it is done: the service it goes in, the item it goes under, and the
    /// presentations there were before, so the new ones can be told apart.
    @State private var adding: (playlist: UUID, after: UUID?, before: Set<UUID>)?

    /// The selected item of the service on show, which new items go under. In Edit, the last item of the section
    /// being added to.
    private var selectedItem: UUID? {
        if ui.simpleEditing { return EditAdd.spot()?.after }
        guard let pl = currentPlaylist, ui.playlistID == pl.id || ui.playlistID == nil,
              let i = ui.itemIndex, pl.items.indices.contains(i) else { return nil }
        return pl.items[i].id
    }

    private func addItem(_ kind: PlaylistItemKind) {
        guard let pl = currentPlaylist, ui.allows(.editPlaylist) else { return }
        if ui.simpleEditing {
            // A new heading or slot fills nothing. A new heading is what is added to next.
            var spot = EditAdd.spot()
            spot?.slot = nil
            let placed = EditAdd.add([PlaylistItem(kind: kind)], at: spot)
            if case .header = kind { ui.addTarget = placed.first }
            return
        }
        ServiceItems.insert([PlaylistItem(kind: kind)], into: pl.id, after: lastAdded ?? selectedItem)
    }

    /// Starts something new for this service. A song, scripture and imported files are made in a sheet, and
    /// go in when it closes; the rest are made at once. It goes under what the picker last added, if anything.
    private func addNew(_ start: () -> Void) {
        guard let pl = currentPlaylist, ui.allows(.editPlaylist), ui.allows(.editLibrary) else { return }
        guard DraftExit.allow() else { return }
        adding = (pl.id, lastAdded ?? selectedItem, Set(store.presentations.map(\.id)))
        start()
        if !(ui.showLyricPaste || ui.showBible || ui.showImport) { finishAdding() }
    }

    private func finishAdding() {
        guard let a = adding else { return }
        adding = nil
        let new = store.presentations.filter { !a.before.contains($0.id) }.map(\.id)
        let placed = ServiceItems.insert(new.map { PlaylistItem(kind: .presentation($0)) }, into: a.playlist, after: a.after, filling: filling)
        filling = nil
        // The service stays open, on the first new item.
        if let first = placed.first, let i = store.playlist(a.playlist)?.items.firstIndex(where: { $0.id == first }) {
            ui.playlistID = a.playlist
            ui.itemIndex = i
            if ui.simpleEditing, placed.count > 1 { EditAdd.landed(placed, in: a.playlist) }
        }
    }

    private var currentPlaylist: Playlist? {
        store.playlist(ui.playlistID) ?? store.currentPlaylist
    }

    private func editPlaylist(_ body: (inout Playlist) -> Void) {
        guard let id = currentPlaylist?.id, ui.allows(.editPlaylist) else { return }
        store.editShow { s in
            if let i = s.playlists.firstIndex(where: { $0.id == id }) { body(&s.playlists[i]) }
        }
    }

    /// Edits one item, found by its id when the edit lands: the list may have been
    /// reordered or synced since the row was drawn. Nothing happens when it is gone.
    private func editItem(_ id: UUID, _ body: (inout PlaylistItem) -> Void) {
        editPlaylist { pl in if let j = pl.items.firstIndex(where: { $0.id == id }) { body(&pl.items[j]) } }
    }

    private func tapItem(_ pl: Playlist, _ i: Int, _ item: PlaylistItem) {
        ui.addedUnder = nil
        if ui.simpleEditing {
            switch item.kind {
            // A heading or an empty slot has no page of its own: picked, it is where the right column adds to.
            case .header, .placeholder: ui.addTarget = item.id; return
            case .media: if ServiceItems.openPanel(item.id, in: pl.id) { ui.addTarget = nil; ui.addTab = .pictures }; return
            case .presentation: break
            }
        }
        if case .presentation(let pid) = item.kind, !select(pid, playlist: pl.id, item: i) { return }
        // Another item clicked closes the panel that was open on one.
        if ui.itemPanel != item.id || ui.simpleEditing { ui.itemPanel = nil }
        ui.addTarget = nil
        if ui.simpleEditing, case .presentation(let pid) = item.kind, let p = store.presentation(pid) { ui.addTab = .of(p.kind) }
        if !item.isPlaceholder { ui.playlistScroll = item.id }   // placeholders aren't in the slide area
        switch item.kind {
        case .presentation: break
        case .media: live.perform(.triggerPlaylistItem(playlist: pl.id, item: i, slide: 0))
        case .header, .placeholder: break
        }
    }

    @ViewBuilder private func playlistRow(_ pl: Playlist, _ i: Int, _ item: PlaylistItem) -> some View {
        switch item.kind {
        case .header(let name) where ui.simpleEditing:
            HStack(spacing: 0) {
                HeaderBand(name: Binding(get: { name }, set: { v in editItem(item.id) { $0.kind = .header(v) } }), color: item.color,
                           folded: ui.foldedHeaders.contains(item.id), count: ServiceSections.section(at: i, in: pl.items).count - 1,
                           mark: foldedMark(pl, i), plain: true) {
                    let on = !ui.foldedHeaders.contains(item.id), all = NSEvent.modifierFlags.contains(.option)
                    withAnimation(.easeOut(duration: 0.15)) { ServiceSections.fold(item.id, on, all: all) }
                }
                Menu { addMenu(to: item.id) } label: {
                    Image(systemName: "plus").font(.system(size: 14, weight: .semibold)).foregroundStyle(Signal.accent)
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                .help("Add here").accessibilityLabel("Add to \(name)")
                .popover(item: Binding(get: { addAt == item.id ? addRequest : nil }, set: { addRequest = $0 }), arrowEdge: .trailing) { addPopover($0) }
            }
            .frame(height: 34)
        case .media where ui.simpleEditing, .presentation where ui.simpleEditing:
            editRow(pl, i, item)
        case .header(let name):
            // Its arrow folds the section; right-click to move the section or change the color.
            HeaderBand(name: Binding(get: { name }, set: { v in editItem(item.id) { $0.kind = .header(v) } }), color: item.color,
                       folded: ui.foldedHeaders.contains(item.id), count: ServiceSections.section(at: i, in: pl.items).count - 1,
                       mark: foldedMark(pl, i)) {
                let on = !ui.foldedHeaders.contains(item.id), all = NSEvent.modifierFlags.contains(.option)
                withAnimation(.easeOut(duration: 0.15)) { ServiceSections.fold(item.id, on, all: all) }
            }
        case .placeholder(let name):
            HStack(spacing: 6) {
                PlaceholderRow(name: Binding(get: { name }, set: { v in editItem(item.id) { $0.kind = .placeholder(v) } })) { dropped in
                    // Something dropped on a placeholder takes its place.
                    EditAdd.fill(dropped, slot: item.id, in: pl.id)
                }
                if ui.simpleEditing {
                    Menu("Fill") {
                        Button("Song…") { EditAdd.open(.songs, for: item.id) }
                        Button("Reading…") { EditAdd.open(.bible, for: item.id) }
                        Button("Picture or video…") { EditAdd.open(.pictures, for: item.id) }
                        Button("Notes or slides…") { EditAdd.open(.notes, for: item.id) }
                    }.menuStyle(.borderlessButton).fixedSize().help("Fill empty slot")
                }
            }
        case .presentation(let pid):
            let on = isLive(pl, i)
            let next = !on && nextItem(pl) == i
            let selected = Self.rowSelected(item.id, at: i, in: pl.id, ui)
            let p = store.presentation(pid)
            HStack(spacing: 9) {
                Image(systemName: Self.icon(p)).font(.system(size: 12))
                    .foregroundStyle(on ? ScreenUse.liveInk : next ? Signal.success : Signal.inkSubtle).frame(width: 16)
                Text(store.itemName(item))
                    .font(Signal.sans(13, selected || on ? .semibold : .regular))
                    .foregroundStyle(selected ? Signal.accent : Signal.ink).lineLimit(1)
                Spacer(minLength: 4)
                if on, ScreenUse.unseen() {
                    Text(ScreenUse.liveWord).font(Signal.sans(11, .semibold)).foregroundStyle(ScreenUse.liveInk)
                } else if on, let p, let cue = live.slide ?? live.announcement {
                    Text("\(cue.index + 1)/\(p.ordered().count)").font(Signal.mono(10, .semibold)).foregroundStyle(Self.counterInk(selected: selected))
                } else if next {
                    Text("Next").font(Signal.sans(10, .semibold)).foregroundStyle(Signal.success)
                }
                // Under the pointer, in Show mode as in Edit (unless Show mode has both the service and its
                // slides locked): its panel, to swap it or go on to edit it. It stays while the panel is open.
                if hoveredItem == item.id || ui.itemPanel == item.id, let p, ServiceItems.pencilShows(ui) {
                    pencil(p.kind == .scripture ? "Change verses or edit" : "Swap or edit",
                           on: ui.itemPanel == item.id) { ServiceItems.openPanel(item.id, in: pl.id) }
                }
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
            .onHover { hover(item.id, $0) }
        case .media(let m):
            // On screen, it is marked as a live song is; with its panel open, as a selected one is.
            let on = isLive(pl, i)
            let next = !on && nextItem(pl) == i
            let panelOpen = ui.itemPanel == item.id
            HStack(spacing: 9) {
                Image(systemName: Self.icon(m.kind)).font(.system(size: 12))
                    .foregroundStyle(on ? ScreenUse.liveInk : next ? Signal.success : Signal.inkSubtle).frame(width: 16)
                Text(store.itemName(item)).font(Signal.sans(13, panelOpen || on ? .semibold : .regular))
                    .foregroundStyle(panelOpen ? Signal.accent : Signal.ink).lineLimit(1)
                Spacer(minLength: 4)
                if on {
                    Text(m.kind == .audio ? "Playing" : ScreenUse.liveWord).font(Signal.sans(11, .semibold)).foregroundStyle(m.kind == .audio ? Signal.program : ScreenUse.liveInk)
                } else if next {
                    Text("Next").font(Signal.sans(10, .semibold)).foregroundStyle(Signal.success)
                }
                if hoveredItem == item.id || panelOpen, m.kind == .image || m.kind == .video, ui.gate(.editPlaylist) == .open {
                    pencil("Swap or edit",
                           on: panelOpen) { ServiceItems.openPanel(item.id, in: pl.id) }
                }
            }
            .contentShape(Rectangle())
            .onHover { hover(item.id, $0) }
        }
    }

    /// On: its slide is live, or its picture, video or sound is playing.
    private func isLive(_ pl: Playlist, _ i: Int) -> Bool { live.itemOnAir(i, in: pl) }

    /// What a folded header says for the items it hides: that one of them is on, or is next.
    private func foldedMark(_ pl: Playlist, _ i: Int) -> HeaderBand.Mark? {
        guard pl.items[i].isHeader, ui.foldedHeaders.contains(pl.items[i].id) else { return nil }
        let own = ServiceSections.section(at: i, in: pl.items)
        if own.contains(where: { isLive(pl, $0) }) { return .live }
        return nextItem(pl).map(own.contains) == true ? .next : nil
    }

    private func moveSection(_ header: UUID, later: Bool) {
        withAnimation(.easeOut(duration: 0.15)) {
            editPlaylist { pl in if let items = ServiceSections.moved(pl.items, header: header, later: later) { pl.items = items } }
        }
    }

    /// The item after the one that is on, whatever it is: where Next goes from its last slide.
    private func nextItem(_ pl: Playlist) -> Int? { live.itemAfterLive(in: pl) }

    /// The row the list shows as selected: the item whose panel is open, else the one the window is on.
    static func selectedItem(in pl: Playlist, _ ui: UIState) -> UUID? {
        guard ui.playlistID == pl.id else { return nil }
        if let open = ui.itemPanel, pl.items.contains(where: { $0.id == open }) { return open }
        guard let i = ui.itemIndex, pl.items.indices.contains(i) else { return nil }
        return pl.items[i].id
    }

    /// A service row's icon for a picture, a video or a sound.
    static func icon(_ kind: MediaKind) -> String {
        switch kind {
        case .audio: return "speaker.wave.2"
        case .image: return "photo"
        default: return "film"
        }
    }

    /// True for the row the window is on. While a panel is open on another item, that one is the row
    /// being worked on, so this one is not marked.
    static func rowSelected(_ item: UUID, at index: Int, in playlist: UUID, _ ui: UIState) -> Bool {
        guard ui.playlistID == playlist, ui.itemIndex == index else { return false }
        return ui.itemPanel == nil || ui.itemPanel == item
    }

    /// The live item's slide count: the on-air colour, but plain on the picked row, whose own tint the
    /// on-air colour is hard to read against.
    static func counterInk(selected: Bool) -> Color { selected ? Signal.ink : Signal.program }

    static func icon(_ p: Presentation?) -> String {
        guard let p else { return "questionmark.square.dashed" }
        switch p.kind {
        case .song: return "music.note"
        case .message: return "text.book.closed"
        case .announcement: return "megaphone"
        case .scripture: return "book"
        case .other:
            let s = p.groups.flatMap(\.slides)
            if s.contains(where: { $0.media?.kind == .video }) { return "film" }
            if s.contains(where: { $0.media != nil }) { return "photo" }
            return "rectangle.on.rectangle"
        }
    }
}

/// Songs dropped anywhere on the service list go at its end.
private struct DropsAtEnd: ViewModifier {
    var on: Bool
    var drop: ([String]) -> Bool
    func body(content: Content) -> some View {
        if on { content.dropDestination(for: String.self) { strings, _ in drop(strings) } } else { content }
    }
}

/// The service at the top of the sidebar: its date, what it is, arrows to the services before
/// and after, and the date as a menu of upcoming and past services (and playlists with no date).
struct ServiceHeader: View {
    var current: Playlist?
    var pick: (UUID) -> Void
    var store = Store.shared
    @Bindable var ui = UIState.shared

    private var dated: [Playlist] { store.show.playlists.filter { $0.date != nil }.sorted { $0.date! < $1.date! } }
    private var today: Date { Calendar.current.startOfDay(for: Date()) }

    static func dateText(_ d: Date) -> String {
        NextWeek.dayText(d)
    }

    private func when(_ d: Date) -> String? {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "today" }
        if cal.isDate(d, equalTo: Date(), toGranularity: .weekOfYear) || (d > Date() && d.timeIntervalSinceNow < 6 * 86400) { return "this week" }
        return nil
    }

    private func subtitle(_ p: Playlist) -> String {
        var parts: [String] = []
        let long = p.date.map { d -> String in let f = DateFormatter(); f.dateStyle = .long; return f.string(from: d) }
        if p.date == nil || p.name != long { parts.append(p.name) }
        else { parts.append("\(p.items.filter { !$0.isHeader && !$0.isPlaceholder }.count) items") }
        if let d = p.date, let w = when(d) { parts.append(w) }
        return parts.joined(separator: " · ")
    }

    private func step(_ by: Int) -> Playlist? {
        let list = dated
        guard let c = current, let i = list.firstIndex(where: { $0.id == c.id }) else { return by > 0 ? list.first { $0.date! >= today } : list.last }
        return list.indices.contains(i + by) ? list[i + by] : nil
    }

    var body: some View {
        HStack(spacing: 10) {
            Button { withAnimation(.easeOut(duration: 0.15)) { ui.playlistBinOpen.toggle() } } label: {
                Image(systemName: "sidebar.squares.left").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ui.playlistBinOpen ? Signal.accent : Signal.inkMuted)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(ui.playlistBinOpen ? Signal.accent.opacity(0.14) : Signal.surfaceRaised.opacity(0.6)))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(ui.playlistBinOpen ? "Hide playlists (Option Command 0)" : "Show playlists (Option Command 0)")
            VStack(alignment: .leading, spacing: 3) {
                Text(current.map { p in p.date.map(Self.dateText) ?? p.name } ?? "No service")
                    .font(Signal.sans(15, .semibold)).foregroundStyle(Signal.ink).lineLimit(1)
                if let c = current {
                    Text(subtitle(c)).font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { ui.playlistBinOpen.toggle() } }
            .help(ui.playlistBinOpen ? "Hide playlists" : "Show playlists")
            HStack(spacing: 4) {
                arrow("chevron.left", step(-1), "Previous service")
                arrow("chevron.right", step(1), "Next service")
            }
        }
    }

    private func arrow(_ icon: String, _ target: Playlist?, _ help: String) -> some View {
        Button { if let t = target { pick(t.id) } } label: {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(target == nil ? Signal.inkSubtle.opacity(0.4) : Signal.inkMuted)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.surfaceRaised.opacity(0.6)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(target.map { help + ": " + $0.name } ?? help)
    }
}

/// Header colors to pick from: a light blue (the default) and
/// the group colors.
enum HeaderColors {
    static let fallback = RGBA(hex: "#CAE7F9")!
    static let presets: [(String, RGBA)] = [
        ("Light blue", fallback),
        ("Blue", RGBA(hex: "#4FA9E4")!), ("Teal", RGBA(hex: "#4FD8C4")!), ("Green", RGBA(hex: "#6CCB6A")!),
        ("Amber", RGBA(hex: "#F2B84B")!), ("Orange", RGBA(hex: "#F2913B")!), ("Red", RGBA(hex: "#FF6B5E")!),
        ("Pink", RGBA(hex: "#F27AB4")!), ("Purple", RGBA(hex: "#9B7BE0")!), ("Grey", RGBA(hex: "#A7B1BC")!),
    ]
}

/// A placeholder in a playlist: a dashed slot with a name you can change.
/// Drop a presentation from the Library on it to fill it.
struct PlaceholderRow: View {
    @Binding var name: String
    var fill: ([ServiceDrop]) -> Bool
    @State private var targeted = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "rectangle.dashed").font(.system(size: 11)).foregroundStyle(Signal.inkSubtle)
            TextField(UIState.shared.simpleEditing ? "Empty slot" : "Placeholder", text: $name).textFieldStyle(.plain)
                .font(Signal.sans(13).italic()).foregroundStyle(Signal.inkMuted)
        }
        .padding(.horizontal, 8).frame(height: 26)
        .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(targeted ? Signal.accentSoft : .clear))
        .overlay(RoundedRectangle(cornerRadius: Signal.rSM)
            .strokeBorder(targeted ? Signal.accent : Signal.lineStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        .dropDestination(for: ServiceDrop.self) { dropped, _ in fill(dropped) } isTargeted: { targeted = $0 }
        .help(UIState.shared.simpleEditing ? "Empty slot" : "Placeholder")
    }
}

/// The Mac's color panel for one header at a time.
@MainActor
final class HeaderColorPanel: NSObject {
    private static let shared = HeaderColorPanel()
    private var apply: ((RGBA) -> Void)?

    static func open(_ start: RGBA, apply: @escaping (RGBA) -> Void) {
        let panel = NSColorPanel.shared
        shared.apply = nil                       // setting the start color mustn't write it back
        panel.color = NSColor(start.color)
        shared.apply = apply
        panel.setTarget(shared)
        panel.setAction(#selector(changed(_:)))
        panel.showsAlpha = false
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func changed(_ sender: NSColorPanel) {
        apply?(RGBA(Color(nsColor: sender.color)))
    }
}

/// Small circles in a color, drawn as real images so menus show the color
/// (macOS tints plain symbol images in menus to one color), as CueStack does.
/// Nil draws an empty ring, for No color.
@MainActor
enum ColorSwatch {
    private static var cache: [String: NSImage] = [:]

    static func image(_ c: RGBA?, size: CGFloat = 12) -> NSImage {
        let key = c?.hexString ?? "none"
        if let i = cache[key] { return i }
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let path = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
            if let c {
                NSColor(c.color).setFill()
                path.fill()
            } else {
                NSColor(Signal.inkSubtle).setStroke()
                path.lineWidth = 1.2
                path.stroke()
            }
            return true
        }
        img.isTemplate = false
        cache[key] = img
        return img
    }
}

/// A playlist header: its name on a colored band. Plain text, so it sizes to
/// the letters (a text field in the list kept a fixed height and cut off
/// letters below the line); double-click to rename it.
struct HeaderBand: View {
    /// What a folded section holds that the operator needs to see.
    enum Mark { case live, next }

    @Binding var name: String
    var color: RGBA?
    var folded = false
    var count = 0
    var mark: Mark? = nil
    /// In Edit: the name as it was typed, larger, with how many items it holds always beside it.
    var plain = false
    var toggle: () -> Void = {}
    @State private var editing = false
    @State private var draft = ""
    @State private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if editing {
                // The name as a box to type in: Return or a click elsewhere keeps it.
                TextField("Header", text: $draft)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit(finish)
                    .onChange(of: focused) { _, f in if !f { finish() } }
                    .onAppear { focused = true }
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: Signal.rSM).fill(Signal.surfaceRaised))
                    .overlay(RoundedRectangle(cornerRadius: Signal.rSM).stroke(Signal.accent))
            } else {
                Text(name.isEmpty ? "Header" : name).lineLimit(1)
            }
        }
        .font(Signal.sans(plain ? 13 : 10, .bold)).tracking(plain ? 0 : 0.8).textCase(plain ? nil : .uppercase).foregroundStyle(editing ? Signal.ink : Signal.inkMuted)
        .padding(.leading, 18).padding(.trailing, folded ? 52 : 22).padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        // The arrow, in the header's color: folds the section, or opens it.
        .overlay(alignment: .leading) {
            Button(action: toggle) {
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(folded ? -90 : 0))
                    .foregroundStyle(color?.color ?? Signal.inkMuted)
                    .frame(width: 18, height: 20, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(folded ? "Expand \(name)" : "Collapse \(name)")
            .help((folded ? "Expand" : "Collapse") + " (Option-click for every section)")
        }
        // Folded: how many items it holds, or that one of them is on or next.
        .overlay(alignment: .trailing) {
            if folded || plain, !editing, !(hovering && UIState.shared.gate(.editPlaylist) == .open) {
                Text(mark == .live ? ScreenUse.liveWord : mark == .next ? "Next" : "\(count)")
                    .font(mark == nil ? (plain ? Signal.sans(12) : Signal.mono(10)) : Signal.sans(10, .semibold))
                    .foregroundStyle(mark == .live ? ScreenUse.liveInk : mark == .next ? Signal.success : Signal.inkSubtle)
            }
        }
        // Under the pointer, a pencil at its right starts the rename, as a double-click does.
        .overlay(alignment: .trailing) {
            if hovering, !editing, UIState.shared.gate(.editPlaylist) == .open {
                Button(action: rename) {
                    Image(systemName: "pencil").font(.system(size: 12)).frame(width: 20, height: 18).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(Signal.inkMuted).help("Rename")
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2, perform: rename)
        .help("Double-click to rename. Drag to move the whole section.")
    }

    private func rename() { draft = name; editing = true }

    private func finish() {
        guard editing else { return }
        editing = false
        let new = Self.renamed(draft, from: name)
        if new != name { name = new }
    }

    /// The name a rename leaves: what was typed without the spaces around it, or the old name when nothing was.
    static func renamed(_ typed: String, from old: String) -> String {
        let v = typed.trimmingCharacters(in: .whitespaces)
        return v.isEmpty ? old : v
    }
}

/// New playlist and new presentations, from the sidebar's + menus and the File menu.
@MainActor
enum NewItems {
    static var ui: UIState { UIState.shared }
    static var store: Store { Store.shared }

    /// A new message, announcement or set of slides: one blank slide in a plain group, so its slides are
    /// Slide 1, Slide 2 and on, with no title or point sections to fill in. Where a service partly runs by itself, an
    /// announcement loops and moves on.
    static func blank(_ kind: PresentationKind) -> Presentation {
        var p = Presentation(name: "New \(kind.title)", kind: kind)
        var first = Slide.text("")
        if kind == .announcement, ui.clockBar {
            first.autoAdvance = 8
            p.loops = true
        }
        p.groups = [SlideGroup.plain([first])]
        return p
    }

    /// A new presentation of a type, started the way that type is made: a song from its lyrics, scripture
    /// from the Bible, the rest blank.
    static func presentation(_ kind: PresentationKind) {
        guard ui.allows(.editLibrary) else { return }
        switch kind {
        case .song: ui.showLyricPaste = true; return
        case .scripture: ui.showBible = true; return
        default: break
        }
        guard DraftExit.allow() else { return }
        let p = blank(kind)
        store.update(p)
        if p.id != ui.presentationID { ui.editing = false }
        ui.presentationID = p.id; ui.itemIndex = nil
        ui.editing = true
    }

    static func playlist() {
        guard ui.allows(.editLibrary), DraftExit.allow() else { return }
        let pl = Playlist(name: ui.simpleEditing ? "New service" : "Playlist \(store.show.playlists.count + 1)", date: Date())
        store.editShow { $0.playlists.append(pl) }
        ui.playlistID = pl.id; ui.itemIndex = nil
        ui.sidebar = .playlists
    }
}

/// Changes to the items of a service, from the Service tab's + and right-click menus.
@MainActor
enum ServiceItems {
    static var store: Store { Store.shared }

    /// Where the Bible window puts scripture while the Service tab's + has it open: the service, and the item
    /// to go under (nil for the end). The window clears it when it closes.
    static var scriptureSlot: UUID?
    static var scriptureTarget: (playlist: UUID, after: UUID?)? {
        didSet { scriptureSlot = nil }
    }

    /// Puts scripture in the service the + opened the Bible window for, under the target, selects it, and
    /// moves the target onto it so the next reading goes below. The same passage can go in more than once.
    /// Returns the service's name, or nil when the window wasn't opened from a service.
    static func placeScripture(_ presentation: UUID) -> String? {
        guard let t = scriptureTarget, let pl = store.playlist(t.playlist) else { return nil }
        let placed = insert([PlaylistItem(kind: .presentation(presentation))], into: t.playlist, after: t.after, skipExisting: false, filling: scriptureSlot)
        guard let item = placed.last else { return nil }
        scriptureTarget = (t.playlist, item)
        if let i = store.playlist(t.playlist)?.items.firstIndex(where: { $0.id == item }) {
            UIState.shared.playlistID = t.playlist
            UIState.shared.itemIndex = i
        }
        return pl.name
    }

    /// Puts items in a playlist, under the item given, or at the end when it is nil or gone. With
    /// `skipExisting`, a presentation already in the playlist is left out (something just made may have put
    /// itself in). Returns the ids of the items that went in.
    @discardableResult
    static func insert(_ items: [PlaylistItem], into playlist: UUID, after: UUID?, skipExisting: Bool = true, filling slot: UUID? = nil) -> [UUID] {
        guard let pl = store.playlist(playlist) else { return [] }
        let there = Set(pl.items.compactMap { item -> UUID? in
            if case .presentation(let id) = item.kind { return id }
            return nil
        })
        var new = items.filter { item in
            if skipExisting, case .presentation(let id) = item.kind { return !there.contains(id) }
            return true
        }
        guard !new.isEmpty else { return [] }
        // Keep the slot's identity so the row selection and any following additions stay in place.
        if let slot {
            guard pl.items.contains(where: { $0.id == slot && $0.isPlaceholder }) else { return [] }
            new[0].id = slot
        }
        store.editShow { s in
            guard let i = s.playlists.firstIndex(where: { $0.id == playlist }) else { return }
            if let slot, let j = s.playlists[i].items.firstIndex(where: { $0.id == slot && $0.isPlaceholder }) {
                s.playlists[i].items.replaceSubrange(j...j, with: new)
                return
            }
            let at = s.playlists[i].items.firstIndex(where: { $0.id == after }).map { $0 + 1 } ?? s.playlists[i].items.count
            s.playlists[i].items.insert(contentsOf: new, at: at)
        }
        ServiceSections.reveal(new.map(\.id), in: playlist)
        return new.map(\.id)
    }

    /// Closes a presentation just taken out of a service, unless the service has it somewhere else, so NEXT doesn't
    /// put it up as the one that was opened last.
    static func letGo(_ item: PlaylistItem, of playlist: UUID) {
        let ui = UIState.shared
        guard case .presentation(let id) = item.kind, ui.presentationID == id,
              Live.shared.itemIndex(of: id, in: playlist, near: nil) == nil else { return }
        ui.presentationID = nil
    }

    /// Whether the + that adds to the service shows: while editing, and in Show mode when it leaves the
    /// service open to change.
    static func addShows(in mode: UIState.Mode, gate: GateState) -> Bool {
        mode == .program || (mode == .operate && gate == .open)
    }

    /// Whether a service item's pencil shows: unless Show mode has both the service and its slides locked.
    static func pencilShows(_ ui: UIState) -> Bool { ui.gate(.editSlides) == .open || ui.gate(.editPlaylist) == .open }

    /// Opens a service item's slides in the editor, as that item (so a duplicate becomes its own when it is
    /// saved). False when Show mode has slides locked or the item isn't a presentation.
    @discardableResult
    static func edit(_ presentation: UUID, in playlist: UUID, at index: Int) -> Bool {
        let ui = UIState.shared
        guard store.presentation(presentation) != nil, ui.allows(.editSlides) else { return false }
        guard DraftExit.allowSelection(presentation, playlist: playlist, item: index) else { return false }
        if presentation != ui.presentationID { ui.editing = false }
        ui.playlistID = playlist
        ui.presentationID = presentation
        ui.itemIndex = index
        ui.editing = true
        return true
    }

    /// Sets whether a video item goes on to the service's next item when it ends. Off, it loops.
    static func goesOn(_ item: inout PlaylistItem, _ on: Bool) {
        guard case .media(var m) = item.kind, m.kind == .video else { return }
        var a = m.adjust ?? MediaAdjust()
        a.end = on ? .next : .loop
        m.adjust = a
        m.loop = !on
        item.kind = .media(m)
    }

    /// An item again, placed under it. A presentation is not copied: the same one is in the service twice,
    /// under the same name, and the new item is marked so that changing it there makes it a presentation of
    /// its own (`Versions`). A header, placeholder or media item is copied as it is. Returns the new item's id.
    @discardableResult
    static func duplicate(_ item: UUID, in playlist: UUID) -> UUID? {
        guard let original = store.playlist(playlist)?.items.first(where: { $0.id == item }) else { return nil }
        var copy = original
        copy.id = UUID()
        if case .presentation(let pid) = original.kind {
            guard store.presentation(pid) != nil else { return nil }
            copy.forksOnEdit = true
        }
        store.editShow { s in
            guard let i = s.playlists.firstIndex(where: { $0.id == playlist }) else { return }
            let at = s.playlists[i].items.firstIndex(where: { $0.id == item }).map { $0 + 1 } ?? s.playlists[i].items.count
            s.playlists[i].items.insert(copy, at: at)
        }
        return copy.id
    }
}

extension ServiceItems {
    /// Names to offer for a new header: the ones the church's services already use, most used first, or the
    /// usual four when there are none yet.
    static func headerNames(in playlists: [Playlist]) -> [String] {
        var counts: [String: Int] = [:]
        var first: [String] = []
        for pl in playlists {
            for item in pl.items {
                guard case .header(let raw) = item.kind else { continue }
                let name = raw.trimmingCharacters(in: .whitespaces)
                if name.isEmpty || name == "Header" { continue }
                if counts[name] == nil { first.append(name) }
                counts[name, default: 0] += 1
            }
        }
        let used = first.enumerated().sorted { a, b in
            counts[a.element] != counts[b.element] ? (counts[a.element] ?? 0) > (counts[b.element] ?? 0) : a.offset < b.offset
        }.map(\.element)
        return used.isEmpty ? ["Pre-service", "Worship", "Message", "Response"] : Array(used.prefix(8))
    }
}

/// What the Service tab's + can add.
enum ServiceAdd: String, Identifiable {
    case song, slides, media, header, placeholder
    var id: String { rawValue }

    /// The library's types a picker lists. Slides are everything that isn't a song, scripture made before
    /// included.
    var kinds: [PresentationKind] {
        switch self {
        case .song: [.song]
        case .slides: [.message, .announcement, .scripture, .other]
        case .media, .header, .placeholder: []
        }
    }

    /// The types a picker's New button makes. New scripture has its own place in the + menu.
    var newKinds: [PresentationKind] { kinds.filter { $0 != .scripture } }
}

/// The Service tab's picker: what the library already has of a kind, narrowed as you type, each added with a
/// click, and a way to make a new one. It stays open so several can be added in a row.
struct ServiceAddPicker: View {
    var what: ServiceAdd
    var inService: Set<UUID>
    var add: (Presentation) -> Void
    var makeNew: (PresentationKind) -> Void
    var edit: (Presentation) -> Void
    var done: () -> Void
    var store = Store.shared
    @State private var query = ""
    @State private var hovered: UUID?
    /// The one the bin was clicked on, until the question is answered.
    @State private var deleting: Presentation?
    /// Why the last delete didn't happen.
    @State private var refusal: String?
    @FocusState private var searching: Bool

    /// Why a presentation can't be deleted now, or nil when it can.
    static func cannotDelete(_ p: Presentation) -> String? {
        let live = Live.shared
        if live.slide?.presentationID == p.id || live.announcement?.presentationID == p.id {
            return "\(p.name) is on screen now. Clear it first."
        }
        return UIState.shared.allows(.editLibrary) ? nil : "Show mode has changing the library locked."
    }

    /// Moves a presentation to the Trash and out of every service, as the Library's Delete does.
    static func delete(_ p: Presentation) {
        guard cannotDelete(p) == nil, UIState.shared.presentationID != p.id || DraftExit.allow() else { return }
        let ui = UIState.shared
        if ui.presentationID == p.id { ui.presentationID = nil }
        Store.shared.delete(p.id)
    }

    /// The services a presentation is in, for the question before it is deleted.
    static func uses(of p: Presentation, in playlists: [Playlist]) -> [String] {
        playlists.filter { pl in
            pl.items.contains { item in
                if case .presentation(let id) = item.kind { return id == p.id }
                return false
            }
        }.map(\.name)
    }

    /// The presentations of these types that the search finds: by name first, then by the words on their slides.
    static func matches(_ all: [Presentation], kinds: [PresentationKind], query: String) -> [Presentation] {
        hits(all, kinds: kinds, query: query).map(\.presentation)
    }

    static func hits(_ all: [Presentation], kinds: [PresentationKind], query: String) -> [LibrarySearch.Hit] {
        LibrarySearch.hits(all.filter { kinds.contains($0.kind) }, query)
    }

    private var title: String {
        what == .song ? "Add a song" : "Add slides"
    }
    private var prompt: String {
        what == .song ? "Search songs and lyrics" : "Search slides and their words"
    }

    var body: some View {
        let found = Self.hits(store.presentations, kinds: what.kinds, query: query)
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Brand.font(13, .semibold))
            TextField(prompt, text: $query).textFieldStyle(.roundedBorder).focused($searching)
                // Return adds the first match, ready for the next search.
                .onSubmit { if let first = found.first?.presentation { add(first); query = "" } }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(found, id: \.presentation.id) { hit in
                        let p = hit.presentation
                        // The row adds; under the pointer it also offers the pencil and the bin at its right.
                        HStack(spacing: 2) {
                            Button { add(p) } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: Sidebar.icon(p)).font(.system(size: 12)).foregroundStyle(Brand.dim).frame(width: 16)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(p.name).font(Brand.font(13)).lineLimit(1)
                                        if let line = hit.line { Text(line).font(Brand.font(11)).foregroundStyle(Brand.dim).lineLimit(1) }
                                    }
                                    Spacer(minLength: 6)
                                    if what.kinds.count > 1 { Text(p.kind.title).font(Brand.font(10)).foregroundStyle(Brand.dim) }
                                    if inService.contains(p.id) {
                                        Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Brand.refresh)
                                    }
                                }
                                .padding(.vertical, 5).padding(.leading, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(inService.contains(p.id) ? "Add again" : "Add to this service")
                            if hovered == p.id {
                                Button { edit(p) } label: {
                                    Image(systemName: "pencil").font(.system(size: 12)).frame(width: 22, height: 22).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).foregroundStyle(Brand.dim).help("Edit slides")
                                Button {
                                    if let why = Self.cannotDelete(p) { refusal = why } else { deleting = p }
                                } label: {
                                    Image(systemName: "trash").font(.system(size: 12)).frame(width: 22, height: 22).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).foregroundStyle(Brand.dim).help("Delete from the library")
                            }
                        }
                        .padding(.trailing, 4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(hovered == p.id ? Brand.raised : Color.clear))
                        .onHover { inside in hovered = inside ? p.id : (hovered == p.id ? nil : hovered) }
                    }
                    if found.isEmpty {
                        Text(query.trimmingCharacters(in: .whitespaces).isEmpty ? "Nothing in the library yet." : "Nothing matches \"\(query.trimmingCharacters(in: .whitespaces))\".")
                            .font(Brand.font(12)).foregroundStyle(Brand.dim).padding(6)
                    }
                }
            }
            .frame(height: 260)
            Divider()
            HStack {
                switch what {
                case .song: Button("New song…") { makeNew(.song) }
                default:
                    Menu("New slides") {
                        ForEach(what.newKinds, id: \.self) { k in
                            Button { makeNew(k) } label: { Label(k.title, systemImage: k.icon) }
                        }
                    }
                    .fixedSize()
                }
                Spacer()
                Button("Done", action: done).keyboardShortcut(.cancelAction)
            }
        }
        .padding(12).frame(width: 340)
        .onAppear { searching = true }
        .confirmationDialog("Delete \(deleting?.name ?? "this")?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Delete", role: .destructive) {
                if let p = deleting { Self.delete(p) }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            let inside = deleting.map { Self.uses(of: $0, in: store.show.playlists) } ?? []
            Text((inside.isEmpty ? "" : "It is in \(inside.joined(separator: ", ")), and comes out of \(inside.count == 1 ? "it" : "them"). ")
                 + "It goes to the Mac's Trash, so it can be put back from there.")
        }
        .alert("It can't be deleted now", isPresented: Binding(get: { refusal != nil }, set: { if !$0 { refusal = nil } })) {
            Button("OK") { refusal = nil }
        } message: { Text(refusal ?? "") }
    }
}

/// The Service tab's picker for a picture or video: the media bin, narrowed as you type, each added with a
/// click as an item of its own, and a way to choose a file that isn't in the bin yet.
struct ServiceMediaPicker: View {
    var add: (MediaRef) -> Void
    var chooseFile: () -> Void
    var done: () -> Void
    var store = Store.shared
    @State private var query = ""
    @State private var hovered: UUID?
    @FocusState private var searching: Bool

    /// The bin's pictures and videos whose name holds the search, by name.
    static func matches(_ all: [MediaRef], query: String) -> [MediaRef] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return all.filter { ($0.kind == .image || $0.kind == .video) && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q)) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        let found = Self.matches(store.show.media, query: query)
        VStack(alignment: .leading, spacing: 8) {
            Text("Add a picture or video").font(Brand.font(13, .semibold))
            TextField("Search the media bin", text: $query).textFieldStyle(.roundedBorder).focused($searching)
                .onSubmit { if let first = found.first { add(first); query = "" } }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(found) { m in
                        Button { add(m) } label: {
                            HStack(spacing: 8) {
                                Group {
                                    if let still = AdjustedImages.shared.image(m, size: canvasSize, scale: 0.25) {
                                        Image(nsImage: still).resizable().aspectRatio(contentMode: .fill)
                                    } else { Color.black }
                                }
                                .frame(width: 48, height: 27).clipShape(RoundedRectangle(cornerRadius: 3))
                                Text(m.name).font(Brand.font(13)).lineLimit(1)
                                Spacer(minLength: 6)
                                Image(systemName: m.kind == .video ? "film" : "photo").font(.system(size: 11)).foregroundStyle(Brand.dim)
                            }
                            .padding(.vertical, 4).padding(.horizontal, 6)
                            .background(RoundedRectangle(cornerRadius: 5).fill(hovered == m.id ? Brand.raised : Color.clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { inside in hovered = inside ? m.id : (hovered == m.id ? nil : hovered) }
                        .help("Add to this service")
                    }
                    if found.isEmpty {
                        Text(query.trimmingCharacters(in: .whitespaces).isEmpty ? "The media bin has no pictures or videos yet." : "Nothing matches \"\(query.trimmingCharacters(in: .whitespaces))\".")
                            .font(Brand.font(12)).foregroundStyle(Brand.dim).padding(6)
                    }
                }
            }
            .frame(height: 260)
            Divider()
            HStack {
                Button("Choose a file…", action: chooseFile)
                Spacer()
                Button("Done", action: done).keyboardShortcut(.cancelAction)
            }
        }
        .padding(12).frame(width: 340)
        .onAppear { searching = true }
    }
}

/// The Service tab's prompt for a header or a placeholder: its name, typed or picked from the ones in use,
/// before it goes in.
struct ServiceNamePrompt: View {
    var what: ServiceAdd
    var suggestions: [String]
    var add: (String) -> Void
    var cancel: () -> Void
    @State private var name = ""
    @FocusState private var typing: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(what == .header ? "Add a header" : UIState.shared.simpleEditing ? "Add an empty slot" : "Add a placeholder").font(Brand.font(13, .semibold))
            TextField(what == .header ? "Header name" : "What goes here later", text: $name)
                .textFieldStyle(.roundedBorder).focused($typing)
                .onSubmit { if !trimmed.isEmpty { add(trimmed) } }
            if !suggestions.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], alignment: .leading, spacing: 6) {
                    ForEach(suggestions, id: \.self) { s in
                        Button(s) { add(s) }.buttonStyle(.link).lineLimit(1)
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
                Button("Add") { add(trimmed) }.keyboardShortcut(.defaultAction).disabled(trimmed.isEmpty)
            }
        }
        .padding(12).frame(width: 300)
        .onAppear { typing = true }
    }
}

/// A row picked in the Library: a playlist or a presentation.
enum LibraryPick: Hashable { case presentation(UUID), playlist(UUID) }

/// What the Library does to several picked rows at once.
@MainActor
enum LibraryPicks {
    static var store: Store { Store.shared }

    /// The picked playlists in Library order and presentations by name, not the order they were clicked.
    static func resolve(_ items: Set<LibraryPick>) -> (playlists: [Playlist], presentations: [Presentation]) {
        var pls: [Playlist] = [], ps: [Presentation] = []
        for i in items {
            switch i {
            case .playlist(let id): if let pl = store.playlist(id) { pls.append(pl) }
            case .presentation(let id): if let p = store.presentation(id) { ps.append(p) }
            }
        }
        let order = store.show.playlists.map(\.id)
        pls.sort { (order.firstIndex(of: $0.id) ?? 0) < (order.firstIndex(of: $1.id) ?? 0) }
        ps.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return (pls, ps)
    }

    static func duplicate(_ pls: [Playlist]) {
        let copies = pls.map { pl in
            var c = pl; c.id = UUID(); c.name += " copy"; c.directorSetlistID = nil
            c.items = c.items.map { var i = $0; i.id = UUID(); return i }
            return c
        }
        store.editShow { $0.playlists += copies }
    }

    /// One new playlist holding the picked ones in order, each under a header
    /// with its name unless it starts with a header of its own. Returns its id.
    @discardableResult static func combine(_ pls: [Playlist]) -> UUID {
        var c = Playlist(name: LibraryBundle.unique("Combined", taken: Set(store.show.playlists.map { $0.name.lowercased() })), date: Date())
        for pl in pls {
            if pl.items.first?.isHeader != true { c.items.append(PlaylistItem(kind: .header(pl.name))) }
            c.items += pl.items.map { var i = $0; i.id = UUID(); return i }
        }
        store.editShow { $0.playlists.append(c) }
        return c.id
    }

    /// Playlists are removed (their songs stay); presentations go to the Trash and out of every playlist.
    static func delete(_ items: Set<LibraryPick>) {
        let ui = UIState.shared
        let (pls, ps) = resolve(items)
        let gone = Set(pls.map(\.id))
        if ps.contains(where: { $0.id == ui.presentationID }) || pls.contains(where: { $0.id == ui.playlistID }) {
            guard DraftExit.allow() else { return }
        }
        if !gone.isEmpty {
            store.editShow { $0.playlists.removeAll { gone.contains($0.id) } }
            if let id = ui.playlistID, gone.contains(id) { ui.playlistID = nil; ui.itemIndex = nil }
        }
        for p in ps {
            if ui.presentationID == p.id { ui.presentationID = nil }
            store.delete(p.id)
        }
    }
}
