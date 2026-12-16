import AppKit
import PewPewCore

// Themed "chrome": the look of the settings window, the editor toolbars and the menu bar
// panel. Every control here draws itself from `ChromeStyle.current` and falls back to the
// native AppKit drawing when the System theme is active, so one view tree serves all themes
// and re-styles live on `Notification.Name.themeChanged`.

/// Colors, shapes and fonts of the chrome for one theme. `current` is nil for System.
@MainActor
struct ChromeStyle {
    enum Shadow { case soft(NSColor), glow(NSColor), hard(NSColor) }

    let theme: AppTheme
    let isDark: Bool
    /// Window background: gradient stops from the top (or the top left), plus an optional grid.
    let backdrop: [NSColor]
    let backdropDiagonal: Bool
    let grid: (color: NSColor, step: CGFloat, width: CGFloat)?
    let card: NSColor
    let cardBorder: NSColor
    let cardBorderWidth: CGFloat
    let cardRadius: CGFloat
    let menuShadow: Shadow
    let text: NSColor
    let secondary: NSColor
    let heading: NSColor
    let headingUppercase: Bool
    let headingKern: CGFloat
    let accent: NSColor
    let onAccent: NSColor
    let separator: NSColor
    let separatorWidth: CGFloat
    let control: NSColor
    let controlBorder: NSColor
    let controlBorderWidth: CGFloat
    let controlRadius: CGFloat
    let controlText: NSColor
    /// Height of the hard drop under buttons (PewPew), 0 for none.
    let controlDrop: CGFloat
    let controlDropColor: NSColor
    /// The last keycap of a shortcut.
    let keyFill: NSColor
    let keyBorder: NSColor
    let keyText: NSColor
    let rowRadius: CGFloat
    let menuFontSize: CGFloat

    static var current: ChromeStyle? { style(for: Theme.current) }

    private static var cache: [String: ChromeStyle] = [:]

    /// Built once per theme and appearance: themed views read it on every draw.
    static func style(for theme: AppTheme) -> ChromeStyle? {
        guard theme != .system else { return nil }
        // Nock follows light and dark; the other themes have one look.
        let dark = theme == .nock && NSApp.effectiveAppearance.isDark
        let key = "\(theme.rawValue)-\(dark)"
        if let cached = cache[key] { return cached }
        let style = make(theme, isDark: dark)
        cache[key] = style
        return style
    }

    private static func make(_ theme: AppTheme, isDark: Bool) -> ChromeStyle? {
        switch theme {
        case .system:
            return nil
        case .quiver:
            return ChromeStyle(
                theme: theme, isDark: false,
                backdrop: [NSColor(hex: 0xf6efe4), NSColor(hex: 0xecdfcd)], backdropDiagonal: false, grid: nil,
                card: Ink.cream, cardBorder: NSColor(hex: 0xdcc8ac), cardBorderWidth: 1, cardRadius: 12,
                menuShadow: .soft(NSColor(hex: 0x4a2a14, alpha: 0.28)),
                text: Ink.quiverText, secondary: NSColor(hex: 0x6a5646), heading: NSColor(hex: 0x7a4a26),
                headingUppercase: true, headingKern: 1.4,
                accent: Ink.leather, onAccent: Ink.creamText,
                separator: NSColor(hex: 0xe6d6bf), separatorWidth: 1,
                control: .white, controlBorder: Ink.tan, controlBorderWidth: 1, controlRadius: 7,
                controlText: Ink.quiverText, controlDrop: 2, controlDropColor: Ink.tan,
                keyFill: Ink.straw, keyBorder: Ink.brass, keyText: Ink.quiverText,
                rowRadius: 7, menuFontSize: 13)
        case .nock:
            if isDark {
                return ChromeStyle(
                    theme: theme, isDark: true,
                    backdrop: [NSColor(hex: 0x1b2238), NSColor(hex: 0x241d38), NSColor(hex: 0x33231f)], backdropDiagonal: true, grid: nil,
                    card: NSColor(white: 1, alpha: 0.08), cardBorder: NSColor(white: 1, alpha: 0.16), cardBorderWidth: 1, cardRadius: 14,
                    menuShadow: .soft(NSColor(white: 0, alpha: 0.45)),
                    text: NSColor(hex: 0xf5f5f7), secondary: NSColor(hex: 0xa1a1a6), heading: NSColor(hex: 0xa1a1a6),
                    headingUppercase: true, headingKern: 0.7,
                    accent: NSColor(hex: 0x0a84ff), onAccent: .white,
                    separator: NSColor(white: 1, alpha: 0.14), separatorWidth: 1,
                    control: NSColor(white: 1, alpha: 0.14), controlBorder: NSColor(white: 1, alpha: 0.1), controlBorderWidth: 0.5,
                    controlRadius: 8, controlText: NSColor(hex: 0xf5f5f7), controlDrop: 0, controlDropColor: .clear,
                    keyFill: NSColor(hex: 0x0a84ff), keyBorder: .clear, keyText: .white,
                    rowRadius: 8, menuFontSize: 13)
            }
            return ChromeStyle(
                theme: theme, isDark: false,
                backdrop: [NSColor(hex: 0xd9e6ff), NSColor(hex: 0xefe6ff), NSColor(hex: 0xffe8dc)], backdropDiagonal: true, grid: nil,
                card: NSColor(white: 1, alpha: 0.66), cardBorder: NSColor(white: 1, alpha: 0.95), cardBorderWidth: 1, cardRadius: 14,
                menuShadow: .soft(NSColor(hex: 0x28325a, alpha: 0.26)),
                text: NSColor(hex: 0x1d1d1f), secondary: NSColor(hex: 0x515154), heading: NSColor(hex: 0x515154),
                headingUppercase: true, headingKern: 0.7,
                accent: NSColor(hex: 0x0064d2), onAccent: .white,
                separator: NSColor(white: 0, alpha: 0.12), separatorWidth: 1,
                control: .white, controlBorder: NSColor(white: 0, alpha: 0.16), controlBorderWidth: 0.5, controlRadius: 8,
                controlText: NSColor(hex: 0x1d1d1f), controlDrop: 0, controlDropColor: .clear,
                keyFill: NSColor(hex: 0x0064d2), keyBorder: .clear, keyText: .white,
                rowRadius: 8, menuFontSize: 13)
        case .tracer:
            return ChromeStyle(
                theme: theme, isDark: true,
                backdrop: [Ink.tracerBlack, Ink.tracerBlack], backdropDiagonal: false,
                grid: (NSColor(hex: 0x0b1a14), 32, 1),
                card: Ink.tracerPanel, cardBorder: Ink.phosphorMid, cardBorderWidth: 1, cardRadius: 10,
                menuShadow: .glow(NSColor(hex: 0x39ff9c, alpha: 0.3)),
                text: Ink.tracerText, secondary: Ink.phosphorSoft, heading: Ink.phosphorSoft,
                headingUppercase: true, headingKern: 1.4,
                accent: Ink.phosphor, onAccent: Ink.tracerBlack,
                separator: Ink.phosphorDim, separatorWidth: 1,
                control: Ink.tracerKey, controlBorder: Ink.phosphorMid, controlBorderWidth: 1, controlRadius: 5,
                controlText: Ink.phosphor, controlDrop: 0, controlDropColor: .clear,
                keyFill: Ink.tracerKey, keyBorder: Ink.phosphor, keyText: Ink.phosphor,
                rowRadius: 5, menuFontSize: 12)
        case .pewpew:
            return ChromeStyle(
                theme: theme, isDark: true,
                backdrop: [Ink.pewNight, Ink.pewNight], backdropDiagonal: false,
                grid: (NSColor(hex: 0x4cf0ff, alpha: 0.08), 40, 2),
                card: Ink.pewPanel, cardBorder: Ink.pewInk, cardBorderWidth: 3, cardRadius: 12,
                menuShadow: .hard(Ink.pewPink),
                text: .white, secondary: NSColor(hex: 0xd9c2ff), heading: Ink.pewCyan,
                headingUppercase: false, headingKern: 0.2,
                accent: Ink.pewYellow, onAccent: Ink.pewInk,
                separator: Ink.pewInk, separatorWidth: 3,
                control: .white, controlBorder: Ink.pewInk, controlBorderWidth: 2, controlRadius: 7,
                controlText: Ink.pewInk, controlDrop: 3, controlDropColor: Ink.pewInk,
                keyFill: Ink.pewPink, keyBorder: Ink.pewInk, keyText: Ink.pewInk,
                rowRadius: 6, menuFontSize: 14)
        }
    }

