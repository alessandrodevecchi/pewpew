import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Background behind a beautified capture.
public enum BeautifyBackground: String, Codable, CaseIterable, Sendable {
    case none, transparent, sunset, ocean, mint, peach, lavender, sky, graphite, black, white, custom

    public var title: String {
        switch self {
        case .none: return "None"
        case .transparent: return "Transparent"
        case .sunset: return "Sunset"
        case .ocean: return "Ocean"
        case .mint: return "Mint"
        case .peach: return "Peach"
        case .lavender: return "Lavender"
        case .sky: return "Sky"
        case .graphite: return "Graphite"
        case .black: return "Black"
        case .white: return "White"
        case .custom: return "Custom Image…"
        }
    }

    /// Two gradient stops, top-left to bottom-right. Same color twice means solid.
    public var colors: (RGBA, RGBA)? {
        switch self {
        case .none, .transparent, .custom: return nil
        case .sunset: return (RGBA(1, 0.55, 0.42), RGBA(0.86, 0.29, 0.62))
        case .ocean: return (RGBA(0.25, 0.6, 1), RGBA(0.37, 0.27, 0.9))
        case .mint: return (RGBA(0.35, 0.86, 0.68), RGBA(0.13, 0.55, 0.65))
        case .peach: return (RGBA(1, 0.85, 0.7), RGBA(1, 0.6, 0.55))
        case .lavender: return (RGBA(0.85, 0.8, 1), RGBA(0.62, 0.55, 0.95))
        case .sky: return (RGBA(0.75, 0.92, 1), RGBA(0.45, 0.72, 0.98))
        case .graphite: return (RGBA(0.27, 0.29, 0.33), RGBA(0.1, 0.11, 0.13))
        case .black: return (RGBA(0.05, 0.05, 0.06), RGBA(0.05, 0.05, 0.06))
        case .white: return (RGBA(0.97, 0.97, 0.98), RGBA(0.97, 0.97, 0.98))
        }
    }

    /// Whether this background adds padding around the capture.
    public var hasPadding: Bool { self != .none }
}

/// A pin frame drawn around a beautified capture, as the pins draw it.
public enum BeautifyFrame: String, Codable, CaseIterable, Sendable {
    case none, handheld, handheldGrid, slimHandheld, slimHandheldGrid, crt, crtScanlines, board, glass, glassDark

    public var title: String {
        switch self {
        case .none: return "None"
        case .handheld: return "Handheld"
        case .handheldGrid: return "Handheld Grid"
        case .slimHandheld: return "Slim"
        case .slimHandheldGrid: return "Slim Grid"
        case .crt: return "CRT"
        case .crtScanlines: return "CRT Lines"
        case .board: return "Board"
        case .glass: return "Glass"
        case .glassDark: return "Glass Dark"
        }
    }

    /// Whether the frame's screen effect is on: the pixel grid or the scanlines.
    public var hasScreenEffect: Bool { self == .handheldGrid || self == .slimHandheldGrid || self == .crtScanlines }

    /// A translucent card: the background behind it is blurred.
    public var isGlass: Bool { self == .glass || self == .glassDark }
}

public struct BeautifyOptions: Codable, Equatable, Sendable {
    public var background: BeautifyBackground
    /// Padding around the capture, as a fraction of its shorter side.
    public var padding: CGFloat
    /// Corner radius in image pixels.
    public var cornerRadius: CGFloat
    public var shadow: Bool
    /// Grow the canvas when an annotation reaches past its edge.
    public var autoExpand: Bool
    public var frame: BeautifyFrame
    /// Image pixels per point of the frame: 2 for a Retina capture.
    public var frameScale: CGFloat

    public init(background: BeautifyBackground = .none, padding: CGFloat = 0.08, cornerRadius: CGFloat = 0,
                shadow: Bool = true, autoExpand: Bool = false, frame: BeautifyFrame = .none, frameScale: CGFloat = 2) {
        self.background = background
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.shadow = shadow
        self.autoExpand = autoExpand
        self.frame = frame
        self.frameScale = frameScale
    }

    public static let plain = BeautifyOptions()
}

/// Space added on each side of the capture, in pixels.
public struct EdgeInsets: Equatable, Sendable {
    public var left, bottom, right, top: CGFloat

    public init(left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0, top: CGFloat = 0) {
        self.left = left; self.bottom = bottom; self.right = right; self.top = top
    }

    public static let zero = EdgeInsets()
    public var isZero: Bool { self == .zero }
}

/// A rendered image and the offset that maps annotation coordinates (pixels of the original
/// capture) into it: `output = point + offset`.
public struct Composition: @unchecked Sendable {
    public let image: CGImage
    public let offset: CGPoint
    /// Corner radius of a glass frame's card, in pixels; 0 for everything else.
    public let glassRadius: CGFloat

