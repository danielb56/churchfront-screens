import AVFoundation
import SwiftUI

/// Edit how a picture or video is shown: fit, zoom and position (drag
/// the preview), flip, color and blur, and for video the in and out points,
/// speed, volume and what happens at the end. Changes apply on Done.
struct MediaEditorSheet: View {
    @Binding var media: MediaRef
    /// The box size when the media is placed on a slide; nil is full screen.
    var placedSize: CGSize? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var draft = MediaAdjust()
    @State private var muted = false
    @State private var preview = PreviewPlayer()
    @State private var dragStart: CGPoint?
    @State private var sizeStart: CGSize?

    private var frameSize: CGSize { placedSize ?? canvasSize }
    private var isVideo: Bool { media.kind == .video }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Edit media").font(Signal.sans(18, .bold))
                    Text(media.name).font(Signal.sans(12)).foregroundStyle(Signal.inkMuted)
                }
                Spacer()
                Button("Reset all") { draft = MediaAdjust(); if isVideo { draft.end = media.loop ? .loop : .hold } }
            }
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 8) {
                    previewPane
                    if isVideo { transport }
                }
                .frame(width: 520)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        pictureControls
                        colorControls
                        if isVideo { playbackControls }
                    }
                    .padding(.trailing, 6)
                }
                .frame(width: 330)
            }
            HStack {
                Text("Drag the picture to move it. Drag the round corner to size it.").font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Done") {
                    var m = media
                    m.adjust = draft.isPlain ? nil : draft
                    m.muted = muted
                    if isVideo { m.loop = (draft.end ?? (media.loop ? .loop : .hold)) == .loop }
                    media = m
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 900, height: 620)
        .onAppear {
            draft = media.adjust ?? MediaAdjust()
            muted = media.muted
            if isVideo { preview.load(media, draft, size: frameSize) }
        }
        .onChange(of: draft) { _, d in if isVideo { preview.update(d, size: frameSize) } }
        .onDisappear { preview.stop() }
    }

    // MARK: Preview

    private var previewPane: some View {
        let aspect = frameSize.width / max(1, frameSize.height)
        return GeometryReader { geo in
            let scale = geo.size.width / frameSize.width
            ZStack {
                Checkerboard()
                if isVideo {
                    PlayerView(player: preview.player)
                } else if let img = AdjustedImages.shared.image(MediaRef(path: media.path, kind: media.kind, adjust: draft),
                                                                size: frameSize, scale: min(1, 700 / frameSize.width), passing: true) {
                    Image(nsImage: img).resizable()
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture().onChanged { v in
                if dragStart == nil { dragStart = CGPoint(x: draft.offsetX, y: draft.offsetY) }
                draft.offsetX = (dragStart?.x ?? 0) + v.translation.width / scale
                draft.offsetY = (dragStart?.y ?? 0) + v.translation.height / scale
            }.onEnded { _ in dragStart = nil })
            .overlay(alignment: .topLeading) { sizeFrame(scale: scale, previewSize: geo.size) }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Signal.rSM))
        .overlay(RoundedRectangle(cornerRadius: Signal.rSM).stroke(Signal.line))
    }

    /// The picture's outline with a corner to drag, shown for every fit so there is always a box to size it by.
    /// Dragging the corner switches to Custom from the size shown. Width and height change apart (no ratio
    /// kept); the picture stays centered on its position, so the corner grows it both ways.
    private func sizeFrame(scale: CGFloat, previewSize: CGSize) -> some View {
        let z = max(0.05, draft.zoom)
        let shown = shownSize()
        let w = shown.width * z * scale, h = shown.height * z * scale
        let cx = (frameSize.width / 2 + draft.offsetX) * scale, cy = (frameSize.height / 2 + draft.offsetY) * scale
        // Clamp only the handle's drawn position so the 14 pt circle stays reachable inside the preview.
        let hx = min(max(0, previewSize.width - 14), max(0, cx + w / 2 - 7))
        let hy = min(max(0, previewSize.height - 14), max(0, cy + h / 2 - 7))
        return ZStack(alignment: .topLeading) {
            Rectangle().strokeBorder(Signal.accent, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .frame(width: max(1, w), height: max(1, h))
                .offset(x: cx - w / 2, y: cy - h / 2)
                .allowsHitTesting(false)
            Circle().fill(Signal.accent).frame(width: 14, height: 14)
                .overlay(Circle().stroke(.white, lineWidth: 1.5))
                .offset(x: hx, y: hy)
                .highPriorityGesture(DragGesture().onChanged { v in
                    if sizeStart == nil {
                        if draft.scaling != .custom {
                            let start = MediaAdjust.fittedSize(shown, for: frameSize)
                            draft.width = start.width
                            draft.height = start.height
                            draft.scaling = .custom
                        }
                        sizeStart = CGSize(width: draft.width, height: draft.height)
                    }
                    let s0 = sizeStart ?? CGSize(width: draft.width, height: draft.height)
                    let rw = (s0.width + 2 * v.translation.width / (scale * z)).rounded()
                    let rh = (s0.height + 2 * v.translation.height / (scale * z)).rounded()
                    let clamped = MediaAdjust.clampedSize(CGSize(width: rw, height: rh), for: frameSize)
                    draft.width = clamped.width
                    draft.height = clamped.height
                }.onEnded { _ in sizeStart = nil })
                .help("Drag to set the width and height")
        }
    }

    /// The picture's own shape fitted to the frame, where Custom starts.
    private func fittedSize() -> CGSize {
        Self.shownSize(.fit, natural: naturalSize(), frame: frameSize, custom: .zero)
    }

    /// The size the picture is drawn at before zoom, in frame points, for the outline.
    private func shownSize() -> CGSize {
        Self.shownSize(draft.scaling, natural: naturalSize(), frame: frameSize, custom: CGSize(width: draft.width, height: draft.height))
    }

    private func naturalSize() -> CGSize {
        if media.kind == .image, let img = ImageCache.shared.image(media.path), img.size.width > 0, img.size.height > 0 {
            return img.size
        } else if isVideo, let s = preview.naturalSize, s.width > 0, s.height > 0 {
            return s
        }
        return CGSize(width: 16, height: 9)
    }

    /// How big each fit draws a picture of `natural` shape in `frame`, matching `MediaFilter.apply`.
    nonisolated static func shownSize(_ scaling: MediaAdjust.Scaling, natural: CGSize, frame: CGSize, custom: CGSize) -> CGSize {
        let kx = frame.width / max(1, natural.width), ky = frame.height / max(1, natural.height)
        switch scaling {
        case .fit: let k = min(kx, ky); return CGSize(width: (natural.width * k).rounded(), height: (natural.height * k).rounded())
        case .fill: let k = max(kx, ky); return CGSize(width: (natural.width * k).rounded(), height: (natural.height * k).rounded())
        case .stretch: return frame
        case .custom: return custom
        }
    }

    private var transport: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Button { preview.toggle() } label: { Image(systemName: preview.playing ? "pause.fill" : "play.fill") }
                    .buttonStyle(.plain).frame(width: 20)
                    .help(preview.playing ? "Pause the preview" : "Play the preview")
                Slider(value: Binding(get: { preview.time }, set: { preview.seek($0) }), in: 0...max(0.1, preview.duration))
                Text(time(preview.time) + " / " + time(preview.duration)).font(Signal.mono(11)).foregroundStyle(Signal.inkMuted)
            }
            HStack(spacing: 10) {
                Button("Set in here") { draft.inPoint = preview.time; if let o = draft.outPoint, o <= draft.inPoint { draft.outPoint = nil } }
                Button("Set out here") { if preview.time > draft.inPoint + 0.1 { draft.outPoint = preview.time } }
                Text("Plays " + time(draft.inPoint) + " to " + time(draft.outPoint ?? preview.duration))
                    .font(Signal.mono(11)).foregroundStyle(Signal.inkSubtle)
                Spacer()
                if draft.inPoint > 0.01 || draft.outPoint != nil {
                    Button("Clear trim") { draft.inPoint = 0; draft.outPoint = nil }.buttonStyle(.link)
                }
            }
            .font(Signal.sans(11))
        }
    }

    // MARK: Controls

    private var pictureControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Caps("Picture")
            Picker("", selection: Binding(get: { draft.scaling }, set: { v in
                // Custom starts from the picture's own shape fitted to the screen, then changes freely.
                if v == .custom && draft.scaling != .custom {
                    let s = MediaAdjust.fittedSize(fittedSize(), for: frameSize)
                    draft.width = s.width
                    draft.height = s.height
                }
                draft.scaling = v
            })) {
                ForEach(MediaAdjust.Scaling.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            if draft.scaling == .custom {
                let limits = MediaAdjust.sizeRange(for: frameSize)
                row("Width", $draft.width, limits.width, "%.0f")
                row("Height", $draft.height, limits.height, "%.0f")
                Text("Drag the round corner on the picture to set its width and height apart.").font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
            }
            row("Zoom", $draft.zoom, 0.5...4, "%.2f×")
            row("Left / right", $draft.offsetX, -frameSize.width...frameSize.width, "%.0f")
            row("Up / down", $draft.offsetY, -frameSize.height...frameSize.height, "%.0f")
            HStack {
                Toggle("Flip across", isOn: $draft.flipH).toggleStyle(.checkbox)
                Toggle("Flip upside down", isOn: $draft.flipV).toggleStyle(.checkbox)
                Spacer()
                Button("Centre") { draft.offsetX = 0; draft.offsetY = 0; draft.zoom = 1 }.buttonStyle(.link)
            }
            .font(Signal.sans(11))
        }
    }

    private var colorControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Caps("Color")
            row("Brightness", $draft.brightness, -0.5...0.5, "%+.2f")
            row("Contrast", $draft.contrast, 0.5...1.5, "%.2f")
            row("Saturation", $draft.saturation, 0...2, "%.2f")
            row("Blur", $draft.blur, 0...40, "%.0f")
            Text("Blur and darken a busy background so the words read.").font(Signal.sans(11)).foregroundStyle(Signal.inkSubtle)
        }
    }

    private var playbackControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Caps("Playback")
            row("Speed", $draft.speed, 0.25...2, "%.2f×")
            Toggle("Muted", isOn: $muted).toggleStyle(.checkbox).font(Signal.sans(12))
            if !muted { row("Volume", $draft.volume, 0...1, "%.0f%%", percent: true) }
            HStack {
                Text("At the end").font(Signal.sans(12))
                Picker("", selection: Binding(get: { draft.end ?? (media.loop ? .loop : .hold) }, set: { draft.end = $0 })) {
                    ForEach(MediaAdjust.End.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden()
            }
        }
    }

    private func row(_ title: String, _ v: Binding<Double>, _ range: ClosedRange<Double>, _ fmt: String, percent: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(title).font(Signal.sans(12)).frame(width: 82, alignment: .leading)
            Slider(value: v, in: range).controlSize(.small)
            Text(String(format: fmt, percent ? v.wrappedValue * 100 : v.wrappedValue)).font(Signal.mono(11))
                .foregroundStyle(Signal.inkMuted).frame(width: 52, alignment: .trailing)
        }
    }

    private func time(_ t: Double) -> String {
        guard t.isFinite else { return "0:00" }
        let s = max(0, t)
        return String(format: "%d:%04.1f", Int(s) / 60, s.truncatingRemainder(dividingBy: 60))
    }
}