    // MARK: Fonts

    func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        switch theme {
        case .tracer:
            return NSFont.monospacedSystemFont(ofSize: size - 0.5, weight: weight)
        case .pewpew:
            // Chunky: one step heavier than asked, in SF Rounded.
            let heavier: NSFont.Weight = weight.rawValue >= NSFont.Weight.semibold.rawValue ? .heavy
                : (weight.rawValue >= NSFont.Weight.medium.rawValue ? .bold : .semibold)
            return .rounded(ofSize: size, weight: heavier)
        default:
            return base
        }
    }

    func titleFont(_ size: CGFloat) -> NSFont {
        switch theme {
        case .quiver:
            let bold = NSFont.systemFont(ofSize: size, weight: .bold)
            return bold.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? bold
        case .tracer:
            return NSFont.monospacedSystemFont(ofSize: size, weight: .bold)
        case .pewpew:
            return .rounded(ofSize: size, weight: .black)
        default:
            return NSFont.systemFont(ofSize: size, weight: .bold)
        }
    }

    /// The theme name as its wordmark.
    var wordmark: String { theme == .tracer ? "tracer_" : theme.title }

    func headingString(_ text: String, size: CGFloat = 11) -> NSAttributedString {
        let weight: NSFont.Weight = theme == .tracer ? .regular : .semibold
        return NSAttributedString(string: headingUppercase ? text.uppercased() : text, attributes: [
            .font: font(theme == .pewpew ? size + 1.5 : size, weight), .foregroundColor: heading, .kern: headingKern,
        ])
    }

    func titleString(_ size: CGFloat) -> NSAttributedString {
        var attributes: [NSAttributedString.Key: Any] = [.font: titleFont(size), .kern: -size * 0.02]
        switch theme {
        case .quiver:
            attributes[.foregroundColor] = Ink.leatherDark
        case .tracer:
            attributes[.foregroundColor] = accent
            let glow = NSShadow()
            glow.shadowColor = accent.withAlphaComponent(0.55)
            glow.shadowBlurRadius = size * 0.4
            attributes[.shadow] = glow
        case .pewpew:
            attributes[.foregroundColor] = accent
            let drop = NSShadow()
            drop.shadowColor = Ink.pewPink
            drop.shadowOffset = NSSize(width: max(2, size * 0.07), height: -max(2, size * 0.07))
            attributes[.shadow] = drop
        default:
            attributes[.foregroundColor] = text
        }
        return NSAttributedString(string: wordmark, attributes: attributes)
    }

    // MARK: Windows

    /// Colors the window frame and title bar to match the theme, or resets them for System.
    static func applyWindowChrome(_ window: NSWindow?) {
        guard let window else { return }
        if let style = current {
            // Nock follows the system appearance; the others are fixed light or dark.
            window.appearance = style.theme == .nock ? nil : NSAppearance(named: style.isDark ? .darkAqua : .aqua)
            window.titlebarAppearsTransparent = true
            window.backgroundColor = style.backdrop[0]
        } else {
            window.appearance = nil
            window.titlebarAppearsTransparent = false
            window.backgroundColor = .windowBackgroundColor
        }
    }

    // MARK: Drawing

    func drawBackdrop(in rect: NSRect) {
        // `rect` is in a flipped view: the gradient runs from the top, or from the top left.
        if let ctx = NSGraphicsContext.current?.cgContext {
            ctx.saveGState()
            ctx.clip(to: rect)
            ThemeArt.linearGradient(ctx, colors: backdrop, from: CGPoint(x: backdropDiagonal ? rect.minX : rect.midX, y: rect.minY),
                                    to: CGPoint(x: backdropDiagonal ? rect.maxX : rect.midX, y: rect.maxY))
            ctx.restoreGState()
        }
        guard let grid else { return }
        grid.color.setFill()
        var x = rect.minX
        while x < rect.maxX {
            NSRect(x: x, y: rect.minY, width: grid.width, height: rect.height).fill(using: .sourceOver)
            x += grid.step
        }
        var y = rect.minY
        while y < rect.maxY {
            NSRect(x: rect.minX, y: y, width: rect.width, height: grid.width).fill(using: .sourceOver)
            y += grid.step
        }
    }

    func drawCard(in rect: NSRect) {
        let inset = cardBorderWidth / 2
        let path = NSBezierPath(roundedRect: rect.insetBy(dx: inset, dy: inset), xRadius: cardRadius - inset, yRadius: cardRadius - inset)
        card.setFill()
        path.fill()
        cardBorder.setStroke()
        path.lineWidth = cardBorderWidth
        path.stroke()
    }

    /// A button-like body in a flipped view. Returns the rect of the face, above the drop.
    @discardableResult
    func drawControl(in bounds: NSRect, fill: NSColor? = nil, border: NSColor? = nil, pressed: Bool = false,
                     radius: CGFloat? = nil, dashed: Bool = false, flat: Bool = false) -> NSRect {
        var face = bounds
        if !flat { face.size.height -= controlDrop }
        if controlDrop > 0, !flat {
            if pressed {
                face.origin.y += controlDrop - 1
            } else {
                let under = NSBezierPath(roundedRect: face.offsetBy(dx: 0, dy: controlDrop), xRadius: radius ?? controlRadius, yRadius: radius ?? controlRadius)
                controlDropColor.setFill()
                under.fill()
            }
        }
        let inset = max(controlBorderWidth, 1) / 2
        let r = (radius ?? controlRadius) - inset
        let path = NSBezierPath(roundedRect: face.insetBy(dx: inset, dy: inset), xRadius: r, yRadius: r)
        var color = fill ?? control
        if pressed { color = pressedColor(color) }
        color.setFill()
        path.fill()
        (border ?? controlBorder).setStroke()
        path.lineWidth = controlBorderWidth
        if dashed { path.setLineDash([3, 3], count: 2, phase: 0) }
        path.stroke()
        return face
    }
}

