import AppKit
import PewPewCore

/// The pinned image inside a frame drawn by the theme: a wooden board with a parchment sheet
/// (Quiver), a glass card (Nock), a CRT terminal (Tracer) or a retro handheld (PewPew).
///
/// The frame has a fixed thickness in points; the image fills what is left and keeps its
/// proportions. Every frame carries send, copy and close controls outside the image: a
/// capsule under the plain pin, a strip in the glass card's header, brass studs on the
/// board's lower rail, the CRT's knobs, the handheld's buttons. The pushpin, the CRT's lamp
/// and the handheld's D-pad and pill are controls too.
@MainActor
final class PinFrameView: NSView {
    let style: ThemePalette.PinFrame
    let imageView: NSImageView
    /// Running number of the pin, shown by the CRT and the handheld.
    let number: Int

    var onClose: (() -> Void)?
    var onCopy: (() -> Void)?
    var onSend: (() -> Void)?
    /// Asks to turn the screen effect on or off: the CRT's lamp, the handheld's left pill.
    var onToggleEffect: (() -> Void)?
    /// Moves the pin by a few points: the handheld's D-pad.
    var onNudge: ((CGFloat, CGFloat) -> Void)?
    /// Asks to switch between the handheld's full and slim body: its right pill.
    var onToggleSlim: (() -> Void)?

    /// The handheld's slim body: a thin shell, no D-pad or labels, small buttons in one row.
    /// The window resizes around it (PinWindow.setSlim).
    var slim = false {
        didSet {
            guard oldValue != slim, style == .handheld else { return }
            layoutParts()
            needsDisplay = true
            overlay?.needsDisplay = true
        }
    }
    var menuProvider: (() -> NSMenu)?
    /// The pin labels ("PIN 01 · ON TOP", "Pin Nº 1", "Pinned"). Off when the frame is drawn
    /// into an exported image.
    var showsLabels = true

    private var overlay: PinOverlayView?
    private var glass: NSVisualEffectView?
    private var glassChrome: PinOverlayView?
    private var hotspots: [Spot: PinHotspot] = [:]
    /// Only the pressed control is redrawn: a full pass over the wooden board is slow.
    fileprivate var pressed: Spot? {
        didSet {
            guard oldValue != pressed else { return }
            for spot in [oldValue, pressed].compactMap({ $0 }) { invalidate(spot) }
        }
    }

    /// Scanlines and vignette on the CRT, the pixel grid on the handheld. Off by default:
    /// the effect gets in the way of reading the capture.
    var screenEffect = false {
        didSet {
            guard oldValue != screenEffect, style == .crt || style == .handheld else { return }
            overlay?.needsDisplay = true
            invalidate(.effect)
        }
    }

    fileprivate enum Spot: Hashable {
        case pushpin, knobSend, knobCopy, knobClose, up, down, left, right, buttonClose, buttonCopy, buttonSend, effect, slim
        /// The three controls of the plain, glass and board frames.
        case send, copy, close
    }

    /// The pushpin lives in the overlay, the glass card's strip in its chrome, every other
    /// control in the frame.
    private func invalidate(_ spot: Spot) {
        let area = rect(of: spot).insetBy(dx: -8, dy: -8)
        if spot == .pushpin {
            overlay?.setNeedsDisplay(area)
        } else if style == .glass {
            glassChrome?.setNeedsDisplay(area)
        } else {
            setNeedsDisplay(area)
        }
    }

    #if DEBUG
    /// Draws one of the send, copy and close controls (0, 1, 2) as pressed, for snapshots.
    func pressControlForSnapshot(_ index: Int) {
        switch style {
        case .plain, .glass, .metalBoard: pressed = [.send, .copy, .close][index]
        case .crt: pressed = [.knobSend, .knobCopy, .knobClose][index]
        case .handheld: pressed = [.buttonSend, .buttonCopy, .buttonClose][index]
        }
    }
    #endif

    /// Space the frame takes around the image, including the room for its drawn shadow.
    static func insets(for style: ThemePalette.PinFrame, slim: Bool = false) -> NSEdgeInsets {
        if style == .handheld, slim { return NSEdgeInsets(top: 19, left: 19, bottom: 45, right: 23) }
        switch style {
        case .plain: return NSEdgeInsets(top: 0, left: 0, bottom: 34, right: 0)
        case .metalBoard: return NSEdgeInsets(top: 62, left: 58, bottom: 90, right: 58)
        case .glass: return NSEdgeInsets(top: 35, left: 10, bottom: 10, right: 10)
        case .crt: return NSEdgeInsets(top: 38, left: 42, bottom: 78, right: 42)
        case .handheld: return NSEdgeInsets(top: 37, left: 39, bottom: 134, right: 47)
        }
    }

    /// Smallest image area that still leaves room for the frame's details.
    static func minImageSize(for style: ThemePalette.PinFrame, slim: Bool = false) -> NSSize {
        if style == .handheld, slim { return NSSize(width: 112, height: 48) }
        switch style {
        case .plain: return NSSize(width: 96, height: 40)
        case .metalBoard: return NSSize(width: 120, height: 70)
        case .glass: return NSSize(width: 110, height: 50)
        case .crt: return NSSize(width: 170, height: 80)
        case .handheld: return NSSize(width: 196, height: 90)
        }
    }

    /// Frames that draw their own shadow do not want the window's.
    static func drawsOwnShadow(_ style: ThemePalette.PinFrame) -> Bool {
        switch style {
        case .plain, .glass: return false
        case .metalBoard, .crt, .handheld: return true
        }
    }

    static func imageCornerRadius(for style: ThemePalette.PinFrame) -> CGFloat {
        switch style {
        case .plain: return 12
        case .glass: return 10
        case .metalBoard: return 1.5
        case .crt: return 9
        case .handheld: return 0
        }
    }

