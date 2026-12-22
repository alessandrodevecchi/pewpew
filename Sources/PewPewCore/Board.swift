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

extension ImageLayer {
    /// Scales and places the image so its visible part fills `frame`; the aspect ratio
    /// comes from the width.
    public mutating func fit(_ frame: CGRect) {
        scale = frame.width / crop.width
        origin = CGPoint(x: (frame.minX - crop.minX * scale).rounded(), y: (frame.minY - crop.minY * scale).rounded())
    }
}

/// A guide line on the board, shown while an image snaps.
public struct BoardGuide: Equatable, Sendable {
    public var from: CGPoint
    public var to: CGPoint

    public init(from: CGPoint, to: CGPoint) {
        self.from = from
        self.to = to
    }

    var transposed: BoardGuide { BoardGuide(from: CGPoint(x: from.y, y: from.x), to: CGPoint(x: to.y, y: to.x)) }
}

/// Magnet for images on the board: edges and centers line up, edges touch, gaps match the
/// gaps already there.
public enum BoardSnap {
    /// Where an edge or center sits across an image: 0 left or bottom, 0.5 center, 1 right or top.
    public typealias Features = [CGFloat]
    public static let moving: Features = [0, 0.5, 1]

    public struct Result: Equatable {
        public var offset: CGVector
        public var guides: [BoardGuide]

        public init(offset: CGVector, guides: [BoardGuide]) {
            self.offset = offset
            self.guides = guides
        }
    }

    /// Snaps `frame` on both axes. `x` and `y` say which edges move: all three for a move,
    /// one edge for a resize, none to leave that axis alone.
    public static func snap(_ frame: CGRect, others: [CGRect], threshold: CGFloat,
                            x: Features = moving, y: Features = moving) -> Result {
        let dx = axis(frame, others, threshold, x)
        let dy = axis(frame.transposed, others.map(\.transposed), threshold, y)
        let final = frame.offsetBy(dx: dx?.delta ?? 0, dy: dy?.delta ?? 0)
        let guides = guides(final, others, x, dx?.gap) + guides(final.transposed, others.map(\.transposed), y, dy?.gap).map(\.transposed)
        return Result(offset: CGVector(dx: dx?.delta ?? 0, dy: dy?.delta ?? 0), guides: guides)
    }

    /// Distance to the nearest snap along x, with the gap it matches when it is a spacing snap.
    static func axis(_ f: CGRect, _ others: [CGRect], _ t: CGFloat, _ features: Features) -> (delta: CGFloat, gap: CGFloat?)? {
        guard !features.isEmpty else { return nil }
        var best: (delta: CGFloat, gap: CGFloat?)?
        func offer(_ d: CGFloat, _ gap: CGFloat? = nil) {
            if abs(d) <= t, abs(d) < abs(best?.delta ?? .infinity) { best = (d, gap) }
        }
        for o in others {
            for target in targets(o, features) {
                for p in features { offer(target - (f.minX + p * f.width)) }
            }
        }
        // Gaps between images side by side on this axis.
        let row = others.filter { overlaps($0, f) }
        let gaps = pairs(others).map { $1.minX - $0.maxX }
        for o in row {
            for g in gaps {
                if features.contains(0), o.maxX <= f.minX + t { offer(o.maxX + g - f.minX, g) }
                if features.contains(1), o.minX >= f.maxX - t { offer(o.minX - g - f.maxX, g) }
            }
        }
        // Centered between two neighbors.
        if features.contains(0), features.contains(1) {
            for l in row where l.maxX <= f.minX + t {
                for r in row where r.minX >= f.maxX - t {
                    let gap = (r.minX - l.maxX - f.width) / 2
                    if gap > 0 { offer(l.maxX + gap - f.minX, gap) }
                }
            }
        }
        return best
    }

    /// Pairs side by side along x that share some height, left one first.
    static func pairs(_ rects: [CGRect]) -> [(CGRect, CGRect)] {
        var result: [(CGRect, CGRect)] = []
        for a in rects {
            for b in rects where b.minX - a.maxX > 0 && overlaps(a, b) { result.append((a, b)) }
        }
        return result
    }

    /// Edges and center of another image; a resized edge meets edges only.
    static func targets(_ o: CGRect, _ features: Features) -> [CGFloat] {
        features.count == 1 ? [o.minX, o.maxX] : [o.minX, o.midX, o.maxX]
    }

    static func overlaps(_ a: CGRect, _ b: CGRect) -> Bool { a.minY < b.maxY && b.minY < a.maxY }

    /// Lines where the moving edges meet another image's, and the matching gaps.
    static func guides(_ f: CGRect, _ others: [CGRect], _ features: Features, _ gap: CGFloat?) -> [BoardGuide] {
        var lines: [BoardGuide] = []
        for o in others {
            for p in features {
                let x = f.minX + p * f.width
                if targets(o, features).contains(where: { abs($0 - x) < 0.5 }) {
                    lines.append(BoardGuide(from: CGPoint(x: x, y: min(f.minY, o.minY)), to: CGPoint(x: x, y: max(f.maxY, o.maxY))))
                }
            }
        }
        if let gap {
            for (a, b) in pairs(others + [f]) where abs(b.minX - a.maxX - gap) < 0.5 {
                let y = (max(a.minY, b.minY) + min(a.maxY, b.maxY)) / 2
                lines.append(BoardGuide(from: CGPoint(x: a.maxX, y: y), to: CGPoint(x: b.minX, y: y)))
            }
        }
        return lines
    }
}

extension CGRect {
    var transposed: CGRect { CGRect(x: minY, y: minX, width: height, height: width) }
}