extension ChromeStyle {
    /// A held control: dark faces light up, light faces darken. Tracer lights toward its
    /// phosphor and Quiver darkens toward its tan, so the press keeps the theme's tone.
    func pressedColor(_ color: NSColor) -> NSColor {
        let rgb = color.usingColorSpace(.sRGB)
        let luminance = rgb.map { 0.299 * $0.redComponent + 0.587 * $0.greenComponent + 0.114 * $0.blueComponent } ?? 1
        if isDark, color.alphaComponent < 1 || luminance < 0.35 {
            return color.blended(withFraction: theme == .tracer ? 0.3 : 0.14, of: theme == .tracer ? accent : .white) ?? color
        }
        if theme == .quiver, luminance > 0.6 { return color.blended(withFraction: 0.5, of: Ink.tan) ?? color }
        return color.blended(withFraction: 0.14, of: .black) ?? color
    }
}

/// Draws a string centered vertically in `rect` (flipped or not) and returns its width.
@MainActor
@discardableResult
private func drawText(_ string: NSAttributedString, in rect: NSRect, align: NSTextAlignment = .left) -> CGFloat {
    let size = string.size()
    let x: CGFloat
    switch align {
    case .center: x = rect.midX - size.width / 2
    case .right: x = rect.maxX - size.width
    default: x = rect.minX
    }
    string.draw(at: NSPoint(x: x.rounded(), y: (rect.midY - size.height / 2).rounded()))
    return size.width
}

extension NSImage {
    /// A template image filled with one color.
    @MainActor
    func chromeTinted(_ color: NSColor) -> NSImage {
        let source = self
        return NSImage(size: size, flipped: false) { rect in
            source.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
    }
}

// MARK: - Theme marks

/// The app icon of each theme, drawn from the mockups.
@MainActor
enum ChromeMark {
    static func image(_ theme: AppTheme, size: CGFloat) -> NSImage {
        // PewPew carries its hard pink shadow, so every mark leaves the same margin for it.
        let pad = (size * 0.06).rounded()
        if theme == .pewpew, let icon = Theme.appIcon {
            // The icon canvas keeps the macOS margins: the tile and its shadow fill the
            // 824 pt square at 100 pt inside the 1024 pt canvas.
            let unit = icon.size.width / 1024
            let source = NSRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit)
            return NSImage(size: NSSize(width: size + pad, height: size + pad), flipped: false) { rect in
                icon.draw(in: rect, from: source, operation: .sourceOver, fraction: 1)
                return true
            }
        }
        return NSImage(size: NSSize(width: size + pad, height: size + pad), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.scaleBy(x: size / 120, y: size / 120)
            draw(theme, in: ctx)
            return true
        }
    }

    private static func tile(_ ctx: CGContext, inset: CGFloat = 0) -> CGPath {
        CGPath(roundedRect: CGRect(x: inset, y: inset, width: 120 - inset * 2, height: 120 - inset * 2),
               cornerWidth: 27 - inset, cornerHeight: 27 - inset, transform: nil)
    }

