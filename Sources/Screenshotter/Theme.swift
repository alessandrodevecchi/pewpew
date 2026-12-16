import AppKit
import QuartzCore
import ScreenshotterCore

extension Notification.Name {
    static let themeChanged = Notification.Name("ScreenshotterThemeChanged")
}

extension RGBA {
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
}

/// The active theme, read by previews, pins, toasts and the send animation.
@MainActor
enum Theme {
    static var current: AppTheme = .system {
        didSet {
            guard oldValue != current else { return }
            NotificationCenter.default.post(name: .themeChanged, object: nil)
        }
    }

    static var palette: ThemePalette { current.palette }
    static var accent: NSColor { palette.accent?.nsColor ?? .controlAccentColor }
    static var surface: NSColor { palette.surface?.nsColor ?? .windowBackgroundColor }
    static var border: NSColor { palette.border?.nsColor ?? .separatorColor }

    static func font(size: CGFloat, weight: NSFont.Weight = .medium) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        let design: NSFontDescriptor.SystemDesign
        switch palette.font {
        case .system: return base
        case .serif: design = .serif
        case .mono: design = .monospaced
        case .rounded: return NSFont(descriptor: NSFont.systemFont(ofSize: size, weight: .heavy).fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: size) ?? base
        }
        return NSFont(descriptor: base.fontDescriptor.withDesign(design) ?? base.fontDescriptor, size: size) ?? base
    }

    /// Menu bar icon. Template images, so macOS tints them for light and dark menu bars.
    static func menuBarImage() -> NSImage? {
        let image: NSImage?
        switch current {
        case .system: image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "Screenshotter")
        case .quiver: image = fletchedArrow()
        case .nock: image = NSImage(systemSymbolName: "arrow.up.right", accessibilityDescription: "Screenshotter")
        case .tracer: image = NSImage(systemSymbolName: "scope", accessibilityDescription: "Screenshotter")
        case .pewpew: image = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "Screenshotter")
        }
        image?.isTemplate = true
        return image
    }

    /// A diagonal arrow with fletching, for Quiver.
    private static func fletchedArrow() -> NSImage {
        NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let shaft = NSBezierPath()
            shaft.move(to: NSPoint(x: 3, y: 3)); shaft.line(to: NSPoint(x: 14, y: 14))
            shaft.lineWidth = 1.6
            shaft.lineCapStyle = .round
            shaft.stroke()
            let head = NSBezierPath()
            head.move(to: NSPoint(x: 16, y: 16)); head.line(to: NSPoint(x: 10.5, y: 14.5)); head.line(to: NSPoint(x: 14.5, y: 10.5))
            head.close(); head.fill()
            for offset in [0.0, 2.6] {
                let f = NSBezierPath()
                f.move(to: NSPoint(x: 3 + offset, y: 3 + offset)); f.line(to: NSPoint(x: 1 + offset, y: 6.5 + offset))
                f.move(to: NSPoint(x: 3 + offset, y: 3 + offset)); f.line(to: NSPoint(x: 6.5 + offset, y: 1 + offset))
                f.lineWidth = 1.3
                f.lineCapStyle = .round
                f.stroke()
            }
            return true
        }
    }
}

// MARK: - Send animation

/// Short animation from a preview to the Herdr window when a capture is sent.
@MainActor
enum SendEffect {
    private static var windows: [NSWindow] = []

    /// `from`: the preview's frame in screen coordinates.
    static func play(from: NSRect) {
        let start = NSPoint(x: from.midX, y: from.midY)
        let end = herdrWindowCenter() ?? NSPoint(x: start.x + 320, y: start.y + 260)
        let pad: CGFloat = 120
        let frame = NSRect(x: min(start.x, end.x) - pad, y: min(start.y, end.y) - pad,
                           width: abs(end.x - start.x) + pad * 2, height: abs(end.y - start.y) + pad * 2)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.level = .statusBar
        window.hasShadow = false
        window.collectionBehavior = [.canJoinAllSpaces, .transient]
        window.isReleasedWhenClosed = false
        let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        window.contentView = view
        window.orderFrontRegardless()
        windows.append(window)

        let a = CGPoint(x: start.x - frame.minX, y: start.y - frame.minY)
        let b = CGPoint(x: end.x - frame.minX, y: end.y - frame.minY)
        let duration: CFTimeInterval
        switch Theme.palette.sendEffect {
        case .glide: duration = glide(in: view.layer!, from: a, to: b)
        case .arrow: duration = arrow(in: view.layer!, from: a, to: b)
        case .tracer: duration = tracer(in: view.layer!, from: a, to: b)
        case .laser: duration = laser(in: view.layer!, from: a, to: b)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.2) {
            window.orderOut(nil)
            windows.removeAll { $0 === window }
        }
    }

