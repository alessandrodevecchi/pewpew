import AppKit
import CoreText
import PewPewCore

extension NSColor {
    /// `0xRRGGBB` in sRGB.
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
    }
}

/// Colors of the theme mockups, shared by pins, previews, toasts and send animations.
enum Ink {
    // Quiver: leather, brass, parchment.
    static let leather = NSColor(hex: 0x6b3f22)
    static let leatherDark = NSColor(hex: 0x3f2414)
    static let walnut = NSColor(hex: 0x4a2a14)
    static let brass = NSColor(hex: 0x8a5f14)
    static let gold = NSColor(hex: 0xe2b04a)
    static let cream = NSColor(hex: 0xfffaf2)
    static let creamText = NSColor(hex: 0xfff7ea)
    static let straw = NSColor(hex: 0xf4dfae)
    static let fletch = NSColor(hex: 0xa33b2a)
    static let tan = NSColor(hex: 0xcdb593)
    static let quiverText = NSColor(hex: 0x2a1c12)

    // Tracer: phosphor on black.
    static let phosphor = NSColor(hex: 0x39ff9c)
    static let phosphorMid = NSColor(hex: 0x1f6b4a)
    static let phosphorDim = NSColor(hex: 0x14382b)
    static let phosphorSoft = NSColor(hex: 0x7fd9ae)
    static let phosphorWhite = NSColor(hex: 0xeafff4)
    static let tracerText = NSColor(hex: 0xd7ffe9)
    static let tracerPanel = NSColor(hex: 0x0a1512)
    static let tracerKey = NSColor(hex: 0x06120e)
    static let tracerBlack = NSColor(hex: 0x050b09)

    // PewPew: arcade.
    static let pewYellow = NSColor(hex: 0xffe600)
    static let pewPink = NSColor(hex: 0xff3d9a)
    static let pewCyan = NSColor(hex: 0x4cf0ff)
    static let pewInk = NSColor(hex: 0x12021f)
    static let pewPurple = NSColor(hex: 0x5b1fd6)
    static let pewNight = NSColor(hex: 0x1a0533)
    static let pewPanel = NSColor(hex: 0x2a0a52)
}

/// Small deterministic generator, so drawn textures look the same on every redraw.
struct SeededRandom {
    private var state: UInt64

    init(_ seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    /// 0...1
    mutating func unit() -> CGFloat { CGFloat(next() >> 11) / CGFloat(1 << 53) }
    mutating func range(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * unit() }
}

/// Art drawn with CoreGraphics: wood, parchment, pins, the comic burst.
@MainActor
enum ThemeArt {
    /// Heavy, wide display face for PewPew labels. A system stand-in for the mockup's Bungee.
    static func arcadeFont(size: CGFloat) -> NSFont {
        NSFont.systemFont(ofSize: size, weight: .black, width: .expanded)
    }

    static func monoFont(size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: size, weight: weight)
    }

