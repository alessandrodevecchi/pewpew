#if DEBUG
import AppKit
import PewPewCore

/// `PewPew --snapshot <folder> <sample.png>` renders the settings window, the editor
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

            if let image = PreviewPanel.thumbnail(of: sample) {
                let panel = PreviewPanel(fileURL: sample, image: image)
                panel.card.showHoverControlsForSnapshot()
                write(panel, to: dir.appendingPathComponent("preview-\(name).png"))
                let small = PreviewPanel(fileURL: sample, image: NSImage(size: NSSize(width: 300, height: 900)))
                small.card.showHoverControlsForSnapshot()
                write(small, to: dir.appendingPathComponent("preview-narrow-\(name).png"))
            }
        }
        snapshotObjects(dir: dir, sample: sample)
        DebugSnapshotChrome.run(dir: dir, sample: sample, scratch: scratch)
        return true
    }

    private static func write(_ window: NSWindow?, to url: URL) {
        guard let window, let content = window.contentView else { return }
        window.layoutIfNeeded()
        content.layoutSubtreeIfNeeded()
        // The frame view, where there is one, brings the window background: the content alone
        // is transparent, and a dark window came out white on white.
        let view = window.styleMask.contains(.titled) ? (content.superview ?? content) : content
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("\(url.lastPathComponent) \(Int(view.bounds.width))x\(Int(view.bounds.height))")
    }
}
#endif