    init(frame: NSRect, style: ThemePalette.PinFrame, imageView: NSImageView, number: Int = 1, slim: Bool = false) {
        self.style = style
        self.slim = style == .handheld && slim
        self.imageView = imageView
        self.number = number
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
        if style == .glass {
            let glass = NSVisualEffectView(frame: bounds)
            glass.material = .popover
            glass.blendingMode = .behindWindow
            glass.state = .active
            glass.wantsLayer = true
            glass.layer?.cornerRadius = 16
            glass.layer?.cornerCurve = .continuous
            glass.layer?.masksToBounds = true
            addSubview(glass)
            self.glass = glass
            // The card's label and border sit above the glass.
            let chrome = PinOverlayView(owner: self, under: true)
            glass.addSubview(chrome)
            chrome.frame = glass.bounds
            chrome.autoresizingMask = [.width, .height]
            glassChrome = chrome
        }
        imageView.autoresizingMask = []
        addSubview(imageView)
        if style == .metalBoard || style == .crt || style == .handheld {
            let overlay = PinOverlayView(owner: self, under: false)
            addSubview(overlay)
            self.overlay = overlay
        }
        let spots: [(Spot, String)]
        switch style {
        case .metalBoard: spots = [(.pushpin, "Pull the pin out to unpin"), (.send, "Send to Herdr"), (.copy, "Copy"), (.close, "Close (Esc)")]
        case .crt: spots = [(.effect, "Scanlines on or off"), (.knobSend, "Send to Herdr"), (.knobCopy, "Copy"), (.knobClose, "Close (Esc)")]
        case .handheld: spots = [(.up, "Nudge up"), (.down, "Nudge down"), (.left, "Nudge left"), (.right, "Nudge right"),
                                 (.effect, "Pixel grid on or off"), (.slim, "Slim or full body"),
                                 (.buttonClose, "Close (Esc)"), (.buttonCopy, "Copy"), (.buttonSend, "Send to Herdr")]
        case .plain, .glass: spots = [(.send, "Send to Herdr"), (.copy, "Copy"), (.close, "Close (Esc)")]
        }
        for (spot, tip) in spots {
            let view = PinHotspot()
            view.toolTip = tip
            view.onPress = { [weak self] down in self?.pressed = down ? spot : nil }
            view.onClick = { [weak self] in self?.perform(spot) }
            addSubview(view)
            hotspots[spot] = view
        }
        layoutParts()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// For an exported image: the visual effect view blurs the desktop and does not draw
    /// offscreen, so the glass card falls back to its translucent fill, with the label and
    /// the controls moved onto the frame under the image.
    func dropVisualEffect() {
        guard let glass, let glassChrome else { return }
        glassChrome.removeFromSuperview()
        addSubview(glassChrome, positioned: .below, relativeTo: imageView)
        glassChrome.frame = bounds
        glass.removeFromSuperview()
        self.glass = nil
    }

    override var mouseDownCanMoveWindow: Bool { true }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutParts()
        needsDisplay = true
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let menu = menuProvider?() else { return super.rightMouseDown(with: event) }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    private func perform(_ spot: Spot) {
        switch spot {
        case .pushpin, .knobClose, .buttonClose, .close: onClose?()
        case .knobCopy, .buttonCopy, .copy: onCopy?()
        case .knobSend, .buttonSend, .send: onSend?()
        case .effect: onToggleEffect?()
        case .slim: onToggleSlim?()
        case .up: onNudge?(0, 1)
        case .down: onNudge?(0, -1)
        case .left: onNudge?(-1, 0)
        case .right: onNudge?(1, 0)
        }
    }

    // MARK: Geometry

    /// Room for the image: the view minus the frame.
    var imageArea: NSRect {
        let i = Self.insets(for: style, slim: slim)
        return NSRect(x: i.left, y: i.bottom, width: max(1, bounds.width - i.left - i.right), height: max(1, bounds.height - i.top - i.bottom))
    }

    private func layoutParts() {
        let area = imageArea
        imageView.frame = imageView.image.map { ThemeArt.aspectFit($0.size, in: area) } ?? area
        glass?.frame = bounds
        overlay?.frame = bounds
        for (spot, view) in hotspots {
            view.frame = rect(of: spot)
            // The slim body has no D-pad.
            view.isHidden = slim && [.up, .down, .left, .right].contains(spot)
        }
    }

    // Quiver
    private var board: NSRect { NSRect(x: 12, y: 20, width: bounds.width - 24, height: bounds.height - 28) }
    /// The sheet sits high on the board: the wide lower rail holds the brass studs.
    private var parchment: NSRect {
        NSRect(x: board.minX + 25, y: board.minY + 49, width: board.width - 50, height: board.height - 74)
    }

    // Send, copy, close: a capsule under the plain pin, a strip in the glass header.
    private var controlStrip: NSRect {
        style == .glass
            ? NSRect(x: bounds.maxX - 8 - 84, y: bounds.maxY - 18 - 12, width: 84, height: 24)
            : NSRect(x: bounds.maxX - 97, y: 1, width: 96, height: 26)
    }
    /// The three controls from the left: send, copy, close.
    private func control(_ index: Int) -> NSRect {
        if style == .metalBoard {
            let d: CGFloat = 24
            return NSRect(x: parchment.maxX - 2 - d - CGFloat(2 - index) * 31, y: board.minY + 29 - d / 2, width: d, height: d)
        }
        let strip = controlStrip
        let w = strip.width / 3
        return NSRect(x: strip.minX + CGFloat(index) * w, y: strip.minY, width: w, height: strip.height)
    }
    fileprivate var pushpinTip: NSPoint { NSPoint(x: imageView.frame.midX, y: imageView.frame.maxY - 7) }

    // Tracer
    private var crtBody: NSRect { NSRect(x: 14, y: 20, width: bounds.width - 28, height: bounds.height - 30) }
    fileprivate var crtScreen: NSRect { imageArea.insetBy(dx: -10, dy: -10) }
    private var crtRowY: CGFloat { crtBody.minY + 31 }
    /// Baseline area of the small markings under the lamp and the knobs.
    private var crtMarkY: CGFloat { crtBody.minY + 13 }
    private var crtLamp: NSPoint { NSPoint(x: crtBody.minX + 27, y: crtRowY) }
    /// Knobs from the left: send, copy, close.
    private func crtKnob(_ index: Int) -> NSRect {
        NSRect(x: crtBody.maxX - 24 - 16 - CGFloat(2 - index) * 33, y: crtRowY - 8, width: 16, height: 16)
    }

    // PewPew
    private var handBody: NSRect { NSRect(x: 2, y: 10, width: bounds.width - 12, height: bounds.height - 12) }
    private var handBezel: NSRect {
        let b = handBody
        return NSRect(x: b.minX + 20, y: b.minY + 90, width: b.width - 40, height: b.height - 110)
    }
    private var handRowY: CGFloat { handBody.minY + 49 }
    private var dpadCenter: NSPoint { NSPoint(x: handBody.minX + 53, y: handRowY) }
    private static let handTilt: CGFloat = .pi / 9
    /// Buttons on a rising diagonal, from the left: close, copy, send.
    private func handButton(_ index: Int) -> NSPoint {
        let c = NSPoint(x: handBody.maxX - 70, y: handRowY + 4)
        let k = CGFloat(index - 1) * 32
        return NSPoint(x: c.x + k * cos(Self.handTilt), y: c.y + k * sin(Self.handTilt))
    }
    /// The two pills between the D-pad and the buttons; the left one switches the pixel grid.
    private func handPill(_ index: Int) -> NSPoint {
        let mid = (dpadCenter.x + 34 + handButton(0).x - 22) / 2
        return NSPoint(x: mid + (index == 0 ? -17 : 17), y: handRowY - 10)
    }

    // PewPew, slim: a thin shell; under the screen, one 30 pt strip with the two pills on
    // the left and the buttons on the right.
    private var slimBody: NSRect { NSRect(x: 2, y: 6, width: bounds.width - 8, height: bounds.height - 8) }
    private var slimBezel: NSRect {
        let b = slimBody
        return NSRect(x: b.minX + 8, y: b.minY + 30, width: b.width - 16, height: b.height - 38)
    }
    private var slimRowY: CGFloat { slimBody.minY + 15 }
    private static let slimButtonScale: CGFloat = 18.0 / 28.0
    /// Buttons in a row, from the left: close, copy, send.
    private func slimButton(_ index: Int) -> NSPoint {
        NSPoint(x: slimBody.maxX - 23 - CGFloat(2 - index) * 23, y: slimRowY + 1)
    }
    private func slimPill(_ index: Int) -> NSPoint {
        NSPoint(x: slimBody.minX + 23 + CGFloat(index) * 25, y: slimRowY - 4)
    }

    private func rect(of spot: Spot) -> NSRect {
        if slim {
            switch spot {
            case .effect, .slim:
                let p = slimPill(spot == .effect ? 0 : 1)
                return NSRect(x: p.x - 12, y: p.y - 7, width: 24, height: 23)
            case .buttonClose, .buttonCopy, .buttonSend:
                let c = slimButton(spot == .buttonClose ? 0 : spot == .buttonCopy ? 1 : 2)
                return NSRect(x: c.x - 11, y: c.y - 12, width: 22, height: 23)
            default: break
            }
        }
        switch spot {
        case .pushpin:
            let t = pushpinTip
            return NSRect(x: t.x - 13, y: t.y + 8, width: 26, height: 30)
        case .send: return control(0)
        case .copy: return control(1)
        case .close: return control(2)
        case .knobSend: return crtKnob(0).insetBy(dx: -4, dy: -4)
        case .knobCopy: return crtKnob(1).insetBy(dx: -4, dy: -4)
        case .knobClose: return crtKnob(2).insetBy(dx: -4, dy: -4)
        case .effect:
            if style == .crt { return NSRect(x: crtLamp.x - 12, y: crtMarkY - 7, width: 24, height: crtRowY + 11 - (crtMarkY - 7)) }
            let p = handPill(0)
            return NSRect(x: p.x - 16, y: p.y - 10, width: 32, height: 36)
        case .slim:
            let p = handPill(1)
            return NSRect(x: p.x - 16, y: p.y - 10, width: 32, height: 36)
        case .up: return NSRect(x: dpadCenter.x - 8, y: dpadCenter.y + 8, width: 16, height: 16)
        case .down: return NSRect(x: dpadCenter.x - 8, y: dpadCenter.y - 24, width: 16, height: 16)
        case .left: return NSRect(x: dpadCenter.x - 24, y: dpadCenter.y - 8, width: 16, height: 16)
        case .right: return NSRect(x: dpadCenter.x + 8, y: dpadCenter.y - 8, width: 16, height: 16)
        case .buttonClose, .buttonCopy, .buttonSend:
            let c = handButton(spot == .buttonClose ? 0 : spot == .buttonCopy ? 1 : 2)
            return NSRect(x: c.x - 15, y: c.y - 17, width: 30, height: 32)
        }
    }

    // MARK: Drawing under the image

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        switch style {
        case .plain: drawControlStrip(ctx)
        case .glass: drawGlassFallback(ctx)
        case .metalBoard: drawBoard(ctx)
        case .crt: drawCRT(ctx)
        case .handheld: drawHandheld(ctx)
        }
    }

