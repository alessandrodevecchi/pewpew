import AppKit
import CoreText
import QuartzCore
import PewPewCore

// MARK: - Timing helpers

/// 0 before `a`, 1 after `b`, linear in between.
private func ramp(_ t: CFTimeInterval, _ a: CFTimeInterval, _ b: CFTimeInterval) -> CGFloat {
    CGFloat(min(1, max(0, (t - a) / (b - a))))
}

/// Piecewise linear value through `(x, value)` stops.
private func key(_ x: CGFloat, _ stops: [(CGFloat, CGFloat)]) -> CGFloat {
    guard let first = stops.first, let last = stops.last else { return 0 }
    if x <= first.0 { return first.1 }
    if x >= last.0 { return last.1 }
    for i in 1..<stops.count where x <= stops[i].0 {
        let (x0, v0) = stops[i - 1], (x1, v1) = stops[i]
        return v0 + (v1 - v0) * (x - x0) / max(0.0001, x1 - x0)
    }
    return last.1
}

/// CSS `cubic-bezier(x1, y1, x2, y2)`.
private func bezier(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat) -> CGFloat {
    guard x > 0, x < 1 else { return min(1, max(0, x)) }
    var t = x
    for _ in 0..<8 {
        let u = 1 - t
        let fx = 3 * u * u * t * x1 + 3 * u * t * t * x2 + t * t * t - x
        let dx = 3 * u * u * x1 + 6 * u * t * (x2 - x1) + 3 * t * t * (1 - x2)
        guard abs(dx) > 0.0001 else { break }
        t = min(1, max(0, t - fx / dx))
    }
    let u = 1 - t
    return 3 * u * u * t * y1 + 3 * u * t * t * y2 + t * t * t
}

private func easeOut(_ x: CGFloat) -> CGFloat { 1 - pow(1 - x, 3) }

// MARK: - Scene

/// The layers of one send animation plus a function that poses them at a time `t`.
///
/// Nothing here uses Core Animation's own timing: `apply(_:)` sets plain model values, so
/// the frame shown at `t` on screen is the frame a snapshot renders at `t`.
@MainActor
final class SendScene {
    let root = CALayer()
    private(set) var duration: CFTimeInterval = 1
    private var steps: [(CFTimeInterval) -> Void] = []

    /// - Parameters:
    ///   - size: size of the overlay; all other values are in its coordinates, y up.
    ///   - source: frame of the preview the capture leaves from.
    ///   - target: frame of the Herdr window, when known.
    init(theme: AppTheme, size: CGSize, source: CGRect, to end: CGPoint, target: CGRect?) {
        root.bounds = CGRect(origin: .zero, size: size)
        root.anchorPoint = .zero
        root.position = .zero
        let start = Self.exitPoint(of: source, toward: end)
        switch theme.palette.sendEffect {
        case .glide: buildGlide(from: start, to: end, target: target)
        case .arrow: buildArrow(from: start, to: end)
        case .tracer: buildTracer(from: start, to: end, source: source)
        case .laser: buildLaser(from: start, to: end)
        }
        apply(0)
    }

