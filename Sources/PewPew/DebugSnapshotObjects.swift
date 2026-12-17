#if DEBUG
import AppKit
import PewPewCore

/// Snapshot outputs for the themed floating objects: pin, preview, toast and key frames of
/// the send animation, per theme, at 2x.
extension DebugSnapshot {
    static func snapshotObjects(dir: URL, sample: URL) {
        guard let image = NSImage(contentsOf: sample), let thumb = PreviewPanel.thumbnail(of: sample) else { return }
        // Snapshots do not depend on what the user has stored.
        PinWindow.settings = { .default }
        PinWindow.storeScreenEffect = { _ in }
        PinWindow.storeSlim = { _ in }
        // Beautify frames, as the editor exports them.
        if let base = ImageComposer.loadImage(sample) {
            let small = ImageComposer.loadImage(sample).flatMap { $0.cropping(to: CGRect(x: 0, y: 0, width: 300, height: 140)) }
            // Glass over a busy background, where the blur shows.
            if let small = base.cropping(to: CGRect(x: 0, y: 0, width: 900, height: 500)),
               let image = ImageComposer.compose(base: small, crop: nil, annotations: [],
                                                 beautify: BeautifyOptions(background: .custom, padding: 0.15, frame: .glass),
                                                 backgroundImage: base)?.image {
                try? ImageComposer.writePNG(image, to: dir.appendingPathComponent("frame-glass-photo.png"))
            }
            for frame in BeautifyFrame.allCases where frame != .none {
                let options = BeautifyOptions(background: .sunset, frame: frame)
                if let image = ImageComposer.compose(base: base, annotations: [], beautify: options) {
                    try? ImageComposer.writePNG(image, to: dir.appendingPathComponent("frame-\(frame.rawValue).png"))
                }
                if let small, let image = ImageComposer.compose(base: small, annotations: [], beautify: BeautifyOptions(frame: frame)) {
                    try? ImageComposer.writePNG(image, to: dir.appendingPathComponent("frame-\(frame.rawValue)-small.png"))
                }
            }
        }
        for theme in AppTheme.allCases {
            Theme.current = theme
            NSApp.appearance = NSAppearance(named: .aqua)
            snapshot(theme, suffix: "", dir: dir, sample: sample, image: image, thumb: thumb)
            // System and Nock follow the system appearance; the other themes have one look.
            if theme == .system || theme == .nock {
                NSApp.appearance = NSAppearance(named: .darkAqua)
                snapshot(theme, suffix: "-dark", dir: dir, sample: sample, image: image, thumb: thumb, sendFrames: false)
            }
        }
        NSApp.appearance = NSAppearance(named: .aqua)

        // Live playback, unseen: the display link must tick and the overlay must go away.
        if CommandLine.arguments.contains("--check-send") {
            for theme in AppTheme.allCases {
                Theme.current = theme
                SendEffect.play(from: NSRect(x: 200, y: 200, width: 200, height: 130)).alphaValue = 0
                RunLoop.main.run(until: Date().addingTimeInterval(1.6))
                let run = SendEffect.lastRun
                print("send-live \(theme.rawValue): frames=\(run?.frames ?? 0) seconds=\(String(format: "%.2f", run?.seconds ?? 0))")
            }
        }
        if CommandLine.arguments.contains("--check-send-screens") {
            // A shot from the leftmost display: one overlay per display it crosses.
            let left = NSScreen.screens.min { $0.frame.minX < $1.frame.minX }!.frame
            let source = NSRect(x: left.midX - 100, y: left.midY - 65, width: 200, height: 130)
            _ = SendEffect.play(from: source)
            let overlays = NSApp.windows.filter { $0.level == .statusBar && $0.isVisible }
            print("send-screens target=\(SendEffect.herdrWindowFrame().map { NSStringFromRect($0) } ?? "none") source=\(NSStringFromRect(source))")
            for w in overlays { print("  overlay \(NSStringFromRect(w.frame)) on \(w.screen?.localizedName ?? "?")") }
            RunLoop.main.run(until: Date().addingTimeInterval(1.6))
        }
        Theme.current = .system
    }

