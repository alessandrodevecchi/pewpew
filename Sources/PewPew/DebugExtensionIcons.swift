#if DEBUG
import AppKit
import PewPewCore

/// Writes the Chrome extension's toolbar icons: each theme's menu bar glyph on a rounded
/// tile in the theme's colors, so it reads on light and dark toolbars.
/// `PewPew --extension-icons <dir>` writes `<theme>-16.png` and `<theme>-32.png`.
@MainActor
enum DebugExtensionIcons {
    /// Tile and glyph colors, as the extension's themes.js `ink` and `onInk`.
    private static let colors: [AppTheme: (tile: NSColor, glyph: NSColor)] = [
        .system: (hex(0x007AFF), .white),
        .nock: (hex(0x0063D1), .white),
        .quiver: (hex(0xA33B29), hex(0xFFF6E6)),
        .tracer: (hex(0x05120D), hex(0x38FF9C)),
        .pewpew: (hex(0x6A12B8), hex(0xFFE600)),
    ]

    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--extension-icons"), args.count > i + 1 else { return false }
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let saved = Theme.current
        for theme in AppTheme.allCases {
            Theme.current = theme
            guard let glyph = Theme.menuBarImage(), let (tile, ink) = colors[theme] else { continue }
            for px in [16, 32] {
                let url = dir.appendingPathComponent("\(theme.rawValue)-\(px).png")
                try? png(glyph: glyph, tile: tile, ink: ink, px: px)?.write(to: url)
            }
        }
        Theme.current = saved
        return true
    }

    private static func png(glyph: NSImage, tile: NSColor, ink: NSColor, px: Int) -> Data? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        let s = CGFloat(px)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        tile.setFill()
        NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: s, height: s), xRadius: s * 0.22, yRadius: s * 0.22).fill()
        // The template glyph, tinted: drawn into its own image, then filled with the ink over its alpha.
        let side = s * 0.78
        let tinted = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            glyph.draw(in: rect)
            ink.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(in: NSRect(x: (s - side) / 2, y: (s - side) / 2, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    private static func hex(_ v: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}
#endif
