import AppKit
import PewPewCore

/// How a theme dresses the preview card: corner radius, border, the room it needs around
/// the card for its plates or glow, and the tint laid over the capture on hover.
@MainActor
struct PreviewStyle {
    var radius: CGFloat
    var borderWidth: CGFloat
    var border: NSColor
    var background: NSColor
    var scrim: NSColor
    /// Space around the card inside the panel.
    var margins: NSEdgeInsets
    /// Distance of the hover controls from the card's edge.
    var padding: CGFloat
    var usesWindowShadow: Bool

    static func of(_ theme: AppTheme) -> PreviewStyle {
        switch theme {
        case .system:
            return PreviewStyle(radius: 12, borderWidth: 1, border: .separatorColor, background: .windowBackgroundColor,
                                scrim: NSColor(white: 0, alpha: 0.16), margins: NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0),
                                padding: 8, usesWindowShadow: true)
        case .nock:
            return PreviewStyle(radius: 14, borderWidth: 0, border: .clear, background: .windowBackgroundColor,
                                scrim: NSColor(srgbRed: 30 / 255, green: 30 / 255, blue: 40 / 255, alpha: 0.28),
                                margins: NSEdgeInsets(top: 12, left: 0, bottom: 0, right: 0), padding: 10, usesWindowShadow: true)
        case .quiver:
            return PreviewStyle(radius: 12, borderWidth: 3, border: Ink.cream, background: Ink.cream,
                                scrim: NSColor(hex: 0x3f2414, alpha: 0.42),
                                margins: NSEdgeInsets(top: 24, left: 2, bottom: 2, right: 20), padding: 10, usesWindowShadow: true)
        case .tracer:
            return PreviewStyle(radius: 8, borderWidth: 1, border: Ink.phosphor, background: NSColor(hex: 0x0d1f19),
                                scrim: NSColor(hex: 0x050b09, alpha: 0.6),
                                margins: NSEdgeInsets(top: 24, left: 18, bottom: 18, right: 24), padding: 8, usesWindowShadow: false)
        case .pewpew:
            return PreviewStyle(radius: 10, borderWidth: 3, border: Ink.pewInk, background: .white,
                                scrim: NSColor(hex: 0x1a0533, alpha: 0.55),
                                margins: NSEdgeInsets(top: 16, left: 0, bottom: 0, right: 16), padding: 10, usesWindowShadow: false)
        }
    }

    static var current: PreviewStyle { of(Theme.current) }
}

/// Draws what sits behind the preview card: the theme's stack of plates, and the glow.
@MainActor
final class PreviewBackdropView: NSView {
    override var isOpaque: Bool { false }

    private var card: NSRect {
        let m = PreviewStyle.current.margins
        return NSRect(x: m.left, y: m.bottom, width: bounds.width - m.left - m.right, height: bounds.height - m.top - m.bottom)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let card = self.card
        switch Theme.current {
        case .system:
            break
        case .nock:
            // Two glass cards peeking out above, as in a stack of notifications.
            let dark = effectiveAppearance.isDark
            for (inset, rise, fill, edge) in [(CGFloat(14), CGFloat(11), 0.45, 0.8), (7, 6, 0.65, 0.9)] {
                let r = NSRect(x: card.minX + inset, y: card.maxY - 40 + rise, width: card.width - inset * 2, height: 40)
                ctx.addPath(ThemeArt.roundedPath(r, radius: 13))
                ctx.setFillColor(NSColor(white: 1, alpha: dark ? fill * 0.35 : fill).cgColor)
                ctx.fillPath()
                ctx.addPath(ThemeArt.roundedPath(r.insetBy(dx: 0.5, dy: 0.5), radius: 12.5))
                ctx.setLineWidth(1)
                ctx.setStrokeColor(NSColor(white: 1, alpha: dark ? edge * 0.3 : edge).cgColor)
                ctx.strokePath()
            }
        case .quiver:
            // Two more sheets of paper, slightly askew.
            for (dx, dy, degrees, color) in [(CGFloat(12), CGFloat(14), CGFloat(-3), NSColor(hex: 0xf1e4d0)), (6, 7, -1.5, NSColor(hex: 0xf8eedd))] {
                ctx.saveGState()
                ctx.translateBy(x: card.midX + dx, y: card.midY + dy)
                ctx.rotate(by: degrees * .pi / 180)
                let r = CGRect(x: -card.width / 2, y: -card.height / 2, width: card.width, height: card.height)
                ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 7, color: NSColor(hex: 0x4a2a14, alpha: 0.28).cgColor)
                ctx.addPath(ThemeArt.roundedPath(r, radius: 12))
                ctx.setFillColor(color.cgColor)
                ctx.fillPath()
                ctx.restoreGState()
            }
        case .tracer:
            for (offset, fill, edge) in [(CGFloat(14), Ink.tracerPanel, Ink.phosphorDim), (7, NSColor(hex: 0x0c1a15), Ink.phosphorMid)] {
                let r = card.offsetBy(dx: offset, dy: offset)
                ctx.addPath(ThemeArt.roundedPath(r, radius: 8))
                ctx.setFillColor(fill.cgColor)
                ctx.fillPath()
                ctx.addPath(ThemeArt.roundedPath(r.insetBy(dx: 0.5, dy: 0.5), radius: 7.5))
                ctx.setLineWidth(1)
                ctx.setStrokeColor(edge.cgColor)
                ctx.strokePath()
            }
            // The front card glows.
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 16, color: Ink.phosphor.withAlphaComponent(0.45).cgColor)
            ctx.addPath(ThemeArt.roundedPath(card, radius: 8))
            ctx.setFillColor(NSColor(hex: 0x0d1f19).cgColor)
            ctx.fillPath()
            ctx.restoreGState()
        case .pewpew:
            for (offset, fill) in [(CGFloat(14), Ink.pewCyan), (7, Ink.pewPink)] {
                let r = card.offsetBy(dx: offset, dy: offset)
                ctx.addPath(ThemeArt.roundedPath(r, radius: 10))
                ctx.setFillColor(fill.cgColor)
                ctx.fillPath()
                ctx.addPath(ThemeArt.roundedPath(r.insetBy(dx: 1.5, dy: 1.5), radius: 8.5))
                ctx.setLineWidth(3)
                ctx.setStrokeColor(Ink.pewInk.cgColor)
                ctx.strokePath()
            }
        }
    }
}