    private static func gradient(_ ctx: CGContext, _ colors: [NSColor], from: CGPoint, to: CGPoint, clip: CGPath) {
        ctx.saveGState()
        ctx.addPath(clip)
        ctx.clip()
        ThemeArt.linearGradient(ctx, colors: colors, from: from, to: to)
        ctx.restoreGState()
    }

    private static func stroke(_ ctx: CGContext, _ points: [[CGPoint]], _ color: NSColor, _ width: CGFloat, cap: CGLineCap = .round, dash: [CGFloat] = []) {
        ctx.saveGState()
        for line in points { ctx.addLines(between: line) }
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.setLineCap(cap)
        ctx.setLineJoin(.round)
        if !dash.isEmpty { ctx.setLineDash(phase: 0, lengths: dash) }
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func fill(_ ctx: CGContext, _ rect: CGRect, _ color: NSColor) {
        ctx.setFillColor(color.cgColor)
        ctx.fill(rect)
    }

    private static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    private static func draw(_ theme: AppTheme, in ctx: CGContext) {
        let body = tile(ctx)
        switch theme {
        case .system:
            break
        case .quiver:
            gradient(ctx, [NSColor(hex: 0x8a5530), Ink.leatherDark], from: p(0, 0), to: p(0, 120), clip: body)
            ctx.saveGState()
            ctx.addPath(tile(ctx, inset: 6))
            ctx.setStrokeColor(NSColor(hex: 0xd9a866).cgColor)
            ctx.setLineWidth(1.5)
            ctx.setLineDash(phase: 0, lengths: [5, 4])
            ctx.strokePath()
            ctx.restoreGState()
            ctx.saveGState()
            ctx.translateBy(x: 60, y: 64)
            ctx.rotate(by: 24 * .pi / 180)
            ctx.translateBy(x: -60, y: -64)
            let shafts: [(CGFloat, CGFloat)] = [(51, 22), (60, 14), (69, 24)]
            stroke(ctx, shafts.map { [p($0.0, 50), p($0.0, $0.1)] }, NSColor(hex: 0xf3e3c3), 3)
            ctx.setFillColor(Ink.gold.cgColor)
            for (x, y) in shafts {
                ctx.addLines(between: [p(x, y), p(x - 5, y + 4), p(x - 5, y + 12), p(x, y + 8), p(x + 5, y + 12), p(x + 5, y + 4)])
                ctx.closePath()
                ctx.fillPath()
            }
            ctx.addPath(CGPath(roundedRect: CGRect(x: 43, y: 46, width: 34, height: 56), cornerWidth: 9, cornerHeight: 9, transform: nil))
            ctx.setFillColor(NSColor(hex: 0xd19a5b).cgColor)
            ctx.fillPath()
            fill(ctx, CGRect(x: 43, y: 54, width: 34, height: 9), NSColor(hex: 0x7a4a26))
            ctx.setFillColor(Ink.gold.cgColor)
            ctx.fillEllipse(in: CGRect(x: 57, y: 55.5, width: 6, height: 6))
            stroke(ctx, [[p(49, 70), p(49, 94)], [p(71, 70), p(71, 94)]], NSColor(hex: 0x7a4a26), 1.5, cap: .butt, dash: [3, 3])
            ctx.restoreGState()
        case .nock:
            gradient(ctx, [NSColor(hex: 0x6fd0ff), NSColor(hex: 0x0a5fe0)], from: p(0, 0), to: p(120, 120), clip: body)
            gradient(ctx, [NSColor(white: 1, alpha: 0.55), NSColor(white: 1, alpha: 0)], from: p(0, 0), to: p(0, 60), clip: body)
            ctx.addPath(tile(ctx, inset: 1))
            ctx.setStrokeColor(NSColor(white: 1, alpha: 0.6).cgColor)
            ctx.setLineWidth(2)
            ctx.strokePath()
            stroke(ctx, [[p(36, 24), p(50, 60), p(36, 96)]], NSColor(white: 1, alpha: 0.7), 3.5)
            stroke(ctx, [[p(50, 60), p(92, 60)], [p(80, 47), p(94, 60), p(80, 73)]], .white, 6)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: CGRect(x: 45, y: 55, width: 10, height: 10))
        case .tracer:
            ctx.addPath(body)
            ctx.setFillColor(NSColor(hex: 0x06100c).cgColor)
            ctx.fillPath()
            ctx.addPath(tile(ctx, inset: 1.5))
            ctx.setStrokeColor(Ink.phosphorMid.cgColor)
            ctx.setLineWidth(3)
            ctx.strokePath()
            stroke(ctx, [[p(26, 44), p(26, 26), p(44, 26)], [p(76, 26), p(94, 26), p(94, 44)],
                         [p(94, 76), p(94, 94), p(76, 94)], [p(44, 94), p(26, 94), p(26, 76)]],
                   Ink.phosphorMid, 4, cap: .butt)
            let trace = CGMutablePath()
            trace.move(to: p(30, 90))
            trace.addLine(to: p(84, 36))
            let streak = trace.copy(strokingWithWidth: 7, lineCap: .round, lineJoin: .round, miterLimit: 1)
            gradient(ctx, [NSColor(hex: 0x39ff9c, alpha: 0), Ink.phosphor], from: p(30, 90), to: p(84, 36), clip: streak)
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 14, color: Ink.phosphor.cgColor)
            ctx.setFillColor(Ink.phosphor.cgColor)
            ctx.fillEllipse(in: CGRect(x: 76, y: 28, width: 16, height: 16))
            ctx.restoreGState()
            ctx.setFillColor(Ink.phosphorWhite.cgColor)
            ctx.fillEllipse(in: CGRect(x: 79, y: 31, width: 10, height: 10))
        case .pewpew:
            ctx.saveGState()
            ctx.translateBy(x: 6, y: 6)
            ctx.addPath(body)
            ctx.setFillColor(Ink.pewPink.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
            gradient(ctx, [Ink.pewPurple, NSColor(hex: 0x2a0a6b)], from: p(0, 0), to: p(120, 120), clip: body)
            ctx.addPath(tile(ctx, inset: 2))
            ctx.setStrokeColor(Ink.pewInk.cgColor)
            ctx.setLineWidth(4)
            ctx.strokePath()
            let ink = Ink.pewInk, yellow = Ink.pewYellow, cyan = Ink.pewCyan, pink = Ink.pewPink
            fill(ctx, CGRect(x: 22, y: 44, width: 46, height: 14), ink)
            fill(ctx, CGRect(x: 18, y: 40, width: 46, height: 14), yellow)
            fill(ctx, CGRect(x: 44, y: 72, width: 46, height: 14), ink)
            fill(ctx, CGRect(x: 40, y: 68, width: 46, height: 14), cyan)
            for (x, y) in [(72, 34), (84, 26), (84, 44), (96, 36)] as [(CGFloat, CGFloat)] { fill(ctx, CGRect(x: x, y: y, width: 8, height: 8), yellow) }
            for (x, y, w) in [(94, 66, 8), (94, 82, 8), (104, 74, 6)] as [(CGFloat, CGFloat, CGFloat)] { fill(ctx, CGRect(x: x, y: y, width: w, height: 8), cyan) }
            for (x, y) in [(18, 74), (28, 84)] as [(CGFloat, CGFloat)] { fill(ctx, CGRect(x: x, y: y, width: 8, height: 8), pink) }
        }
    }
}

