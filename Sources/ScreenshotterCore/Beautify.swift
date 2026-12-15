import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Background behind a beautified capture.
public enum BeautifyBackground: String, Codable, CaseIterable, Sendable {
    case none, sunset, ocean, mint, graphite, white

    public var title: String {
        switch self {
        case .none: return "None"
        case .sunset: return "Sunset"
        case .ocean: return "Ocean"
        case .mint: return "Mint"
        case .graphite: return "Graphite"
        case .white: return "White"
        }
    }

    /// Two gradient stops, top-left to bottom-right. Same color twice means solid.
    public var colors: (RGBA, RGBA)? {
        switch self {
        case .none: return nil
        case .sunset: return (RGBA(1, 0.55, 0.42), RGBA(0.86, 0.29, 0.62))
        case .ocean: return (RGBA(0.25, 0.6, 1), RGBA(0.37, 0.27, 0.9))
        case .mint: return (RGBA(0.35, 0.86, 0.68), RGBA(0.13, 0.55, 0.65))
        case .graphite: return (RGBA(0.27, 0.29, 0.33), RGBA(0.1, 0.11, 0.13))
        case .white: return (RGBA(0.97, 0.97, 0.98), RGBA(0.97, 0.97, 0.98))
        }
    }
}

public struct BeautifyOptions: Codable, Equatable, Sendable {
    public var background: BeautifyBackground
    /// Padding around the capture, as a fraction of its shorter side.
    public var padding: CGFloat
    /// Corner radius in image pixels.
    public var cornerRadius: CGFloat
    public var shadow: Bool

    public init(background: BeautifyBackground = .none, padding: CGFloat = 0.08, cornerRadius: CGFloat = 0, shadow: Bool = true) {
        self.background = background
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.shadow = shadow
    }

    /// No visible change: the renderer returns the input unchanged.
    public var isIdentity: Bool { background == .none && cornerRadius == 0 }

    public static let plain = BeautifyOptions()
}

public enum ImageComposer {
    /// The final image: annotations drawn on the capture, then rounded corners, padding,
    /// background and shadow.
    public static func compose(base: CGImage, annotations: [Annotation], beautify: BeautifyOptions) -> CGImage? {
        guard let annotated = draw(base: base, annotations: annotations) else { return nil }
        return applyBeautify(annotated, beautify)
    }

    static func draw(base: CGImage, annotations: [Annotation]) -> CGImage? {
        guard !annotations.isEmpty else { return base }
        guard let ctx = makeContext(width: base.width, height: base.height) else { return nil }
        ctx.draw(base, in: CGRect(x: 0, y: 0, width: base.width, height: base.height))
        AnnotationRenderer.draw(annotations, base: base, in: ctx)
        return ctx.makeImage()
    }

    static func applyBeautify(_ image: CGImage, _ o: BeautifyOptions) -> CGImage? {
        guard !o.isIdentity else { return image }
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let pad = o.background == .none ? 0 : (min(w, h) * o.padding).rounded()
        let outW = Int(w + pad * 2), outH = Int(h + pad * 2)
        guard let ctx = makeContext(width: outW, height: outH) else { return nil }

        if let (c1, c2) = o.background.colors {
            let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                      colors: [c1.cgColor, c2.cgColor] as CFArray, locations: [0, 1])!
            ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: CGFloat(outH)), end: CGPoint(x: CGFloat(outW), y: 0), options: [])
        }

        let rect = CGRect(x: pad, y: pad, width: w, height: h)
        let radius = min(o.cornerRadius, min(w, h) / 2)
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        if o.shadow, o.background != .none {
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
        ctx.draw(image, in: rect)
        ctx.restoreGState()
        return ctx.makeImage()
    }

    static func makeContext(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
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