/// A hover control drawn in the theme's style: round and cream for Quiver, a squared key
/// for Tracer, a chunky outlined key with a hard shadow for PewPew, frosted for Nock.
@MainActor
final class PreviewButton: NSButton {
    enum Role {
        case plain
        /// The pin button, which PewPew colors cyan.
        case pin
        /// The big send button in the middle of the card.
        case send
        /// The send button as one more small icon, for cards too short for the big one.
        case sendIcon
    }

    let role: Role
    private let symbol: String
    private let theme: AppTheme

    init(symbol: String, role: Role, tip: String, target: AnyObject?, action: Selector) {
        self.symbol = symbol
        self.role = role
        theme = Theme.current
        super.init(frame: .zero)
        self.target = target
        self.action = action
        toolTip = tip
        setAccessibilityLabel(tip)
        isBordered = false
        title = ""
        setButtonType(.momentaryChange)
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .vertical)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Room around the drawn shape for its shadow or glow.
    private var artInsets: NSEdgeInsets {
        switch (role, theme) {
        case (.send, .quiver): return NSEdgeInsets(top: 4, left: 8, bottom: 12, right: 8)
        case (.send, .tracer): return NSEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        case (.send, .pewpew): return NSEdgeInsets(top: 0, left: 0, bottom: 3, right: 3)
        case (.send, _): return NSEdgeInsets(top: 6, left: 10, bottom: 14, right: 10)
        case (_, .pewpew): return NSEdgeInsets(top: 0, left: 0, bottom: 2, right: 2)
        default: return NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        }
    }