// MARK: - Containers

/// Window background of the active theme; draws nothing for System.
@MainActor
final class ChromeBackgroundView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        NotificationCenter.default.addObserver(self, selector: #selector(themeDidChange), name: .themeChanged, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    @objc private func themeDidChange() { needsDisplay = true }

    /// Nock follows light and dark: keep the title bar on the backdrop's color.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if let style = ChromeStyle.current, window?.contentView === self { window?.backgroundColor = style.backdrop[0] }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        ChromeStyle.current?.drawBackdrop(in: bounds)
    }
}

/// A card with an optional heading. For System it draws nothing and uses `systemPadding`,
/// so the native layout stays as it was.
@MainActor
final class ChromeCardView: NSView {
    let stack = NSStackView()
    private let padding: CGFloat
    private let systemPadding: CGFloat
    private var edges: [NSLayoutConstraint] = []

    init(heading: String? = nil, views: [NSView], orientation: NSUserInterfaceLayoutOrientation = .vertical,
         spacing: CGFloat = 10, padding: CGFloat = 14, systemPadding: CGFloat = 0) {
        self.padding = padding
        self.systemPadding = systemPadding
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = orientation
        stack.alignment = orientation == .vertical ? .leading : .centerY
        stack.spacing = spacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        if let heading {
            let label = ChromeLabel(labelWithString: heading)
            label.role = .heading
            stack.addArrangedSubview(label)
            stack.setCustomSpacing(spacing + 2, after: label)
        }
        for view in views { stack.addArrangedSubview(view) }
        addSubview(stack)
        edges = [
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            trailingAnchor.constraint(greaterThanOrEqualTo: stack.trailingAnchor),
            bottomAnchor.constraint(equalTo: stack.bottomAnchor),
        ]
        let hug = trailingAnchor.constraint(equalTo: stack.trailingAnchor)
        hug.priority = .defaultLow
        NSLayoutConstraint.activate(edges + [hug])
        hugConstraint = hug
        refresh()
        NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .themeChanged, object: nil)
    }

    private var hugConstraint: NSLayoutConstraint?

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    /// Stretches the content to the card's full width (for rows with a flexible spacer).
    func fillWidth() {
        hugConstraint?.priority = .required
        for view in stack.arrangedSubviews { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
    }

    /// Lets the card grow taller than its content; the last view takes the extra height.
    func stretchLast() {
        stack.distribution = .fill
        stack.arrangedSubviews.last?.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .vertical)
    }

    @objc private func refresh() {
        let inset = ChromeStyle.current == nil ? systemPadding : padding
        for edge in edges { edge.constant = inset }
        hugConstraint?.constant = inset
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        ChromeStyle.current?.drawCard(in: bounds)
    }
}

/// A rule in the theme's separator style (stitched for Quiver).
@MainActor
final class ChromeRuleView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(equalToConstant: 3).isActive = true
        NotificationCenter.default.addObserver(self, selector: #selector(themeDidChange), name: .themeChanged, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func themeDidChange() { needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        guard let style = ChromeStyle.current else { return }
        let line = NSBezierPath()
        line.move(to: NSPoint(x: 0, y: bounds.midY))
        line.line(to: NSPoint(x: bounds.maxX, y: bounds.midY))
        if style.theme == .quiver {
            NSColor(hex: 0xc9973c).setStroke()
            line.lineWidth = 1.5
            line.setLineDash([6, 4], count: 2, phase: 0)
        } else {
            style.separator.setStroke()
            line.lineWidth = style.separatorWidth
        }
        line.stroke()
    }
}

// MARK: - Labels

/// Label that follows the theme's font and colors.
@MainActor
final class ChromeLabel: NSTextField {
    enum Role { case body, secondary, caption, heading, kicker, title, tagline }

