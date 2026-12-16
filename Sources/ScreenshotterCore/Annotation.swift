import CoreGraphics
import CoreText
import Foundation

/// RGBA color with components in 0...1, independent of AppKit.
public struct RGBA: Codable, Equatable, Hashable, Sendable {
    public var r, g, b, a: CGFloat

    public init(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    public var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

    public static let red = RGBA(0.94, 0.23, 0.2)
    public static let orange = RGBA(1, 0.58, 0)
    public static let yellow = RGBA(1, 0.84, 0.04)
    public static let green = RGBA(0.2, 0.78, 0.35)
    public static let blue = RGBA(0, 0.48, 1)
    public static let purple = RGBA(0.69, 0.32, 0.87)
    public static let pink = RGBA(1, 0.18, 0.57)
    public static let white = RGBA(1, 1, 1)
    public static let gray = RGBA(0.56, 0.56, 0.58)
    public static let black = RGBA(0, 0, 0)

    /// Quick colors offered in the editor.
    public static let presets: [RGBA] = [.red, .orange, .yellow, .green, .blue, .purple, .pink, .black, .gray, .white]
}

/// One object drawn on a capture. It stays editable until the image is exported.
///
/// Coordinates are pixels of the original capture, origin at the bottom left (CoreGraphics).
/// They may fall outside the capture, in the padding around it.
public struct Annotation: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable {
        case arrow, line, rectangle, ellipse, highlight, pixelate, text, counter
    }

    public var id = UUID()
    public var kind: Kind
    /// Arrow and line: tail. Boxes: one corner. Text: top-left corner. Counter: center.
    public var start: CGPoint
    /// Arrow and line: tip. Boxes: the opposite corner. Unused for text and counter.
    public var end: CGPoint
    /// Stroke, text or counter circle color.
    public var color: RGBA
    /// Second color: box fill, text background, counter number. `nil` means none (white for counters).
    public var fill: RGBA?
    public var width: CGFloat
    public var text: String
    public var number: Int
    /// Text font size, or counter diameter.
    public var size: CGFloat

    public init(kind: Kind, start: CGPoint, end: CGPoint, color: RGBA = .red, fill: RGBA? = nil,
                width: CGFloat = 6, text: String = "", number: Int = 0, size: CGFloat = 0) {
        self.kind = kind
        self.start = start
        self.end = end
        self.color = color
        self.fill = fill
        self.width = width
        self.text = text
        self.number = number
        self.size = size
    }

    // MARK: Factories

    public static func arrow(from: CGPoint, to: CGPoint, color: RGBA, width: CGFloat) -> Annotation {
        Annotation(kind: .arrow, start: from, end: to, color: color, width: width)
    }

    public static func line(from: CGPoint, to: CGPoint, color: RGBA, width: CGFloat) -> Annotation {
        Annotation(kind: .line, start: from, end: to, color: color, width: width)
    }

    public static func rectangle(_ r: CGRect, color: RGBA, fill: RGBA? = nil, width: CGFloat) -> Annotation {
        Annotation(kind: .rectangle, start: r.origin, end: CGPoint(x: r.maxX, y: r.maxY), color: color, fill: fill, width: width)
    }

    public static func ellipse(_ r: CGRect, color: RGBA, fill: RGBA? = nil, width: CGFloat) -> Annotation {
        Annotation(kind: .ellipse, start: r.origin, end: CGPoint(x: r.maxX, y: r.maxY), color: color, fill: fill, width: width)
    }

    public static func highlight(_ r: CGRect, color: RGBA) -> Annotation {
        Annotation(kind: .highlight, start: r.origin, end: CGPoint(x: r.maxX, y: r.maxY), color: color, width: 0)
    }

    public static func pixelate(_ r: CGRect) -> Annotation {
        Annotation(kind: .pixelate, start: r.origin, end: CGPoint(x: r.maxX, y: r.maxY), color: .black, width: 0)
    }

