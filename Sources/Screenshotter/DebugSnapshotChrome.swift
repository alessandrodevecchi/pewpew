#if DEBUG
import AppKit
import ScreenshotterCore

/// Chrome part of `--snapshot`: the settings window, the editor and the themed menu panel
/// for every theme, as `chrome-<theme>-<surface>.png`. Nock also renders in dark mode.
@MainActor
enum DebugSnapshotChrome {
    static func run(dir: URL, sample: URL, scratch: CaptureStore) {
        if CommandLine.arguments.contains("--chrome-live") {
            runLive(dir: dir, sample: sample, scratch: scratch)
            return
        }
        let delegate = AppDelegate()
        var variants: [(name: String, theme: AppTheme, dark: Bool)] = AppTheme.allCases.map { ($0.rawValue, $0, false) }
        variants.append(("nock-dark", .nock, true))
        for variant in variants {
            NSApp.appearance = NSAppearance(named: variant.dark ? .darkAqua : .aqua)
            Theme.current = variant.theme

            var values = Settings.default
            values.theme = variant.theme
            let settings = SettingsWindowController(settings: values) { _ in }
            settings.showStatus("Unsaved captures are kept in ~/Library/Caches/dev.screenshotter.app/captures.")
            write(settings.window, to: dir.appendingPathComponent("chrome-\(variant.name)-settings.png"))

            if let editor = EditorWindowController(fileURL: sample, store: scratch, onFinish: { _, _ in }, onClose: {}),
               let window = editor.window {
                window.setContentSize(NSSize(width: window.minSize.width, height: 560))
                write(window, to: dir.appendingPathComponent("chrome-\(variant.name)-editor.png"))
            }

            guard let style = ChromeStyle.current else { continue }
            write(controlStates(), to: dir.appendingPathComponent("chrome-\(variant.name)-controls.png"), frame: false)
            let menu = NSMenu()
            delegate.menuNeedsUpdate(menu)
            let menuView = ChromeMenuView(menu: menu, style: style)
            menuView.highlightedIndex = menuView.rows.firstIndex { $0.item.chromeTitle.hasPrefix("Send Latest") } ?? 0
            let backdrop = ChromeBackgroundView(frame: NSRect(origin: .zero, size: menuView.frame.size))
            backdrop.addSubview(menuView)
            let window = NSWindow(contentRect: backdrop.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: style.isDark ? .darkAqua : .aqua)
            window.contentView = backdrop
            write(window, to: dir.appendingPathComponent("chrome-\(variant.name)-menu.png"), frame: false)
        }
        NSApp.appearance = NSAppearance(named: .aqua)
        Theme.current = .system
    }

    /// Control states the windows do not show at rest: a shortcut being recorded, no
    /// shortcut, a long key name, pressed and disabled buttons.
    private static func controlStates() -> NSWindow {
        let recording = HotkeyRecorderButton(hotkey: .defaultAreaCapture)
        recording.isRecording = true
        let long = HotkeyRecorderButton(hotkey: Hotkey(keyCode: 49, modifiers: Hotkey.control | Hotkey.command))
        let pressed = ChromeButton(title: "Pressed", target: nil, action: nil)
        pressed.kind = .push
        pressed.isHighlighted = true
        let disabled = ChromeButton(title: "Disabled", target: nil, action: nil)
        disabled.kind = .push
        disabled.isEnabled = false
        let primary = ChromeButton(title: "Primary", target: nil, action: nil)
        primary.kind = .primary
        let row = NSStackView(views: [recording, HotkeyRecorderButton(hotkey: nil), long, pressed, disabled, primary])
        row.spacing = 12
        row.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        row.translatesAutoresizingMaskIntoConstraints = false
        let content = ChromeBackgroundView()
        content.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: content.leadingAnchor), row.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            row.topAnchor.constraint(equalTo: content.topAnchor), row.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: row.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        ChromeStyle.applyWindowChrome(window)
        window.contentView = content
        window.setContentSize(row.fittingSize)
        return window
    }

    /// `--snapshot <dir> <sample> --chrome-live`: puts the real windows and the menu panel on
    /// screen for a moment and captures them with `screencapture`, to check what AppKit
    /// really composites (glass, bezels, shadows) and the live re-style of the settings.
    /// The calling terminal needs the Screen Recording permission.
    private static func runLive(dir: URL, sample: URL, scratch: CaptureStore) {
        NSApp.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        func pump(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
        func capture(_ window: NSWindow?, _ name: String) {
            guard let window else { return }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = ["-x", "-o", "-l\(window.windowNumber)", dir.appendingPathComponent(name).path]
            try? process.run()
            process.waitUntilExit()
            print("\(name) status \(process.terminationStatus)")
        }
        // One settings window that changes theme while open: the live re-style path.
        Theme.current = .system
        let settings = SettingsWindowController(settings: .default) { _ in }
        settings.window?.orderFrontRegardless()
        pump(0.4)
        capture(settings.window, "live-system-settings.png")
        for theme in AppTheme.allCases where theme != .system {
            Theme.current = theme
            item.button?.image = Theme.menuBarImage()
            pump(0.5)
            capture(settings.window, "live-\(theme.rawValue)-settings.png")

            if let editor = EditorWindowController(fileURL: sample, store: scratch, onFinish: { _, _ in }, onClose: {}) {
                editor.window?.orderFrontRegardless()
                pump(0.5)
                capture(editor.window, "live-\(theme.rawValue)-editor.png")
                editor.window?.orderOut(nil)
            }

            if let style = ChromeStyle.current, let button = item.button {
                let menu = NSMenu()
                delegate.menuNeedsUpdate(menu)
                ChromeMenuPanel.toggle(menu: menu, style: style, button: button)
                ChromeMenuPanel.current?.menuView.moveHighlight(1)
                ChromeMenuPanel.current?.menuView.moveHighlight(1)
                pump(0.6)
                capture(ChromeMenuPanel.current, "live-\(theme.rawValue)-menu.png")
                if let frame = ChromeMenuPanel.current?.frame, let anchor = button.window?.frame {
                    print("menu frame \(frame) under status item \(anchor), key: \(ChromeMenuPanel.current?.isKeyWindow ?? false)")
                }
                ChromeMenuPanel.closeCurrent()
                pump(0.3)
            }
        }
        Theme.current = .system
        pump(0.5)
        capture(settings.window, "live-system-again-settings.png")
        settings.window?.orderOut(nil)
        NSStatusBar.system.removeStatusItem(item)
    }

    /// `frame`: include the title bar by rendering the window's frame view.
    private static func write(_ window: NSWindow?, to url: URL, frame: Bool = true) {
        guard let window, let content = window.contentView else { return }
        window.layoutIfNeeded()
        content.layoutSubtreeIfNeeded()
        let view = frame ? (content.superview ?? content) : content
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("\(url.lastPathComponent) \(Int(view.bounds.width))x\(Int(view.bounds.height))")
    }
}
#endif