    var role: Role = .body { didSet { refresh() } }
    /// Point size for System; themed sizes derive from it.
    var pointSize: CGFloat = NSFont.systemFontSize { didSet { refresh() } }
    private var observing = false
    private var plain: String?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    @objc func refresh() {
        if !observing {
            observing = true
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .themeChanged, object: nil)
        }
        let style = ChromeStyle.current
        switch role {
        case .body:
            font = style?.font(pointSize) ?? .systemFont(ofSize: pointSize)
            textColor = style?.text ?? .labelColor
        case .secondary, .caption:
            // A caption is plain text for System and steps back in the themes.
            font = style?.font(pointSize) ?? .systemFont(ofSize: pointSize)
            textColor = style?.secondary ?? (role == .caption ? .labelColor : .secondaryLabelColor)
        case .tagline:
            font = style?.font(13) ?? .systemFont(ofSize: 13)
            textColor = style.map { $0.theme == .pewpew || $0.theme == .tracer ? $0.text : $0.secondary } ?? .secondaryLabelColor
        case .heading, .kicker:
            if plain == nil { plain = stringValue }
            let text = plain ?? ""
            if let style {
                attributedStringValue = style.headingString(text, size: role == .kicker ? 10.5 : 11)
            } else {
                attributedStringValue = NSAttributedString(string: text, attributes: [
                    .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.secondaryLabelColor,
                ])
            }
        case .title:
            if let style {
                attributedStringValue = style.titleString(pointSize)
            } else {
                attributedStringValue = NSAttributedString(string: stringValue, attributes: [.font: NSFont.systemFont(ofSize: pointSize, weight: .bold)])
            }
        }
    }
}

/// Symbol that takes the theme's secondary color.
@MainActor
final class ChromeSymbolView: NSImageView {
    private var observing = false

    @objc func refresh() {
        if !observing {
            observing = true
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: .themeChanged, object: nil)
        }
        contentTintColor = ChromeStyle.current?.secondary ?? .secondaryLabelColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }
}

/// Header of a themed window: the theme's mark, wordmark and tagline.
@MainActor
final class ChromeHeaderView: NSStackView {
    convenience init(style: ChromeStyle, kicker: String) {
        let mark = NSImageView(image: ChromeMark.image(style.theme, size: 56))
        mark.setAccessibilityElement(false)
        let kickerLabel = ChromeLabel(labelWithString: style.theme == .tracer ? kicker.replacingOccurrences(of: "·", with: "//") : kicker)
        kickerLabel.role = .kicker
        let title = ChromeLabel(labelWithString: style.wordmark)
        title.pointSize = 30
        title.role = .title
        // In the PewPew theme the wordmark is the app's name, so the line under it is the
        // app's slogan rather than the theme's description.
        let tagline = ChromeLabel(labelWithString: style.theme == .pewpew ? "Screenshots go pew, so agents go brr." : style.theme.tagline)
        tagline.role = .tagline
        let text = NSStackView(views: [kickerLabel, title, tagline])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 1
        self.init(views: [mark, text])
        spacing = 14
        alignment = .centerY
    }
}

// MARK: - Buttons

/// The System look of the editor's icon tiles (drag out, send): one size, fill and radius.
@MainActor
enum SystemTile {
    static let radius: CGFloat = 8
    static var ink: NSColor { .secondaryLabelColor }

    /// The fill resolved for the view's own appearance; a layer color does not follow it.
    static func fill(for view: NSView, hovering: Bool) -> CGColor {
        var color = NSColor.quaternaryLabelColor.cgColor
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            color = (hovering ? NSColor.tertiaryLabelColor : NSColor.quaternaryLabelColor).cgColor
        }
        return color
    }
}

/// Button that draws itself in the theme's style and natively for System.
@MainActor
class ChromeButton: NSButton {
    enum Kind { case push, primary, icon, checkbox, chip, keys }