    /// Center of the frontmost Herdr window, in Cocoa screen coordinates. Window bounds and
    /// owner names are readable without the Screen Recording permission.
    static func herdrWindowCenter() -> NSPoint? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let primary = NSScreen.screens.first else { return nil }
        for info in list {
            guard let owner = info[kCGWindowOwnerName as String] as? String, owner.lowercased().contains("herdr"),
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let b = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let w = b["Width"], let h = b["Height"], w > 100, h > 100 else { continue }
            return NSPoint(x: x + w / 2, y: primary.frame.height - (y + h / 2))
        }
        return nil
    }

    private static func angle(_ a: CGPoint, _ b: CGPoint) -> CGFloat { atan2(b.y - a.y, b.x - a.x) }

    private static func ring(in root: CALayer, at p: CGPoint, color: CGColor, delay: CFTimeInterval, size: CGFloat = 70) {
        let ring = CAShapeLayer()
        ring.path = CGPath(ellipseIn: CGRect(x: -size / 2, y: -size / 2, width: size, height: size), transform: nil)
        ring.position = p
        ring.fillColor = nil
        ring.strokeColor = color
        ring.lineWidth = 3
        ring.opacity = 0
        root.addSublayer(ring)
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 0.3; scale.toValue = 1.4
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 0]; fade.keyTimes = [0, 0.2, 1]
        let group = CAAnimationGroup()
        group.animations = [scale, fade]
        group.duration = 0.45
        group.beginTime = CACurrentMediaTime() + delay
        group.fillMode = .backwards
        ring.add(group, forKey: "ring")
    }

    private static func move(_ layer: CALayer, from a: CGPoint, to b: CGPoint, duration: CFTimeInterval, arc: CGFloat) {
        let path = CGMutablePath()
        path.move(to: a)
        let mid = CGPoint(x: (a.x + b.x) / 2, y: max(a.y, b.y) + arc)
        path.addQuadCurve(to: b, control: mid)
        let anim = CAKeyframeAnimation(keyPath: "position")
        anim.path = path
        anim.rotationMode = .rotateAuto
        anim.duration = duration
        anim.timingFunction = CAMediaTimingFunction(name: .easeIn)
        layer.position = b
        layer.opacity = 0
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [1, 1, 0]; fade.keyTimes = [0, 0.85, 1]; fade.duration = duration
        layer.add(anim, forKey: "move")
        layer.add(fade, forKey: "fade")
    }

    /// System and Nock: a small chevron glides over, then a soft focus ring.
    private static func glide(in root: CALayer, from a: CGPoint, to b: CGPoint) -> CFTimeInterval {
        let chevron = CAShapeLayer()
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -10, y: 7)); p.addLine(to: CGPoint(x: 4, y: 0)); p.addLine(to: CGPoint(x: -10, y: -7))
        chevron.path = p
        chevron.strokeColor = Theme.accent.cgColor
        chevron.fillColor = nil
        chevron.lineWidth = 3
        chevron.lineCap = .round
        chevron.lineJoin = .round
        root.addSublayer(chevron)
        move(chevron, from: a, to: b, duration: 0.4, arc: 40)
        ring(in: root, at: b, color: Theme.accent.cgColor, delay: 0.35)
        return 0.8
    }

    /// Quiver: a fletched arrow flies in an arc and lands with a ring.
    private static func arrow(in root: CALayer, from a: CGPoint, to b: CGPoint) -> CFTimeInterval {
        let shape = CALayer()
        shape.bounds = CGRect(x: 0, y: 0, width: 64, height: 16)
        let shaft = CAShapeLayer()
        let s = CGMutablePath()
        s.move(to: CGPoint(x: 6, y: 8)); s.addLine(to: CGPoint(x: 52, y: 8))
        shaft.path = s
        shaft.strokeColor = NSColor(srgbRed: 0.42, green: 0.25, blue: 0.13, alpha: 1).cgColor
        shaft.lineWidth = 3
        shaft.lineCap = .round
        let head = CAShapeLayer()
        let h = CGMutablePath()
        h.move(to: CGPoint(x: 64, y: 8)); h.addLine(to: CGPoint(x: 50, y: 15)); h.addLine(to: CGPoint(x: 50, y: 1)); h.closeSubpath()
        head.path = h
        head.fillColor = NSColor(srgbRed: 0.54, green: 0.37, blue: 0.08, alpha: 1).cgColor
        let fletch = CAShapeLayer()
        let f = CGMutablePath()
        for x in [CGFloat(2), 9] {
            f.move(to: CGPoint(x: x, y: 8)); f.addLine(to: CGPoint(x: x + 8, y: 15)); f.addLine(to: CGPoint(x: x + 11, y: 8))
            f.addLine(to: CGPoint(x: x + 8, y: 1)); f.closeSubpath()
        }
        fletch.path = f
        fletch.fillColor = NSColor(srgbRed: 0.64, green: 0.23, blue: 0.16, alpha: 1).cgColor
        [shaft, fletch, head].forEach(shape.addSublayer)
        root.addSublayer(shape)
        move(shape, from: a, to: b, duration: 0.45, arc: 90)
        ring(in: root, at: b, color: NSColor(srgbRed: 0.54, green: 0.37, blue: 0.08, alpha: 1).cgColor, delay: 0.42)
        return 0.9
    }

    /// Tracer: a glowing green segment streaks along a faint dashed trail.
    private static func tracer(in root: CALayer, from a: CGPoint, to b: CGPoint) -> CFTimeInterval {
        let green = Theme.accent.cgColor
        let path = CGMutablePath()
        path.move(to: a); path.addLine(to: b)
        let trail = CAShapeLayer()
        trail.path = path
        trail.strokeColor = green.copy(alpha: 0.35)
        trail.lineWidth = 1.5
        trail.lineDashPattern = [6, 6]
        trail.opacity = 0
        let streak = CAShapeLayer()
        streak.path = path
        streak.strokeColor = green
        streak.lineWidth = 4
        streak.lineCap = .round
        streak.shadowColor = green
        streak.shadowRadius = 10
        streak.shadowOpacity = 1
        streak.shadowOffset = .zero
        streak.strokeStart = 1
        root.addSublayer(trail)
        root.addSublayer(streak)
        let end = CABasicAnimation(keyPath: "strokeEnd")
        end.fromValue = 0; end.toValue = 1; end.duration = 0.35
        let start = CABasicAnimation(keyPath: "strokeStart")
        start.fromValue = 0; start.toValue = 1; start.beginTime = 0.12; start.duration = 0.35
        let group = CAAnimationGroup()
        group.animations = [end, start]
        group.duration = 0.47
        group.timingFunction = CAMediaTimingFunction(name: .easeIn)
        streak.add(group, forKey: "streak")
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 0]; fade.keyTimes = [0, 0.3, 1]; fade.duration = 0.8
        trail.add(fade, forKey: "fade")
        ring(in: root, at: b, color: green, delay: 0.4, size: 50)
        return 0.85
    }

    /// PewPew: a pink and yellow laser bolt, then a "PEW!" burst.
    private static func laser(in root: CALayer, from a: CGPoint, to b: CGPoint) -> CFTimeInterval {
        let path = CGMutablePath()
        path.move(to: a); path.addLine(to: b)
        for (color, width) in [(NSColor(srgbRed: 1, green: 0.24, blue: 0.6, alpha: 1), CGFloat(9)), (NSColor(srgbRed: 1, green: 0.9, blue: 0, alpha: 1), 3)] {
            let bolt = CAShapeLayer()
            bolt.path = path
            bolt.strokeColor = color.cgColor
            bolt.lineWidth = width
            bolt.lineCap = .round
            bolt.strokeStart = 1
            root.addSublayer(bolt)
            let end = CABasicAnimation(keyPath: "strokeEnd")
            end.fromValue = 0; end.toValue = 1; end.duration = 0.2
            let start = CABasicAnimation(keyPath: "strokeStart")
            start.fromValue = 0; start.toValue = 1; start.beginTime = 0.08; start.duration = 0.2
            let group = CAAnimationGroup()
            group.animations = [end, start]
            group.duration = 0.28
            bolt.add(group, forKey: "bolt")
        }
        // Starburst and label at the target.
        let burst = CAShapeLayer()
        let star = CGMutablePath()
        let points = 12
        for i in 0..<(points * 2) {
            let r: CGFloat = i % 2 == 0 ? 46 : 24
            let t = CGFloat(i) * .pi / CGFloat(points)
            let p = CGPoint(x: cos(t) * r, y: sin(t) * r)
            if i == 0 { star.move(to: p) } else { star.addLine(to: p) }
        }
        star.closeSubpath()
        burst.path = star
        burst.fillColor = NSColor(srgbRed: 1, green: 0.9, blue: 0, alpha: 1).cgColor
        burst.strokeColor = NSColor(srgbRed: 0.07, green: 0.01, blue: 0.12, alpha: 1).cgColor
        burst.lineWidth = 3
        burst.position = b
        burst.opacity = 0
        let label = CATextLayer()
        label.string = "PEW!"
        label.font = Theme.font(size: 20, weight: .heavy)
        label.fontSize = 20
        label.foregroundColor = NSColor(srgbRed: 1, green: 0.24, blue: 0.6, alpha: 1).cgColor
        label.alignmentMode = .center
        label.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        label.bounds = CGRect(x: 0, y: 0, width: 80, height: 26)
        label.position = b
        label.opacity = 0
        root.addSublayer(burst)
        root.addSublayer(label)
        for layer in [burst, label] as [CALayer] {
            let scale = CAKeyframeAnimation(keyPath: "transform.scale")
            scale.values = [0.2, 1.15, 1]; scale.keyTimes = [0, 0.4, 1]
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = [1, 1, 0]; fade.keyTimes = [0, 0.7, 1]
            let group = CAAnimationGroup()
            group.animations = [scale, fade]
            group.duration = 0.5
            group.beginTime = CACurrentMediaTime() + 0.2
            group.fillMode = .backwards
            layer.add(group, forKey: "burst")
        }
        return 0.8
    }
}

