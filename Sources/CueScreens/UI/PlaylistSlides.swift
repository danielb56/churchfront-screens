import SwiftUI

/// A playlist's slides in one scroll, item after item, as a run sheet:
/// scroll down through the whole service instead of picking each item to see
/// its slides. Headers sit between the presentations; placeholders are left out.
/// Picking an item in the sidebar or the service timeline scrolls to it, and
/// the view follows the live slide.
struct PlaylistSlides: View {
    var playlistID: UUID
    @Bindable var ui = UIState.shared
    var store = Store.shared
    var live = Live.shared
    @State private var columns = 0
    /// The slides to a line there is room for now.
    @State private var fits = 0
    @State private var rows = DrawnRows()
    /// The live slide the view last followed, by its item and not the item's place, which changes as the service does.
    @State private var followed: (item: UUID, slide: Int)?

    var body: some View {
        if let pl = store.playlist(playlistID) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        // Placeholders stay in the sidebar and timeline, where they're
                        // filled; here they'd only be empty space.
                        // Nothing is drawn until the width is known, so the rows are only ever laid out once.
                        ForEach(columns == 0 ? [] : Array(pl.items.enumerated()).filter { !$0.element.isPlaceholder }, id: \.element.id) { i, item in
                            row(pl, i, item).background { RowMark(item: item.id, rows: rows) }.id(item.id)
                        }
                        if pl.items.isEmpty {
                            Text(ui.simpleEditing ? "Nothing in this service yet. Press + beside a song on the right to add it." : "This playlist is empty")
                                .font(Signal.bodySm).foregroundStyle(Signal.inkSubtle).padding(24)
                        }
                    }
                    .padding(.bottom, 24)
                    // A lazy stack goes on believing the row heights it measured, so with another number of slides
                    // to a line every jump after it landed somewhere else. It starts afresh instead.
                    .id(columns)
                }
                .onGeometryChange(for: Int.self) { max(1, Int(($0.size.width - 14) / (ui.thumbSize + 14))) } action: { n in
                    fits = n
                    // Another mode opens at the usual widths and is given the dragged ones a moment later. The rows wait
                    // for those, so the live slide is there from the first and not travelled to.
                    if columns > 0 || !SidebarWidth.settling { columns = n }
                    else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { columns = fits } }
                }
                .onChange(of: columns) { was, _ in
                    guard was > 0 else { opened(pl, proxy); return }
                    if let c = liveCell(pl) { toCell(proxy, c) }
                    else if let i = live.place.flatMap({ $0.playlist == pl.id ? $0.index : nil }) ?? ui.itemIndex, pl.items.indices.contains(i) { settle(proxy, pl.items[i].id, .top) }
                }
                .onChange(of: ui.playlistScrollTick) { _, _ in
                    guard let id = ui.playlistScroll else { return }
                    settle(proxy, id, .top)
                    ui.playlistScroll = nil
                }
                .onChange(of: live.slide) { _, _ in
                    // Stepping through a song moves the view only when the live slide
                    // leaves it; a jump to a section not yet drawn goes there first.
                    // Only for the slide that is still live. Fast Next presses left these
                    // checks a step behind: the anchor had handled the newer slide, so the stale
                    // one jumped the view back to the top of the song (first Sunday).
                    // Off, it is forgotten: put on again (Back after Clear all) it is brought into view like any other.
                    guard let cue = live.slide, liveCell(pl) != nil, let i = cue.itemIndex else { LiveFollow.handled = nil; followed = nil; return }
                    // The service was reordered around it: the same slide is on, so the view stays where the operator has it.
                    let same = followed?.item == pl.items[i].id && followed?.slide == cue.index
                    followed = (pl.items[i].id, cue.index)
                    if same { LiveFollow.handled = AnyHashable(cue); return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        guard live.slide == cue, LiveFollow.handled != AnyHashable(cue), let c = liveCell(pl) else { return }
                        toCell(proxy, c)
                    }
                }
                .onChange(of: live.place) { _, at in
                    // A picture or video that goes on is followed too, so Next onto one never leaves the last song in view.
                    guard let at, live.slide == nil, at.playlist == pl.id, !ui.simpleEditing, pl.items.indices.contains(at.index) else { return }
                    let row = pl.items[at.index].id
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                        guard live.slide == nil, live.place == at, LiveFollow.handled != AnyHashable(at) else { return }
                        // A sound and an announcement have no live cell to look for: their row is gone to, and that is all.
                        guard case .media(let m) = pl.items[at.index].kind, MediaThumb.shows(m.kind) else {
                            settle(proxy, row, .top) { live.slide == nil && live.place == at }
                            return
                        }
                        toCell(proxy, (row, row), of: at) { live.slide == nil && live.place == at }
                    }
                }
            }
        }
    }

    /// Opening the playlist, or back from the editor or another mode, once the width is known and the rows can be laid
    /// out: the item just picked (a click that closed the editor used to land on the live slide instead), else the live
    /// slide when it's in this playlist, else where the operator was.
    private func opened(_ pl: Playlist, _ proxy: ScrollViewProxy) {
        if liveCell(pl) != nil, let cue = live.slide, let i = cue.itemIndex { followed = (pl.items[i].id, cue.index) }
        if let id = ui.playlistScroll, pl.items.contains(where: { $0.id == id }) { settle(proxy, id, .top) }
        else if let c = liveCell(pl) { toCell(proxy, c) }
        else if let i = live.place.flatMap({ $0.playlist == pl.id ? $0.index : nil }) ?? ui.itemIndex, pl.items.indices.contains(i) { settle(proxy, pl.items[i].id, .top) }
        ui.playlistScroll = nil
    }

    /// The live slide, when it went live from this playlist: its item's row
    /// and its own cell inside that row.
    private func liveCell(_ pl: Playlist) -> (row: UUID, cell: String)? {
        guard let cue = live.slide, cue.playlistID == pl.id, let i = cue.itemIndex, pl.items.indices.contains(i),
              let p = store.presentation(cue.presentationID) else { return nil }
        let order = p.ordered()
        return order.indices.contains(cue.index) ? (pl.items[i].id, "\(i)-\(order[cue.index].id)") : nil
    }

    /// A slide's cell only exists once its section is drawn, so go to the
    /// section first, then to the slide.
    private func toCell(_ proxy: ScrollViewProxy, _ c: (row: UUID, cell: String)) {
        let cue = live.slide
        toCell(proxy, c, of: cue.map(AnyHashable.init)) { live.slide == cue }
    }

    private func toCell<Cell: Hashable>(_ proxy: ScrollViewProxy, _ c: (row: UUID, cell: Cell), of target: AnyHashable?, while isOn: @escaping () -> Bool) {
        proxy.scrollTo(c.row, anchor: .top)
        // Once the section is drawn, center the slide. A jump lands short, or goes nowhere, while the rows it passes
        // settle their heights. So this looks where the live cell really is until that is on show twice running, and
        // when two asks haven't brought it, pages there. It stops when something else goes live, which follows
        // itself, and after a second or two whatever happens.
        func pass(_ n: Int, settled: Bool) {
            DispatchQueue.main.asyncAfter(deadline: .now() + (n < 3 ? 0.1 : 0.02)) {
                guard isOn(), n < 90 else { return }
                let shown = LiveFollow.isShown(target)
                if shown, settled { return }
                if !shown {
                    if LiveFollow.anchorFor == target, let v = LiveFollow.anchor, v.window != nil { _ = LiveFollow.bringIntoView(v) }
                    else if n < 2 { proxy.scrollTo(c.row, anchor: .top); proxy.scrollTo(c.cell, anchor: .center) }
                    else { rows.step(to: c.row, in: store.playlist(playlistID)?.items.map(\.id) ?? [], part: part(of: c.row)) }
                }
                pass(n + 1, settled: shown)
            }
        }
        pass(0, settled: false)
    }

    /// How far down its row the live slide sits, from 0 to 1.
    private func part(of row: UUID) -> CGFloat {
        guard let cue = live.slide, let n = store.presentation(cue.presentationID)?.ordered().count, n > 0 else { return 0 }
        return CGFloat(cue.index) / CGFloat(n)
    }

    /// A lazy stack only knows the height of rows it has drawn, so a jump to a
    /// far section lands short. Scrolling again once those rows are drawn
    /// settles on the exact spot.
    private func settle<ID: Hashable>(_ proxy: ScrollViewProxy, _ id: ID, _ anchor: UnitPoint, while isOn: @escaping () -> Bool = { true }) {
        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: anchor) }
        for delay in [0.15, 0.4] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { if isOn() { proxy.scrollTo(id, anchor: anchor) } }
        }
    }

    @ViewBuilder private func row(_ pl: Playlist, _ i: Int, _ item: PlaylistItem) -> some View {
        switch item.kind {
        case .presentation(let pid):
            SlideGrid(presentationID: pid, playlistID: pl.id, item: i)
        case .header(let name):
            Text(name).font(Signal.sans(13, .bold))
                .foregroundStyle(item.color?.textOn ?? Signal.inkMuted)
                .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .background(item.color?.color ?? Signal.surfaceHeader)
        case .placeholder:
            EmptyView()
        case .media(let m):
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: m.kind == .audio ? "waveform" : Sidebar.icon(m.kind)).foregroundStyle(Signal.inkMuted)
                    Text(store.itemName(item)).font(Signal.sans(13, .semibold))
                    Spacer()
                    if ui.simpleEditing {
                        if ServiceItems.hasPanel(item) {
                            PillButton(title: "Edit", height: 24) { ServiceItems.openPanel(item.id, in: pl.id) }
                                .help("Swap or edit")
                        }
                    } else {
                        let on = live.itemOnAir(i, in: pl)
                        PillButton(title: on ? "Playing" : "Play", active: on, quiet: true, height: 24) { live.perform(.triggerPlaylistItem(playlist: pl.id, item: i, slide: 0)) }
                    }
                }
                .padding(.horizontal, 14).frame(minHeight: 40)
                if MediaThumb.shows(m.kind) {
                    // The picture or video itself, in the slide grid's own columns so it is the size of the
                    // slides around it. A click plays it, as a click on a slide shows the slide.
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: ui.thumbSize), spacing: 14)], spacing: 16) {
                        MediaThumb(media: m, isLive: live.media?.path == m.path) {
                            if ui.simpleEditing { ServiceItems.openPanel(item.id, in: pl.id) }
                            else if ui.allows(.fireSlides) { live.perform(.triggerPlaylistItem(playlist: pl.id, item: i, slide: 0)) }
                        }
                        .followsLive(!ui.simpleEditing && live.slide == nil && live.itemOnAir(i, in: pl) ? live.place.map(AnyHashable.init) : nil)
                    }
                    .padding(.horizontal, 14).padding(.bottom, 14)
                }
            }
            .overlay(alignment: .bottom) { Hairline() }
        }
    }
}

