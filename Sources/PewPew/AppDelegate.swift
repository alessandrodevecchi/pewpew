import AppKit
import PewPewCore
import os

/// Capture timings, read with `log stream --predicate 'subsystem == "dev.pewpew.app"'`.
private let perfLog = Logger(subsystem: "dev.pewpew.app", category: "perf")

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settingsStore = SettingsStore()
    private var settings = Settings.default
    private lazy var store = CaptureStore.standard(
        bundleIdentifier: Bundle.main.bundleIdentifier ?? "dev.pewpew.app")
    private lazy var previews = PreviewManager(store: store, settings: { [unowned self] in self.settings })
    private var statusItem: NSStatusItem!
    private let statusMenu = NSMenu()
    private var areaHotkey: GlobalHotkey!
    private var windowHotkey: GlobalHotkey!
    private var textHotkey: GlobalHotkey!
    private var sendHotkey: GlobalHotkey!
    private var scrollHotkey: GlobalHotkey!
    private var scrollCapture: ScrollCapture?
    private var settingsWindow: SettingsWindowController?
    private var settingsCloseObserver: NSObjectProtocol?
    private var hotkeyProblems: [String] = []
    private var cleanupTimer: Timer?
    private var capturing = false

    /// The app was called Screenshotter (`dev.screenshotter.app`): keep its settings and
    /// its unsaved captures, once.
    private func migrateFromScreenshotter() {
        settingsStore.migrate(from: UserDefaults(suiteName: "dev.screenshotter.app"))
        let fm = FileManager.default
        let old = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Caches/dev.screenshotter.app/captures", isDirectory: true)
        guard fm.fileExists(atPath: old.path), !fm.fileExists(atPath: store.directory.path) else { return }
        try? fm.createDirectory(at: store.directory.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.moveItem(at: old, to: store.directory)
    }

    /// "Open With › PewPew" in the Finder: each image opens in the editor. Exports go to
    /// the captures folder, so the original file is never changed.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { previews.edit(url) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        migrateFromScreenshotter()
        settings = settingsStore.load()
        Theme.current = settings.theme
        // Pins read and store the screen effect through the app's settings, so the
        // Settings window cannot write back a stale value.
        PinWindow.settings = { [unowned self] in self.settings }
        PinWindow.storeScreenEffect = { [unowned self] on in
            var new = self.settings
            new.pinScreenEffect = on
            self.apply(new)
        }
        PinWindow.storeSlim = { [unowned self] on in
            var new = self.settings
            new.pinSlim = on
            self.apply(new)
        }
        try? FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Theme.menuBarImage()
        statusMenu.delegate = self
        configureStatusItem()

        areaHotkey = GlobalHotkey(id: 1) { [weak self] in self?.capture(.area) }
        windowHotkey = GlobalHotkey(id: 2) { [weak self] in self?.capture(.window) }
        textHotkey = GlobalHotkey(id: 3) { [weak self] in self?.capture(.area, thenCopyText: true) }
        sendHotkey = GlobalHotkey(id: 4) { [weak self] in self?.sendLatest() }
        scrollHotkey = GlobalHotkey(id: 5) { [weak self] in self?.captureScrolling() }
        registerHotkeys()

        // Element captures from the Chrome extension, saved by `ChromeHost`. Only files in
        // the captures folder are shown, whoever posts the notification.
        DistributedNotificationCenter.default().addObserver(
            forName: ChromeHost.captureNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let path = note.object as? String else { return }
            let edit = note.userInfo?["action"] as? String == "edit"
            MainActor.assumeIsolated { self?.showChromeCapture(URL(fileURLWithPath: path), edit: edit) }
        }

        DistributedNotificationCenter.default().addObserver(
            forName: ChromeHost.closeNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let path = note.object as? String else { return }
            MainActor.assumeIsolated { self?.previews.closePreviews(of: URL(fileURLWithPath: path)) }
        }

        cleanUp()
        cleanupTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.cleanUp() }
        }
    }

    // MARK: Menu

    /// System shows the native menu. The themes replace it with a panel in their own style,
    /// built from the same menu items.
    private func configureStatusItem() {
        ChromeMenuPanel.closeCurrent()
        guard let button = statusItem.button else { return }
        if ChromeStyle.current == nil {
            statusItem.menu = statusMenu
            button.action = nil
        } else {
            statusItem.menu = nil
            button.target = self
            button.action = #selector(toggleThemedMenu)
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }
    }

    @objc private func toggleThemedMenu() {
        guard let style = ChromeStyle.current, let button = statusItem.button else { return }
        if !ChromeMenuPanel.isOpen { menuNeedsUpdate(statusMenu) }
        ChromeMenuPanel.toggle(menu: statusMenu, style: style, button: button)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ key: Hotkey?, _ action: Selector) {
            menu.addItem(ChromeMenuItem(title, shortcut: key?.displayString, action: action, target: self))
        }
        add("Capture Area", settings.areaHotkey, #selector(captureArea))
        add("Capture Window", settings.windowHotkey, #selector(captureWindow))
        add("Capture Text", settings.textHotkey, #selector(captureText))
        add("Capture Scrolling", settings.scrollHotkey, #selector(captureScrolling))
        if HerdrSender.isAvailable {
            add("Send Latest to Herdr", settings.sendLatestHotkey, #selector(sendLatestTapped))
        }

        if !hotkeyProblems.isEmpty {
            let warning = menu.addItem(withTitle: "Shortcut unavailable: \(hotkeyProblems.joined(separator: ", "))", action: #selector(openSettings), keyEquivalent: "")
            warning.target = self
        }

        menu.addItem(.separator())
        let recent = recentCaptures(limit: 5)
        if !recent.isEmpty {
            menu.addItem(withTitle: "Recent", action: nil, keyEquivalent: "").isEnabled = false
            for url in recent {
                let item = menu.addItem(withTitle: url.deletingPathExtension().lastPathComponent, action: #selector(reopenCapture(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = url
                item.indentationLevel = 1
            }
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: "Open Captures Folder", action: #selector(openCapturesFolder), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Open Save Folder", action: #selector(openSaveFolder), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Quit PewPew", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    // MARK: Capture

    @objc private func captureArea() { capture(.area) }
    @objc private func captureWindow() { capture(.window) }
    @objc private func captureText() { capture(.area, thenCopyText: true) }

    /// Select an area, then scroll it: the frames are joined into one tall capture.
    @objc private func captureScrolling() {
        // The shortcut again ends a scrolling capture in progress.
        if let scrollCapture { return scrollCapture.finish() }
        guard !capturing else { return }
        capturing = true
        try? FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        let url = store.newCaptureURL()
        let session = ScrollCapture(url: url)
        scrollCapture = session
        session.start { [weak self] result in
            guard let self else { return }
            self.capturing = false
            self.scrollCapture = nil
            if let result { self.afterCapture(result, endedAt: NSEvent.mouseLocation) }
        }
    }

    /// `thenCopyText`: recognize the text and copy it instead of showing a preview.
    private func capture(_ mode: CaptureMode, thenCopyText: Bool = false) {
        guard !capturing else { return }
        capturing = true
        try? FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        let url = store.newCaptureURL()
        let start = ProcessInfo.processInfo.systemUptime
        // The selection ends on mouse up inside screencapture, which keeps the events to
        // itself: poll the global button state, only while capturing.
        var selectionEnd: TimeInterval?
        var wasDown = false
        let poll = Timer(timeInterval: 0.004, repeats: true) { _ in
            let down = NSEvent.pressedMouseButtons & 1 != 0
            if wasDown && !down { selectionEnd = ProcessInfo.processInfo.systemUptime }
            wasDown = down
        }
        RunLoop.main.add(poll, forMode: .common)
        Capturer.capture(mode, to: url, playSound: settings.playSound, windowShadow: settings.windowShadow) { [weak self] result in
            poll.invalidate()
            guard let self else { return }
            self.capturing = false
            guard let result else { return }
            let exited = ProcessInfo.processInfo.systemUptime
            if thenCopyText {
                TextRecognizer.copyText(from: result, joinLines: self.settings.ocrJoinLines)
            } else {
                self.afterCapture(result, endedAt: NSEvent.mouseLocation)
                DispatchQueue.main.async {
                    let shown = ProcessInfo.processInfo.systemUptime
                    let ms = { (a: TimeInterval, b: TimeInterval) in Int(((b - a) * 1000).rounded()) }
                    let fromEnd = selectionEnd.map { "\(ms($0, shown)) ms" } ?? "n/a"
                    let fromEndToExit = selectionEnd.map { "\(ms($0, exited)) ms" } ?? "n/a"
                    perfLog.notice("capture: selection end to preview \(fromEnd, privacy: .public) (screencapture writing \(fromEndToExit, privacy: .public)), screencapture exit to preview \(ms(exited, shown)) ms, total \(ms(start, shown)) ms")
                }
            }
        }
        perfLog.notice("capture: hotkey to screencapture launched \(Int(((ProcessInfo.processInfo.systemUptime - start) * 1000).rounded())) ms")
    }

    /// Runs the "after capture" actions from the settings. `point` is where the selection
    /// ended, so a free preview can open next to it.
    private func afterCapture(_ url: URL, endedAt point: NSPoint) {
        if settings.copyAfterCapture { previews.copyToPasteboard(url) }
        if settings.saveAfterCapture {
            do {
                try previews.saveCopy(url)
            } catch {
                Toast.show("Could not save: \(error.localizedDescription)")
            }
        }
        if settings.openEditorAfterCapture {
            previews.edit(url)
        } else if settings.showPreview {
            previews.show(url, near: point)
        } else if settings.copyAfterCapture {
            Toast.show("Copied")
        }
    }

    private func showChromeCapture(_ url: URL, edit: Bool) {
        let file = url.standardizedFileURL.resolvingSymlinksInPath()
        let folder = store.directory.standardizedFileURL.resolvingSymlinksInPath()
        guard file.deletingLastPathComponent() == folder,
              FileManager.default.fileExists(atPath: file.path) else { return }
        if edit {
            previews.edit(file)
        } else {
            afterCapture(file, endedAt: NSEvent.mouseLocation)
        }
    }

    @objc private func sendLatestTapped() { sendLatest() }

    /// Sends the newest preview, or the newest capture when no preview is open, to the
    /// focused Herdr agent, wherever the keyboard focus is.
    private func sendLatest() {
        guard HerdrSender.isAvailable else {
            Toast.show("Herdr not found")
            return
        }
        previews.sendLatest(fallback: recentCaptures(limit: 1).first)
    }

    @objc private func reopenCapture(_ sender: NSMenuItem) {
        if let url = sender.representedObject as? URL { previews.show(url) }
    }

    private func recentCaptures(limit: Int) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: store.directory, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles])) ?? []
        return items
            .filter { $0.pathExtension.lowercased() == "png" }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
            .prefix(limit)
            .map { $0 }
    }

    // MARK: Folders and settings

    @objc private func openCapturesFolder() { NSWorkspace.shared.open(store.directory) }

    @objc private func openSaveFolder() {
        let folder = settings.saveFolderURL()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            let controller = SettingsWindowController(settings: settings) { [weak self] new in
                guard let self else { return }
                // The Settings window does not edit the pin screen effect and body: keep the
                // live values.
                var new = new
                new.pinScreenEffect = self.settings.pinScreenEffect
                new.pinSlim = self.settings.pinSlim
                self.apply(new)
            }
            settingsWindow = controller
            // Built again on the next open: a closed window should not keep its views around.
            settingsCloseObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: controller.window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.settingsWindowWillClose() }
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.showWindow(nil)
        settingsWindow?.window?.makeKeyAndOrderFront(nil)
        updateSettingsStatus()
    }

    private func settingsWindowWillClose() {
        if let settingsCloseObserver { NotificationCenter.default.removeObserver(settingsCloseObserver) }
        settingsCloseObserver = nil
        // Released after the close finishes, not while the window is still closing.
        let closing = settingsWindow
        DispatchQueue.main.async { [weak self] in
            guard let self, self.settingsWindow === closing, closing?.window?.isVisible != true else { return }
            self.settingsWindow = nil
        }
    }

    private func apply(_ new: Settings) {
        let hotkeysChanged = new.areaHotkey != settings.areaHotkey || new.windowHotkey != settings.windowHotkey
            || new.textHotkey != settings.textHotkey || new.sendLatestHotkey != settings.sendLatestHotkey
            || new.scrollHotkey != settings.scrollHotkey
        let cornerChanged = new.previewCorner != settings.previewCorner || new.previewPlacement != settings.previewPlacement
        settings = new
        settingsStore.save(new)
        if Theme.current != new.theme {
            Theme.current = new.theme
            statusItem.button?.image = Theme.menuBarImage()
            configureStatusItem()
        }
        if hotkeysChanged { registerHotkeys() }
        if cornerChanged { previews.relayout() }
        updateSettingsStatus()
    }

    private func registerHotkeys() {
        hotkeyProblems = []
        var used: [Hotkey] = []
        let pairs: [(GlobalHotkey, Hotkey?)] = [
            (areaHotkey, settings.areaHotkey), (windowHotkey, settings.windowHotkey),
            (textHotkey, settings.textHotkey), (sendHotkey, settings.sendLatestHotkey),
            (scrollHotkey, settings.scrollHotkey),
        ]
        for (hotkey, key) in pairs {
            guard let key else {
                hotkey.unregister()
                continue
            }
            if used.contains(key) {
                hotkey.unregister()
                hotkeyProblems.append("\(key.displayString) used twice")
                continue
            }
            used.append(key)
            if !hotkey.register(key) { hotkeyProblems.append(key.displayString) }
        }
    }

    private func updateSettingsStatus() {
        let text = hotkeyProblems.isEmpty
            ? "Unsaved captures are kept in \(store.directory.path)."
            : "Shortcut unavailable, another app may use it: \(hotkeyProblems.joined(separator: ", "))."
        settingsWindow?.showStatus(text)
    }

    private func cleanUp() {
        guard let maxAge = settings.retentionInterval else { return }
        for url in store.expiredCaptures(olderThan: maxAge) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
