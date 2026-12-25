import SwiftUI

extension EditItems {
    /// Another picture or video in an item's place. It keeps its place, the name given to it, and for a video its
    /// sound and what it does at the end. The screens keep what they show, and Undo puts the old one back.
    @discardableResult
    static func swap(_ item: UUID, in playlist: UUID, to media: MediaRef) -> Bool {
        guard UIState.shared.allows(.editPlaylist) else { return false }
        var m = media
        m.id = UUID()
        store.endTyping()
        guard Store.byHand({ ServiceItems.swap(item, in: playlist, toMedia: m) }) else { return false }
        EditSlides.keep([media])
        return true
    }

    /// Changes how a picture or video in the service plays or looks.
    static func setMedia(_ item: UUID, in playlist: UUID, _ body: (inout MediaRef) -> Void) {
        store.endTyping()
        change(item, in: playlist) { i in
            guard case .media(var m) = i.kind else { return }
            body(&m)
            i.kind = .media(m)
        }
    }

    /// What a video does when it ends. Stopping and starting again are the video's own; the other two are kept with
    /// its other changes.
    static func setEnding(_ item: UUID, in playlist: UUID, _ end: MediaAdjust.End) {
        setMedia(item, in: playlist) { m in
            var a = m.adjust ?? MediaAdjust()
            a.end = end == .loop || end == .hold ? nil : end
            m.loop = end == .loop
            m.adjust = a.isPlain ? nil : a
        }
    }

    /// How loud a video starts, 0 to 1. All the way down is its sound off, and On then goes back to what it was.
    static func setVolume(_ item: UUID, in playlist: UUID, _ v: Double) {
        guard v.isFinite else { return }
        setMedia(item, in: playlist) { m in
            m.muted = VideoVolume.silent(v)
            guard !m.muted else { return }
            var a = m.adjust ?? MediaAdjust()
            a.volume = min(1, (v * 100).rounded() / 100)
            m.adjust = a.isPlain ? nil : a
        }
    }

    /// The picture or video whose page is open in the middle, which one pressed on the right takes the place of.
    static var openMedia: (playlist: UUID, item: UUID, name: String)? {
        let ui = UIState.shared
        guard ui.simpleEditing, ui.sidebar == .playlists, !ui.editing, let pl = store.playlist(ui.playlistID), !pl.items.contains(where: { $0.id == ui.addTarget }),
              let id = Sidebar.selectedItem(in: pl, ui), let item = pl.items.first(where: { $0.id == id }), ServiceItems.hasPanel(item),
              case .media = item.kind else { return nil }
        return (pl.id, id, store.itemName(item))
    }

    /// Asks for files, and gives back the pictures and videos among them.
    static func chooseFiles(several: Bool) -> [MediaRef] {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = several
        panel.allowedContentTypes = [.image, .movie]
        guard panel.runModal() == .OK else { return [] }
        let left = unusable(panel.urls)
        if !left.isEmpty {
            let a = NSAlert()
            a.messageText = left.count == 1 ? "“\(left[0])” can’t be used" : "\(left.count) files can’t be used"
            a.informativeText = (left.count == 1 ? "" : left.joined(separator: "\n") + "\n\n")
                + "Save it as a JPEG or PNG picture, or an MP4 or MOV video, and choose it again."
            a.runModal()
        }
        return panel.urls.compactMap { MediaLibrary.ref($0.path) }.filter { $0.kind == .image || $0.kind == .video }
    }

    /// The names of the files that are not a kind of picture or video the app shows.
    static func unusable(_ files: [URL]) -> [String] {
        files.filter { url in MediaRef.from(url: url).map { $0.kind != .image && $0.kind != .video } ?? true }.map(\.lastPathComponent)
    }
}

/// A picture or video in Edit: a large look at it, its name in the list, how it plays, and swapping it.
struct EditMediaPage: View {
    var playlist: UUID
    var item: UUID
    var media: MediaRef
    var store = Store.shared
    var ui = UIState.shared
    @State private var renaming = false
    @State private var adjusting = false
    @State private var targeted = false
    @State private var draft = ""
    @FocusState private var naming: Bool

    private var name: String { store.playlist(playlist)?.items.first { $0.id == item }.map(store.itemName) ?? media.shortName }
    private var isVideo: Bool { media.kind == .video }

    var body: some View {
        // The picture is as large as the space allows, so the space is measured from outside it.
        GeometryReader { geo in page(geo.size) }
            .background(Signal.bg)
            .sheet(isPresented: $adjusting) { MediaEditorSheet(media: binding) }
            .onDisappear { store.endTyping() }
    }