    func apply(_ t: CFTimeInterval) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for step in steps { step(t) }
        CATransaction.commit()
    }

    /// Where the line from the center of `rect` to `point` leaves the rectangle.
    static func exitPoint(of rect: CGRect, toward point: CGPoint) -> CGPoint {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let dx = point.x - c.x, dy = point.y - c.y
        guard rect.width > 0, rect.height > 0, abs(dx) + abs(dy) > 0.001, !rect.contains(point) else { return c }
        let kx = dx == 0 ? CGFloat.infinity : (rect.width / 2) / abs(dx)
        let ky = dy == 0 ? CGFloat.infinity : (rect.height / 2) / abs(dy)
        let k = min(kx, ky)
        return CGPoint(x: c.x + dx * k, y: c.y + dy * k)
    }

    private func shape(_ path: CGPath, fill: NSColor? = nil, stroke: NSColor? = nil, width: CGFloat = 0) -> CAShapeLayer {
        let layer = CAShapeLayer()
        layer.path = path
        layer.fillColor = fill?.cgColor
        layer.strokeColor = stroke?.cgColor
        layer.lineWidth = width
        layer.lineCap = .round
        layer.lineJoin = .round
        return layer
    }

    private func polygon(_ points: [(CGFloat, CGFloat)], closed: Bool = true) -> CGPath {
        let p = CGMutablePath()
        p.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        if closed { p.closeSubpath() }
        return p
    }

    private func line(_ a: CGPoint, _ b: CGPoint) -> CGPath {
        let p = CGMutablePath()
        p.move(to: a); p.addLine(to: b)
        return p
    }

    private func glow(_ layer: CALayer, _ color: NSColor, radius: CGFloat, opacity: Float = 1) {
        layer.shadowColor = color.cgColor
        layer.shadowRadius = radius
        layer.shadowOpacity = opacity
        layer.shadowOffset = .zero
    }

    private func pose(_ layer: CALayer, at p: CGPoint, angle: CGFloat, scale: CGFloat = 1) {
        layer.position = p
        layer.setAffineTransform(CGAffineTransform(rotationAngle: angle).scaledBy(x: scale, y: scale))
    }

    // MARK: System and Nock: a thin arrow glides, the target rings once

    private func buildGlide(from a: CGPoint, to b: CGPoint, target: CGRect?) {
        duration = 1.0
        let accent = Theme.accent
        let angle = atan2(b.y - a.y, b.x - a.x)

        let arrow = CALayer()
        let tail = CAGradientLayer()
        tail.bounds = CGRect(x: 0, y: 0, width: 72, height: 2.5)
        tail.anchorPoint = CGPoint(x: 1, y: 0.5)
        tail.position = CGPoint(x: -2, y: 0)
        tail.startPoint = CGPoint(x: 0, y: 0.5)
        tail.endPoint = CGPoint(x: 1, y: 0.5)
        tail.colors = [accent.withAlphaComponent(0).cgColor, accent.cgColor]
        tail.cornerRadius = 1.25
        let head = shape(polygon([(-9, 8), (0, 0), (-9, -8)], closed: false), stroke: accent, width: 3)
        arrow.addSublayer(tail)
        arrow.addSublayer(head)
        // A white halo keeps the thin line readable on dark and busy backgrounds.
        glow(arrow, .white, radius: 2.5, opacity: 0.85)
        root.addSublayer(arrow)

        let ring: CAShapeLayer
        if let target {
            ring = shape(ThemeArt.roundedPath(target.insetBy(dx: -3, dy: -3), radius: 14), stroke: accent.withAlphaComponent(0.5), width: 5)
        } else {
            ring = shape(CGPath(ellipseIn: CGRect(x: -26, y: -26, width: 52, height: 52), transform: nil), stroke: accent.withAlphaComponent(0.6), width: 4)
            ring.position = b
        }
        ring.opacity = 0
        root.insertSublayer(ring, at: 0)

        steps.append { [unowned self] t in
            let x = ramp(t, 0, 0.5)
            let p = bezier(0.3, 0, 0.1, 1, x)
            self.pose(arrow, at: CGPoint(x: a.x + (b.x - a.x) * p, y: a.y + (b.y - a.y) * p), angle: angle)
            arrow.opacity = Float(key(x, [(0, 0.25), (0.25, 1), (0.8, 1), (1, 0)]))
            let r = ramp(t, 0.42, 1.0)
            ring.opacity = Float(key(r, [(0, 0), (0.22, 1), (0.5, 1), (1, 0)]))
            if target == nil { ring.setAffineTransform(CGAffineTransform(scaleX: 0.7 + 0.5 * easeOut(r), y: 0.7 + 0.5 * easeOut(r))) }
        }
    }

    // MARK: Quiver: a fletched arrow lands with a thud

    private func buildArrow(from a: CGPoint, to b: CGPoint) {
        duration = 1.15
        let angle = atan2(b.y - a.y, b.x - a.x)
        let ux = cos(angle), uy = sin(angle)
        let s: CGFloat = 1.25
        let length = 96 * s

        // Faint line the arrow leaves in the air.
        let trail = CAGradientLayer()
        trail.anchorPoint = CGPoint(x: 0, y: 0.5)
        trail.startPoint = CGPoint(x: 0, y: 0.5)
        trail.endPoint = CGPoint(x: 1, y: 0.5)
        trail.colors = [Ink.gold.withAlphaComponent(0).cgColor, Ink.cream.withAlphaComponent(0.95).cgColor]
        trail.cornerRadius = 1
        glow(trail, Ink.leather, radius: 1.5, opacity: 0.45)
        root.addSublayer(trail)

        // Straw target that shows where the arrow lands.
        let targetLayer = CALayer()
        targetLayer.position = b
        func disc(_ r: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2), transform: nil) }
        let face = shape(disc(27), fill: Ink.cream.withAlphaComponent(0.92), stroke: Ink.leather, width: 2.5)
        let mid = shape(disc(16), fill: Ink.straw, stroke: NSColor(hex: 0xc9973c), width: 2.5)
        let bull = shape(disc(5.5), fill: Ink.fletch)
        [face, mid, bull].forEach(targetLayer.addSublayer)
        glow(targetLayer, Ink.leatherDark, radius: 6, opacity: 0.35)
        targetLayer.shadowOffset = CGSize(width: 0, height: -3)
        targetLayer.opacity = 0
        root.addSublayer(targetLayer)

        // The arrow of the mockup, 96 x 16 units; the tip is the layer's origin.
        let arrow = CALayer()
        let shaft = shape(line(CGPoint(x: -88 * s, y: 0), CGPoint(x: -12 * s, y: 0)), stroke: Ink.walnut, width: 2.6 * s)
        shaft.lineCap = .butt
        let shaftLight = shape(line(CGPoint(x: -86 * s, y: 0.7 * s), CGPoint(x: -14 * s, y: 0.7 * s)), stroke: NSColor(hex: 0x9a6a3f), width: 0.7 * s)
        let headTop = shape(polygon([(0, 0), (-16 * s, 6 * s), (-16 * s, 0)]), fill: NSColor(hex: 0xc59a3a))
        let headBottom = shape(polygon([(0, 0), (-16 * s, 0), (-16 * s, -6 * s)]), fill: Ink.brass)
        arrow.addSublayer(shaft)
        arrow.addSublayer(shaftLight)
        for offset in [CGFloat(0), 9] {
            let x = (offset - 96) * s
            arrow.addSublayer(shape(polygon([(x, 6 * s), (x + 9 * s, 0), (x + 4 * s, 0)]), fill: NSColor(hex: 0xbf4a36)))
            arrow.addSublayer(shape(polygon([(x, -6 * s), (x + 9 * s, 0), (x + 4 * s, 0)]), fill: NSColor(hex: 0x8c2f20)))
        }
        arrow.addSublayer(headTop)
        arrow.addSublayer(headBottom)
        glow(arrow, Ink.leatherDark, radius: 3, opacity: 0.4)
        arrow.shadowOffset = CGSize(width: 0, height: -3)

        // Speed lines, as in the mockup's "Loose" step.
        let speed = CALayer()
        for (dy, len) in [(CGFloat(7), CGFloat(34)), (-7, 46)] {
            let l = shape(line(CGPoint(x: (-104 - len) * s, y: dy * s), CGPoint(x: -104 * s, y: dy * s)), stroke: NSColor(hex: 0xc9973c), width: 2 * s)
            speed.addSublayer(l)
        }
        arrow.addSublayer(speed)
        root.addSublayer(arrow)

        let nock = CGPoint(x: a.x + ux * length * 0.5, y: a.y + uy * length * 0.5)
        steps.append { [unowned self] t in
            // Draw: the arrow appears on the preview's edge and pulls back 8 pt.
            let pull = 8 * easeOut(ramp(t, 0, 0.14))
            let from = CGPoint(x: nock.x - ux * pull, y: nock.y - uy * pull)
            // Loose.
            let p = bezier(0.3, 0.55, 0.35, 1, ramp(t, 0.14, 0.44))
            let tip = CGPoint(x: from.x + (b.x - from.x) * p, y: from.y + (b.y - from.y) * p)
            // Land: the shaft quivers around the tip.
            let tau = t - 0.44
            let wobble = tau > 0 ? 0.11 * CGFloat(sin(tau * 46) * exp(-tau * 9)) : 0
            self.pose(arrow, at: tip, angle: angle + wobble)
            let out = 1 - ramp(t, 0.9, 1.12)
            arrow.opacity = Float(ramp(t, 0, 0.06) * out)
            speed.opacity = Float(key(ramp(t, 0.14, 0.44), [(0, 0), (0.2, 0.9), (0.7, 0.7), (1, 0)]))

            let travelled = max(0, hypot(tip.x - a.x, tip.y - a.y) - length)
            trail.bounds = CGRect(x: 0, y: 0, width: travelled, height: 2)
            self.pose(trail, at: a, angle: angle)
            trail.opacity = Float(1 - ramp(t, 0.44, 0.72))

            let pop = ramp(t, 0.38, 0.5)
            let k = key(pop, [(0, 0.6), (0.7, 1.08), (1, 1)])
            targetLayer.setAffineTransform(CGAffineTransform(scaleX: k, y: k))
            targetLayer.opacity = Float(pop * out)
        }
    }

    // MARK: Tracer: lock, a glowing streak, a dashed trail that stays

    private func buildTracer(from a: CGPoint, to b: CGPoint, source: CGRect) {
        duration = 1.25
        let angle = atan2(b.y - a.y, b.x - a.x)
        let green = Ink.phosphor

        // 01 LOCK: brackets close on the preview.
        let brackets = shape(CGMutablePath(), stroke: green, width: 2)
        brackets.lineCap = .square
        brackets.lineJoin = .miter
        glow(brackets, green, radius: 5, opacity: 0.9)
        root.addSublayer(brackets)

        // The trail that stays behind.
        let trail = shape(line(a, b), stroke: Ink.phosphorMid, width: 2)
        trail.lineCap = .butt
        trail.lineDashPattern = [6, 6]
        glow(trail, green, radius: 3, opacity: 0.55)
        root.addSublayer(trail)

        // 03 HIT: the pane ripples once.
        func circle(_ r: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2), transform: nil) }
        let ripples = [shape(circle(14), stroke: green, width: 2), shape(circle(26), stroke: green, width: 2)]
        for r in ripples {
            r.position = b
            r.opacity = 0
            glow(r, green, radius: 5, opacity: 0.8)
            root.addSublayer(r)
        }

        // 02 TRACE: fading tail, halo, white-hot head.
        let streak = CALayer()
        let tail = CAGradientLayer()
        tail.bounds = CGRect(x: 0, y: 0, width: 116, height: 3.5)
        tail.anchorPoint = CGPoint(x: 1, y: 0.5)
        tail.startPoint = CGPoint(x: 0, y: 0.5)
        tail.endPoint = CGPoint(x: 1, y: 0.5)
        tail.colors = [green.withAlphaComponent(0).cgColor, green.cgColor]
        tail.cornerRadius = 1.75
        glow(tail, green, radius: 6)
        let halo = shape(circle(12), fill: green.withAlphaComponent(0.35))
        let head = shape(circle(5.5), fill: Ink.phosphorWhite)
        glow(head, green, radius: 9)
        [tail, halo, head].forEach(streak.addSublayer)
        root.addSublayer(streak)

        steps.append { [unowned self] t in
            let gap = 18 - 12 * easeOut(ramp(t, 0, 0.14))
            let r = source.insetBy(dx: -gap, dy: -gap)
            let arm: CGFloat = min(14, min(r.width, r.height) / 3)
            let p = CGMutablePath()
            p.addLines(between: [CGPoint(x: r.minX, y: r.maxY - arm), CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX + arm, y: r.maxY)])
            p.addLines(between: [CGPoint(x: r.maxX - arm, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY - arm)])
            p.addLines(between: [CGPoint(x: r.maxX, y: r.minY + arm), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX - arm, y: r.minY)])
            p.addLines(between: [CGPoint(x: r.minX + arm, y: r.minY), CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.minX, y: r.minY + arm)])
            brackets.path = p
            brackets.opacity = Float(ramp(t, 0, 0.07) * (1 - ramp(t, 0.5, 0.7)))

            let fly = bezier(0.3, 0, 0.2, 1, ramp(t, 0.12, 0.42))
            self.pose(streak, at: CGPoint(x: a.x + (b.x - a.x) * fly, y: a.y + (b.y - a.y) * fly), angle: angle)
            streak.opacity = Float(ramp(t, 0.1, 0.14) * (1 - ramp(t, 0.42, 0.54)))
            // The tail is as long as the distance covered so far, up to its full length.
            let covered = hypot(b.x - a.x, b.y - a.y) * fly
            tail.bounds = CGRect(x: 0, y: 0, width: min(116, covered), height: 3.5)

            trail.strokeEnd = fly
            trail.opacity = Float(1 - ramp(t, 1.0, 1.22))

            let hit = ramp(t, 0.42, 0.9)
            for (i, ripple) in ripples.enumerated() {
                let k = 0.6 + 1.1 * easeOut(hit)
                ripple.setAffineTransform(CGAffineTransform(scaleX: k, y: k))
                ripple.opacity = hit > 0 ? Float((i == 0 ? 0.9 : 0.5) * (1 - hit)) : 0
            }
        }
    }

    // MARK: PewPew: charge, a laser bolt, a comic burst

    private func buildLaser(from a: CGPoint, to b: CGPoint) {
        duration = 1.2
        let angle = atan2(b.y - a.y, b.x - a.x)
        let distance = max(1, hypot(b.x - a.x, b.y - a.y))
        let s: CGFloat = 1.5
        let boltLength = 52 * s

        // Pink dashes left in the bolt's wake.
        let dashes = shape(line(a, b), stroke: Ink.pewPink, width: 4 * s)
        dashes.lineCap = .butt
        dashes.lineDashPattern = [NSNumber(value: 10 * s), NSNumber(value: 8 * s)]
        root.addSublayer(dashes)

        // Charge: muzzle bars and loose pixels at the preview's edge.
        let muzzle = CALayer()
        var bars: [CAShapeLayer] = []
        for (x, w, h) in [(CGFloat(10), CGFloat(8), CGFloat(12)), (23, 6, 22)] {
            let bar = shape(CGPath(rect: CGRect(x: -w * s / 2, y: -h * s / 2, width: w * s, height: h * s), transform: nil),
                            fill: Ink.pewYellow, stroke: Ink.pewInk, width: 2)
            bar.lineJoin = .miter
            bar.position = CGPoint(x: x * s, y: 0)
            muzzle.addSublayer(bar)
            bars.append(bar)
        }
        var pixels: [CAShapeLayer] = []
        for (x, y) in [(CGFloat(-10), CGFloat(0)), (-22, 9), (-22, -9)] {
            let px = shape(CGPath(rect: CGRect(x: -3 * s, y: -3 * s, width: 6 * s, height: 6 * s), transform: nil), fill: Ink.pewCyan, stroke: Ink.pewInk, width: 1.5)
            px.lineJoin = .miter
            px.position = CGPoint(x: x * s, y: y * s)
            muzzle.addSublayer(px)
            pixels.append(px)
        }
        root.addSublayer(muzzle)

        // The bolt: pink to yellow to white, with a pink glow.
        let bolt = CAGradientLayer()
        bolt.bounds = CGRect(x: 0, y: 0, width: boltLength, height: 10 * s)
        bolt.anchorPoint = CGPoint(x: 1, y: 0.5)
        bolt.startPoint = CGPoint(x: 0, y: 0.5)
        bolt.endPoint = CGPoint(x: 1, y: 0.5)
        bolt.colors = [Ink.pewPink.cgColor, Ink.pewYellow.cgColor, NSColor.white.cgColor]
        bolt.locations = [0, 0.45, 1]
        bolt.cornerRadius = 5 * s
        glow(bolt, Ink.pewPink, radius: 11)
        bolt.shadowPath = ThemeArt.roundedPath(bolt.bounds.insetBy(dx: -2, dy: -2), radius: 5 * s + 2)
        root.addSublayer(bolt)

        // Hit: pixels fly off the impact.
        var debris: [(CAShapeLayer, CGFloat, CGFloat)] = []
        let debrisColors = [Ink.pewYellow, Ink.pewCyan, Ink.pewPink, Ink.pewYellow, Ink.pewCyan, Ink.pewYellow, Ink.pewPink]
        for (i, color) in debrisColors.enumerated() {
            let size: CGFloat = i % 2 == 0 ? 9 : 7
            let d = shape(CGPath(rect: CGRect(x: -size / 2, y: -size / 2, width: size, height: size), transform: nil), fill: color, stroke: Ink.pewInk, width: 1.5)
            d.lineJoin = .miter
            d.opacity = 0
            root.addSublayer(d)
            // Thrown back toward the shooter, in a fan.
            let spread = angle + .pi + (CGFloat(i) - 3) * 0.42
            debris.append((d, spread, 62 + CGFloat((i * 37) % 30)))
        }

        // The mockup's burst: yellow star, ink outline, ink "PEW".
        let k: CGFloat = 108.0 / 56.0
        let burst = CALayer()
        let star = shape(ThemeArt.burstPath(scale: k), fill: Ink.pewYellow, stroke: Ink.pewInk, width: 2.5 * k)
        star.lineJoin = .miter
        star.miterLimit = 6
        // Sized as in the mockup: the word spans a little under half of the star.
        var wordPath = ThemeArt.textPath("PEW", font: ThemeArt.arcadeFont(size: 24))
        let fit = 25 * k / max(1, wordPath.boundingBoxOfPath.width)
        var shrink = CGAffineTransform(scaleX: fit, y: fit)
        wordPath = wordPath.copy(using: &shrink) ?? wordPath
        let word = shape(wordPath, fill: Ink.pewInk)
        word.position = CGPoint(x: 0, y: -1.2 * k)
        burst.addSublayer(star)
        burst.addSublayer(word)
        burst.position = b
        burst.opacity = 0
        root.addSublayer(burst)

        steps.append { [unowned self] t in
            // Charge.
            self.pose(muzzle, at: a, angle: angle)
            let charge = ramp(t, 0, 0.12)
            for (i, bar) in bars.enumerated() {
                let grow = key(ramp(t, 0.02 + Double(i) * 0.03, 0.12 + Double(i) * 0.03), [(0, 0.2), (0.7, 1.15), (1, 1)])
                bar.setAffineTransform(CGAffineTransform(scaleX: 1, y: grow))
            }
            for (i, px) in pixels.enumerated() {
                px.opacity = Float(ramp(t, Double(i) * 0.03, Double(i) * 0.03 + 0.04))
            }
            muzzle.opacity = Float(min(1, charge * 3) * (1 - ramp(t, 0.16, 0.24)))

            // Pew.
            let fly = ramp(t, 0.12, 0.34)
            let headAt = boltLength * 0.9 + (distance - boltLength * 0.9) * fly
            self.pose(bolt, at: CGPoint(x: a.x + cos(angle) * headAt, y: a.y + sin(angle) * headAt), angle: angle)
            bolt.opacity = t >= 0.12 && t < 0.345 ? 1 : 0
            let wakeEnd = max(0, (headAt - boltLength - 6) / distance)
            dashes.strokeEnd = wakeEnd
            dashes.strokeStart = max(0, wakeEnd - 0.34) + (1 - max(0, wakeEnd - 0.34)) * ramp(t, 0.34, 0.5) * 0.999
            dashes.opacity = Float(1 - ramp(t, 0.36, 0.5))

            // Hit.
            let x = ramp(t, 0.34, 1.16)
            let scale = key(x, [(0, 0.2), (0.13, 1.15), (0.5, 1), (1, 1)])
            let turn = key(x, [(0, 20), (0.13, -6), (0.5, 0), (1, 0)]) * .pi / 180
            burst.setAffineTransform(CGAffineTransform(rotationAngle: turn).scaledBy(x: scale, y: scale))
            burst.opacity = t < 0.34 ? 0 : Float(key(x, [(0, 0), (0.06, 1), (0.84, 1), (1, 0)]))

            let fling = ramp(t, 0.34, 0.74)
            for (i, (d, direction, reach)) in debris.enumerated() {
                let r = 30 + reach * easeOut(fling)
                d.position = CGPoint(x: b.x + cos(direction) * r, y: b.y + sin(direction) * r)
                d.setAffineTransform(CGAffineTransform(rotationAngle: fling * (i % 2 == 0 ? 2.4 : -2.4)))
                d.opacity = fling > 0 ? Float(key(fling, [(0, 0), (0.1, 1), (0.65, 1), (1, 0)])) : 0
            }
        }
    }
}