/// A service's picture or video as a thumbnail, drawn as a slide's is, so a run sheet shows what each item
/// looks like and not only its file's name. A video is its still frame, read off the main thread first.
struct MediaThumb: View {
    var media: MediaRef
    var isLive: Bool
    var play: () -> Void
    @State private var hovering = false

    /// Everything that has a picture gets a thumbnail. A sound has none.
    static func shows(_ kind: MediaKind) -> Bool { kind != .audio }

    var body: some View {
        let missing = MediaCheck.isMissing(media)
        CanvasFit(transparent: true) {
            if missing {
                Color(white: 0.08)
            } else {
                SlideMediaStill(media: media).environment(\.isThumbnail, true)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .overlay {
            if missing {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 22)).foregroundStyle(Signal.warning)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !missing, media.kind == .video {
                Image(systemName: "film").font(.system(size: 9)).foregroundStyle(.white.opacity(0.8)).padding(5)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 5)
            .stroke(isLive ? ScreenUse.liveInk : (hovering ? Signal.lineStrong : Signal.line), lineWidth: isLive ? 2 : 1)
            .padding(-2))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { play() }
        .help(missing ? "Missing file" : UIState.shared.simpleEditing ? "Swap or edit" : "Play")
    }
}

extension PlaylistItem {
    var isPlaceholder: Bool { if case .placeholder = kind { return true } else { return false } }
    var isHeader: Bool { if case .header = kind { return true } else { return false } }
}

/// Where a run sheet's drawn rows really are, asked of AppKit, for a jump the lazy stack got wrong.
@MainActor private final class DrawnRows {
    private struct Mark { weak var view: NSView? }
    private var marks: [UUID: Mark] = [:]

    func mark(_ item: UUID, _ v: NSView) { marks[item] = Mark(view: v) }
    private func view(_ item: UUID) -> NSView? { marks[item]?.view.flatMap { $0.window == nil ? nil : $0 } }

    /// One step towards a row: to the right part of it once it is drawn, or most of a page nearer to it.
    func step(to row: UUID, in items: [UUID], part: CGFloat) {
        let drawn = items.indices.filter { view(items[$0]) != nil }
        guard let at = items.firstIndex(of: row), let first = drawn.first, let any = view(items[first]),
              let sv = any.enclosingScrollView else { return }
        let clip = sv.contentView, page = clip.bounds.height
        var y = clip.bounds.minY
        if let v = view(row) {
            let r = v.convert(v.bounds, to: clip)
            y = r.minY + r.height * part - page * 0.3
        } else {
            y += page * (at < first ? -0.9 : 0.9)
        }
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: max(0, min((sv.documentView?.frame.height ?? page) - page, y))))
        sv.reflectScrolledClipView(clip)
    }
}

private struct RowMark: NSViewRepresentable {
    var item: UUID
    var rows: DrawnRows
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ v: NSView, context: Context) { rows.mark(item, v) }
}
