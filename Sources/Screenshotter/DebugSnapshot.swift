import AppKit
import ScreenshotterCore

/// `Screenshotter --snapshot <folder> <sample.png>` renders the settings window, the editor
/// at its minimum size, a preview with its hover controls and a pin to PNG files, then
/// exits. Used to check layout without clicking through the app.
@MainActor
enum DebugSnapshot {
    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), args.count > i + 2 else { return false }
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        let sample = URL(fileURLWithPath: args[i + 2])
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let scratch = CaptureStore(directory: dir.appendingPathComponent("scratch", isDirectory: true))

        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            let settings = SettingsWindowController(settings: .default) { _ in }
            write(settings.window, to: dir.appendingPathComponent("settings-\(name).png"))

            if let editor = EditorWindowController(fileURL: sample, store: scratch, onFinish: { _, _ in }, onClose: {}),
               let window = editor.window {
                window.setContentSize(NSSize(width: window.minSize.width, height: 560))
                write(window, to: dir.appendingPathComponent("editor-min-\(name).png"))
            }

            if let image = NSImage(contentsOf: sample) {
                let panel = PreviewPanel(fileURL: sample, image: image)
                (panel.contentView as? PreviewContentView)?.showHoverControlsForSnapshot()
                write(panel, to: dir.appendingPathComponent("preview-\(name).png"))
                let small = PreviewPanel(fileURL: sample, image: NSImage(size: NSSize(width: 300, height: 900)))
                (small.contentView as? PreviewContentView)?.showHoverControlsForSnapshot()
                write(small, to: dir.appendingPathComponent("preview-narrow-\(name).png"))
            }
        }
        NSApp.appearance = NSAppearance(named: .aqua)
        if let image = NSImage(contentsOf: sample) {
            for theme in AppTheme.allCases {
                Theme.current = theme
                let panel = PreviewPanel(fileURL: sample, image: image)
                (panel.contentView as? PreviewContentView)?.showHoverControlsForSnapshot()
                write(panel, to: dir.appendingPathComponent("theme-\(theme.rawValue)-preview.png"))
                let pin = PinWindow(fileURL: sample, image: image)
                pin.setContentSize(NSSize(width: 420, height: pin.frame.height * 420 / pin.frame.width))
                write(pin, to: dir.appendingPathComponent("theme-\(theme.rawValue)-pin.png"))
            }
        }
        DebugSnapshotChrome.run(dir: dir, sample: sample, scratch: scratch)
        return true
    }

    private static func write(_ window: NSWindow?, to url: URL) {
        guard let window, let view = window.contentView else { return }
        window.layoutIfNeeded()
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("\(url.lastPathComponent) \(Int(view.bounds.width))x\(Int(view.bounds.height))")
    }
}