    /// Rounded rectangle with one radius per corner, in a y-up coordinate space.
    static func roundedPath(_ r: CGRect, topLeft: CGFloat, topRight: CGFloat, bottomRight: CGFloat, bottomLeft: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: r.minX + bottomLeft, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: bottomRight)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: topRight)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: topLeft)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: bottomLeft)
        p.closeSubpath()
        return p
    }

    static func roundedPath(_ r: CGRect, radius: CGFloat) -> CGPath {
        let k = max(0, min(radius, min(r.width, r.height) / 2))
        return CGPath(roundedRect: r, cornerWidth: k, cornerHeight: k, transform: nil)
    }

    static func linearGradient(_ ctx: CGContext, colors: [NSColor], locations: [CGFloat]? = nil, from: CGPoint, to: CGPoint) {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let g = CGGradient(colorsSpace: space, colors: colors.map(\.cgColor) as CFArray, locations: locations) else { return }
        ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    static func radialGradient(_ ctx: CGContext, colors: [NSColor], locations: [CGFloat]? = nil, center: CGPoint, radius: CGFloat, focus: CGPoint? = nil) {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let g = CGGradient(colorsSpace: space, colors: colors.map(\.cgColor) as CFArray, locations: locations) else { return }
        ctx.drawRadialGradient(g, startCenter: focus ?? center, startRadius: 0, endCenter: center, endRadius: radius,
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    // MARK: Wood

    /// A walnut board made of planks, with grain that bends around a few knots.
    static func drawWood(_ ctx: CGContext, in rect: CGRect, seed: UInt64 = 7) {
        var rng = SeededRandom(seed)
        ctx.saveGState()
        ctx.clip(to: rect)
        linearGradient(ctx, colors: [NSColor(hex: 0x8d5a31), NSColor(hex: 0x74441f)],
                       from: CGPoint(x: rect.minX, y: rect.maxY), to: CGPoint(x: rect.minX, y: rect.minY))

        let plankCount = max(2, Int((rect.height / 54).rounded()))
        let plankHeight = rect.height / CGFloat(plankCount)
        for index in 0..<plankCount {
            let plank = CGRect(x: rect.minX, y: rect.minY + CGFloat(index) * plankHeight, width: rect.width, height: plankHeight)
            ctx.saveGState()
            ctx.clip(to: plank)

            // Each plank is cut from a different board: shift its tone a little.
            let tone = rng.range(-1, 1)
            ctx.setFillColor((tone > 0 ? NSColor(hex: 0xd9a066, alpha: 0.16 * tone) : NSColor(hex: 0x2c1608, alpha: -0.2 * tone)).cgColor)
            ctx.fill(plank)

            // Knots bend the grain around them.
            var knots: [(c: CGPoint, rx: CGFloat, ry: CGFloat)] = []
            if rng.unit() < 0.6, plank.width > 160 {
                knots.append((CGPoint(x: plank.minX + rng.range(0.12, 0.88) * plank.width, y: plank.minY + rng.range(0.3, 0.7) * plank.height),
                              rng.range(9, 15), rng.range(3.5, 5.5)))
            }
            let a1 = rng.range(1.2, 3.2), f1 = rng.range(0.006, 0.014), p1 = rng.range(0, 6.28)
            let a2 = rng.range(0.4, 1.1), f2 = rng.range(0.03, 0.06), p2 = rng.range(0, 6.28)

            // Wide soft bands of early and late wood.
            for _ in 0..<5 {
                let y = plank.minY + rng.unit() * plank.height
                let band = CGMutablePath()
                var x = plank.minX - 4
                var first = true
                while x <= plank.maxX + 8 {
                    let pt = CGPoint(x: x, y: grainY(x: x, y: y, a1: a1, f1: f1, p1: p1, a2: a2, f2: f2, p2: p2, knots: knots))
                    if first { band.move(to: pt); first = false } else { band.addLine(to: pt) }
                    x += 8
                }
                ctx.addPath(band)
                ctx.setLineWidth(rng.range(5, 12))
                ctx.setStrokeColor((rng.unit() < 0.5 ? NSColor(hex: 0x3a1e0c, alpha: rng.range(0.05, 0.11))
                                                     : NSColor(hex: 0xe0aa6e, alpha: rng.range(0.05, 0.1))).cgColor)
                ctx.strokePath()
            }

            // Fine grain lines.
            var y = plank.minY - 2
            while y < plank.maxY + 2 {
                let line = CGMutablePath()
                var x = plank.minX - 4
                var first = true
                let wobble = rng.range(0.85, 1.15)
                while x <= plank.maxX + 6 {
                    let pt = CGPoint(x: x, y: grainY(x: x, y: y, a1: a1 * wobble, f1: f1, p1: p1, a2: a2, f2: f2, p2: p2, knots: knots))
                    if first { line.move(to: pt); first = false } else { line.addLine(to: pt) }
                    x += 5
                }
                ctx.addPath(line)
                let dark = rng.unit() < 0.72
                ctx.setLineWidth(rng.range(0.35, dark ? 1.25 : 0.9))
                ctx.setStrokeColor((dark ? NSColor(hex: 0x2e1607, alpha: rng.range(0.1, 0.42))
                                         : NSColor(hex: 0xf0c48d, alpha: rng.range(0.08, 0.26))).cgColor)
                ctx.strokePath()
                y += rng.range(1.0, 2.4)
            }

            // Pores: short dark dashes along the grain.
            for _ in 0..<Int(plank.width * plank.height / 260) {
                let x = plank.minX + rng.unit() * plank.width
                let y0 = plank.minY + rng.unit() * plank.height
                let len = rng.range(3, 11)
                let y1 = grainY(x: x, y: y0, a1: a1, f1: f1, p1: p1, a2: a2, f2: f2, p2: p2, knots: knots)
                let y2 = grainY(x: x + len, y: y0, a1: a1, f1: f1, p1: p1, a2: a2, f2: f2, p2: p2, knots: knots)
                ctx.move(to: CGPoint(x: x, y: y1)); ctx.addLine(to: CGPoint(x: x + len, y: y2))
                ctx.setLineWidth(rng.range(0.4, 0.8))
                ctx.setStrokeColor(NSColor(hex: 0x23100a, alpha: rng.range(0.12, 0.3)).cgColor)
                ctx.strokePath()
            }

            for knot in knots {
                let r = CGRect(x: knot.c.x - knot.rx * 0.62, y: knot.c.y - knot.ry * 0.9, width: knot.rx * 1.24, height: knot.ry * 1.8)
                ctx.saveGState()
                ctx.addEllipse(in: r); ctx.clip()
                radialGradient(ctx, colors: [NSColor(hex: 0x1d0d05), NSColor(hex: 0x4a2710), NSColor(hex: 0x5e3416, alpha: 0.6)],
                               locations: [0, 0.6, 1], center: knot.c, radius: knot.rx * 0.7)
                ctx.restoreGState()
                for ring in 1...3 {
                    let k = 1 + CGFloat(ring) * 0.32
                    ctx.addEllipse(in: CGRect(x: knot.c.x - knot.rx * 0.62 * k, y: knot.c.y - knot.ry * 0.9 * k, width: knot.rx * 1.24 * k, height: knot.ry * 1.8 * k))
                    ctx.setLineWidth(0.7)
                    ctx.setStrokeColor(NSColor(hex: 0x2a1407, alpha: 0.34 - CGFloat(ring) * 0.08).cgColor)
                    ctx.strokePath()
                }
            }

            // A butt joint where two boards meet.
            if rng.unit() < 0.7, plank.width > 220 {
                let x = plank.minX + rng.range(0.2, 0.8) * plank.width
                ctx.setFillColor(NSColor(hex: 0x1c0d05, alpha: 0.55).cgColor)
                ctx.fill(CGRect(x: x, y: plank.minY, width: 1, height: plank.height))
                ctx.setFillColor(NSColor(hex: 0xf0c48d, alpha: 0.14).cgColor)
                ctx.fill(CGRect(x: x + 1, y: plank.minY, width: 0.75, height: plank.height))
            }
            ctx.restoreGState()

            // Seam between planks: a dark groove with a lit lower lip.
            if index > 0 {
                ctx.setFillColor(NSColor(hex: 0x1c0d05, alpha: 0.6).cgColor)
                ctx.fill(CGRect(x: rect.minX, y: plank.minY - 0.6, width: rect.width, height: 1.2))
                ctx.setFillColor(NSColor(hex: 0xf0c48d, alpha: 0.16).cgColor)
                ctx.fill(CGRect(x: rect.minX, y: plank.minY - 1.5, width: rect.width, height: 0.8))
            }
        }

        // Light falls from the top left; the far corner sits in shade.
        linearGradient(ctx, colors: [NSColor(white: 1, alpha: 0.12), NSColor(white: 1, alpha: 0), NSColor(white: 0, alpha: 0.2)],
                       locations: [0, 0.45, 1], from: CGPoint(x: rect.minX, y: rect.maxY), to: CGPoint(x: rect.maxX, y: rect.minY))
        ctx.restoreGState()
    }

    private static func grainY(x: CGFloat, y: CGFloat, a1: CGFloat, f1: CGFloat, p1: CGFloat, a2: CGFloat, f2: CGFloat, p2: CGFloat,
                               knots: [(c: CGPoint, rx: CGFloat, ry: CGFloat)]) -> CGFloat {
        var out = y + a1 * sin(x * f1 + p1) + a2 * sin(x * f2 + p2)
        for knot in knots {
            let dx = (x - knot.c.x) / (knot.rx * 1.5)
            let dy = (y - knot.c.y) / (knot.ry * 2.6)
            let push = exp(-(dx * dx) - (dy * dy) * 0.6)
            out += (y >= knot.c.y ? 1 : -1) * knot.ry * 1.25 * push
        }
        return out
    }

    // MARK: Parchment

    /// Outline of a hand-cut sheet: almost a rectangle, with slightly uneven edges.
    static func parchmentPath(in rect: CGRect, seed: UInt64 = 11) -> CGPath {
        var rng = SeededRandom(seed)
        let path = CGMutablePath()
        var points: [CGPoint] = []
        let step: CGFloat = 13
        func edge(from a: CGPoint, to b: CGPoint, normal: CGPoint) {
            let length = hypot(b.x - a.x, b.y - a.y)
            let count = max(2, Int(length / step))
            var drift: CGFloat = 0
            for i in 0..<count {
                let t = CGFloat(i) / CGFloat(count)
                drift = drift * 0.6 + rng.range(-0.55, 0.55)
                // Corners stay put, the middle of each edge wanders.
                let k = min(1, min(t, 1 - t) * 6)
                points.append(CGPoint(x: a.x + (b.x - a.x) * t + normal.x * drift * k, y: a.y + (b.y - a.y) * t + normal.y * drift * k))
            }
        }
        let c: CGFloat = 2.5 // worn corners
        edge(from: CGPoint(x: rect.minX + c, y: rect.minY), to: CGPoint(x: rect.maxX - c, y: rect.minY), normal: CGPoint(x: 0, y: 1))
        points.append(CGPoint(x: rect.maxX - c, y: rect.minY))
        edge(from: CGPoint(x: rect.maxX, y: rect.minY + c), to: CGPoint(x: rect.maxX, y: rect.maxY - c), normal: CGPoint(x: -1, y: 0))
        points.append(CGPoint(x: rect.maxX, y: rect.maxY - c))
        edge(from: CGPoint(x: rect.maxX - c, y: rect.maxY), to: CGPoint(x: rect.minX + c, y: rect.maxY), normal: CGPoint(x: 0, y: -1))
        points.append(CGPoint(x: rect.minX + c, y: rect.maxY))
        edge(from: CGPoint(x: rect.minX, y: rect.maxY - c), to: CGPoint(x: rect.minX, y: rect.minY + c), normal: CGPoint(x: 1, y: 0))
        points.append(CGPoint(x: rect.minX, y: rect.minY + c))
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }

    /// An aged sheet: warm tone, darker toward the edges, fibers and a few specks.
    static func drawParchment(_ ctx: CGContext, in rect: CGRect, seed: UInt64 = 11) {
        var rng = SeededRandom(seed &+ 101)
        let path = parchmentPath(in: rect, seed: seed)

        // Shadow on the board: the sheet lifts a little at the bottom.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 1.5, height: -4), blur: 9, color: NSColor(hex: 0x140803, alpha: 0.6).cgColor)
        ctx.addPath(path)
        ctx.setFillColor(NSColor(hex: 0xf1e2c0).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        radialGradient(ctx, colors: [NSColor(hex: 0xf8eed6), NSColor(hex: 0xf1e2c0), NSColor(hex: 0xe6d0a2)], locations: [0, 0.62, 1],
                       center: CGPoint(x: rect.midX, y: rect.midY), radius: hypot(rect.width, rect.height) * 0.56,
                       focus: CGPoint(x: rect.minX + rect.width * 0.42, y: rect.minY + rect.height * 0.58))

        // Faint stains.
        for _ in 0..<4 {
            let c = CGPoint(x: rect.minX + rng.unit() * rect.width, y: rect.minY + rng.unit() * rect.height)
            radialGradient(ctx, colors: [NSColor(hex: 0xb98a4a, alpha: rng.range(0.05, 0.1)), NSColor(hex: 0xb98a4a, alpha: 0)],
                           center: c, radius: rng.range(26, 70))
        }
        // Fibers.
        for _ in 0..<Int(rect.width * rect.height / 420) {
            let p = CGPoint(x: rect.minX + rng.unit() * rect.width, y: rect.minY + rng.unit() * rect.height)
            let angle = rng.range(0, .pi)
            let len = rng.range(2, 7)
            ctx.move(to: p)
            ctx.addLine(to: CGPoint(x: p.x + cos(angle) * len, y: p.y + sin(angle) * len))
            ctx.setLineWidth(rng.range(0.3, 0.6))
            ctx.setStrokeColor((rng.unit() < 0.7 ? NSColor(hex: 0x8a6535, alpha: rng.range(0.06, 0.16)) : NSColor(white: 1, alpha: rng.range(0.15, 0.35))).cgColor)
            ctx.strokePath()
        }
        // Specks.
        for _ in 0..<Int(rect.width * rect.height / 1500) {
            let p = CGPoint(x: rect.minX + rng.unit() * rect.width, y: rect.minY + rng.unit() * rect.height)
            let r = rng.range(0.3, 0.9)
            ctx.setFillColor(NSColor(hex: 0x6e4a22, alpha: rng.range(0.1, 0.28)).cgColor)
            ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        }
        // Edges toasted by age: an inner shadow that follows the cut.
        ctx.setShadow(offset: .zero, blur: 14, color: NSColor(hex: 0x8a5a22, alpha: 0.7).cgColor)
        ctx.addPath(path)
        ctx.setLineWidth(3)
        ctx.setStrokeColor(NSColor(hex: 0xa9793c, alpha: 0.55).cgColor)
        ctx.strokePath()
        ctx.restoreGState()

        ctx.addPath(path)
        ctx.setLineWidth(0.6)
        ctx.setStrokeColor(NSColor(hex: 0x7a5426, alpha: 0.5).cgColor)
        ctx.strokePath()
    }

    // MARK: Pins and tacks

    /// The red pushpin of the Quiver mockup. `tip` is where the needle enters the sheet; the
    /// head sits above it. Total height is about 34 pt.
    static func drawPushpin(_ ctx: CGContext, tip: CGPoint, pressed: Bool = false) {
        let lift: CGFloat = pressed ? 20 : 24
        let head = CGPoint(x: tip.x, y: tip.y + lift)
        let radius: CGFloat = 10.5

        // Shadow thrown on the sheet, down and to the right.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 4, height: -6), blur: 5, color: NSColor(white: 0, alpha: 0.42).cgColor)
        ctx.setFillColor(NSColor(hex: 0x7a1a14).cgColor)
        ctx.fillEllipse(in: CGRect(x: head.x - radius, y: head.y - radius, width: radius * 2, height: radius * 2))
        ctx.restoreGState()

        // Needle: steel, lighter on the left.
        ctx.saveGState()
        let needle = CGRect(x: tip.x - 1.1, y: tip.y, width: 2.2, height: lift - 4)
        ctx.addPath(roundedPath(needle, radius: 1.1)); ctx.clip()
        linearGradient(ctx, colors: [NSColor(hex: 0xd7dce1), NSColor(hex: 0x6a7077), NSColor(hex: 0x3f444a)],
                       from: CGPoint(x: needle.minX, y: 0), to: CGPoint(x: needle.maxX, y: 0))
        ctx.restoreGState()
        // The hole it makes.
        ctx.setFillColor(NSColor(white: 0, alpha: 0.4).cgColor)
        ctx.fillEllipse(in: CGRect(x: tip.x - 1.8, y: tip.y - 1.1, width: 3.6, height: 2.2))

        // Collar under the head.
        ctx.setFillColor(NSColor(hex: 0x6e1611).cgColor)
        ctx.fillEllipse(in: CGRect(x: head.x - 4.6, y: head.y - radius - 2.4, width: 9.2, height: 5.6))

        // Glossy head.
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: head.x - radius, y: head.y - radius, width: radius * 2, height: radius * 2)); ctx.clip()
        radialGradient(ctx, colors: [NSColor(hex: 0xe8564a), NSColor(hex: 0xb3261e), NSColor(hex: 0x761510)], locations: [0, 0.55, 1],
                       center: head, radius: radius * 1.25, focus: CGPoint(x: head.x - 3.6, y: head.y + 3.8))
        ctx.restoreGState()
        ctx.setStrokeColor(NSColor(hex: 0x5c100c, alpha: 0.8).cgColor)
        ctx.setLineWidth(0.75)
        ctx.strokeEllipse(in: CGRect(x: head.x - radius + 0.4, y: head.y - radius + 0.4, width: radius * 2 - 0.8, height: radius * 2 - 0.8))
        // Highlight, as in the mockup.
        ctx.setFillColor(NSColor(hex: 0xf7a79e, alpha: 0.95).cgColor)
        ctx.fillEllipse(in: CGRect(x: head.x - 6.6, y: head.y + 0.6, width: 6.2, height: 5.6))
        ctx.setFillColor(NSColor(white: 1, alpha: 0.8).cgColor)
        ctx.fillEllipse(in: CGRect(x: head.x - 5.4, y: head.y + 2.8, width: 2.4, height: 2))
    }

    /// A domed brass tack.
    static func drawTack(_ ctx: CGContext, center c: CGPoint, radius r: CGFloat = 4.2) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 1, height: -1.6), blur: 2.2, color: NSColor(white: 0, alpha: 0.55).cgColor)
        ctx.setFillColor(NSColor(hex: 0x8a6420).cgColor)
        ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)); ctx.clip()
        radialGradient(ctx, colors: [NSColor(hex: 0xfff1c4), NSColor(hex: 0xd9a843), NSColor(hex: 0x86601c)], locations: [0, 0.5, 1],
                       center: c, radius: r * 1.2, focus: CGPoint(x: c.x - r * 0.35, y: c.y + r * 0.4))
        ctx.restoreGState()
        ctx.setStrokeColor(NSColor(hex: 0x5b3f10, alpha: 0.9).cgColor)
        ctx.setLineWidth(0.6)
        ctx.strokeEllipse(in: CGRect(x: c.x - r + 0.3, y: c.y - r + 0.3, width: r * 2 - 0.6, height: r * 2 - 0.6))
    }

    // MARK: Shapes shared with the send animation

    /// The comic burst of the PewPew mockup, 56 x 56 units, y up, centered on the origin.
    static func burstPath(scale: CGFloat) -> CGPath {
        let pts: [(CGFloat, CGFloat)] = [
            (28, 0), (34, 12), (46, 5), (44, 19), (56, 22), (46, 30), (54, 42), (40, 41), (38, 55),
            (28, 45), (18, 55), (16, 41), (2, 42), (10, 30), (0, 22), (12, 19), (10, 5), (22, 12),
        ]
        let p = CGMutablePath()
        for (i, pt) in pts.enumerated() {
            let q = CGPoint(x: (pt.0 - 28) * scale, y: (28 - pt.1) * scale)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath()
        return p
    }

    /// Outline of `string` set in `font`, centered on the origin.
    static func textPath(_ string: String, font: NSFont) -> CGPath {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [.font: font]))
        let path = CGMutablePath()
        for run in (CTLineGetGlyphRuns(line) as? [CTRun]) ?? [] {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            guard let value = attributes[kCTFontAttributeName as String] else { continue }
            let runFont = value as! CTFont
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
            for i in 0..<count {
                guard let glyph = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) else { continue }
                path.addPath(glyph, transform: CGAffineTransform(translationX: positions[i].x, y: positions[i].y))
            }
        }
        let box = path.boundingBoxOfPath
        guard !box.isNull, !box.isEmpty else { return path }
        var center = CGAffineTransform(translationX: -box.midX, y: -box.midY)
        return path.copy(using: &center) ?? path
    }

    /// Fits `size` inside `rect`, keeping its proportions, centered.
    static func aspectFit(_ size: CGSize, in rect: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0, rect.width > 0, rect.height > 0 else { return rect }
        let k = min(rect.width / size.width, rect.height / size.height)
        let w = (size.width * k).rounded(), h = (size.height * k).rounded()
        return CGRect(x: (rect.midX - w / 2).rounded(), y: (rect.midY - h / 2).rounded(), width: w, height: h)
    }
}