#if DEBUG
extension SendScene {
    /// Moments worth a snapshot: launch, flight, impact, settle. They follow the timings
    /// in the builders above.
    static func keyTimes(for effect: ThemePalette.SendEffect) -> [CFTimeInterval] {
        switch effect {
        case .glide: return [0.1, 0.28, 0.52, 0.72]
        case .arrow: return [0.1, 0.27, 0.47, 0.75]
        case .tracer: return [0.1, 0.3, 0.46, 0.8]
        case .laser: return [0.09, 0.22, 0.44, 0.7]
        }
    }
}
#endif

// MARK: - Playback

/// Short animation from a preview to the Herdr window when a capture is sent.
@MainActor
enum SendEffect {
    private static var players: [SendPlayer] = []

    #if DEBUG
    /// Frames drawn and seconds taken by the last finished run, for the snapshot self-check.
    private(set) static var lastRun: (frames: Int, seconds: CFTimeInterval)?
    #endif

    /// `from`: the preview's frame in screen coordinates. Returns the overlay window; the
    /// snapshot mode makes it transparent to check unseen that playback runs and cleans up.
    @discardableResult
    static func play(from: NSRect) -> NSWindow {
        let target = herdrWindowFrame()
        let end = target.map { NSPoint(x: $0.midX, y: $0.midY) } ?? NSPoint(x: from.midX + 320, y: from.midY + 260)
        let pad: CGFloat = 150
        var frame = from.union(NSRect(x: end.x, y: end.y, width: 0, height: 0)).insetBy(dx: -pad, dy: -pad)
        // The glide draws a ring around the whole target window.
        if let target, Theme.palette.sendEffect == .glide { frame = frame.union(target.insetBy(dx: -12, dy: -12)) }

        // With "Displays have separate Spaces" (the macOS default) a window draws on one
        // display only, so the shot gets one overlay per display it crosses. Each draws its
        // own copy of the same scene, offset so the slices line up into one straight shot.
        let local: (NSRect) -> CGRect = { $0.offsetBy(dx: -frame.minX, dy: -frame.minY) }
        let slices = NSScreen.screens.map { $0.frame.intersection(frame) }.filter { !$0.isEmpty }
        var windows: [NSWindow] = []
        for slice in slices.isEmpty ? [frame] : slices {
            let window = NSWindow(contentRect: slice, styleMask: .borderless, backing: .buffered, defer: false)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.ignoresMouseEvents = true
            window.level = .statusBar
            window.hasShadow = false
            window.collectionBehavior = [.canJoinAllSpaces, .transient]
            window.isReleasedWhenClosed = false
            window.setFrame(slice, display: false)

            let scene = SendScene(theme: Theme.current, size: frame.size, source: local(from),
                                  to: CGPoint(x: end.x - frame.minX, y: end.y - frame.minY), target: target.map(local))
            let host = CALayer()
            host.masksToBounds = true
            host.addSublayer(scene.root)
            scene.root.position = CGPoint(x: frame.minX - slice.minX, y: frame.minY - slice.minY)
            let view = NSView(frame: NSRect(origin: .zero, size: slice.size))
            view.layer = host
            view.wantsLayer = true
            host.contentsScale = window.backingScaleFactor
            scene.root.contentsScale = window.backingScaleFactor
            window.contentView = view
            window.orderFrontRegardless()

            let player = SendPlayer(window: window, view: view, scene: scene) { finished in
                #if DEBUG
                lastRun = (finished.frames, finished.elapsed)
                #endif
                players.removeAll { $0 === finished }
            }
            players.append(player)
            player.start()
            windows.append(window)
        }
        // The window holding the source, which callers and snapshots treat as the shot's own.
        return windows.first { $0.frame.contains(NSPoint(x: from.midX, y: from.midY)) } ?? windows[0]
    }