    private var label: NSAttributedString? {
        guard role == .send else { return nil }
        switch theme {
        case .quiver:
            return NSAttributedString(string: "Loose", attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: Ink.creamText])
        case .tracer:
            return NSAttributedString(string: "SEND", attributes: [.font: ThemeArt.monoFont(size: 12, weight: .bold), .foregroundColor: Ink.tracerBlack, .kern: 0.4])
        case .pewpew:
            return NSAttributedString(string: "PEW!", attributes: [.font: ThemeArt.arcadeFont(size: 12.5), .foregroundColor: Ink.pewInk, .kern: 0.3])
        case .system, .nock:
            return nil
        }
    }

    private var artSize: NSSize {
        guard role == .send else { return NSSize(width: 28, height: 28) }
        switch theme {
        case .quiver: return NSSize(width: 14 + 16 + 8 + ceil(label?.size().width ?? 0) + 14, height: 36)
        case .tracer: return NSSize(width: 12 + 16 + 8 + ceil(label?.size().width ?? 0) + 12, height: 34)
        case .pewpew: return NSSize(width: 14 + 16 + 8 + ceil(label?.size().width ?? 0) + 14, height: 36)
        case .system, .nock: return NSSize(width: 40, height: 40)
        }
    }

    /// Auto Layout sizes the alignment rect, which is the drawn shape without its shadow.
    override var intrinsicContentSize: NSSize { artSize }

    override var alignmentRectInsets: NSEdgeInsets { artInsets }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let i = artInsets
        var art = NSRect(x: i.left, y: i.bottom, width: bounds.width - i.left - i.right, height: bounds.height - i.top - i.bottom)
        let down = isHighlighted
        if role == .send {
            drawSend(ctx, art: art, down: down)
            return
        }
        let dark = effectiveAppearance.isDark
        art = Self.drawPlate(ctx, art: art, theme: theme, accent: role == .sendIcon, tinted: role == .pin, down: down, dark: dark)
        let color = Self.iconColor(theme: theme, accent: role == .sendIcon, dark: dark)
        drawSymbol(in: art, pointSize: 12, color: color)
    }

    private func drawSymbol(in rect: NSRect, pointSize: CGFloat, color: NSColor) {
        let weight: NSFont.Weight = theme == .pewpew ? .heavy : .medium
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight).applying(.init(paletteColors: [color]))
        // Send has one glyph per theme, shared with the pins and the editor.
        let glyph = symbol == "paperplane"
            ? ThemeArt.sendGlyph(theme: theme, pointSize: pointSize, weight: weight, color: color)
            : NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        guard let image = glyph else { return }
        let s = image.size
        image.draw(in: NSRect(x: (rect.midX - s.width / 2).rounded(), y: (rect.midY - s.height / 2).rounded(), width: s.width, height: s.height))
    }

    static func iconColor(theme: AppTheme, accent: Bool, dark: Bool) -> NSColor {
        switch theme {
        case .quiver: return accent ? Ink.creamText : Ink.walnut
        case .tracer: return accent ? Ink.tracerBlack : Ink.phosphor
        case .pewpew: return Ink.pewInk
        case .system, .nock: return accent || dark ? .white : NSColor(hex: 0x1d1d1f)
        }
    }

    /// Fills and outlines a small control and returns the rect its icon is centered in.
    static func drawPlate(_ ctx: CGContext, art: NSRect, theme: AppTheme, accent: Bool, tinted: Bool, down: Bool, dark: Bool) -> NSRect {
        var art = art
        switch theme {
        case .quiver:
            ctx.addEllipse(in: art)
            ctx.setFillColor((accent ? Ink.leather : Ink.cream).cgColor)
            ctx.fillPath()
            ctx.setLineWidth(1)
            ctx.setStrokeColor((accent ? Ink.gold : Ink.tan).cgColor)
            ctx.strokeEllipse(in: art.insetBy(dx: 0.5, dy: 0.5))
        case .tracer:
            if accent {
                ctx.saveGState()
                ctx.setShadow(offset: .zero, blur: 8, color: Ink.phosphor.withAlphaComponent(0.6).cgColor)
                ctx.addPath(ThemeArt.roundedPath(art, radius: 6))
                ctx.setFillColor(Ink.phosphor.cgColor)
                ctx.fillPath()
                ctx.restoreGState()
            } else {
                ctx.addPath(ThemeArt.roundedPath(art, radius: 6))
                ctx.setFillColor(Ink.tracerKey.cgColor)
                ctx.fillPath()
                ctx.addPath(ThemeArt.roundedPath(art.insetBy(dx: 0.5, dy: 0.5), radius: 5.5))
                ctx.setLineWidth(1)
                ctx.setStrokeColor((down ? Ink.phosphor : Ink.phosphorMid).cgColor)
                ctx.strokePath()
            }
        case .pewpew:
            // Hard ink shadow; the key sinks into it when pressed.
            ctx.addPath(ThemeArt.roundedPath(art.offsetBy(dx: 2, dy: -2), radius: 7))
            ctx.setFillColor(Ink.pewInk.cgColor)
            ctx.fillPath()
            if down { art = art.offsetBy(dx: 1.5, dy: -1.5) }
            ctx.addPath(ThemeArt.roundedPath(art, radius: 7))
            ctx.setFillColor((accent ? Ink.pewYellow : tinted ? Ink.pewCyan : NSColor.white).cgColor)
            ctx.fillPath()
            ctx.addPath(ThemeArt.roundedPath(art.insetBy(dx: 1, dy: 1), radius: 6))
            ctx.setLineWidth(2)
            ctx.setStrokeColor(Ink.pewInk.cgColor)
            ctx.strokePath()
        case .system, .nock:
            ctx.addEllipse(in: art)
            ctx.setFillColor((accent ? Theme.accent : dark ? NSColor(white: 0.22, alpha: 0.9) : NSColor(white: 1, alpha: 0.9)).cgColor)
            ctx.fillPath()
            ctx.setLineWidth(1)
            ctx.setStrokeColor(NSColor(white: 1, alpha: dark ? 0.28 : 0.95).cgColor)
            ctx.strokeEllipse(in: art.insetBy(dx: 0.5, dy: 0.5))
        }
        if down, theme != .pewpew, theme != .tracer {
            ctx.addEllipse(in: art)
            ctx.setFillColor(NSColor(white: 0, alpha: 0.14).cgColor)
            ctx.fillPath()
        }
        return art
    }

    private func drawSend(_ ctx: CGContext, art: NSRect, down: Bool) {
        var art = art
        switch theme {
        case .quiver:
            let pill = ThemeArt.roundedPath(art, radius: art.height / 2)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 9, color: NSColor(white: 0, alpha: 0.34).cgColor)
            ctx.addPath(pill)
            ctx.setFillColor(Ink.leather.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
            ctx.saveGState()
            ctx.addPath(pill)
            ctx.clip()
            ThemeArt.linearGradient(ctx, colors: down ? [NSColor(hex: 0x5a3319), Ink.walnut] : [NSColor(hex: 0x7d4a28), NSColor(hex: 0x5a3319)],
                                    from: CGPoint(x: 0, y: art.maxY), to: CGPoint(x: 0, y: art.minY))
            // Stitched leather: a dashed seam just inside the edge.
            ctx.addPath(ThemeArt.roundedPath(art.insetBy(dx: 3.5, dy: 3.5), radius: art.height / 2 - 3.5))
            ctx.setLineWidth(0.8)
            ctx.setLineDash(phase: 0, lengths: [3, 2.5])
            ctx.setStrokeColor(NSColor(hex: 0xd9a866, alpha: 0.55).cgColor)
            ctx.strokePath()
            ctx.restoreGState()
            ctx.addPath(ThemeArt.roundedPath(art.insetBy(dx: 0.5, dy: 0.5), radius: art.height / 2 - 0.5))
            ctx.setLineWidth(1)
            ctx.setStrokeColor(Ink.gold.cgColor)
            ctx.strokePath()
            drawContent(in: art, color: Ink.creamText)
        case .tracer:
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 12, color: Ink.phosphor.withAlphaComponent(0.7).cgColor)
            ctx.addPath(ThemeArt.roundedPath(art, radius: 6))
            ctx.setFillColor((down ? Ink.phosphorWhite : Ink.phosphor).cgColor)
            ctx.fillPath()
            ctx.restoreGState()
            drawContent(in: art, color: Ink.tracerBlack)
        case .pewpew:
            ctx.addPath(ThemeArt.roundedPath(art.offsetBy(dx: 3, dy: -3), radius: 9))
            ctx.setFillColor(Ink.pewPink.cgColor)
            ctx.fillPath()
            if down { art = art.offsetBy(dx: 2, dy: -2) }
            ctx.addPath(ThemeArt.roundedPath(art, radius: 9))
            ctx.setFillColor(Ink.pewYellow.cgColor)
            ctx.fillPath()
            ctx.addPath(ThemeArt.roundedPath(art.insetBy(dx: 1.5, dy: 1.5), radius: 7.5))
            ctx.setLineWidth(3)
            ctx.setStrokeColor(Ink.pewInk.cgColor)
            ctx.strokePath()
            drawContent(in: art, color: Ink.pewInk)
        case .system, .nock:
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -5), blur: 11, color: Theme.accent.shadow(withLevel: 0.35)?.withAlphaComponent(0.45).cgColor ?? NSColor.black.cgColor)
            ctx.addEllipse(in: art)
            ctx.setFillColor(Theme.accent.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
            if down {
                ctx.addEllipse(in: art)
                ctx.setFillColor(NSColor(white: 0, alpha: 0.16).cgColor)
                ctx.fillPath()
            }
            ctx.setLineWidth(1)
            ctx.setStrokeColor(NSColor(white: 1, alpha: 0.9).cgColor)
            ctx.strokeEllipse(in: art.insetBy(dx: 0.5, dy: 0.5))
            drawSymbol(in: art.offsetBy(dx: -1, dy: -0.5), pointSize: 15, color: .white)
        }
    }

    /// Icon and label, centered together.
    private func drawContent(in art: NSRect, color: NSColor) {
        guard let label else { return }
        let text = label.size()
        let total = 16 + 8 + text.width
        let x = art.midX - total / 2
        drawSymbol(in: NSRect(x: x, y: art.minY, width: 16, height: art.height), pointSize: 12.5, color: color)
        label.draw(at: NSPoint(x: x + 24, y: (art.midY - text.height / 2).rounded()))
    }
}