// MARK: - Pin frames

/// The pinned image inside a frame drawn by the theme: a metal board with a pushpin, glass,
/// a CRT bezel with scanlines, or a handheld console.
@MainActor
final class PinFrameView: NSView {
    let style: ThemePalette.PinFrame
    let imageView: NSImageView

    /// Space the frame takes around the image: left, bottom, right, top.
    static func insets(for style: ThemePalette.PinFrame) -> NSEdgeInsets {
        switch style {
        case .plain: return NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        case .metalBoard: return NSEdgeInsets(top: 22, left: 16, bottom: 16, right: 16)
        case .glass: return NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        case .crt: return NSEdgeInsets(top: 20, left: 20, bottom: 34, right: 20)
        case .handheld: return NSEdgeInsets(top: 18, left: 18, bottom: 64, right: 18)
        }
    }

    init(frame: NSRect, style: ThemePalette.PinFrame, imageView: NSImageView) {
        self.style = style
        self.imageView = imageView
        super.init(frame: frame)
        wantsLayer = true
        let i = Self.insets(for: style)
        if style == .glass {
            let glass = NSVisualEffectView(frame: bounds)
            glass.material = .hudWindow
            glass.blendingMode = .behindWindow
            glass.state = .active
            glass.wantsLayer = true
            glass.layer?.cornerRadius = 18
            glass.layer?.cornerCurve = .continuous
            glass.layer?.masksToBounds = true
            glass.autoresizingMask = [.width, .height]
            addSubview(glass)
        }
        imageView.frame = NSRect(x: i.left, y: i.bottom, width: frame.width - i.left - i.right, height: frame.height - i.top - i.bottom)
        imageView.autoresizingMask = [.width, .height]
        addSubview(imageView)
        if style == .crt {
            let scan = ScanlineView(frame: imageView.frame)
            scan.autoresizingMask = [.width, .height]
            addSubview(scan)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var mouseDownCanMoveWindow: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let i = Self.insets(for: style)
        let screen = NSRect(x: i.left, y: i.bottom, width: bounds.width - i.left - i.right, height: bounds.height - i.top - i.bottom)
        switch style {
        case .plain, .glass:
            break
        case .metalBoard:
            let body = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 10, yRadius: 10)
            NSGradient(colors: [NSColor(white: 0.86, alpha: 1), NSColor(white: 0.66, alpha: 1), NSColor(white: 0.8, alpha: 1)])?.draw(in: body, angle: -90)
            NSColor(white: 1, alpha: 0.12).setStroke()
            for y in stride(from: bounds.minY + 3, to: bounds.maxY, by: 3) { // brushed lines
                let line = NSBezierPath(); line.move(to: NSPoint(x: bounds.minX + 4, y: y)); line.line(to: NSPoint(x: bounds.maxX - 4, y: y))
                line.lineWidth = 0.5; line.stroke()
            }
            NSColor(white: 0.4, alpha: 1).setStroke()
            body.lineWidth = 1.5
            body.stroke()
            for p in [NSPoint(x: 8, y: 8), NSPoint(x: bounds.maxX - 8, y: 8), NSPoint(x: 8, y: bounds.maxY - 8), NSPoint(x: bounds.maxX - 8, y: bounds.maxY - 8)] {
                let screw = NSBezierPath(ovalIn: NSRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7))
                NSColor(white: 0.55, alpha: 1).setFill(); screw.fill()
                NSColor(white: 0.3, alpha: 1).setStroke()
                let slot = NSBezierPath(); slot.move(to: NSPoint(x: p.x - 2.5, y: p.y - 1)); slot.line(to: NSPoint(x: p.x + 2.5, y: p.y + 1)); slot.lineWidth = 1; slot.stroke()
            }
            // Red pushpin at the top center, over the image's edge.
            let pin = NSPoint(x: bounds.midX, y: bounds.maxY - 12)
            NSColor(white: 0, alpha: 0.25).setFill()
            NSBezierPath(ovalIn: NSRect(x: pin.x - 6, y: pin.y - 10, width: 14, height: 14)).fill()
            NSColor(srgbRed: 0.64, green: 0.23, blue: 0.16, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: pin.x - 8, y: pin.y - 8, width: 16, height: 16)).fill()
            NSColor(white: 1, alpha: 0.5).setFill()
            NSBezierPath(ovalIn: NSRect(x: pin.x - 4, y: pin.y + 1, width: 5, height: 4)).fill()
        case .crt:
            let body = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 22, yRadius: 22)
            NSGradient(colors: [NSColor(white: 0.16, alpha: 1), NSColor(white: 0.08, alpha: 1)])?.draw(in: body, angle: -90)
            NSColor(srgbRed: 0.12, green: 0.42, blue: 0.29, alpha: 1).setStroke()
            body.lineWidth = 1.5
            body.stroke()
            NSColor.black.setFill()
            NSBezierPath(roundedRect: screen.insetBy(dx: -4, dy: -4), xRadius: 12, yRadius: 12).fill()
            let led = NSBezierPath(ovalIn: NSRect(x: bounds.maxX - 30, y: 12, width: 7, height: 7))
            NSColor(srgbRed: 0.22, green: 1, blue: 0.61, alpha: 1).setFill()
            led.fill()
            let label = NSAttributedString(string: "TRACER", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .bold),
                .foregroundColor: NSColor(srgbRed: 0.5, green: 0.85, blue: 0.68, alpha: 1),
            ])
            label.draw(at: NSPoint(x: 22, y: 10))
        case .handheld:
            let body = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 18, yRadius: 18)
            NSColor(srgbRed: 1, green: 0.9, blue: 0, alpha: 1).setFill()
            body.fill()
            NSColor(srgbRed: 0.07, green: 0.01, blue: 0.12, alpha: 1).setStroke()
            body.lineWidth = 3
            body.stroke()
            NSColor(srgbRed: 0.07, green: 0.01, blue: 0.12, alpha: 1).setFill()
            NSBezierPath(roundedRect: screen.insetBy(dx: -5, dy: -5), xRadius: 8, yRadius: 8).fill()
            // D-pad and two buttons.
            let c = NSPoint(x: 42, y: 30)
            NSBezierPath(roundedRect: NSRect(x: c.x - 15, y: c.y - 5, width: 30, height: 10), xRadius: 2, yRadius: 2).fill()
            NSBezierPath(roundedRect: NSRect(x: c.x - 5, y: c.y - 15, width: 10, height: 30), xRadius: 2, yRadius: 2).fill()
            NSColor(srgbRed: 1, green: 0.24, blue: 0.6, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: bounds.maxX - 46, y: 18, width: 16, height: 16)).fill()
            NSColor(srgbRed: 0.3, green: 0.94, blue: 1, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: bounds.maxX - 28, y: 30, width: 16, height: 16)).fill()
        }
    }
}

/// Horizontal scanlines and a green tint over a CRT pin.
@MainActor
final class ScanlineView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor(srgbRed: 0.22, green: 1, blue: 0.61, alpha: 0.06).setFill()
        bounds.fill()
        NSColor(white: 0, alpha: 0.22).setFill()
        for y in stride(from: bounds.minY, to: bounds.maxY, by: 3) {
            NSRect(x: bounds.minX, y: y, width: bounds.width, height: 1).fill()
        }
        let vignette = NSGradient(colors: [NSColor.clear, NSColor(white: 0, alpha: 0.35)])
        vignette?.draw(in: NSBezierPath(rect: bounds), relativeCenterPosition: .zero)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
