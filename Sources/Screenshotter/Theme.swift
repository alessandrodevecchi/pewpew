import AppKit
import QuartzCore
import ScreenshotterCore

extension Notification.Name {
    static let themeChanged = Notification.Name("ScreenshotterThemeChanged")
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
