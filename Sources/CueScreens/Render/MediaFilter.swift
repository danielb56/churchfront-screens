import AppKit
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins

/// The one place a picture is fitted, moved, flipped, colored and blurred
///. Images go through it once and are cached; videos go through it
/// frame by frame in an `AVVideoComposition`, so the screens, the
/// Blackmagic and NDI outputs and the recorder all get the same picture.
enum MediaFilter {
    static let context = CIContext(options: [.cacheIntermediates: false])

    /// `src` laid into a `size` frame (pixels, origin at zero), following
    /// `a`. `pointScale` is pixels per canvas point, for the offsets and blur.
    static func apply(_ src: CIImage, _ a: MediaAdjust?, into size: CGSize, pointScale: CGFloat = 1, crop: Bool = true) -> CIImage {
        let a = a ?? MediaAdjust()
        let e = src.extent
        guard e.width > 0, e.height > 0, e.width.isFinite, e.height.isFinite, size.width > 0, size.height > 0 else { return .empty() }
        var sx = size.width / e.width, sy = size.height / e.height
        switch a.scaling {
        case .fill: sx = max(sx, sy); sy = sx
        case .fit: sx = min(sx, sy); sy = sx
        case .stretch: break
        case .custom:
            sx = CGFloat(max(1, a.width)) * pointScale / e.width
            sy = CGFloat(max(1, a.height)) * pointScale / e.height
        }
        let z = CGFloat(max(0.05, a.zoom))
        sx *= z * (a.flipH ? -1 : 1)
        sy *= z * (a.flipV ? -1 : 1)
        var img = src.transformed(by: CGAffineTransform(translationX: -e.midX, y: -e.midY))
            .transformed(by: CGAffineTransform(scaleX: sx, y: sy))
            .transformed(by: CGAffineTransform(translationX: size.width / 2 + CGFloat(a.offsetX) * pointScale,
                                               y: size.height / 2 - CGFloat(a.offsetY) * pointScale))
        let placed = img.extent
        if abs(a.brightness) > 0.001 || abs(a.contrast - 1) > 0.001 || abs(a.saturation - 1) > 0.001 {
            let f = CIFilter.colorControls()
            f.inputImage = img
            f.brightness = Float(a.brightness)
            f.contrast = Float(a.contrast)
            f.saturation = Float(a.saturation)
            img = f.outputImage ?? img
        }
        if a.blur > 0.05 {
            let f = CIFilter.gaussianBlur()
            f.inputImage = img.clampedToExtent()
            f.radius = Float(a.blur * pointScale)
            img = (f.outputImage ?? img).cropped(to: placed)
        }
        return crop ? img.cropped(to: CGRect(origin: .zero, size: size)) : img
    }

    /// `apply`, laid over clear so every pixel of the frame is written. A video frame reuses its buffer, so a
    /// picture that doesn't cover the frame (zoomed out, moved, Fit or a Custom size) would otherwise leave the
    /// last frames' pixels around it as trails.
    static func videoFrame(_ src: CIImage, _ a: MediaAdjust?, into size: CGSize, pointScale: CGFloat = 1) -> CIImage {
        let frame = CGRect(origin: .zero, size: size)
        return apply(src, a, into: size, pointScale: pointScale).composited(over: CIImage(color: .clear).cropped(to: frame))
    }

    /// A video composition that applies `a` to every frame at `renderSize`,
    /// or nil when the picture is unchanged (the player then draws the file
    /// as is, which is cheaper).
    static func composition(for asset: AVAsset, _ a: MediaAdjust?, renderSize: CGSize = canvasSize) -> AVVideoComposition? {
        guard let a, a.changesPicture else { return nil }
        let scale = renderSize.width / canvasSize.width
        let comp = AVMutableVideoComposition(asset: asset) { request in
            let out = videoFrame(request.sourceImage, a, into: renderSize, pointScale: scale)
            request.finish(with: out, context: nil)
        }
        comp.renderSize = renderSize
        return comp
    }

    /// An adjusted still, for screens and thumbnails. `size` is in canvas points.
    @MainActor static func image(_ m: MediaRef, size: CGSize = canvasSize, scale: CGFloat = 1) -> NSImage? {
        AdjustedImages.shared.image(m, size: size, scale: scale)
    }
}

/// Adjusted stills, cached by file, adjustment and size.
@MainActor
final class AdjustedImages {
    static let shared = AdjustedImages()
    private struct Key: Hashable { var path: String; var adjust: MediaAdjust; var w: Int; var h: Int }
    private lazy var software = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false])
    private var cache: [Key: NSImage] = [:]

    func image(_ m: MediaRef, size: CGSize, scale: CGFloat) -> NSImage? {
        let px = CGSize(width: max(1, (size.width * scale).rounded()), height: max(1, (size.height * scale).rounded()))
        let key = Key(path: m.path, adjust: m.adjust ?? MediaAdjust(), w: Int(px.width), h: Int(px.height))
        if let i = cache[key] { return i }
        let source: CIImage?
        switch m.kind {
        case .image: source = ImageCache.shared.image(m.path).flatMap { $0.cgImage(forProposedRect: nil, context: nil, hints: nil) }.map { CIImage(cgImage: $0) }
        case .video: source = StillFrames.shared.image(for: m)
            .flatMap { $0.cgImage(forProposedRect: nil, context: nil, hints: nil) }.map { CIImage(cgImage: $0) }
        default: source = nil
        }
        guard let source else { return nil }
        let a = m.adjust ?? MediaAdjust()
        let out = MediaFilter.apply(source, a, into: px, pointScale: scale)
        // Offscreen hosts can have no usable Core Image renderer. Preserve geometry for unfiltered stills.
        func drawStill() -> CGImage? {
            guard m.kind == .image, a.blur == 0, a.brightness == 0, a.contrast == 1, a.saturation == 1,
                  !a.flipH, !a.flipV,
                  let original = ImageCache.shared.image(m.path)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let ctx = CGContext(data: nil, width: key.w, height: key.h, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            let bounds = MediaFilter.apply(source, a, into: px, pointScale: scale, crop: false).extent
            guard !bounds.isInfinite, !bounds.isNull, !bounds.isEmpty else { return nil }
            ctx.draw(original, in: bounds)
            return ctx.makeImage()
        }
        let rect = CGRect(origin: .zero, size: px)
        guard let cg = MediaFilter.context.createCGImage(out, from: rect) ?? software.createCGImage(out, from: rect) ?? drawStill() else { return nil }
        let img = NSImage(cgImage: cg, size: size)
        if cache.count > 200 { cache.removeAll() }
        cache[key] = img
        return img
    }
}