    public static func text(_ s: String, topLeft: CGPoint, color: RGBA, fill: RGBA? = nil, size: CGFloat) -> Annotation {
        Annotation(kind: .text, start: topLeft, end: topLeft, color: color, fill: fill, width: 0, text: s, size: size)
    }

    public static func counter(_ n: Int, at center: CGPoint, color: RGBA, fill: RGBA? = nil, size: CGFloat) -> Annotation {
        Annotation(kind: .counter, start: center, end: center, color: color, fill: fill, width: 0, number: n, size: size)
    }

    // MARK: Geometry

    /// Rectangle spanned by two drag points, whatever the drag direction.
    public static func rect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// The two back corners of an arrow head of length `length` at `tip`, pointing away from `tail`.
    public static func arrowHead(tail: CGPoint, tip: CGPoint, length: CGFloat) -> (CGPoint, CGPoint) {
        let angle = atan2(tip.y - tail.y, tip.x - tail.x)
        let spread: CGFloat = .pi / 7
        let left = CGPoint(x: tip.x - length * cos(angle - spread), y: tip.y - length * sin(angle - spread))
        let right = CGPoint(x: tip.x - length * cos(angle + spread), y: tip.y - length * sin(angle + spread))
        return (left, right)
    }

    public var isBox: Bool { [.rectangle, .ellipse, .highlight, .pixelate].contains(kind) }
    public var isSegment: Bool { kind == .arrow || kind == .line }

    /// The box for box kinds.
    public var box: CGRect { Annotation.rect(from: start, to: end) }

    var arrowHeadLength: CGFloat { max(width * 4.5, 14) }

    /// Padding around text drawn on a background color.
    var textInset: CGFloat { fill == nil ? 0 : size * 0.3 }

    /// Text block size without the background inset.
    var textBlockSize: CGSize {
        let font = AnnotationRenderer.font(size)
        let lines = text.isEmpty ? [" "] : text.components(separatedBy: "\n")
        var w: CGFloat = 0
        for line in lines {
            let ct = AnnotationRenderer.line(line, font: font, color: color)
            w = max(w, CGFloat(CTLineGetTypographicBounds(ct, nil, nil, nil)))
        }
        return CGSize(width: w, height: CGFloat(lines.count) * size * 1.2)
    }

    /// Everything the annotation paints, used for hit testing, selection and canvas growth.
    public var bounds: CGRect {
        switch kind {
        case .arrow, .line:
            let pad = kind == .arrow ? max(arrowHeadLength, width) : width
            return Annotation.rect(from: start, to: end).insetBy(dx: -pad, dy: -pad)
        case .rectangle, .ellipse:
            return box.insetBy(dx: -width / 2, dy: -width / 2)
        case .highlight, .pixelate:
            return box
        case .text:
            let s = textBlockSize
            let i = textInset
            return CGRect(x: start.x - i, y: start.y - s.height - i, width: s.width + 2 * i, height: s.height + 2 * i)
        case .counter:
            return CGRect(x: start.x - size / 2, y: start.y - size / 2, width: size, height: size)
        }
    }

    /// Whether a click at `p` picks this annotation. `tolerance` is in image pixels.
    public func hitTest(_ p: CGPoint, tolerance: CGFloat) -> Bool {
        switch kind {
        case .arrow, .line:
            return Annotation.distance(from: p, toSegment: start, end) <= width / 2 + tolerance
        case .rectangle:
            let r = box
            if fill != nil { return r.insetBy(dx: -tolerance, dy: -tolerance).contains(p) }
            let outer = r.insetBy(dx: -(width / 2 + tolerance), dy: -(width / 2 + tolerance))
            let inner = r.insetBy(dx: width / 2 + tolerance, dy: width / 2 + tolerance)
            return outer.contains(p) && (inner.isNull || inner.isEmpty || !inner.contains(p))
        case .ellipse:
            let r = box
            let a = max(r.width / 2, 1), b = max(r.height / 2, 1)
            let dx = (p.x - r.midX) / a, dy = (p.y - r.midY) / b
            let d = (dx * dx + dy * dy).squareRoot()
            if fill != nil { return d <= 1 + tolerance / min(a, b) }
            return abs(d - 1) * min(a, b) <= width / 2 + tolerance
        case .highlight, .pixelate, .text, .counter:
            return bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(p)
        }
    }