    /// Seen only where the visual effect view does not render (snapshots): the mockup's
    /// translucent white card.
    private func drawGlassFallback(_ ctx: CGContext) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        ctx.addPath(ThemeArt.roundedPath(bounds, radius: 16))
        ctx.setFillColor((dark ? NSColor(white: 0.16, alpha: 0.7) : NSColor(white: 1, alpha: 0.62)).cgColor)
        ctx.fillPath()
    }

    /// Send, copy and close as one capsule of small symbol buttons. Send takes the accent.
    fileprivate func drawControlStrip(_ ctx: CGContext) {
        let dark = effectiveAppearance.isDark
        let onGlass = style == .glass
        let strip = controlStrip
        let shape = ThemeArt.roundedPath(strip, radius: strip.height / 2)
        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()
        let fill: NSColor = onGlass ? NSColor(white: 1, alpha: dark ? 0.1 : 0.5) : (dark ? NSColor(white: 0.19, alpha: 0.97) : NSColor(white: 1, alpha: 0.97))
        ctx.setFillColor(fill.cgColor)
        ctx.fill(strip)
        let spots: [Spot] = [.send, .copy, .close]
        if let index = spots.firstIndex(where: { $0 == pressed }) {
            // A capsule of its own inside the strip: a plain fill of the cell ends in a hard edge.
            let cell = control(index).insetBy(dx: 2, dy: 3)
            ctx.addPath(ThemeArt.roundedPath(cell, radius: cell.height / 2))
            ctx.setFillColor((dark ? NSColor(white: 1, alpha: 0.18) : NSColor(white: 0, alpha: 0.12)).cgColor)
            ctx.fillPath()
        }
        ctx.restoreGState()
        ctx.addPath(ThemeArt.roundedPath(strip.insetBy(dx: 0.5, dy: 0.5), radius: strip.height / 2 - 0.5))
        ctx.setLineWidth(1)
        let edge: NSColor = onGlass ? NSColor(white: 1, alpha: dark ? 0.2 : 0.85) : (dark ? NSColor(white: 1, alpha: 0.2) : NSColor(white: 0, alpha: 0.14))
        ctx.setStrokeColor(edge.cgColor)
        ctx.strokePath()

        let ink = dark ? NSColor(white: 1, alpha: 0.9) : NSColor(white: 0.1, alpha: 0.82)
        let theme: AppTheme = onGlass ? .nock : .system
        let size: CGFloat = onGlass ? 11 : 12
        func symbol(_ name: String) -> NSImage? {
            NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size, weight: .semibold).applying(.init(paletteColors: [ink])))
        }
        let images = [ThemeArt.sendGlyph(theme: theme, pointSize: size, weight: .semibold, color: Theme.accent(dark: dark)),
                      symbol(onGlass ? "square.on.square" : "doc.on.doc"), symbol("xmark")]
        for (index, image) in images.enumerated() {
            guard let image else { continue }
            let cell = control(index)
            let s = image.size
            // The round ends of the capsule push the outer icons a little toward the middle.
            let nudge: CGFloat = index == 0 ? 1 : index == 2 ? -1 : 0
            image.draw(in: NSRect(x: (cell.midX - s.width / 2 + nudge).rounded(), y: (cell.midY - s.height / 2).rounded(), width: s.width, height: s.height))
        }
    }

    /// A domed brass stud on the board's rail, with its glyph engraved.
    private func drawStud(_ ctx: CGContext, in rect: NSRect, glyph: ButtonGlyph, down: Bool) {
        let r = down ? rect.offsetBy(dx: 0, dy: -0.75) : rect
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0.5, height: down ? -0.75 : -2), blur: down ? 1.5 : 3.5, color: NSColor(hex: 0x1e0f05, alpha: 0.75).cgColor)
        ctx.setFillColor(NSColor(hex: 0x6b4a12).cgColor)
        ctx.fillEllipse(in: r)
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addEllipse(in: r); ctx.clip()
        ThemeArt.radialGradient(ctx, colors: down ? [NSColor(hex: 0xe9c870), NSColor(hex: 0xc0902c), NSColor(hex: 0x7d5512)]
                                                  : [NSColor(hex: 0xffefb4), NSColor(hex: 0xdcae45), NSColor(hex: 0x8f6316)],
                                locations: [0, 0.55, 1], center: CGPoint(x: r.midX, y: r.midY), radius: r.width * 0.62,
                                focus: CGPoint(x: r.midX - r.width * 0.2, y: r.midY + r.height * 0.24))
        ctx.restoreGState()
        // Turned rim: a dark outline and a fine groove inside it.
        ctx.setLineWidth(1)
        ctx.setStrokeColor(NSColor(hex: 0x4a3008).cgColor)
        ctx.strokeEllipse(in: r.insetBy(dx: 0.5, dy: 0.5))
        ctx.setLineWidth(0.75)
        ctx.setStrokeColor(NSColor(hex: 0x7a5410, alpha: 0.7).cgColor)
        ctx.strokeEllipse(in: r.insetBy(dx: 2.6, dy: 2.6))
        ctx.setStrokeColor(NSColor(hex: 0xfff3c4, alpha: 0.55).cgColor)
        ctx.strokeEllipse(in: r.insetBy(dx: 3.3, dy: 3.3))
        // Engraved: the cut in dark walnut, its lower edge catching the light.
        let c = CGPoint(x: r.midX, y: r.midY)
        strokeGlyph(ctx, glyph, center: CGPoint(x: c.x + 0.3, y: c.y - 0.6), color: NSColor(hex: 0xfff3c4, alpha: 0.5))
        strokeGlyph(ctx, glyph, center: c, color: NSColor(hex: 0x3f2414))
    }

    private func strokeGlyph(_ ctx: CGContext, _ glyph: ButtonGlyph, center c: CGPoint, color: NSColor) {
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        switch glyph {
        case .close:
            ctx.setLineWidth(1.9)
            ctx.move(to: CGPoint(x: c.x - 3.3, y: c.y - 3.3)); ctx.addLine(to: CGPoint(x: c.x + 3.3, y: c.y + 3.3))
            ctx.move(to: CGPoint(x: c.x - 3.3, y: c.y + 3.3)); ctx.addLine(to: CGPoint(x: c.x + 3.3, y: c.y - 3.3))
            ctx.strokePath()
        case .copy:
            ctx.setLineWidth(1.5)
            let back = CGRect(x: c.x - 5, y: c.y - 1.8, width: 6.8, height: 6.8)
            let front = CGRect(x: c.x - 1.8, y: c.y - 5, width: 6.8, height: 6.8)
            // The back sheet shows only where the front one does not cover it.
            ctx.saveGState()
            ctx.addRect(back.insetBy(dx: -3, dy: -3))
            ctx.addRect(front.insetBy(dx: -1.4, dy: -1.4))
            ctx.clip(using: .evenOdd)
            ctx.addPath(ThemeArt.roundedPath(back, radius: 1.6))
            ctx.strokePath()
            ctx.restoreGState()
            ctx.addPath(ThemeArt.roundedPath(front, radius: 1.6))
            ctx.strokePath()
        case .send:
            ThemeArt.drawFletchedArrow(ctx, center: c, size: 14.5, color: color)
        }
        ctx.restoreGState()
    }

    private func drawBoard(_ ctx: CGContext) {
        let board = self.board
        let outline = ThemeArt.roundedPath(board, radius: 9)

        // Shadow of the board on the desktop.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -7), blur: 13, color: NSColor(hex: 0x1e0f05, alpha: 0.5).cgColor)
        ctx.addPath(outline)
        ctx.setFillColor(NSColor(hex: 0x5a3418).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(outline)
        ctx.clip()
        ThemeArt.drawWood(ctx, in: board, seed: 7)

        // A routed rim: darker moulding with a lit top edge and a shaded inner step.
        let rim: CGFloat = 9
        let inner = ThemeArt.roundedPath(board.insetBy(dx: rim, dy: rim), radius: 4)
        ctx.saveGState()
        ctx.addPath(outline)
        ctx.addPath(inner)
        ctx.clip(using: .evenOdd)
        ctx.setFillColor(NSColor(hex: 0x2a1407, alpha: 0.34).cgColor)
        ctx.fill(board)
        ThemeArt.linearGradient(ctx, colors: [NSColor(hex: 0xffd9a3, alpha: 0.34), NSColor(hex: 0xffd9a3, alpha: 0), NSColor(white: 0, alpha: 0.3)],
                                locations: [0, 0.5, 1], from: CGPoint(x: board.minX, y: board.maxY), to: CGPoint(x: board.maxX, y: board.minY))
        ctx.restoreGState()
        // Step from the rim down to the field: dark above and left, light below and right.
        ctx.saveGState()
        ctx.addPath(inner)
        ctx.clip()
        ctx.setShadow(offset: CGSize(width: 1.5, height: -2.5), blur: 5, color: NSColor(white: 0, alpha: 0.6).cgColor)
        ctx.addPath(ThemeArt.roundedPath(board.insetBy(dx: rim - 6, dy: rim - 6), radius: 8))
        ctx.setLineWidth(12)
        ctx.setStrokeColor(NSColor(hex: 0x2a1407).cgColor)
        ctx.strokePath()
        ctx.restoreGState()
        ctx.addPath(inner)
        ctx.setLineWidth(0.75)
        ctx.setStrokeColor(NSColor(hex: 0xf3c48c, alpha: 0.3).cgColor)
        ctx.strokePath()
        ctx.restoreGState()

        // Outer edge: a thin highlight inside a dark outline.
        ctx.addPath(ThemeArt.roundedPath(board.insetBy(dx: 1.25, dy: 1.25), radius: 8))
        ctx.setLineWidth(1)
        ctx.setStrokeColor(NSColor(hex: 0xffdfb0, alpha: 0.32).cgColor)
        ctx.strokePath()
        ctx.addPath(ThemeArt.roundedPath(board.insetBy(dx: 0.5, dy: 0.5), radius: 9))
        ctx.setLineWidth(1)
        ctx.setStrokeColor(NSColor(hex: 0x2b1608).cgColor)
        ctx.strokePath()

        // The parchment, tacked at its corners.
        let sheet = parchment
        ThemeArt.drawParchment(ctx, in: sheet, seed: 11)
        for p in [NSPoint(x: sheet.minX + 8, y: sheet.minY + 8), NSPoint(x: sheet.maxX - 8, y: sheet.minY + 8),
                  NSPoint(x: sheet.minX + 8, y: sheet.maxY - 8), NSPoint(x: sheet.maxX - 8, y: sheet.maxY - 8)] {
            ThemeArt.drawTack(ctx, center: p)
        }

        // Brass studs on the lower rail: send, copy, close. The pin's number is burned in
        // beside them when the board is wide enough.
        let studs: [(Spot, ButtonGlyph)] = [(.send, .send), (.copy, .copy), (.close, .close)]
        for (index, (spot, glyph)) in studs.enumerated() {
            drawStud(ctx, in: control(index), glyph: glyph, down: pressed == spot)
        }
        let brand = NSAttributedString(string: "Pin N\u{00BA} \(number)", attributes: [
            .font: NSFont(descriptor: NSFont.systemFont(ofSize: 12, weight: .semibold).fontDescriptor.withDesign(.serif)?.withSymbolicTraits(.italic)
                          ?? NSFont.systemFont(ofSize: 12).fontDescriptor, size: 12) ?? NSFont.systemFont(ofSize: 12),
            .foregroundColor: NSColor(hex: 0x1e0f05, alpha: 0.78), .kern: 0.3,
        ])
        if showsLabels, sheet.minX + 4 + brand.size().width < control(0).minX - 10 {
            let at = NSPoint(x: sheet.minX + 4, y: control(0).midY - brand.size().height / 2)
            NSAttributedString(string: brand.string, attributes: brand.attributes(at: 0, effectiveRange: nil)
                .merging([.foregroundColor: NSColor(hex: 0xffdfb0, alpha: 0.22)]) { _, new in new }).draw(at: NSPoint(x: at.x + 0.4, y: at.y - 0.8))
            brand.draw(at: at)
        }

        // The capture as a print with a thin white border, lying on the sheet.
        let print = imageView.frame.insetBy(dx: -3.5, dy: -3.5)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 1, height: -2.5), blur: 6, color: NSColor(hex: 0x3a2208, alpha: 0.5).cgColor)
        ctx.setFillColor(NSColor(hex: 0xfffdf8).cgColor)
        ctx.fill(print)
        ctx.restoreGState()
        ctx.setStrokeColor(NSColor(hex: 0xbfa77c, alpha: 0.6).cgColor)
        ctx.setLineWidth(0.5)
        ctx.stroke(print.insetBy(dx: 0.25, dy: 0.25))
    }

    private func drawCRT(_ ctx: CGContext) {
        let body = crtBody
        let outline = ThemeArt.roundedPath(body, radius: 26)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 14, color: NSColor(white: 0, alpha: 0.6).cgColor)
        ctx.addPath(outline)
        ctx.setFillColor(NSColor(hex: 0x0c1411).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(outline)
        ctx.clip()
        ThemeArt.linearGradient(ctx, colors: [NSColor(hex: 0x1d2a25), NSColor(hex: 0x0c1411)],
                                from: CGPoint(x: 0, y: body.maxY), to: CGPoint(x: 0, y: body.minY))
        // Moulded plastic: a soft sheen across the top.
        ThemeArt.linearGradient(ctx, colors: [NSColor(hex: 0xd7ffe9, alpha: 0.07), NSColor(hex: 0xd7ffe9, alpha: 0)],
                                from: CGPoint(x: 0, y: body.maxY), to: CGPoint(x: 0, y: body.maxY - 26))

        // The tube glows onto the bezel.
        let screen = crtScreen
        let screenPath = ThemeArt.roundedPath(screen, radius: 22)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 30, color: Ink.phosphor.withAlphaComponent(0.5).cgColor)
        ctx.addPath(screenPath)
        ctx.setFillColor(NSColor(hex: 0x030705).cgColor)
        ctx.fillPath()
        ctx.restoreGState()
        // Recess lip around the tube.
        ctx.addPath(ThemeArt.roundedPath(screen.insetBy(dx: -1, dy: -1), radius: 23))
        ctx.setLineWidth(1)
        ctx.setStrokeColor(NSColor(hex: 0xd7ffe9, alpha: 0.1).cgColor)
        ctx.strokePath()
        ctx.addPath(ThemeArt.roundedPath(screen.insetBy(dx: 3, dy: 3), radius: 19))
        ctx.setFillColor(NSColor(hex: 0x06140f).cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        // Inner top highlight and outline of the case.
        ctx.saveGState()
        ctx.clip(to: CGRect(x: body.minX, y: body.maxY - 20, width: body.width, height: 20))
        ctx.addPath(ThemeArt.roundedPath(body.insetBy(dx: 1.25, dy: 1.25), radius: 25))
        ctx.setLineWidth(1)
        ctx.setStrokeColor(NSColor(hex: 0xd7ffe9, alpha: 0.16).cgColor)
        ctx.strokePath()
        ctx.restoreGState()
        ctx.addPath(ThemeArt.roundedPath(body.insetBy(dx: 0.5, dy: 0.5), radius: 26))
        ctx.setLineWidth(1)
        ctx.setStrokeColor(NSColor(hex: 0x2f473d).cgColor)
        ctx.strokePath()

        // Lower bezel: the scanline lamp, the label, three marked knobs.
        let y = crtRowY
        let lamp = crtLamp
        let socket = CGRect(x: lamp.x - 8, y: lamp.y - 8, width: 16, height: 16)
        let lampDown = pressed == .effect
        // A push-button lamp in a dark socket: lit while the scanlines are on.
        ctx.setFillColor(Ink.tracerBlack.cgColor)
        ctx.fillEllipse(in: socket)
        ctx.setStrokeColor(NSColor(hex: 0x4f7565).cgColor)
        ctx.setLineWidth(1)
        ctx.strokeEllipse(in: socket.insetBy(dx: 0.5, dy: 0.5))
        let led = socket.insetBy(dx: lampDown ? 4.5 : 4, dy: lampDown ? 4.5 : 4)
        if screenEffect {
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 8, color: Ink.phosphor.cgColor)
            ctx.setFillColor(Ink.phosphor.cgColor)
            ctx.fillEllipse(in: led)
            ctx.restoreGState()
            ctx.setFillColor(NSColor(white: 1, alpha: 0.7).cgColor)
            ctx.fillEllipse(in: CGRect(x: led.minX + 1.6, y: led.minY + 4, width: 2.6, height: 2.2))
        } else {
            ctx.setFillColor(NSColor(hex: 0x1f5a41).cgColor)
            ctx.fillEllipse(in: led)
            ctx.setFillColor(Ink.phosphorSoft.withAlphaComponent(0.35).cgColor)
            ctx.fillEllipse(in: CGRect(x: led.minX + 1.6, y: led.minY + 4, width: 2.6, height: 2.2))
        }
        Self.drawScreenIcon(ctx, center: CGPoint(x: lamp.x, y: crtMarkY), grid: false,
                            color: screenEffect ? Ink.phosphor : Ink.phosphorSoft, fill: screenEffect ? Ink.phosphor.withAlphaComponent(0.25) : nil)

        let label = NSAttributedString(string: String(format: "PIN %02d · ON TOP", number), attributes: [
            .font: ThemeArt.monoFont(size: 12, weight: .medium), .foregroundColor: Ink.phosphorSoft, .kern: 0.6,
        ])
        let room = crtKnob(0).minX - 14 - (socket.maxX + 9)
        let text = label.size().width <= room ? label : NSAttributedString(string: String(format: "PIN %02d", number), attributes: label.attributes(at: 0, effectiveRange: nil))
        if showsLabels, text.size().width <= room { text.draw(at: NSPoint(x: socket.maxX + 9, y: y - text.size().height / 2)) }

        let knobs: [(Spot, String, CGFloat)] = [(.knobSend, "SEND", 1.57), (.knobCopy, "COPY", 2.3), (.knobClose, "CLOSE", 0.8)]
        for (index, (spot, name, angle)) in knobs.enumerated() {
            let r = crtKnob(index)
            let down = pressed == spot
            ctx.saveGState()
            ctx.addEllipse(in: r); ctx.clip()
            ThemeArt.radialGradient(ctx, colors: down ? [NSColor(hex: 0x2a3f36), NSColor(hex: 0x16241e)] : [NSColor(hex: 0x486a5b), NSColor(hex: 0x23362e)],
                                    center: CGPoint(x: r.midX, y: r.midY), radius: 10, focus: CGPoint(x: r.midX - 2.5, y: r.midY + 3))
            ctx.restoreGState()
            ctx.setStrokeColor(Ink.tracerBlack.cgColor)
            ctx.setLineWidth(1)
            ctx.strokeEllipse(in: r.insetBy(dx: 0.5, dy: 0.5))
            // Pointer mark, turned differently on each knob.
            ctx.move(to: CGPoint(x: r.midX + cos(angle) * 2, y: r.midY + sin(angle) * 2))
            ctx.addLine(to: CGPoint(x: r.midX + cos(angle) * 6, y: r.midY + sin(angle) * 6))
            ctx.setLineCap(.round)
            ctx.setLineWidth(1.4)
            ctx.setStrokeColor(Ink.phosphorSoft.withAlphaComponent(down ? 1 : 0.75).cgColor)
            ctx.strokePath()
            // What the knob does, printed on the bezel under it.
            let mark = NSAttributedString(string: name, attributes: [
                .font: ThemeArt.monoFont(size: 8, weight: .bold), .foregroundColor: down ? Ink.phosphor : Ink.phosphorSoft, .kern: 0.5,
            ])
            let m = mark.size()
            mark.draw(at: NSPoint(x: r.midX - (m.width - 0.5) / 2, y: crtMarkY - m.height / 2))
        }
    }

    /// A tiny screen with scanlines or a pixel grid: the mark of the screen-effect switch.
    private static func drawScreenIcon(_ ctx: CGContext, center c: CGPoint, grid: Bool, color: NSColor, fill: NSColor?) {
        let r = CGRect(x: c.x - 6.5, y: c.y - 4.5, width: 13, height: 9)
        ctx.saveGState()
        if let fill {
            ctx.addPath(ThemeArt.roundedPath(r, radius: 2))
            ctx.setFillColor(fill.cgColor)
            ctx.fillPath()
        }
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineCap(.butt)
        ctx.addPath(ThemeArt.roundedPath(r.insetBy(dx: 0.6, dy: 0.6), radius: 1.8))
        ctx.setLineWidth(1.2)
        ctx.strokePath()
        ctx.setLineWidth(1)
        if grid {
            for dx in [CGFloat(-2.2), 2.2] { ctx.move(to: CGPoint(x: c.x + dx, y: r.minY + 1)); ctx.addLine(to: CGPoint(x: c.x + dx, y: r.maxY - 1)) }
            for dy in [CGFloat(0)] { ctx.move(to: CGPoint(x: r.minX + 1, y: c.y + dy)); ctx.addLine(to: CGPoint(x: r.maxX - 1, y: c.y + dy)) }
        } else {
            for dy in [CGFloat(-1.5), 0.5] { ctx.move(to: CGPoint(x: r.minX + 2.5, y: c.y + dy + 0.5)); ctx.addLine(to: CGPoint(x: r.maxX - 2.5, y: c.y + dy + 0.5)) }
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawHandheld(_ ctx: CGContext) {
        if slim { return drawSlimHandheld(ctx) }
        let body = handBody
        let shell = ThemeArt.roundedPath(body.insetBy(dx: 2, dy: 2), topLeft: 18, topRight: 18, bottomRight: 46, bottomLeft: 18)

        // Hard pink shadow.
        ctx.saveGState()
        ctx.translateBy(x: 8, y: -8)
        ctx.addPath(ThemeArt.roundedPath(body, topLeft: 20, topRight: 20, bottomRight: 48, bottomLeft: 20))
        ctx.setFillColor(Ink.pewPink.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        // Yellow plastic shell: lit from the top left, shaded toward the big corner.
        ctx.saveGState()
        ctx.addPath(shell)
        ctx.clip()
        ctx.setFillColor(Ink.pewYellow.cgColor)
        ctx.fill(body)
        ThemeArt.linearGradient(ctx, colors: [NSColor(hex: 0xfff9b8, alpha: 0.4), NSColor(hex: 0xfff9b8, alpha: 0), NSColor(hex: 0xe59a00, alpha: 0.36)],
                                locations: [0, 0.38, 1], from: CGPoint(x: body.minX, y: body.maxY), to: CGPoint(x: body.maxX, y: body.minY))
        // Moulded edge: a light line inside the top and left, a darker lip at the bottom right.
        let lip = ThemeArt.roundedPath(body.insetBy(dx: 7, dy: 7), topLeft: 13, topRight: 13, bottomRight: 41, bottomLeft: 13)
        ctx.saveGState()
        ctx.addPath(lip)
        ctx.setLineWidth(2)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        ThemeArt.linearGradient(ctx, colors: [NSColor(white: 1, alpha: 0.8), NSColor(white: 1, alpha: 0), NSColor(hex: 0xc98200, alpha: 0.55)],
                                locations: [0, 0.5, 1], from: CGPoint(x: body.minX, y: body.maxY), to: CGPoint(x: body.maxX, y: body.minY))
        ctx.restoreGState()
        ctx.restoreGState()
        ctx.addPath(shell)
        ctx.setLineWidth(4)
        ctx.setStrokeColor(Ink.pewInk.cgColor)
        ctx.strokePath()

        // Screen bezel.
        let bezel = handBezel
        let bezelPath = ThemeArt.roundedPath(bezel, topLeft: 10, topRight: 10, bottomRight: 26, bottomLeft: 10)
        ctx.saveGState()
        ctx.addPath(bezelPath)
        ctx.clip()
        ctx.setFillColor(Ink.pewInk.cgColor)
        ctx.fill(bezel)
        ThemeArt.linearGradient(ctx, colors: [NSColor(hex: 0x4a2a78, alpha: 0.55), NSColor(hex: 0x4a2a78, alpha: 0)],
                                from: CGPoint(x: 0, y: bezel.maxY), to: CGPoint(x: 0, y: bezel.maxY - 16))
        ctx.restoreGState()
        // Recess: the shell's light catches the lower edge of the bezel cut-out.
        ctx.saveGState()
        ctx.clip(to: CGRect(x: bezel.minX - 3, y: bezel.minY - 3, width: bezel.width + 6, height: 16))
        ctx.addPath(ThemeArt.roundedPath(bezel.insetBy(dx: -1, dy: -1), topLeft: 11, topRight: 11, bottomRight: 27, bottomLeft: 11))
        ctx.setLineWidth(1.5)
        ctx.setStrokeColor(NSColor(hex: 0xfffbd0, alpha: 0.9).cgColor)
        ctx.strokePath()
        ctx.restoreGState()

        // Screen: cyan border around the image.
        let screen = imageArea.insetBy(dx: -3, dy: -3)
        ctx.setFillColor(Ink.pewCyan.cgColor)
        ctx.fill(screen)
        ctx.setFillColor(Ink.pewNight.cgColor)
        ctx.fill(imageArea)

        // Labels under the screen.
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont(descriptor: NSFont.systemFont(ofSize: 12, weight: .heavy).fontDescriptor.withDesign(.rounded) ?? NSFont.systemFont(ofSize: 12).fontDescriptor, size: 12)
                ?? NSFont.systemFont(ofSize: 12, weight: .heavy),
            .foregroundColor: Ink.pewCyan, .kern: 0.4,
        ]
        let left = NSAttributedString(string: String(format: "PIN %02d", number), attributes: attributes)
        let right = NSAttributedString(string: "ON TOP", attributes: attributes)
        let labelY = bezel.minY + 8
        if showsLabels {
            left.draw(at: NSPoint(x: screen.minX, y: labelY))
            right.draw(at: NSPoint(x: screen.maxX - right.size().width, y: labelY))
        }

        drawDpad(ctx)
        // Start and select: the left pill switches the LCD's pixel grid, the right one the slim body.
        for index in 0..<2 { drawHandPill(ctx, at: handPill(index), tilt: Self.handTilt, index: index) }
        let buttons: [(Spot, ButtonGlyph, String)] = [(.buttonClose, .close, "CLOSE"), (.buttonCopy, .copy, "COPY"), (.buttonSend, .send, "PEW!")]
        let markFont = NSFont(descriptor: NSFont.systemFont(ofSize: 7.5, weight: .black).fontDescriptor.withDesign(.rounded) ?? NSFont.systemFont(ofSize: 7.5).fontDescriptor, size: 7.5)
            ?? NSFont.systemFont(ofSize: 7.5, weight: .black)
        for (index, (spot, glyph, name)) in buttons.enumerated() {
            let c = handButton(index)
            drawRoundButton(ctx, center: c, glyph: glyph, down: pressed == spot)
            // The button's name, printed on the shell along the diagonal.
            let mark = NSAttributedString(string: name, attributes: [.font: markFont, .foregroundColor: Ink.pewInk, .kern: 0.3])
            let m = mark.size()
            ctx.saveGState()
            ctx.translateBy(x: c.x, y: c.y)
            ctx.rotate(by: Self.handTilt)
            mark.draw(at: NSPoint(x: -m.width / 2, y: -23 - m.height))
            ctx.restoreGState()
        }
    }

    private enum ButtonGlyph { case close, copy, send }

    /// One of the two pills, with its icon above: 0 switches the pixel grid and glows while
    /// it is on, 1 switches the slim body.
    private func drawHandPill(_ ctx: CGContext, at p: NSPoint, tilt: CGFloat, index: Int) {
        let spot: Spot = index == 0 ? .effect : .slim
        let on = index == 0 ? screenEffect : slim
        let down = pressed == spot
        let small = slim
        ctx.saveGState()
        ctx.translateBy(x: p.x, y: p.y)
        ctx.rotate(by: tilt)
        let pill = small ? CGRect(x: -9, y: -3, width: 18, height: 6) : CGRect(x: -12, y: -3.5, width: 24, height: 7)
        ctx.addPath(ThemeArt.roundedPath(pill.offsetBy(dx: 0, dy: small ? -1.5 : -2), radius: pill.height / 2))
        ctx.setFillColor(NSColor(hex: 0xc98200, alpha: 0.7).cgColor)
        ctx.fillPath()
        let top = pill.offsetBy(dx: 0, dy: down ? (small ? -1 : -1.5) : 0)
        ctx.addPath(ThemeArt.roundedPath(top, radius: pill.height / 2))
        ctx.setFillColor(Ink.pewInk.cgColor)
        ctx.fillPath()
        if on {
            ctx.addPath(ThemeArt.roundedPath(top.insetBy(dx: small ? 2 : 2.5, dy: small ? 1.6 : 2), radius: 1.5))
            ctx.setFillColor(Ink.pewCyan.cgColor)
            ctx.fillPath()
        }
        let iconY: CGFloat = small ? 11 : 15
        if index == 0 {
            Self.drawScreenIcon(ctx, center: CGPoint(x: 0, y: iconY), grid: true, color: Ink.pewInk, fill: on ? Ink.pewCyan : nil)
        } else {
            Self.drawConsoleIcon(ctx, center: CGPoint(x: 0, y: iconY), slim: on)
        }
        ctx.restoreGState()
    }

    /// The icon above the right pill: the handheld standing up, or lying flat and lit
    /// when the slim body is on.
    private static func drawConsoleIcon(_ ctx: CGContext, center c: CGPoint, slim: Bool) {
        ctx.saveGState()
        ctx.setStrokeColor(Ink.pewInk.cgColor)
        ctx.setFillColor(Ink.pewInk.cgColor)
        if slim {
            let r = CGRect(x: c.x - 6.5, y: c.y - 3.5, width: 13, height: 7)
            ctx.addPath(ThemeArt.roundedPath(r, radius: 2))
            ctx.setFillColor(Ink.pewCyan.cgColor)
            ctx.fillPath()
            ctx.addPath(ThemeArt.roundedPath(r.insetBy(dx: 0.6, dy: 0.6), radius: 1.6))
            ctx.setLineWidth(1.2)
            ctx.strokePath()
            ctx.setFillColor(Ink.pewInk.cgColor)
            ctx.fill(CGRect(x: c.x - 4, y: c.y - 0.5, width: 5, height: 2))
            ctx.fillEllipse(in: CGRect(x: c.x + 2.2, y: c.y - 1, width: 2.2, height: 2.2))
        } else {
            let r = CGRect(x: c.x - 4.5, y: c.y - 5.5, width: 9, height: 11)
            ctx.addPath(ThemeArt.roundedPath(r.insetBy(dx: 0.6, dy: 0.6), topLeft: 1.6, topRight: 1.6, bottomRight: 3.2, bottomLeft: 1.6))
            ctx.setLineWidth(1.2)
            ctx.strokePath()
            ctx.stroke(CGRect(x: c.x - 2.4, y: c.y + 0.4, width: 4.8, height: 3.4).insetBy(dx: 0.4, dy: 0.4), width: 0.9)
            ctx.fillEllipse(in: CGRect(x: c.x - 2.6, y: c.y - 3.4, width: 1.8, height: 1.8))
            ctx.fillEllipse(in: CGRect(x: c.x + 0.8, y: c.y - 3.4, width: 1.8, height: 1.8))
        }
        ctx.restoreGState()
    }

    /// The slim body: the same shell, bezel and buttons, thinner and without the D-pad,
    /// the labels and the printed names.
    private func drawSlimHandheld(_ ctx: CGContext) {
        let body = slimBody
        // Hard pink shadow, closer than the full body's.
        ctx.saveGState()
        ctx.translateBy(x: 4, y: -4)
        ctx.addPath(ThemeArt.roundedPath(body, topLeft: 13, topRight: 13, bottomRight: 13, bottomLeft: 13))
        ctx.setFillColor(Ink.pewPink.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        let shell = ThemeArt.roundedPath(body.insetBy(dx: 1.5, dy: 1.5), topLeft: 12, topRight: 12, bottomRight: 12, bottomLeft: 12)
        ctx.saveGState()
        ctx.addPath(shell)
        ctx.clip()
        ctx.setFillColor(Ink.pewYellow.cgColor)
        ctx.fill(body)
        ThemeArt.linearGradient(ctx, colors: [NSColor(hex: 0xfff9b8, alpha: 0.4), NSColor(hex: 0xfff9b8, alpha: 0), NSColor(hex: 0xe59a00, alpha: 0.36)],
                                locations: [0, 0.38, 1], from: CGPoint(x: body.minX, y: body.maxY), to: CGPoint(x: body.maxX, y: body.minY))
        let lip = ThemeArt.roundedPath(body.insetBy(dx: 5, dy: 5), topLeft: 8, topRight: 8, bottomRight: 8, bottomLeft: 8)
        ctx.saveGState()
        ctx.addPath(lip)
        ctx.setLineWidth(1.5)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        ThemeArt.linearGradient(ctx, colors: [NSColor(white: 1, alpha: 0.8), NSColor(white: 1, alpha: 0), NSColor(hex: 0xc98200, alpha: 0.55)],
                                locations: [0, 0.5, 1], from: CGPoint(x: body.minX, y: body.maxY), to: CGPoint(x: body.maxX, y: body.minY))
        ctx.restoreGState()
        ctx.restoreGState()
        ctx.addPath(shell)
        ctx.setLineWidth(3)
        ctx.setStrokeColor(Ink.pewInk.cgColor)
        ctx.strokePath()

        let bezel = slimBezel
        let bezelPath = ThemeArt.roundedPath(bezel, topLeft: 6, topRight: 6, bottomRight: 6, bottomLeft: 6)
        ctx.saveGState()
        ctx.addPath(bezelPath)
        ctx.clip()
        ctx.setFillColor(Ink.pewInk.cgColor)
        ctx.fill(bezel)
        ThemeArt.linearGradient(ctx, colors: [NSColor(hex: 0x4a2a78, alpha: 0.55), NSColor(hex: 0x4a2a78, alpha: 0)],
                                from: CGPoint(x: 0, y: bezel.maxY), to: CGPoint(x: 0, y: bezel.maxY - 10))
        ctx.restoreGState()
        ctx.saveGState()
        ctx.clip(to: CGRect(x: bezel.minX - 3, y: bezel.minY - 3, width: bezel.width + 6, height: 10))
        ctx.addPath(ThemeArt.roundedPath(bezel.insetBy(dx: -1, dy: -1), topLeft: 7, topRight: 7, bottomRight: 7, bottomLeft: 7))
        ctx.setLineWidth(1.2)
        ctx.setStrokeColor(NSColor(hex: 0xfffbd0, alpha: 0.9).cgColor)
        ctx.strokePath()
        ctx.restoreGState()

        let screen = imageArea.insetBy(dx: -3, dy: -3)
        ctx.setFillColor(Ink.pewCyan.cgColor)
        ctx.fill(screen)
        ctx.setFillColor(Ink.pewNight.cgColor)
        ctx.fill(imageArea)

        for index in 0..<2 { drawHandPill(ctx, at: slimPill(index), tilt: 0, index: index) }
        let buttons: [(Spot, ButtonGlyph)] = [(.buttonClose, .close), (.buttonCopy, .copy), (.buttonSend, .send)]
        for (index, (spot, glyph)) in buttons.enumerated() {
            let c = slimButton(index)
            ctx.saveGState()
            ctx.translateBy(x: c.x, y: c.y)
            ctx.scaleBy(x: Self.slimButtonScale, y: Self.slimButtonScale)
            drawRoundButton(ctx, center: .zero, glyph: glyph, down: pressed == spot)
            ctx.restoreGState()
        }
    }

    private func drawDpad(_ ctx: CGContext) {
        let c = dpadCenter
        let cross = CGMutablePath()
        cross.addRect(CGRect(x: c.x - 24, y: c.y - 8, width: 48, height: 16))
        cross.addRect(CGRect(x: c.x - 8, y: c.y - 24, width: 16, height: 48))
        // Sunk into the shell: a darker well below, then the cross.
        ctx.saveGState()
        ctx.translateBy(x: 0, y: -2.5)
        ctx.addPath(cross)
        ctx.setFillColor(NSColor(hex: 0xc98200, alpha: 0.75).cgColor)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(cross)
        ctx.setFillColor(Ink.pewInk.cgColor)
        ctx.fillPath()
        // Top faces catch a little light.
        ctx.setFillColor(NSColor(hex: 0x3b1c63).cgColor)
        ctx.fill(CGRect(x: c.x - 8, y: c.y + 22, width: 16, height: 2))
        ctx.fill(CGRect(x: c.x - 24, y: c.y + 6, width: 16, height: 2))
        ctx.fill(CGRect(x: c.x + 8, y: c.y + 6, width: 16, height: 2))
        // Arrow marks; the pressed one lights up.
        let marks: [(Spot, CGFloat, CGFloat)] = [(.up, 0, 1), (.down, 0, -1), (.left, -1, 0), (.right, 1, 0)]
        for (spot, dx, dy) in marks {
            let m = CGPoint(x: c.x + dx * 16.5, y: c.y + dy * 16.5)
            let tri = CGMutablePath()
            tri.move(to: CGPoint(x: m.x + dx * 3.2, y: m.y + dy * 3.2))
            tri.addLine(to: CGPoint(x: m.x - dx * 2 + dy * 3.4, y: m.y - dy * 2 + dx * 3.4))
            tri.addLine(to: CGPoint(x: m.x - dx * 2 - dy * 3.4, y: m.y - dy * 2 - dx * 3.4))
            tri.closeSubpath()
            ctx.addPath(tri)
            ctx.setFillColor((pressed == spot ? Ink.pewCyan : NSColor(hex: 0x3b1c63)).cgColor)
            ctx.fillPath()
        }
        ctx.setFillColor(Ink.pewPurple.cgColor)
        ctx.fillEllipse(in: CGRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10))
        ctx.setFillColor(NSColor(hex: 0x8a5cf0).cgColor)
        ctx.fillEllipse(in: CGRect(x: c.x - 3, y: c.y, width: 3.4, height: 3))
    }

    /// Pink arcade button: ink outline, a hard shadow below that shrinks when pressed.
    private func drawRoundButton(_ ctx: CGContext, center: NSPoint, glyph: ButtonGlyph, down: Bool) {
        let r: CGFloat = 14
        let base = CGRect(x: center.x - r, y: center.y - r - 3, width: r * 2, height: r * 2)
        ctx.setFillColor(Ink.pewInk.cgColor)
        ctx.fillEllipse(in: base)
        // Held down: the cap sinks onto its base and its pink deepens.
        let top = base.offsetBy(dx: 0, dy: down ? 0.5 : 3)
        ctx.fillEllipse(in: top)
        let face = top.insetBy(dx: 3, dy: 3)
        ctx.saveGState()
        ctx.addEllipse(in: face); ctx.clip()
        ctx.setFillColor((down ? NSColor(hex: 0xd62a80) : Ink.pewPink).cgColor)
        ctx.fill(face)
        // Shaded lower rim and a glossy arc.
        ctx.setFillColor(NSColor(hex: 0xc81f73).cgColor)
        ctx.fillEllipse(in: face.offsetBy(dx: 0, dy: -face.height * 0.86))
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addArc(center: CGPoint(x: face.midX, y: face.midY), radius: face.width / 2 - 3.6, startAngle: .pi * 0.58, endAngle: .pi * 0.95, clockwise: false)
        ctx.setLineCap(.round)
        ctx.setLineWidth(2.4)
        ctx.setStrokeColor(NSColor(hex: 0xffb3d9, alpha: down ? 0.45 : 1).cgColor)
        ctx.strokePath()
        ctx.restoreGState()

        // The glyph, in ink on the face: a cross, two sheets, a paper plane.
        let c = CGPoint(x: face.midX, y: face.midY)
        ctx.saveGState()
        ctx.setFillColor(Ink.pewInk.cgColor)
        ctx.setStrokeColor(Ink.pewInk.cgColor)
        switch glyph {
        case .close:
            ctx.setLineCap(.round)
            ctx.setLineWidth(3)
            ctx.move(to: CGPoint(x: c.x - 4.2, y: c.y - 4.2)); ctx.addLine(to: CGPoint(x: c.x + 4.2, y: c.y + 4.2))
            ctx.move(to: CGPoint(x: c.x - 4.2, y: c.y + 4.2)); ctx.addLine(to: CGPoint(x: c.x + 4.2, y: c.y - 4.2))
            ctx.strokePath()
        case .copy:
            ctx.addPath(ThemeArt.roundedPath(CGRect(x: c.x - 5.6, y: c.y - 2.4, width: 8, height: 8), radius: 1.8))
            ctx.setLineWidth(1.8)
            ctx.strokePath()
            let front = CGRect(x: c.x - 2.6, y: c.y - 6.4, width: 9, height: 9)
            ctx.addPath(ThemeArt.roundedPath(front.insetBy(dx: -1.2, dy: -1.2), radius: 3))
            ctx.setFillColor(Ink.pewPink.cgColor)
            ctx.fillPath()
            ctx.addPath(ThemeArt.roundedPath(front, radius: 2))
            ctx.setFillColor(Ink.pewInk.cgColor)
            ctx.fillPath()
        case .send:
            // The same paper plane as the send button of the previews and the editor.
            let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .bold)
            if let plane = NSImage(systemSymbolName: "paperplane", accessibilityDescription: nil)?
                .withSymbolConfiguration(config)?.chromeTinted(Ink.pewInk) {
                let size = plane.size
                plane.draw(in: NSRect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height),
                           from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
        }
        ctx.restoreGState()
    }

    // MARK: Drawing over the image

    fileprivate func drawOver(_ ctx: CGContext) {
        switch style {
        case .plain, .glass: break
        case .metalBoard:
            ThemeArt.drawPushpin(ctx, tip: pushpinTip, pressed: pressed == .pushpin)
        case .crt:
            guard screenEffect else { break }
            let glassRect = crtScreen.insetBy(dx: 3, dy: 3)
            ctx.saveGState()
            ctx.addPath(ThemeArt.roundedPath(glassRect, radius: 19))
            ctx.clip()
            ctx.setFillColor(Ink.phosphor.withAlphaComponent(0.05).cgColor)
            ctx.fill(glassRect)
            ctx.setFillColor(NSColor(white: 0, alpha: 0.18).cgColor)
            var y = glassRect.minY
            while y < glassRect.maxY {
                ctx.fill(CGRect(x: glassRect.minX, y: y, width: glassRect.width, height: 1))
                y += 3
            }
            // Vignette: clear in the middle, dark toward the corners of the tube.
            ctx.saveGState()
            ctx.translateBy(x: glassRect.midX, y: glassRect.midY)
            ctx.scaleBy(x: glassRect.width / 2, y: glassRect.height / 2)
            ThemeArt.radialGradient(ctx, colors: [NSColor(white: 0, alpha: 0), NSColor(white: 0, alpha: 0), NSColor(white: 0, alpha: 0.5)],
                                    locations: [0, 0.62, 1], center: .zero, radius: 1.42)
            ctx.restoreGState()
            // Reflection on the curved glass.
            ThemeArt.linearGradient(ctx, colors: [NSColor(hex: 0xd7ffe9, alpha: 0.1), NSColor(hex: 0xd7ffe9, alpha: 0)],
                                    from: CGPoint(x: glassRect.minX, y: glassRect.maxY),
                                    to: CGPoint(x: glassRect.minX + glassRect.width * 0.28, y: glassRect.maxY - glassRect.height * 0.5))
            ctx.restoreGState()
        case .handheld:
            guard screenEffect else { break }
            // The LCD's pixel grid.
            let area = imageArea
            ctx.saveGState()
            ctx.clip(to: area)
            ctx.setFillColor(Ink.pewInk.withAlphaComponent(0.1).cgColor)
            var x = area.minX
            while x < area.maxX { ctx.fill(CGRect(x: x, y: area.minY, width: 1, height: area.height)); x += 4 }
            var y = area.maxY - 1
            while y > area.minY { ctx.fill(CGRect(x: area.minX, y: y, width: area.width, height: 1)); y -= 4 }
            ctx.restoreGState()
        }
    }

    /// The glass card's header and border, drawn above the visual effect view.
    fileprivate func drawGlassChrome(_ ctx: CGContext) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let title = NSAttributedString(string: "Pinned", attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.labelColor,
        ])
        // Header: the pin mark, the title when there is room, then the control strip.
        let rowY = bounds.maxY - 10 - 8
        var x: CGFloat = 12
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold).applying(.init(paletteColors: [Theme.accent(dark: dark)]))
        if let pin = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            let s = pin.size
            pin.draw(in: NSRect(x: x, y: rowY - s.height / 2, width: s.width, height: s.height))
            x += s.width + 6
        }
        if showsLabels, x + title.size().width < controlStrip.minX - 8 {
            title.draw(at: NSPoint(x: x, y: rowY - title.size().height / 2))
        }
        drawControlStrip(ctx)
        ctx.addPath(ThemeArt.roundedPath(bounds.insetBy(dx: 0.5, dy: 0.5), radius: 15.5))
        ctx.setLineWidth(1)
        ctx.setStrokeColor(NSColor(white: 1, alpha: dark ? 0.22 : 0.95).cgColor)
        ctx.strokePath()
    }
}