    private func page(_ size: CGSize) -> some View {
        VStack(spacing: 0) {
            EditPageHeader(icon: Sidebar.icon(media.kind), name: name, about: about, narrow: size.width < 700, playlist: playlist, item: item,
                           renaming: $renaming, rename: { EditItems.rename(item, in: playlist, to: $0) }) {}
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if ServiceItems.isLive(item, in: playlist) { onScreens }
                    // As large as leaves the answers under it in view.
                    let wide = max(240, min(800, size.width - 40, (size.height - 60 - 330) * 16 / 9))
                    EditPreview(media: media)
                        .frame(width: wide, height: wide * 9 / 16)
                        .clipShape(RoundedRectangle(cornerRadius: Signal.rMD))
                        .overlay(RoundedRectangle(cornerRadius: Signal.rMD).strokeBorder(targeted ? Signal.accent : Signal.line, lineWidth: targeted ? 3 : 1))
                        .dropDestination(for: ServiceDrop.self) { dropped, _ in
                            guard let m = dropped.compactMap(\.media).first(where: { $0.kind == .image || $0.kind == .video }) else { return false }
                            return EditItems.swap(item, in: playlist, to: m)
                        } isTargeted: { targeted = $0 }
                        .frame(maxWidth: .infinity)
                    line("Name in the list", narrow: size.width < 700) { nameBox }
                    if isVideo {
                        line("When it ends", narrow: size.width < 700) { ending }
                        line("Sound", narrow: size.width < 700) {
                            EditChoice(items: [(true, "On"), (false, "Off")], selection: !media.muted) { on in
                                EditItems.setMedia(item, in: playlist) { $0.muted = !on }
                            }
                            if !media.muted {
                                VideoVolume(level: media.adjust?.volume ?? 1, width: size.width < 700 ? 90 : 140) { EditItems.setVolume(item, in: playlist, $0) }
                                    .padding(.leading, 6)
                            }
                            hint("This page never plays its sound")
                        }
                    }
                    Hairline()
                    line("Swap it", narrow: size.width < 700) {
                        EditButton("Choose a file", icon: "folder") {
                            if let m = EditItems.chooseFiles(several: false).first { EditItems.swap(item, in: playlist, to: m) }
                        }
                        // With a heading or an empty slot picked, one pressed on the right goes there instead.
                        hint(EditItems.openMedia == nil ? "or drop a file on the picture" : "or press one on the right, or drop a file on the picture")
                    }
                    line("How it looks", narrow: size.width < 700) {
                        EditButton(isVideo ? "Trim, size, colour and speed" : "Size, place and colour", icon: "slider.horizontal.3") { adjusting = true }
                    }
                }
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 24)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
    }

    private var about: String {
        guard isVideo else { return "Picture" }
        return "Video" + (MediaLibrary.shared.duration(media).map { ", " + MediaLibrary.time($0) } ?? "")
    }

    private var onScreens: some View {
        HStack(spacing: 10) {
            Circle().fill(ScreenUse.liveInk).frame(width: 8, height: 8)
            (Text("On the screens now").font(Signal.sans(13, .bold)).foregroundColor(Signal.ink)
             + Text("  What you change here shows the next time you press it.").font(Signal.sans(13)).foregroundColor(Signal.inkMuted))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).frame(minHeight: 40)
        .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(Signal.surfaceHeader))
        .overlay(RoundedRectangle(cornerRadius: Signal.rMD).strokeBorder(ScreenUse.liveInk.opacity(0.5)))
    }

    private func line<C: View>(_ title: String, narrow: Bool, @ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: 10) {
            Text(title).font(Signal.sans(14, .bold)).foregroundStyle(Signal.ink).frame(width: narrow ? 116 : 150, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
        .frame(minHeight: 36)
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(Signal.sans(13)).foregroundStyle(Signal.inkMuted).lineLimit(2).padding(.leading, 6)
    }

    /// Typed straight into the list on the left, one step for Undo each time it is typed in.
    private var nameBox: some View {
        HStack(spacing: 10) {
            TextField("Name in the list", text: $draft, prompt: Text(media.shortName))
                .textFieldStyle(.plain).font(Signal.sans(14)).focused($naming)
                .padding(.horizontal, 12).frame(maxWidth: 340).frame(height: 36)
                .background(RoundedRectangle(cornerRadius: Signal.rMD).fill(Signal.surfaceHeader))
                .overlay(RoundedRectangle(cornerRadius: Signal.rMD).strokeBorder(naming ? Signal.accent : Signal.lineStrong, lineWidth: naming ? 2 : 1))
                .onSubmit { naming = false }
                .onAppear { draft = name }
                .onChange(of: draft) { _, new in
                    guard naming else { return }
                    store.typing(in: "name \(item)") { EditItems.rename(item, in: playlist, to: new) }
                }
                .onChange(of: name) { _, now in
                    if !naming || draft.trimmingCharacters(in: .whitespacesAndNewlines) != now && !draft.trimmingCharacters(in: .whitespaces).isEmpty { draft = now }
                }
                .onChange(of: naming) { _, on in if !on { store.endTyping(); draft = name } }
            hint("The file keeps its own name")
        }
    }

    @ViewBuilder private var ending: some View {
        let end = media.endBehavior
        EditChoice(items: [(MediaAdjust.End.hold, "Stop on the last picture"), (.loop, "Start again")], selection: end) { EditItems.setEnding(item, in: playlist, $0) }
        if end == .clear || end == .next { EditButton(Self.other(end), on: true) {} }
        Menu {
            ForEach([MediaAdjust.End.clear, .next]) { e in Button(Self.other(e)) { EditItems.setEnding(item, in: playlist, e) } }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).foregroundStyle(Signal.inkMuted).frame(width: 28, height: 34).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Other endings").accessibilityLabel("Other endings")
    }

    static func other(_ e: MediaAdjust.End) -> String { e == .clear ? "Go to black" : "Go on to the next item" }

    /// The item's media for its settings: found by the item's id, as the service may have changed since this was drawn.
    private var binding: Binding<MediaRef> {
        let first = media, playlist = playlist, item = item
        return Binding(get: {
            if case .media(let m)? = Store.shared.playlist(playlist)?.items.first(where: { $0.id == item })?.kind { return m }
            return first
        }, set: { v in EditItems.setMedia(item, in: playlist) { $0 = v } })
    }
}