    /// Points the user can drag to reshape. Text and counters only move.
    public var handles: [CGPoint] {
        if isSegment { return [start, end] }
        if isBox {
            let r = box
            return [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                    CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)]
        }
        return []
    }

    public func moved(by d: CGVector) -> Annotation {
        var a = self
        a.start = CGPoint(x: start.x + d.dx, y: start.y + d.dy)
        a.end = CGPoint(x: end.x + d.dx, y: end.y + d.dy)
        return a
    }

    /// The annotation with handle `index` (from `handles`) dragged to `p`.
    public func movingHandle(_ index: Int, to p: CGPoint) -> Annotation {
        var a = self
        if isSegment {
            if index == 0 { a.start = p } else { a.end = p }
        } else if isBox {
            let corners = handles
            a.start = corners[(index + 2) % 4] // the opposite corner stays put
            a.end = p
        }
        return a
    }

    public static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let len2 = dx * dx + dy * dy
        guard len2 > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}

/// Draws annotations into a CoreGraphics context whose coordinates are image pixels.
public enum AnnotationRenderer {
    /// Source for pixelation: an image and the offset that maps annotation coordinates into it.
    public struct PixelSource {
        public let image: CGImage
        public let offset: CGPoint

        public init(image: CGImage, offset: CGPoint) {
            self.image = image
            self.offset = offset
        }
    }

    public static func draw(_ annotations: [Annotation], source: PixelSource?, in ctx: CGContext) {
        for annotation in annotations { draw(annotation, source: source, in: ctx) }
    }