    public init(image: CGImage, offset: CGPoint, glassRadius: CGFloat = 0) {
        self.image = image
        self.offset = offset
        self.glassRadius = glassRadius
    }
}

public enum ImageComposer {
    /// Draws a pin frame around an image. Set by the app, which owns the frame art; it returns
    /// the framed image and where the image's bottom left corner sits in it. Called on the
    /// main thread.
    nonisolated(unsafe) public static var frameRenderer: ((CGImage, BeautifyFrame, CGFloat) -> Composition?)?

    /// The final image: the cropped capture with its background, then the annotations on top.
    /// Annotations may extend into the padding.
    public static func compose(base: CGImage, crop: CGRect? = nil, annotations: [Annotation],
                               beautify: BeautifyOptions, backgroundImage: CGImage? = nil) -> Composition? {
        let crop = crop ?? fullRect(base)
        let insets = insets(base: base, crop: crop, annotations: annotations, beautify: beautify)
        guard let layer = layer(base: base, crop: crop, insets: insets, beautify: beautify, backgroundImage: backgroundImage)
        else { return nil }
        guard !annotations.isEmpty else { return layer }
        guard let ctx = makeContext(width: layer.image.width, height: layer.image.height) else { return nil }
        ctx.draw(layer.image, in: CGRect(x: 0, y: 0, width: layer.image.width, height: layer.image.height))
        ctx.translateBy(x: layer.offset.x, y: layer.offset.y)
        AnnotationRenderer.draw(annotations, source: .init(image: layer.image, offset: layer.offset), in: ctx)
        guard let image = ctx.makeImage() else { return nil }
        return Composition(image: image, offset: layer.offset)
    }

    /// Shorthand that returns only the image.
    public static func compose(base: CGImage, annotations: [Annotation], beautify: BeautifyOptions) -> CGImage? {
        compose(base: base, crop: nil, annotations: annotations, beautify: beautify)?.image
    }

    public static func fullRect(_ image: CGImage) -> CGRect {
        CGRect(x: 0, y: 0, width: image.width, height: image.height)
    }

    /// Padding from the beautify options, grown where annotations reach past it when
    /// `autoExpand` is on.
    public static func insets(base: CGImage, crop: CGRect, annotations: [Annotation], beautify o: BeautifyOptions) -> EdgeInsets {
        insets(board: crop, annotations: annotations, beautify: o)
    }

    /// Padding around a board, grown where annotations reach past it when `autoExpand` is on.
    public static func insets(board crop: CGRect, annotations: [Annotation], beautify o: BeautifyOptions) -> EdgeInsets {
        let pad = o.background.hasPadding ? (min(crop.width, crop.height) * o.padding).rounded() : 0
        var insets = EdgeInsets(left: pad, bottom: pad, right: pad, top: pad)
        guard o.autoExpand, !annotations.isEmpty else { return insets }
        let union = annotations.map(\.bounds).reduce(CGRect.null) { $0.union($1) }
        guard !union.isNull else { return insets }
        let margin = max(12, (min(crop.width, crop.height) * 0.03).rounded())
        insets.left = max(insets.left, (crop.minX - union.minX + margin).rounded(.up))
        insets.bottom = max(insets.bottom, (crop.minY - union.minY + margin).rounded(.up))
        insets.right = max(insets.right, (union.maxX - crop.maxX + margin).rounded(.up))
        insets.top = max(insets.top, (union.maxY - crop.maxY + margin).rounded(.up))
        // A margin only applies where something actually sticks out.
        if union.minX >= crop.minX { insets.left = pad }
        if union.minY >= crop.minY { insets.bottom = pad }
        if union.maxX <= crop.maxX { insets.right = pad }
        if union.maxY <= crop.maxY { insets.top = pad }
        return insets
    }