/// Art that sits above the pinned image: the pushpin, the CRT's scanlines, the LCD grid.
/// Clicks pass through it.
@MainActor
final class PinOverlayView: NSView {
    private weak var owner: PinFrameView?
    private let under: Bool

    init(owner: PinFrameView, under: Bool) {
        self.owner = owner
        self.under = under
        super.init(frame: owner.bounds)
        wantsLayer = true
        layerContentsRedrawPolicy = .duringViewResize
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let owner else { return }
        if under { owner.drawGlassChrome(ctx) } else { owner.drawOver(ctx) }
    }
}

/// An invisible click target over a drawn control.
@MainActor
final class PinHotspot: NSView {
    var onPress: ((Bool) -> Void)?
    var onClick: (() -> Void)?

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    override func mouseDown(with event: NSEvent) { onPress?(true) }

    override func mouseUp(with event: NSEvent) {
        onPress?(false)
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }
}

/// The close button that appears over the pinned image on hover: a filled badge with a
/// contrasting ring and a shadow, so that it reads on light and on dark captures alike.
@MainActor
final class PinCloseBadge: NSButton {
    static let side: CGFloat = 28
    private let theme = Theme.current

    init(target: AnyObject?, action: Selector) {
        super.init(frame: NSRect(x: 0, y: 0, width: Self.side, height: Self.side))
        self.target = target
        self.action = action
        title = ""
        isBordered = false
        setButtonType(.momentaryChange)
        setAccessibilityLabel("Close")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let down = isHighlighted
        let fill: NSColor, ring: NSColor, mark: NSColor
        switch theme {
        case .system, .nock: (fill, ring, mark) = (NSColor(white: 0.08, alpha: 0.86), NSColor(white: 1, alpha: 0.96), .white)
        case .quiver: (fill, ring, mark) = (Ink.leatherDark, Ink.cream, Ink.cream)
        case .tracer: (fill, ring, mark) = (Ink.tracerBlack, Ink.phosphor, Ink.phosphorWhite)
        case .pewpew: (fill, ring, mark) = (Ink.pewPink, Ink.pewInk, Ink.pewInk)
        }
        let disc = CGRect(x: bounds.midX - 10, y: bounds.midY - 10 + 1, width: 20, height: 20)
        // A dark halo for light captures, the light ring for dark ones.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: NSColor(white: 0, alpha: 0.6).cgColor)
        ctx.setFillColor((theme == .pewpew ? NSColor.white : ring).cgColor)
        ctx.fillEllipse(in: theme == .pewpew ? disc.insetBy(dx: -1.5, dy: -1.5) : disc)
        ctx.restoreGState()
        if theme == .pewpew {
            // White outside the ink outline: the ink alone would vanish on a dark capture.
            ctx.setFillColor(ring.cgColor)
            ctx.fillEllipse(in: disc)
            ctx.setFillColor((down ? NSColor(hex: 0xc81f73) : fill).cgColor)
            ctx.fillEllipse(in: disc.insetBy(dx: 2, dy: 2))
        } else {
            ctx.setFillColor(fill.cgColor)
            ctx.fillEllipse(in: disc.insetBy(dx: 1.5, dy: 1.5))
            if down {
                ctx.setFillColor(ring.withAlphaComponent(0.25).cgColor)
                ctx.fillEllipse(in: disc.insetBy(dx: 1.5, dy: 1.5))
            }
        }
        let k: CGFloat = 3.4
        ctx.setLineCap(.round)
        ctx.setLineWidth(theme == .pewpew ? 2.4 : 1.8)
        ctx.setStrokeColor(mark.cgColor)
        ctx.move(to: CGPoint(x: disc.midX - k, y: disc.midY - k)); ctx.addLine(to: CGPoint(x: disc.midX + k, y: disc.midY + k))
        ctx.move(to: CGPoint(x: disc.midX - k, y: disc.midY + k)); ctx.addLine(to: CGPoint(x: disc.midX + k, y: disc.midY - k))
        ctx.strokePath()
    }
}