/// The preview's own player, so editing never touches what's live.
@MainActor
@Observable
final class PreviewPlayer {
    let player = AVPlayer()
    private(set) var time: Double = 0
    private(set) var duration: Double = 0
    private(set) var playing = false
    /// The video's own frame size, turned upright, for where Custom starts.
    private(set) var naturalSize: CGSize? = nil
    @ObservationIgnored private var observer: Any?
    @ObservationIgnored private var asset: AVURLAsset?
    @ObservationIgnored private var speed: Double = 1

    func load(_ m: MediaRef, _ a: MediaAdjust, size: CGSize) {
        let asset = AVURLAsset(url: m.url)
        self.asset = asset
        speed = a.speed
        let item = AVPlayerItem(asset: asset)
        item.videoComposition = MediaFilter.composition(for: asset, a, renderSize: Self.previewSize(size), designSize: size)
        player.replaceCurrentItem(with: item)
        player.isMuted = true
        Task { @MainActor in
            if let d = try? await asset.load(.duration) { self.duration = d.seconds.isFinite ? d.seconds : 0 }
            if let t = try? await asset.loadTracks(withMediaType: .video).first,
               let (size, tf) = try? await t.load(.naturalSize, .preferredTransform) {
                let r = CGRect(origin: .zero, size: size).applying(tf)
                self.naturalSize = CGSize(width: abs(r.width), height: abs(r.height))
            }
        }
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.time = t.seconds
                self.playing = self.player.rate != 0
            }
        }
        if a.inPoint > 0.01 { seek(a.inPoint) }
    }

    /// Smaller than the output, so dragging stays smooth.
    static func previewSize(_ s: CGSize) -> CGSize {
        let k = min(1, 960 / max(1, s.width))
        return CGSize(width: (s.width * k).rounded(), height: (s.height * k).rounded())
    }

    func update(_ a: MediaAdjust, size: CGSize) {
        guard let asset, let item = player.currentItem else { return }
        // A composition with nothing to do still has to be cleared, or the old look stays.
        item.videoComposition = MediaFilter.composition(for: asset, a.changesPicture ? a : nil, renderSize: Self.previewSize(size), designSize: size)
        speed = a.speed
        player.rate = playing ? Float(speed) : 0
    }

    func toggle() { if player.rate != 0 { player.pause() } else { player.rate = Float(speed) } }
    func seek(_ t: Double) { player.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero); time = t }
    func stop() {
        player.pause()
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
        player.replaceCurrentItem(with: nil)
    }
}
