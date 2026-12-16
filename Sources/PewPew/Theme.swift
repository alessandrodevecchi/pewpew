import AppKit
import QuartzCore
import PewPewCore

extension Notification.Name {
    static let themeChanged = Notification.Name("PewPewThemeChanged")
}

extension RGBA {
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: a) }
}

extension NSAppearance {
    /// Dark Mode, including its vibrant and high-contrast variants.
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

extension NSFont {
    /// The system font in its SF Rounded design.
    static func rounded(ofSize size: CGFloat, weight: NSFont.Weight) -> NSFont {
        let font = systemFont(ofSize: size, weight: weight)
        return font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? font
    }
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
    /// The accent for a surface in the given appearance: Nock's blue is brighter on dark glass.
    static func accent(dark: Bool) -> NSColor { current == .nock && dark ? NSColor(hex: 0x0a84ff) : accent }
    static var surface: NSColor { palette.surface?.nsColor ?? .windowBackgroundColor }
    static var border: NSColor { palette.border?.nsColor ?? .separatorColor }

    static func font(size: CGFloat, weight: NSFont.Weight = .medium) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        let design: NSFontDescriptor.SystemDesign
        switch palette.font {
        case .system: return base
        case .serif: design = .serif
        case .mono: design = .monospaced
        case .rounded: return .rounded(ofSize: size, weight: .heavy)
        }
        return NSFont(descriptor: base.fontDescriptor.withDesign(design) ?? base.fontDescriptor, size: size) ?? base
    }

    /// Menu bar icon. Template images, so macOS tints them for light and dark menu bars.
    static func menuBarImage() -> NSImage? {
        let image: NSImage?
        switch current {
        case .system: image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "PewPew")
        case .quiver: image = fletchedArrow()
        case .nock: image = NSImage(systemSymbolName: "arrow.up.right", accessibilityDescription: "PewPew")
        case .tracer: image = NSImage(systemSymbolName: "scope", accessibilityDescription: "PewPew")
        case .pewpew: image = blaster()
        }
        image?.isTemplate = true
        return image
    }

    /// The PewPew blaster, firing up and to the right (`Assets` tray icon, 18 pt).
    private static func blaster() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.translateBy(x: 6.9, y: 9.5)
            ctx.rotate(by: -.pi / 4)
            ctx.scaleBy(x: 1.02, y: 1.02)
            ctx.setFillColor(NSColor.black.cgColor)
            for (x, y, w, h, r) in [(-4.9, -2.1, 7.4, 4.2, 1.3), (1, -1.1, 4.6, 2.2, 0.3),
                                    (4.6, -2.6, 1.8, 5.2, 0.8), (7.6, -1.2, 3.2, 2.4, 0.9)] as [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] {
                ctx.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil))
            }
            let grip = CGMutablePath()
            grip.move(to: CGPoint(x: -4.5, y: 0))
            grip.addLine(to: CGPoint(x: -0.9, y: 0))
            grip.addLine(to: CGPoint(x: -1.7, y: 4.9))
            grip.addQuadCurve(to: CGPoint(x: -2.6, y: 5.6), control: CGPoint(x: -1.8, y: 5.6))
            grip.addLine(to: CGPoint(x: -5, y: 5.6))
            grip.addQuadCurve(to: CGPoint(x: -5.7, y: 4.9), control: CGPoint(x: -5.8, y: 5.6))
            grip.closeSubpath()
            ctx.addPath(grip)
            ctx.fillPath()
            return true
        }
        image.accessibilityDescription = "PewPew"
        return image
    }

    /// The app icon, for the PewPew mark in Settings and the menu. Debug runs, which have
    /// no app bundle, read it from `Assets`.
    static let appIcon: NSImage? = {
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns") { return NSImage(contentsOf: url) }
        #if DEBUG
        let assets = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Assets/AppIcon.iconset/icon_512x512@2x.png").standardized
        return NSImage(contentsOf: assets)
        #else
        return nil
        #endif
    }()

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
