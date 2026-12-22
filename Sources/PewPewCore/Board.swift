import CoreGraphics
import Foundation

/// One image on the editor's board. Board coordinates are pixels with a bottom-left origin,
/// the same space as the annotations: the first capture sits at the origin with scale 1.
public struct ImageLayer: Equatable, Identifiable, @unchecked Sendable {
    public let id: UUID
    public let image: CGImage
    /// The visible part, in pixels of `image`.
    public var crop: CGRect
    /// Board position of the image's bottom-left pixel.
    public var origin: CGPoint
    /// Board pixels per image pixel.
    public var scale: CGFloat

    public init(image: CGImage, origin: CGPoint = .zero, scale: CGFloat = 1, id: UUID = UUID()) {
        self.id = id
        self.image = image
        self.crop = ImageComposer.fullRect(image)
        self.origin = origin
        self.scale = scale
    }

    /// The visible part on the board.
    public var frame: CGRect { boardRect(crop) }

    /// The whole image on the board, cropped or not.
    public var fullFrame: CGRect { boardRect(ImageComposer.fullRect(image)) }

    func boardRect(_ r: CGRect) -> CGRect {
        CGRect(x: origin.x + r.minX * scale, y: origin.y + r.minY * scale, width: r.width * scale, height: r.height * scale)
    }

    /// Sets the crop from a rectangle on the board, kept inside the image.
    public mutating func setCrop(board r: CGRect) {
        let inImage = CGRect(x: (r.minX - origin.x) / scale, y: (r.minY - origin.y) / scale,
                             width: r.width / scale, height: r.height / scale)
        let clamped = inImage.integral.intersection(ImageComposer.fullRect(image))
        if !clamped.isNull, clamped.width >= 1, clamped.height >= 1 { crop = clamped }
    }

    /// The visible part as its own image.
    public var croppedImage: CGImage? {
        if crop == ImageComposer.fullRect(image) { return image }
        let flipped = CGRect(x: crop.minX, y: CGFloat(image.height) - crop.maxY, width: crop.width, height: crop.height)
        return image.cropping(to: flipped)
    }

    public static func == (a: ImageLayer, b: ImageLayer) -> Bool {
        a.id == b.id && a.image === b.image && a.crop == b.crop && a.origin == b.origin && a.scale == b.scale
    }
}

extension ImageComposer {
    /// The smallest rectangle holding every image, in whole pixels.
    public static func board(_ layers: [ImageLayer]) -> CGRect {
        layers.map(\.frame).reduce(CGRect.null) { $0.union($1) }.integral
    }

    /// The final image of a board: images, background, then annotations on top.
    public static func compose(layers: [ImageLayer], annotations: [Annotation], beautify: BeautifyOptions,
                               backgroundImage: CGImage? = nil) -> Composition? {
        let insets = insets(board: board(layers), annotations: annotations, beautify: beautify)
        guard let layer = layer(layers: layers, insets: insets, beautify: beautify, backgroundImage: backgroundImage)
        else { return nil }
        guard !annotations.isEmpty else { return layer }
        guard let ctx = makeContext(width: layer.image.width, height: layer.image.height) else { return nil }
        ctx.draw(layer.image, in: CGRect(x: 0, y: 0, width: layer.image.width, height: layer.image.height))
        ctx.translateBy(x: layer.offset.x, y: layer.offset.y)
        AnnotationRenderer.draw(annotations, source: .init(image: layer.image, offset: layer.offset), in: ctx)
        guard let image = ctx.makeImage() else { return nil }
        return Composition(image: image, offset: layer.offset)
    }

    /// The board's images with background, padding, rounded corners and shadow; no annotations.
    /// Each image gets its own corners and shadow; a pin frame wraps the whole board.
    public static func layer(layers: [ImageLayer], insets: EdgeInsets, beautify o: BeautifyOptions,
                             backgroundImage: CGImage?) -> Composition? {
        guard let first = layers.first else { return nil }
        // One image at its own size: the single-capture path, shifted by its position.
        if layers.count == 1, first.scale == 1 {
            guard let made = layer(base: first.image, crop: first.crop, insets: insets, beautify: o,
                                   backgroundImage: backgroundImage) else { return nil }
            return Composition(image: made.image, offset: CGPoint(x: made.offset.x + first.origin.x, y: made.offset.y + first.origin.y),
                               glassRadius: made.glassRadius)
        }
        let board = board(layers)
        guard !board.isNull, board.width >= 1, board.height >= 1 else { return nil }

        if o.frame != .none {
            // The frame takes the whole board as one picture.
            guard let ctx = makeContext(width: Int(board.width), height: Int(board.height)) else { return nil }
            ctx.interpolationQuality = .high
            for l in layers {
                guard let image = l.croppedImage else { continue }
                ctx.draw(image, in: l.frame.offsetBy(dx: -board.minX, dy: -board.minY))
            }
            guard let flat = ctx.makeImage(),
                  let made = layer(base: flat, crop: fullRect(flat), insets: insets, beautify: o, backgroundImage: backgroundImage)
            else { return nil }
            return Composition(image: made.image, offset: CGPoint(x: made.offset.x + board.minX, y: made.offset.y + board.minY),
                               glassRadius: made.glassRadius)
        }

        let outW = Int(board.width + insets.left + insets.right)
        let outH = Int(board.height + insets.bottom + insets.top)
        guard let ctx = makeContext(width: outW, height: outH) else { return nil }
        ctx.interpolationQuality = .high
        drawBackground(o, backgroundImage, in: ctx, rect: CGRect(x: 0, y: 0, width: outW, height: outH))
        let shift = CGPoint(x: insets.left - board.minX, y: insets.bottom - board.minY)
        for l in layers {
            guard let image = l.croppedImage else { continue }
            let rect = l.frame.offsetBy(dx: shift.x, dy: shift.y)
            let radius = min(o.cornerRadius, min(rect.width, rect.height) / 2)
            ctx.saveGState()
            // The shadow follows the image's own pixels, so it falls on the images below.
            if o.shadow, o.background.hasPadding {
                setShadow(in: ctx, insets: insets)
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            }
            ctx.saveGState()
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            ctx.clip()
            ctx.draw(image, in: rect)
            ctx.restoreGState()
            if o.shadow, o.background.hasPadding { ctx.endTransparencyLayer() }
            ctx.restoreGState()
        }
        guard let image = ctx.makeImage() else { return nil }
        return Composition(image: image, offset: shift)
    }
}