    private static func snapshot(_ theme: AppTheme, suffix: String, dir: URL, sample: URL, image: NSImage, thumb: NSImage, sendFrames: Bool = true) {
        let name = theme.rawValue + suffix

        // Pin: the image area 360 pt wide, as "PIN 03" to show the running number.
        let pin = PinWindow(fileURL: sample, image: image, number: 3)
        let inset = PinFrameView.insets(for: theme.palette.pinFrame)
        let imageHeight = (360 * image.size.height / max(image.size.width, 1)).rounded()
        pin.setContentSize(NSSize(width: 360 + inset.left + inset.right, height: imageHeight + inset.top + inset.bottom))
        write(view: pin.contentView, to: dir.appendingPathComponent("theme-\(name)-pin.png"))

        // Pin states: the hover close badge on a dark and on a light capture, the screen
        // effect switched on, and the smallest pin (all controls must still fit).
        let frame = theme.palette.pinFrame
        for (tone, picture) in [("dark", plainCapture(dark: true)), ("light", plainCapture(dark: false))] {
            let hover = PinWindow(fileURL: sample, image: picture, number: 3)
            hover.showHoverControlsForSnapshot()
            write(view: hover.contentView, to: dir.appendingPathComponent("theme-\(name)-pin-hover-\(tone).png"))
        }
        // One control held down (send), and the smallest pin of the frames that gained controls.
        pin.pressControlForSnapshot(0)
        write(view: pin.contentView, to: dir.appendingPathComponent("theme-\(name)-pin-pressed.png"))
        if frame == .plain || frame == .glass || frame == .metalBoard {
            let small = PinWindow(fileURL: sample, image: smallCapture(of: image), number: 12)
            write(view: small.contentView, to: dir.appendingPathComponent("theme-\(name)-pin-min.png"))
        }
        if frame == .crt || frame == .handheld {
            pin.screenEffect = true
            write(view: pin.contentView, to: dir.appendingPathComponent("theme-\(name)-pin-effect.png"))
            let small = PinWindow(fileURL: sample, image: smallCapture(of: image), number: 12)
            write(view: small.contentView, to: dir.appendingPathComponent("theme-\(name)-pin-min.png"))
        }
        if frame == .handheld {
            // Slim body: the same 360 pt image, a tall capture, the smallest pin, a held
            // button, and a full pin switched to slim (the image keeps its size).
            let slim = PinWindow(fileURL: sample, image: image, number: 3, slim: true)
            let i = PinFrameView.insets(for: .handheld, slim: true)
            slim.setContentSize(NSSize(width: 360 + i.left + i.right, height: imageHeight + i.top + i.bottom))
            write(view: slim.contentView, to: dir.appendingPathComponent("theme-\(name)-pin-slim.png"))
            slim.screenEffect = true
            slim.pressControlForSnapshot(0)
            write(view: slim.contentView, to: dir.appendingPathComponent("theme-\(name)-pin-slim-pressed.png"))
            let tall = PinWindow(fileURL: sample, image: tallCapture(), number: 1, slim: true)
            write(view: tall.contentView, to: dir.appendingPathComponent("theme-\(name)-pin-slim-tall.png"))
            let tallFull = PinWindow(fileURL: sample, image: tallCapture(), number: 1, slim: false)
            write(view: tallFull.contentView, to: dir.appendingPathComponent("theme-\(name)-pin-full-tall.png"))
            let before = tallFull.frame
            tallFull.setSlim(true)
            print("slim-switch full \(NSStringFromRect(before)) -> slim \(NSStringFromRect(tallFull.frame))")
            let small = PinWindow(fileURL: sample, image: smallCapture(of: image), number: 12, slim: true)
            write(view: small.contentView, to: dir.appendingPathComponent("theme-\(name)-pin-slim-min.png"))
        }

        // Preview with its hover controls, with and without room for the big send button.
        PreviewContentView.alwaysShowsSend = true
        let preview = PreviewPanel(fileURL: sample, image: thumb)
        preview.card.showHoverControlsForSnapshot()
        write(view: preview.contentView, to: dir.appendingPathComponent("theme-\(name)-preview.png"))
        let idle = PreviewPanel(fileURL: sample, image: thumb)
        write(view: idle.contentView, to: dir.appendingPathComponent("theme-\(name)-preview-idle.png"))
        let short = PreviewPanel(fileURL: sample, image: NSImage(size: NSSize(width: 700, height: 90)))
        short.card.showHoverControlsForSnapshot()
        write(view: short.contentView, to: dir.appendingPathComponent("theme-\(name)-preview-short.png"))
        PreviewContentView.alwaysShowsSend = false

        write(view: ToastView(message: "Sent to Herdr"), to: dir.appendingPathComponent("theme-\(name)-toast.png"))

        // Send animation: four key frames over a stand-in preview and terminal.
        guard sendFrames else { return }
        let size = CGSize(width: 640, height: 250)
        let source = CGRect(x: 36, y: 70, width: 180, height: 120)
        let target = CGRect(x: 420, y: 40, width: 190, height: 150)
        let scene = SendScene(theme: theme, size: size, source: source, to: CGPoint(x: target.midX, y: target.midY), target: target)
        for (index, time) in SendScene.keyTimes(for: theme.palette.sendEffect).enumerated() {
            scene.apply(time)
            write(scene: scene, size: size, source: source, target: target, theme: theme,
                  to: dir.appendingPathComponent("theme-\(name)-send-\(index + 1).png"))
        }
    }