/// A look at a picture or video, never on the screens and never heard. A video is read only once it is played.
struct EditPreview: View {
    var media: MediaRef
    @State private var preview: PreviewPlayer?

    private var from: Double { media.adjust?.inPoint ?? 0 }
    private var length: Double { max(0, (media.adjust?.outPoint ?? MediaLibrary.shared.duration(media) ?? 0) - from) }
    private var at: Double { min(length, max(0, (preview?.time ?? from) - from)) }

    var body: some View {
        let _ = ReplacedFiles.shared.turn
        ZStack {
            Color.black
            if let preview { PlayerView(player: preview.player) }
            else if MediaCheck.isMissing(media) {
                Label("This file can’t be found", systemImage: "exclamationmark.triangle.fill").font(Signal.sans(14)).foregroundStyle(Signal.warning)
            } else if let still = AdjustedImages.shared.image(media, size: canvasSize, scale: 0.5) {
                Image(nsImage: still).resizable().aspectRatio(contentMode: .fit)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if media.kind == .video { play() } }
        .overlay(alignment: .bottom) { if media.kind == .video, !MediaCheck.isMissing(media) { controls } }
        .onChange(of: media) { _, _ in close() }
        .onChange(of: preview?.time) { _, _ in
            // It stops where the video would end, ready to play again.
            if let p = preview, p.playing, length > 0, at >= length - 0.06 { p.toggle(); p.seek(from) }
        }
        .onDisappear { close() }
    }

    private var controls: some View {
        HStack(spacing: 14) {
            Button { play() } label: {
                Image(systemName: preview?.playing == true ? "pause.fill" : "play.fill").font(.system(size: 15)).frame(width: 20, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(preview?.playing == true ? "Pause" : "Play it here only").accessibilityLabel(preview?.playing == true ? "Pause" : "Play")
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.35)).frame(height: 4)
                    Capsule().fill(.white).frame(width: length > 0 ? geo.size.width * at / length : 0, height: 4)
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    ready().seek(from + length * min(1, max(0, v.location.x / max(1, geo.size.width))))
                })
            }
            .frame(height: 28)
            .accessibilityElement().accessibilityLabel("Position").accessibilityValue(MediaLibrary.time(at))
            .accessibilityAdjustableAction { d in ready().seek(from + min(length, max(0, at + (d == .increment ? 5 : -5)))) }
            Text("\(MediaLibrary.time(at)) of \(MediaLibrary.time(length))").font(Signal.sans(13, .semibold)).monospacedDigit().fixedSize()
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16).padding(.bottom, 8).padding(.top, 20)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
    }

    private func play() { ready().toggle() }

    private func ready() -> PreviewPlayer {
        if let preview { return preview }
        let p = PreviewPlayer()
        p.load(media, media.adjust ?? MediaAdjust(), size: canvasSize)
        preview = p
        return p
    }

    private func close() { preview?.stop(); preview = nil }
}