    public static func draw(_ a: Annotation, source: PixelSource?, in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        switch a.kind {
        case .arrow:
            ctx.setStrokeColor(a.color.cgColor)
            ctx.setFillColor(a.color.cgColor)
            ctx.setLineWidth(a.width)
            let (left, right) = Annotation.arrowHead(tail: a.start, tip: a.end, length: a.arrowHeadLength)
            // Stop the shaft inside the head so the tip stays sharp.
            let mid = CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2)
            ctx.move(to: a.start)
            ctx.addLine(to: mid)
            ctx.strokePath()
            ctx.move(to: a.end)
            ctx.addLine(to: left)
            ctx.addLine(to: right)
            ctx.closePath()
            ctx.fillPath()

        case .line:
            ctx.setStrokeColor(a.color.cgColor)
            ctx.setLineWidth(a.width)
            ctx.move(to: a.start)
            ctx.addLine(to: a.end)
            ctx.strokePath()

        case .rectangle:
            let r = a.box
            let path = CGPath(roundedRect: r, cornerWidth: min(4, r.width / 2), cornerHeight: min(4, r.height / 2), transform: nil)
            if let fill = a.fill {
                ctx.setFillColor(fill.cgColor)
                ctx.addPath(path)
                ctx.fillPath()
            }
            ctx.setStrokeColor(a.color.cgColor)
            ctx.setLineWidth(a.width)
            ctx.addPath(path)
            ctx.strokePath()

        case .ellipse:
            if let fill = a.fill {
                ctx.setFillColor(fill.cgColor)
                ctx.fillEllipse(in: a.box)
            }
            ctx.setStrokeColor(a.color.cgColor)
            ctx.setLineWidth(a.width)
            ctx.strokeEllipse(in: a.box)

        case .highlight:
            ctx.setFillColor(RGBA(a.color.r, a.color.g, a.color.b, 0.35).cgColor)
            ctx.setBlendMode(.multiply)
            ctx.fill(a.box)

        case .pixelate:
            guard let source else { return }
            let r = a.box.integral
            let inSource = r.offsetBy(dx: source.offset.x, dy: source.offset.y)
            guard let (patch, covered) = pixelated(source.image, rect: inSource) else { return }
            ctx.interpolationQuality = .none
            ctx.draw(patch, in: covered.offsetBy(dx: -source.offset.x, dy: -source.offset.y))

        case .text:
            drawText(a, in: ctx)

        case .counter:
            let rect = a.bounds
            ctx.setFillColor(a.color.cgColor)
            ctx.fillEllipse(in: rect)
            let numberColor = a.fill ?? .white
            ctx.setStrokeColor(numberColor.cgColor)
            ctx.setLineWidth(max(2, a.size / 14))
            ctx.strokeEllipse(in: rect.insetBy(dx: a.size / 28 + 1, dy: a.size / 28 + 1))
            let ct = line("\(a.number)", font: font(a.size * 0.55), color: numberColor)
            // Glyph bounds do not depend on the context's text position, unlike image bounds.
            let glyphs = CTLineGetBoundsWithOptions(ct, .useGlyphPathBounds)
            ctx.textMatrix = .identity
            ctx.textPosition = CGPoint(x: a.start.x - glyphs.width / 2 - glyphs.minX,
                                       y: a.start.y - glyphs.height / 2 - glyphs.minY)
            CTLineDraw(ct, ctx)
        }
    }

    static func font(_ size: CGFloat) -> CTFont {
        CTFontCreateWithName("HelveticaNeue-Bold" as CFString, max(size, 1), nil)
    }

    static func line(_ string: String, font: CTFont, color: RGBA) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [
            kCTFontAttributeName as NSAttributedString.Key: font,
            kCTForegroundColorAttributeName as NSAttributedString.Key: color.cgColor,
        ]))
    }

    /// Text from its top-left corner. Without a background it gets a soft dark outline so it
    /// reads on any image.
    static func drawText(_ a: Annotation, in ctx: CGContext) {
        let font = font(a.size)
        if let fill = a.fill {
            let r = a.bounds
            ctx.setFillColor(fill.cgColor)
            ctx.addPath(CGPath(roundedRect: r, cornerWidth: a.size * 0.25, cornerHeight: a.size * 0.25, transform: nil))
            ctx.fillPath()
        } else {
            ctx.setShadow(offset: .zero, blur: a.size / 5, color: RGBA(0, 0, 0, 0.55).cgColor)
        }
        ctx.textMatrix = .identity
        let ascent = CTFontGetAscent(font)
        var y = a.start.y - ascent
        for text in a.text.components(separatedBy: "\n") {
            ctx.textPosition = CGPoint(x: a.start.x, y: y)
            CTLineDraw(line(text, font: font, color: a.color), ctx)
            y -= a.size * 1.2
        }
    }

    /// A downscaled copy of `rect` from `image`, drawn back without smoothing to look
    /// pixelated, and the part of `rect` it covers. `rect` uses bottom-left coordinates;
    /// CGImage cropping uses top-left.
    static func pixelated(_ image: CGImage, rect: CGRect) -> (CGImage, CGRect)? {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let r = rect.integral.intersection(bounds)
        guard !r.isNull, r.width >= 2, r.height >= 2 else { return nil }
        let flipped = CGRect(x: r.minX, y: CGFloat(image.height) - r.maxY, width: r.width, height: r.height)
        guard let crop = image.cropping(to: flipped) else { return nil }
        let block: CGFloat = max(8, min(r.width, r.height) / 12)
        let w = max(1, Int(r.width / block)), h = max(1, Int(r.height / block))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let out = ctx.makeImage() else { return nil }
        return (out, r)
    }
}