    /// A stand-in capture of one tone with a few lines of "text", to judge what sits on it.
    private static func plainCapture(dark: Bool) -> NSImage {
        let size = NSSize(width: 360, height: 220)
        return NSImage(size: size, flipped: false) { rect in
            (dark ? NSColor(hex: 0x0b0b10) : NSColor(hex: 0xfbfbfd)).setFill()
            rect.fill()
            (dark ? NSColor(white: 1, alpha: 0.5) : NSColor(white: 0, alpha: 0.5)).setFill()
            for (row, width) in [CGFloat(250), 300, 180, 280, 220, 120].enumerated() {
                NSRect(x: 24, y: size.height - 40 - CGFloat(row) * 26, width: width, height: 8).fill()
            }
            return true
        }
    }

    /// The top left corner of the sample at 60 by 40 pt, for the smallest pin.
    /// A tall page, as a full-page browser capture.
    private static func tallCapture() -> NSImage {
        NSImage(size: NSSize(width: 300, height: 860), flipped: false) { r in
            NSColor(white: 0.96, alpha: 1).setFill(); r.fill()
            NSColor(srgbRed: 0.1, green: 0.3, blue: 0.6, alpha: 1).setFill()
            NSRect(x: 0, y: r.maxY - 70, width: r.width, height: 70).fill()
            NSColor(white: 0.75, alpha: 1).setFill()
            for k in 0..<24 { NSRect(x: 24, y: r.maxY - 110 - CGFloat(k) * 30, width: CGFloat(140 + (k * 37) % 110), height: 8).fill() }
            return true
        }
    }

    private static func smallCapture(of image: NSImage) -> NSImage {
        let size = NSSize(width: 60, height: 40)
        return NSImage(size: size, flipped: false) { rect in
            let side = min(image.size.width, 240)
            let source = NSRect(x: 0, y: image.size.height - side * size.height / size.width, width: side, height: side * size.height / size.width)
            image.draw(in: rect, from: source, operation: .copy, fraction: 1)
            return true
        }
    }

    static func write(view: NSView?, to url: URL, scale: CGFloat = 2) {
        guard let view else { return }
        view.window?.layoutIfNeeded()
        view.layoutSubtreeIfNeeded()
        let size = view.bounds.size
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("\(url.lastPathComponent) \(Int(size.width))x\(Int(size.height)) @\(Int(scale))x")
    }

    /// Renders the scene's layers over a plain backdrop in the theme's mood.
    private static func write(scene: SendScene, size: CGSize, source: CGRect, target: CGRect, theme: AppTheme, to url: URL) {
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return }
        rep.size = size
        let ctx = context.cgContext
        ctx.scaleBy(x: scale, y: scale)
        let backdrop: NSColor, card: NSColor, terminal: NSColor
        switch theme {
        case .system: (backdrop, card, terminal) = (NSColor(hex: 0xe6e6eb), .white, NSColor(hex: 0x1c1c1e))
        case .quiver: (backdrop, card, terminal) = (NSColor(hex: 0xd9bd97), Ink.cream, Ink.quiverText)
        case .nock: (backdrop, card, terminal) = (NSColor(hex: 0xa9a2f2), .white, NSColor(hex: 0x1c1c1e))
        case .tracer: (backdrop, card, terminal) = (NSColor(hex: 0x07110e), NSColor(hex: 0x0d1f19), Ink.tracerKey)
        case .pewpew: (backdrop, card, terminal) = (Ink.pewPanel, .white, Ink.pewInk)
        }
        ctx.setFillColor(backdrop.cgColor)
        ctx.fill(CGRect(origin: .zero, size: size))
        ctx.addPath(ThemeArt.roundedPath(source, radius: 10))
        ctx.setFillColor(card.cgColor)
        ctx.fillPath()
        ctx.addPath(ThemeArt.roundedPath(target, radius: 10))
        ctx.setFillColor(terminal.cgColor)
        ctx.fillPath()
        scene.root.render(in: ctx)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print(url.lastPathComponent)
    }
}
#endif