// MARK: - Send glyph

extension ThemeArt {
    /// The theme's glyph for "send", the same on previews, pins and the editor: a fletched
    /// arrow in flight for Quiver, a paper plane for the other themes.
    /// `pointSize` nil gives the symbol's default size; `color` nil gives a template image.
    static func sendGlyph(theme: AppTheme = Theme.current, pointSize: CGFloat? = nil, weight: NSFont.Weight = .medium,
                          color: NSColor? = nil) -> NSImage? {
        guard theme == .quiver else {
            var image = NSImage(systemSymbolName: "paperplane", accessibilityDescription: "Send")
            if let pointSize { image = image?.withSymbolConfiguration(.init(pointSize: pointSize, weight: weight)) }
            if let color { image = image?.withSymbolConfiguration(.init(paletteColors: [color])) }
            return image
        }
        let side = ((pointSize ?? 13) * 1.3).rounded()
        let heavy = weight.rawValue >= NSFont.Weight.bold.rawValue
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            drawFletchedArrow(ctx, center: CGPoint(x: rect.midX, y: rect.midY), size: side, color: color ?? .black, heavy: heavy)
            return true
        }
        image.isTemplate = color == nil
        image.accessibilityDescription = "Send"
        return image
    }

    /// An arrow flying up and to the right, with two pairs of feathers, in a box `size` wide.
    static func drawFletchedArrow(_ ctx: CGContext, center: CGPoint, size: CGFloat, color: NSColor, heavy: Bool = false) {
        let k = size / 18
        ctx.saveGState()
        ctx.translateBy(x: center.x - 9 * k, y: center.y - 9 * k)
        ctx.scaleBy(x: k, y: k)
        ctx.setStrokeColor(color.cgColor)
        ctx.setFillColor(color.cgColor)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(heavy ? 2 : 1.6)
        ctx.move(to: CGPoint(x: 3.2, y: 3.2)); ctx.addLine(to: CGPoint(x: 13.5, y: 13.5))
        ctx.strokePath()
        ctx.move(to: CGPoint(x: 16.6, y: 16.6)); ctx.addLine(to: CGPoint(x: 9.8, y: 14.9)); ctx.addLine(to: CGPoint(x: 14.9, y: 9.8))
        ctx.closePath()
        ctx.setLineWidth(0.8)
        ctx.drawPath(using: .fillStroke)
        ctx.setLineWidth(heavy ? 1.6 : 1.3)
        for offset in [CGFloat(0), 2.7] {
            let o = 3.2 + offset
            ctx.move(to: CGPoint(x: o, y: o)); ctx.addLine(to: CGPoint(x: o - 2, y: o + 3.4))
            ctx.move(to: CGPoint(x: o, y: o)); ctx.addLine(to: CGPoint(x: o + 3.4, y: o - 2))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }
}