    var kind: Kind = .push { didSet { refreshChrome() } }
    /// Selected state of a `.chip`.
    var isChipSelected = false { didSet { needsDisplay = true } }
    /// A `.keys` button waiting for a new shortcut.
    var isRecording = false {
        didSet {
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }
    private var observing = false
    /// The last tinted icon, reused while the image and the color stay the same.
    private var tintCache: (source: NSImage, color: NSColor, tinted: NSImage)?

    @objc func refreshChrome() {
        if !observing {
            observing = true
            NotificationCenter.default.addObserver(self, selector: #selector(refreshChrome), name: .themeChanged, object: nil)
        }
        if kind != .checkbox { isBordered = ChromeStyle.current == nil && !isSystemTile }
        if isSystemTile {
            let tile = ChromeStyle.current == nil
            wantsLayer = true
            layer?.cornerRadius = tile ? SystemTile.radius : 0
            layer?.cornerCurve = .continuous
            layer?.backgroundColor = tile ? SystemTile.fill(for: self, hovering: false) : nil
            contentTintColor = tile ? SystemTile.ink : nil
        }
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    /// For System: a borderless tile on a quiet fill instead of the native bezel, the same
    /// control as the editor's drag-out grip next to it.
    var isSystemTile = false { didSet { refreshChrome() } }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        if isSystemTile { refreshChrome() }
        needsDisplay = true
    }

    override var title: String {
        didSet {
            invalidateIntrinsicContentSize()
            needsDisplay = true
        }
    }

    private var isSmall: Bool { controlSize == .small || controlSize == .mini }
    private var fontSize: CGFloat { isSmall ? 11 : 13 }

    override func accessibilityValue() -> Any? {
        kind == .chip ? NSNumber(value: isChipSelected) : super.accessibilityValue()
    }

    private func label(_ style: ChromeStyle, color: NSColor, weight: NSFont.Weight = .medium) -> NSAttributedString {
        NSAttributedString(string: title, attributes: [.font: style.font(fontSize, weight), .foregroundColor: color])
    }

    /// Themed buttons draw over their whole frame, so the bezel's alignment insets
    /// (a toolbar bezel has some) would only make them taller than their neighbours.
    override var alignmentRectInsets: NSEdgeInsets {
        ChromeStyle.current == nil && !isSystemTile ? super.alignmentRectInsets : NSEdgeInsetsZero
    }

    override var intrinsicContentSize: NSSize {
        guard let style = ChromeStyle.current else { return super.intrinsicContentSize }
        switch kind {
        case .push, .primary:
            let text = label(style, color: .black, weight: .semibold).size()
            let height: CGFloat = isSmall ? 22 : (controlSize == .large ? 30 : 26)
            return NSSize(width: ceil(text.width) + (isSmall ? 20 : 28), height: height + style.controlDrop)
        case .icon:
            return NSSize(width: 32, height: 26 + style.controlDrop)
        case .chip:
            return NSSize(width: 32, height: 28 + style.controlDrop)
        case .checkbox:
            let text = label(style, color: .black).size()
            let box: CGFloat = isSmall ? 14 : 16
            return NSSize(width: box + 7 + ceil(text.width) + 2, height: max(box, ceil(text.height)) + 2)
        case .keys:
            let caps = keycaps(style)
            let width = caps.isEmpty ? 150 : caps.reduce(-5) { $0 + $1.width + 5 }
            return NSSize(width: width, height: 28 + style.controlDrop)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let style = ChromeStyle.current, let ctx = NSGraphicsContext.current?.cgContext else {
            super.draw(dirtyRect)
            return
        }
        ctx.saveGState()
        // A disabled control fades as one piece: without the layer its drop shows through the face.
        let faded = !isEnabled
        if faded {
            ctx.setAlpha(0.4)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        defer {
            if faded { ctx.endTransparencyLayer() }
            ctx.restoreGState()
        }
        switch kind {
        case .push, .primary:
            let primary = kind == .primary
            let face = style.drawControl(in: bounds, fill: primary ? style.accent : nil,
                                         border: primary && style.controlDrop == 0 ? style.accent : nil, pressed: isHighlighted)
            drawText(label(style, color: primary ? style.onAccent : style.controlText, weight: primary ? .semibold : .medium),
                     in: face, align: .center)
        case .icon, .chip:
            let selected = kind == .chip && isChipSelected
            let face = style.drawControl(in: bounds, fill: selected ? style.accent : nil,
                                         border: selected && style.controlDrop == 0 ? style.accent : nil, pressed: isHighlighted)
            if let image {
                let tinted = tinted(image, selected ? style.onAccent : style.controlText)
                let size = image.size
                tinted.draw(in: NSRect(x: (face.midX - size.width / 2).rounded(), y: (face.midY - size.height / 2).rounded(),
                                       width: size.width, height: size.height),
                            from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
        case .checkbox:
            let side: CGFloat = isSmall ? 14 : 16
            let box = NSRect(x: 1, y: ((bounds.height - side) / 2).rounded(), width: side, height: side)
            let on = state == .on
            // PewPew's thick ink border needs a tight corner, or the box reads as a radio button.
            let radius: CGFloat = style.theme == .tracer ? 3 : (style.theme == .pewpew ? 2.5 : 4.5)
            let border = max(style.controlBorderWidth, 1)
            let path = NSBezierPath(roundedRect: box.insetBy(dx: border / 2, dy: border / 2), xRadius: radius, yRadius: radius)
            var fill = on ? style.accent : style.control
            if isHighlighted { fill = fill.blended(withFraction: 0.18, of: .gray) ?? fill }
            fill.setFill()
            path.fill()
            (on && style.controlDrop == 0 ? style.accent : style.controlBorder).setStroke()
            path.lineWidth = border
            path.stroke()
            if on {
                let check = NSBezierPath()
                check.move(to: NSPoint(x: box.minX + side * 0.27, y: box.minY + side * 0.52))
                check.line(to: NSPoint(x: box.minX + side * 0.44, y: box.minY + side * 0.69))
                check.line(to: NSPoint(x: box.minX + side * 0.74, y: box.minY + side * 0.32))
                check.lineWidth = isSmall ? 1.7 : 2
                check.lineCapStyle = .round
                check.lineJoinStyle = .round
                style.onAccent.setStroke()
                check.stroke()
            }
            drawText(label(style, color: style.text),
                     in: NSRect(x: box.maxX + 7, y: 0, width: bounds.width - box.maxX - 7, height: bounds.height))
        case .keys:
            drawKeys(style)
        }
    }

    private func tinted(_ image: NSImage, _ color: NSColor) -> NSImage {
        if let cache = tintCache, cache.source === image, cache.color == color { return cache.tinted }
        let tinted = image.chromeTinted(color)
        tintCache = (image, color, tinted)
        return tinted
    }

    /// One cap per modifier and one for the key; empty while recording or without shortcut.
    private func keycaps(_ style: ChromeStyle) -> [(string: NSAttributedString, width: CGFloat)] {
        let modifiers = title.prefix { "⌃⌥⇧⌘".contains($0) }
        guard !isRecording, !modifiers.isEmpty else { return [] }
        let caps = modifiers.map(String.init) + [String(title.dropFirst(modifiers.count))]
        return caps.enumerated().map { i, cap in
            let last = i == caps.count - 1
            let string = NSAttributedString(string: cap, attributes: [
                .font: last ? style.font(13, .semibold) : NSFont.systemFont(ofSize: 14),
                .foregroundColor: last ? style.keyText : style.controlText,
            ])
            return (string, max(28, ceil(string.size().width) + 16))
        }
    }

    /// Shortcut as keycaps, the key highlighted.
    private func drawKeys(_ style: ChromeStyle) {
        let caps = keycaps(style)
        if caps.isEmpty {
            let fill = isRecording ? style.accent.withAlphaComponent(style.isDark ? 0.2 : 0.12)
                : style.control.withAlphaComponent(style.isDark ? 0.1 : 0.55)
            let border = isRecording ? style.accent : (style.controlDrop > 0 && style.isDark ? style.secondary : style.controlBorder)
            let face = style.drawControl(in: NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height - style.controlDrop + 0),
                                         fill: fill, border: border, pressed: false, dashed: true, flat: true)
            drawText(NSAttributedString(string: isRecording ? "Press keys…" : "Click to record", attributes: [
                .font: style.font(11.5, .medium),
                .foregroundColor: isRecording ? (style.isDark ? style.accent : style.text) : style.secondary,
            ]), in: face, align: .center)
            return
        }
        var x: CGFloat = 0
        for (i, cap) in caps.enumerated() {
            let last = i == caps.count - 1
            let rect = NSRect(x: x, y: 0, width: cap.width, height: bounds.height)
            let face = style.drawControl(in: rect, fill: last ? style.keyFill : nil,
                                         border: last && style.keyBorder != .clear ? style.keyBorder : nil, pressed: isHighlighted)
            drawText(cap.string, in: face, align: .center)
            x += cap.width + 5
        }
    }
}

/// Pop-up button with a themed face; its menu stays native.
@MainActor
final class ChromePopUpButton: NSPopUpButton {
    private var observing = false

    @objc func refreshChrome() {
        if !observing {
            observing = true
            NotificationCenter.default.addObserver(self, selector: #selector(refreshChrome), name: .themeChanged, object: nil)
        }
        isBordered = ChromeStyle.current == nil
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refreshChrome()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    private var isSmall: Bool { controlSize == .small || controlSize == .mini }

    /// As for `ChromeButton`: the themed face covers the whole frame, so the native bezel's
    /// alignment insets would pull the neighbours closer than the stack's spacing.
    override var alignmentRectInsets: NSEdgeInsets {
        ChromeStyle.current == nil ? super.alignmentRectInsets : NSEdgeInsetsZero
    }

    private func label(_ style: ChromeStyle, _ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: style.font(isSmall ? 11 : 13, .medium), .foregroundColor: style.controlText])
    }

    override var intrinsicContentSize: NSSize {
        guard let style = ChromeStyle.current else { return super.intrinsicContentSize }
        var widest: CGFloat = 0
        for item in itemArray {
            widest = max(widest, ceil(label(style, item.title).size().width) + (item.image.map { $0.size.width + (item.title.isEmpty ? 0 : 5) } ?? 0))
        }
        return NSSize(width: widest + 10 + 24, height: (isSmall ? 22 : 26) + style.controlDrop)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let style = ChromeStyle.current else {
            super.draw(dirtyRect)
            return
        }
        let face = style.drawControl(in: bounds, pressed: isHighlighted)
        var x = face.minX + 10
        if let image = selectedItem?.image {
            let size = image.size
            image.draw(in: NSRect(x: x, y: (face.midY - size.height / 2).rounded(), width: size.width, height: size.height),
                       from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            x += size.width + 5
        }
        // The arrows: two small chevrons, as on the native control.
        let arrows = NSBezierPath()
        let cx = face.maxX - 12, cy = face.midY
        for direction in [-1.0, 1.0] {
            arrows.move(to: NSPoint(x: cx - 3, y: cy + direction * 2))
            arrows.line(to: NSPoint(x: cx, y: cy + direction * 5))
            arrows.line(to: NSPoint(x: cx + 3, y: cy + direction * 2))
        }
        arrows.lineWidth = 1.5
        arrows.lineCapStyle = .round
        arrows.lineJoinStyle = .round
        (style.theme == .tracer ? style.secondary : style.controlText.withAlphaComponent(0.6)).setStroke()
        arrows.stroke()
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: NSRect(x: x, y: face.minY, width: face.maxX - 22 - x, height: face.height)).addClip()
        drawText(label(style, titleOfSelectedItem ?? ""), in: NSRect(x: x, y: face.minY, width: face.width, height: face.height))
        NSGraphicsContext.restoreGraphicsState()
    }
}

// MARK: - Tool picker

/// One-of-many picker for the editor tools: a native segmented control for System, a row of
/// chips in the themes.
@MainActor
final class ChromeToolPicker: NSView {
    struct Item {
        let symbol: String
        let title: String
    }

    private let items: [Item]
    private var segmented: NSSegmentedControl?
    private var chips: [ChromeButton] = []
    weak var target: AnyObject?
    var action: Selector?

    var selectedSegment = 0 {
        didSet {
            segmented?.selectedSegment = selectedSegment
            for (i, chip) in chips.enumerated() { chip.isChipSelected = i == selectedSegment }
        }
    }

    init(items: [Item]) {
        self.items = items
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel("Tool")
        rebuild()
        NotificationCenter.default.addObserver(self, selector: #selector(rebuild), name: .themeChanged, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func image(_ item: Item) -> NSImage? {
        NSImage(systemSymbolName: item.symbol, accessibilityDescription: item.title)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
    }

    @objc private func rebuild() {
        subviews.forEach { $0.removeFromSuperview() }
        segmented = nil
        chips = []
        let content: NSView
        if ChromeStyle.current == nil {
            let control = NSSegmentedControl()
            control.segmentCount = items.count
            control.trackingMode = .selectOne
            for (i, item) in items.enumerated() {
                control.setImage(image(item), forSegment: i)
                control.setToolTip(item.title, forSegment: i)
                control.setWidth(32, forSegment: i)
            }
            control.selectedSegment = selectedSegment
            control.target = self
            control.action = #selector(segmentChanged(_:))
            segmented = control
            content = control
        } else {
            let row = NSStackView()
            row.spacing = 4
            for (i, item) in items.enumerated() {
                let chip = ChromeButton(image: image(item) ?? NSImage(), target: self, action: #selector(chipTapped(_:)))
                chip.kind = .chip
                chip.tag = i
                chip.toolTip = item.title
                chip.setAccessibilityLabel(item.title)
                chip.setAccessibilityRole(.radioButton)
                chip.isChipSelected = i == selectedSegment
                chips.append(chip)
                row.addArrangedSubview(chip)
            }
            content = row
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor), content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor), content.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @objc private func segmentChanged(_ sender: NSSegmentedControl) {
        selectedSegment = sender.selectedSegment
        send()
    }

    @objc private func chipTapped(_ sender: NSButton) {
        selectedSegment = sender.tag
        send()
    }

    private func send() {
        if let action { NSApp.sendAction(action, to: target, from: self) }
    }
}
