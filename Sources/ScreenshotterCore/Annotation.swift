import CoreGraphics
import CoreText
import Foundation

/// RGBA color with components in 0...1, independent of AppKit.
public struct RGBA: Codable, Equatable, Sendable {
    public var r, g, b, a: CGFloat

    public init(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) {
        self.r = r; self.g = g; self.b = b; self.a = a
    }

    public var cgColor: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

    public static let red = RGBA(0.94, 0.23, 0.2)
    public static let yellow = RGBA(1, 0.84, 0.04)
    public static let white = RGBA(1, 1, 1)
    public static let black = RGBA(0, 0, 0)
}

/// One mark drawn on a capture. Coordinates are image pixels with the origin at the
/// bottom left, matching CoreGraphics.
public enum Annotation: Equatable, Sendable {
    case arrow(from: CGPoint, to: CGPoint, color: RGBA, width: CGFloat)
    case rectangle(CGRect, color: RGBA, width: CGFloat)
    case ellipse(CGRect, color: RGBA, width: CGFloat)
    case highlight(CGRect, color: RGBA)
    case pixelate(CGRect)
    case text(String, at: CGPoint, color: RGBA, size: CGFloat)
    case counter(Int, at: CGPoint, color: RGBA, size: CGFloat)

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
}

/// Draws annotations into a CoreGraphics context in image coordinates.
public enum AnnotationRenderer {
    /// Draws every annotation. `base` is needed for pixelation.
    public static func draw(_ annotations: [Annotation], base: CGImage, in ctx: CGContext) {
        for annotation in annotations { draw(annotation, base: base, in: ctx) }
    }

    public static func draw(_ annotation: Annotation, base: CGImage, in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        switch annotation {
        case let .arrow(from, to, color, width):
            ctx.setStrokeColor(color.cgColor)
            ctx.setFillColor(color.cgColor)
            ctx.setLineWidth(width)
            let headLength = max(width * 4.5, 14)
            let (left, right) = Annotation.arrowHead(tail: from, tip: to, length: headLength)
            // Stop the shaft inside the head so the tip stays sharp.
            let mid = CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2)
            ctx.move(to: from)
            ctx.addLine(to: mid)
            ctx.strokePath()
            ctx.move(to: to)
            ctx.addLine(to: left)
            ctx.addLine(to: right)
            ctx.closePath()
            ctx.fillPath()

        case let .rectangle(rect, color, width):
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(width)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: min(4, rect.width / 2), cornerHeight: min(4, rect.height / 2), transform: nil))
            ctx.strokePath()

        case let .ellipse(rect, color, width):
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(width)
            ctx.strokeEllipse(in: rect)

        case let .highlight(rect, color):
            ctx.setFillColor(RGBA(color.r, color.g, color.b, 0.35).cgColor)
            ctx.setBlendMode(.multiply)
            ctx.fill(rect)

        case let .pixelate(rect):
            guard let patch = pixelated(base, rect: rect) else { return }
            ctx.interpolationQuality = .none
            ctx.draw(patch, in: rect.integral)

        case let .text(string, point, color, size):
            drawText(string, at: point, color: color, size: size, in: ctx)

        case let .counter(number, center, color, size):
            let rect = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
            ctx.setFillColor(color.cgColor)
            ctx.fillEllipse(in: rect)
            ctx.setStrokeColor(RGBA.white.cgColor)
            ctx.setLineWidth(max(2, size / 14))
            ctx.strokeEllipse(in: rect.insetBy(dx: 1, dy: 1))
            let label = "\(number)"
            let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, size * 0.55, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: label, attributes: [
                kCTFontAttributeName as NSAttributedString.Key: font,
                kCTForegroundColorAttributeName as NSAttributedString.Key: RGBA.white.cgColor,
            ]))
            let bounds = CTLineGetImageBounds(line, ctx)
            ctx.textPosition = CGPoint(x: center.x - bounds.width / 2 - bounds.minX, y: center.y - bounds.height / 2 - bounds.minY)
            CTLineDraw(line, ctx)
        }
    }

    /// Text with a soft dark outline so it reads on any background.
    static func drawText(_ string: String, at point: CGPoint, color: RGBA, size: CGFloat, in ctx: CGContext) {
        let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, size, nil)
        ctx.setShadow(offset: .zero, blur: size / 5, color: RGBA(0, 0, 0, 0.55).cgColor)
        var y = point.y
        for line in string.components(separatedBy: "\n") {
            let ctLine = CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: [
                kCTFontAttributeName as NSAttributedString.Key: font,
                kCTForegroundColorAttributeName as NSAttributedString.Key: color.cgColor,
            ]))
            ctx.textPosition = CGPoint(x: point.x, y: y)
            CTLineDraw(ctLine, ctx)
            y -= size * 1.2
        }
    }

    /// A downscaled copy of `rect` from `image`, drawn back without smoothing to look pixelated.
    /// `rect` is in bottom-left image coordinates; CGImage cropping uses top-left.
    static func pixelated(_ image: CGImage, rect: CGRect) -> CGImage? {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let r = rect.integral.intersection(bounds)
        guard r.width >= 2, r.height >= 2 else { return nil }
        let flipped = CGRect(x: r.minX, y: CGFloat(image.height) - r.maxY, width: r.width, height: r.height)
        guard let crop = image.cropping(to: flipped) else { return nil }
        let block: CGFloat = max(8, min(r.width, r.height) / 12)
        let w = max(1, Int(r.width / block)), h = max(1, Int(r.height / block))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()
    }
}