    /// The cropped capture with background, padding, rounded corners and shadow; no annotations.
    public static func layer(base: CGImage, crop: CGRect, insets: EdgeInsets, beautify o: BeautifyOptions,
                             backgroundImage: CGImage?) -> Composition? {
        let crop = crop.integral.intersection(fullRect(base))
        guard !crop.isNull, crop.width >= 1, crop.height >= 1 else { return nil }
        var offset = CGPoint(x: insets.left - crop.minX, y: insets.bottom - crop.minY)
        if crop == fullRect(base), insets.isZero, o.cornerRadius == 0, o.frame == .none {
            return Composition(image: base, offset: offset)
        }
        var content: CGImage
        if crop == fullRect(base) {
            content = base
        } else {
            let flipped = CGRect(x: crop.minX, y: CGFloat(base.height) - crop.maxY, width: crop.width, height: crop.height)
            guard let c = base.cropping(to: flipped) else { return nil }
            content = c
        }
        // A frame takes the place of the rounded corners: it has its own shape.
        var framed: Composition?
        if o.frame != .none, let renderer = frameRenderer, let made = renderer(content, o.frame, o.frameScale) {
            framed = made
            content = made.image
        }
        let size = CGSize(width: content.width, height: content.height)
        if let framed { offset.x += framed.offset.x; offset.y += framed.offset.y }
        let outW = Int(size.width + insets.left + insets.right)
        let outH = Int(size.height + insets.bottom + insets.top)
        guard let ctx = makeContext(width: outW, height: outH) else { return nil }
        let all = CGRect(x: 0, y: 0, width: outW, height: outH)
        drawBackground(o, backgroundImage, in: ctx, rect: all)

        let rect = CGRect(x: insets.left, y: insets.bottom, width: size.width, height: size.height)
        if let framed {
            // Frosted glass: the background shows through the card, blurred.
            if framed.glassRadius > 0, o.background.hasPadding, o.background != .transparent,
               let backdrop = ctx.makeImage(), let blurred = blur(backdrop, radius: framed.glassRadius * 1.2) {
                ctx.saveGState()
                ctx.addPath(CGPath(roundedRect: rect, cornerWidth: framed.glassRadius, cornerHeight: framed.glassRadius, transform: nil))
                ctx.clip()
                ctx.draw(blurred, in: all)
                ctx.restoreGState()
            }
            // The frame's own outline casts the shadow.
            ctx.saveGState()
            if o.shadow, o.background.hasPadding {
                let pad = max(min(insets.left, insets.bottom, insets.right, insets.top), 8)
                ctx.setShadow(offset: CGSize(width: 0, height: -pad * 0.15), blur: pad * 0.45, color: RGBA(0, 0, 0, 0.35).cgColor)
            }
            ctx.draw(content, in: rect)
            ctx.restoreGState()
            guard let image = ctx.makeImage() else { return nil }
            return Composition(image: image, offset: offset)
        }
        let radius = min(o.cornerRadius, min(crop.width, crop.height) / 2)
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        if o.shadow, o.background.hasPadding {
            let pad = max(min(insets.left, insets.bottom, insets.right, insets.top), 8)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -pad * 0.15), blur: pad * 0.45, color: RGBA(0, 0, 0, 0.35).cgColor)
            ctx.addPath(path)
            ctx.setFillColor(RGBA.black.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.clear(rect)
        ctx.draw(content, in: rect)
        ctx.restoreGState()
        guard let image = ctx.makeImage() else { return nil }
        return Composition(image: image, offset: offset)
    }

    static func drawBackground(_ o: BeautifyOptions, _ backgroundImage: CGImage?, in ctx: CGContext, rect all: CGRect) {
        switch o.background {
        case .custom:
            if let backgroundImage { ctx.draw(backgroundImage, in: aspectFill(backgroundImage, in: all)) }
        default:
            if let (c1, c2) = o.background.colors {
                let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                          colors: [c1.cgColor, c2.cgColor] as CFArray, locations: [0, 1])!
                ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: all.height), end: CGPoint(x: all.width, y: 0), options: [])
            }
        }
    }

    /// Shadow under a capture, sized from the padding around it.
    static func setShadow(in ctx: CGContext, insets: EdgeInsets) {
        let pad = max(min(insets.left, insets.bottom, insets.right, insets.top), 8)
        ctx.setShadow(offset: CGSize(width: 0, height: -pad * 0.15), blur: pad * 0.45, color: RGBA(0, 0, 0, 0.35).cgColor)
    }

    /// A Gaussian blur that keeps the image's size; the edges do not fade.
    static func blur(_ image: CGImage, radius: CGFloat) -> CGImage? {
        let input = CIImage(cgImage: image)
        guard let filter = CIFilter(name: "CIGaussianBlur") else { return nil }
        filter.setValue(input.clampedToExtent(), forKey: kCIInputImageKey)
        filter.setValue(radius, forKey: kCIInputRadiusKey)
        guard let output = filter.outputImage?.cropped(to: input.extent) else { return nil }
        return CIContext(options: [.useSoftwareRenderer: false]).createCGImage(output, from: input.extent)
    }

    static func aspectFill(_ image: CGImage, in rect: CGRect) -> CGRect {
        let scale = max(rect.width / CGFloat(image.width), rect.height / CGFloat(image.height))
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        return CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }

    public static func makeContext(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: max(width, 1), height: max(height, 1), bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    // MARK: Files

    public static func loadImage(_ url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Writes a PNG, keeping the given DPI so Retina captures keep their point size.
    public static func writePNG(_ image: CGImage, to url: URL, dpi: CGFloat = 144) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let props: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
    }

    /// DPI stored in a PNG, 72 when missing.
    public static func dpi(of url: URL) -> CGFloat {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let dpi = props[kCGImagePropertyDPIWidth] as? CGFloat else { return 72 }
        return dpi
    }
}
