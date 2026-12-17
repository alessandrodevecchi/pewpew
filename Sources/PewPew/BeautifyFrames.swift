import AppKit
import PewPewCore

/// Draws the pin frames into beautified images, with the same art as the pins on screen.
@MainActor
enum BeautifyFrames {
    static func install() {
        ImageComposer.frameRenderer = { image, frame, scale in
            MainActor.assumeIsolated { render(image, frame: frame, scale: scale) }
        }
    }

    static func style(of frame: BeautifyFrame) -> (ThemePalette.PinFrame, slim: Bool)? {
        switch frame {
        case .none: return nil
        case .handheld, .handheldGrid: return (.handheld, false)
        case .slimHandheld, .slimHandheldGrid: return (.handheld, true)
        case .crt, .crtScanlines: return (.crt, false)
        case .board: return (.metalBoard, false)
        case .glass, .glassDark: return (.glass, false)
        }
    }

    /// The image inside the frame, drawn at `scale` image pixels per point of the frame. A
    /// small image gets a smaller frame scale, so the frame never covers its details.
    static func render(_ image: CGImage, frame: BeautifyFrame, scale: CGFloat) -> Composition? {
        guard let (style, slim) = style(of: frame) else { return nil }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let minImage = PinFrameView.minImageSize(for: style, slim: slim)
        let s = max(0.25, min(max(scale, 1), width / minImage.width, height / minImage.height))
        let imageSize = NSSize(width: width / s, height: height / s)
        let inset = PinFrameView.insets(for: style, slim: slim)
        let size = NSSize(width: imageSize.width + inset.left + inset.right, height: imageSize.height + inset.top + inset.bottom)

        let imageView = NSImageView(frame: NSRect(origin: .zero, size: imageSize))
        imageView.image = NSImage(cgImage: image, size: imageSize)
        imageView.imageScaling = .scaleAxesIndependently
        imageView.wantsLayer = true
        imageView.layer?.cornerRadius = PinFrameView.imageCornerRadius(for: style)
        imageView.layer?.cornerCurve = .continuous
        imageView.layer?.masksToBounds = true
        let view = PinFrameView(frame: NSRect(origin: .zero, size: size), style: style, imageView: imageView, slim: slim)
        view.showsLabels = false
        if frame.isGlass {
            view.appearance = NSAppearance(named: frame == .glassDark ? .darkAqua : .aqua)
            view.dropVisualEffect()
        }
        view.screenEffect = frame.hasScreenEffect
        view.layoutSubtreeIfNeeded()

        let pixelsWide = Int((size.width * s).rounded()), pixelsHigh = Int((size.height * s).rounded())
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixelsWide, pixelsHigh: pixelsHigh,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let framed = rep.cgImage else { return nil }
        return Composition(image: framed, offset: CGPoint(x: (inset.left * s).rounded(), y: (inset.bottom * s).rounded()),
                           glassRadius: frame.isGlass ? 16 * s : 0)
    }
}