    /// Frame of the frontmost Herdr window, in Cocoa screen coordinates. Window bounds and
    /// owner names are readable without the Screen Recording permission.
    static func herdrWindowFrame() -> NSRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let primary = NSScreen.screens.first else { return nil }
        for info in list {
            guard let owner = info[kCGWindowOwnerName as String] as? String, owner.lowercased().contains("herdr"),
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let b = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let w = b["Width"], let h = b["Height"], w > 100, h > 100 else { continue }
            return NSRect(x: x, y: primary.frame.height - (y + h), width: w, height: h)
        }
        return nil
    }
}

/// Drives one scene from the display's refresh, then removes its overlay window.
@MainActor
private final class SendPlayer: NSObject {
    private let window: NSWindow
    private let view: NSView
    private let scene: SendScene
    private let onFinish: @MainActor (SendPlayer) -> Void
    private var link: CADisplayLink?
    private var startTime: CFTimeInterval = 0
    #if DEBUG
    private(set) var frames = 0
    private(set) var elapsed: CFTimeInterval = 0
    #endif

    init(window: NSWindow, view: NSView, scene: SendScene, onFinish: @escaping @MainActor (SendPlayer) -> Void) {
        self.window = window
        self.view = view
        self.scene = scene
        self.onFinish = onFinish
    }

    func start() {
        startTime = CACurrentMediaTime()
        let link = view.displayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        let t = CACurrentMediaTime() - startTime
        #if DEBUG
        frames += 1
        elapsed = t
        #endif
        scene.apply(min(t, scene.duration))
        guard t >= scene.duration else { return }
        link.invalidate()
        self.link = nil
        window.orderOut(nil)
        onFinish(self)
    }
}
