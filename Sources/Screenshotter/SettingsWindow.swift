import AppKit
import ServiceManagement
import ScreenshotterCore

/// Button that records a shortcut: click it, then press the new combination.
/// Delete while recording removes the shortcut.
@MainActor
final class HotkeyRecorderButton: NSButton {
    var hotkey: Hotkey? { didSet { refreshTitle() } }
    var onChange: ((Hotkey?) -> Void)?
    private var monitor: Any?

    init(hotkey: Hotkey?) {
        self.hotkey = hotkey
        super.init(frame: .zero)
        bezelStyle = .rounded
        target = self
        action = #selector(startRecording)
        refreshTitle()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func refreshTitle() {
        title = hotkey?.displayString ?? "None"
        contentTintColor = nil
    }

    @objc func clearTapped() { clear() }

    func clear() {
        stopRecording()
        hotkey = nil
        onChange?(nil)
    }

    @objc private func startRecording() {
        guard monitor == nil else { return }
        title = "Press keys… (Esc cancels, ⌫ removes)"
        contentTintColor = .controlAccentColor
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Copy the plain values out: NSEvent is not Sendable.
            let keyCode = event.keyCode
            let mods = UInt(event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue)
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self else { return false }
                self.handleRecorded(keyCode: keyCode, modifiers: mods)
                return true
            }
            return consumed ? nil : event
        }
    }

    private func handleRecorded(keyCode: UInt16, modifiers: UInt) {
        if keyCode == 53 { // Esc
            stopRecording()
            return
        }
        if keyCode == 51, modifiers == 0 { // Delete: no shortcut
            clear()
            return
        }
        let candidate = Hotkey(keyCode: UInt32(keyCode), modifiers: modifiers)
        if candidate.isValid {
            hotkey = candidate
            stopRecording()
            onChange?(candidate)
        } else {
            NSSound.beep()
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        refreshTitle()
    }
}

/// Settings window built with AppKit only (SwiftUI macros are missing from the
/// Command Line Tools toolchain).
@MainActor
final class SettingsWindowController: NSWindowController {
    private var settings: Settings
    private let onChange: (Settings) -> Void
    private let folderLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")

    init(settings: Settings, onChange: @escaping (Settings) -> Void) {
        self.settings = settings
        self.onChange = onChange
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 560),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Screenshotter Settings"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        buildUI()
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func showStatus(_ text: String) { statusLabel.stringValue = text }

    private func commit() { onChange(settings) }

    private func buildUI() {
        let area = hotkeyRow(settings.areaHotkey) { $0.areaHotkey = $1 }
        let window = hotkeyRow(settings.windowHotkey) { $0.windowHotkey = $1 }
        let text = hotkeyRow(settings.textHotkey) { $0.textHotkey = $1 }
        let send = hotkeyRow(settings.sendLatestHotkey) { $0.sendLatestHotkey = $1 }

        folderLabel.stringValue = settings.saveFolder
        folderLabel.lineBreakMode = .byTruncatingMiddle
        folderLabel.textColor = .secondaryLabelColor
        folderLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 240).isActive = true
        let choose = NSButton(title: "Choose…", target: self, action: #selector(chooseFolder))
        let folderRow = NSStackView(views: [folderLabel, choose])

        let retention = NSPopUpButton()
        let retentionOptions = [(1, "1 day"), (3, "3 days"), (7, "7 days"), (30, "30 days"), (0, "Forever")]
        retention.addItems(withTitles: retentionOptions.map(\.1))
        retention.selectItem(at: retentionOptions.firstIndex { $0.0 == settings.retentionDays } ?? 2)
        retention.target = self
        retention.action = #selector(retentionChanged(_:))
        retention.tag = 0

        let corner = NSPopUpButton()
        corner.addItems(withTitles: PreviewCorner.allCases.map { "Stacked, \($0.title.lowercased())" } + ["Free, next to the capture"])
        corner.selectItem(at: settings.previewPlacement == .nearCapture
            ? PreviewCorner.allCases.count
            : PreviewCorner.allCases.firstIndex(of: settings.previewCorner) ?? 0)
        corner.target = self
        corner.action = #selector(cornerChanged(_:))

        let autoClose = NSPopUpButton()
        let autoCloseOptions = [(0, "Never"), (5, "After 5 seconds"), (10, "After 10 seconds"), (30, "After 30 seconds")]
        autoClose.addItems(withTitles: autoCloseOptions.map(\.1))
        autoClose.selectItem(at: autoCloseOptions.firstIndex { $0.0 == settings.autoCloseSeconds } ?? 0)
        autoClose.target = self
        autoClose.action = #selector(autoCloseChanged(_:))

        let closeAfterDrag = NSButton(checkboxWithTitle: "Close the preview after dragging it", target: self, action: #selector(closeAfterDragChanged(_:)))
        closeAfterDrag.state = settings.closeAfterDrag ? .on : .off
        let sound = NSButton(checkboxWithTitle: "Play the capture sound", target: self, action: #selector(soundChanged(_:)))
        sound.state = settings.playSound ? .on : .off
        let login = NSButton(checkboxWithTitle: "Open at login", target: self, action: #selector(loginChanged(_:)))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off

        let showPreview = checkbox("Show preview", settings.showPreview) { $0.showPreview = $1 }
        let copyAfter = checkbox("Copy", settings.copyAfterCapture) { $0.copyAfterCapture = $1 }
        let saveAfter = checkbox("Save", settings.saveAfterCapture) { $0.saveAfterCapture = $1 }
        let editorAfter = checkbox("Open editor", settings.openEditorAfterCapture) { $0.openEditorAfterCapture = $1 }
        let afterRow = NSStackView(views: [showPreview, copyAfter, saveAfter, editorAfter])
        afterRow.spacing = 12
        let shadow = checkbox("Keep the window shadow in window captures", settings.windowShadow) { $0.windowShadow = $1 }
        let themePopup = NSPopUpButton()
        themePopup.addItems(withTitles: AppTheme.allCases.map { "\($0.title): \($0.tagline)" })
        themePopup.selectItem(at: AppTheme.allCases.firstIndex(of: settings.theme) ?? 0)
        themePopup.target = self
        themePopup.action = #selector(themeChanged(_:))
        let tryEffect = NSButton(title: "Try It", target: self, action: #selector(tryEffect(_:)))
        tryEffect.toolTip = "Play the send animation"
        let themeRow = NSStackView(views: [themePopup, tryEffect])
        themeRow.spacing = 8
        let sendAnimation = checkbox("Animate sending to Herdr", settings.sendAnimation) { $0.sendAnimation = $1 }
        let joinLines = checkbox("Join recognized lines (OCR) into one paragraph", settings.ocrJoinLines) { $0.ocrJoinLines = $1 }

        let grid = NSGridView(views: [
            [NSTextField(labelWithString: "Theme:"), themeRow],
            [NSGridCell.emptyContentView, sendAnimation],
            [NSTextField(labelWithString: "Capture area:"), area],
            [NSTextField(labelWithString: "Capture window:"), window],
            [NSTextField(labelWithString: "Capture text (OCR):"), text],
            [NSTextField(labelWithString: "Send latest to Herdr:"), send],
            [NSTextField(labelWithString: "After capture:"), afterRow],
            [NSTextField(labelWithString: "Save to:"), folderRow],
            [NSTextField(labelWithString: "Keep unsaved captures:"), retention],
            [NSTextField(labelWithString: "Previews:"), corner],
            [NSTextField(labelWithString: "Close previews:"), autoClose],
            [NSGridCell.emptyContentView, closeAfterDrag],
            [NSGridCell.emptyContentView, sound],
            [NSGridCell.emptyContentView, shadow],
            [NSGridCell.emptyContentView, joinLines],
            [NSGridCell.emptyContentView, login],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        // Groups: shortcuts, after capture, storage, previews, other options.
        for row in [2, 6, 7, 9, 12] { grid.row(at: row).topPadding = 10 }
        grid.rowSpacing = 12
        grid.columnSpacing = 10

        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 3
        statusLabel.preferredMaxLayoutWidth = 520

        let stack = NSStackView(views: [grid, statusLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 24, bottom: 24, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        self.window?.contentView = content
        content.layoutSubtreeIfNeeded()
        // The fitting size can leave the widest row (after-capture checkboxes) clipped.
        let fit = stack.fittingSize
        self.window?.setContentSize(NSSize(width: max(fit.width, 640), height: fit.height))
    }

    @objc private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = settings.saveFolderURL()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        settings.saveFolder = url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
        folderLabel.stringValue = settings.saveFolder
        commit()
    }

    @objc private func retentionChanged(_ sender: NSPopUpButton) {
        settings.retentionDays = [1, 3, 7, 30, 0][sender.indexOfSelectedItem]
        commit()
    }

    @objc private func cornerChanged(_ sender: NSPopUpButton) {
        let index = sender.indexOfSelectedItem
        if index < PreviewCorner.allCases.count {
            settings.previewPlacement = .corner
            settings.previewCorner = PreviewCorner.allCases[index]
        } else {
            settings.previewPlacement = .nearCapture
        }
        commit()
    }

    /// Recorder plus a button that removes the shortcut.
    private func hotkeyRow(_ key: Hotkey?, _ apply: @escaping (inout Settings, Hotkey?) -> Void) -> NSView {
        let recorder = HotkeyRecorderButton(hotkey: key)
        recorder.widthAnchor.constraint(equalToConstant: 250).isActive = true
        recorder.onChange = { [weak self] key in
            guard let self else { return }
            apply(&self.settings, key)
            self.commit()
        }
        let clear = NSButton(image: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Remove shortcut")!,
                             target: recorder, action: #selector(HotkeyRecorderButton.clearTapped))
        clear.isBordered = false
        clear.contentTintColor = .tertiaryLabelColor
        clear.toolTip = "Remove the shortcut"
        let row = NSStackView(views: [recorder, clear])
        row.spacing = 4
        return row
    }

    @objc private func themeChanged(_ sender: NSPopUpButton) {
        settings.theme = AppTheme.allCases[sender.indexOfSelectedItem]
        commit()
    }

    @objc private func tryEffect(_ sender: NSButton) {
        guard let window = sender.window else { return }
        SendEffect.play(from: window.convertToScreen(sender.convert(sender.bounds, to: nil)))
    }

    private var checkboxActions: [ObjectIdentifier: (inout Settings, Bool) -> Void] = [:]

    private func checkbox(_ title: String, _ value: Bool, _ apply: @escaping (inout Settings, Bool) -> Void) -> NSButton {
        let button = NSButton(checkboxWithTitle: title, target: self, action: #selector(checkboxChanged(_:)))
        button.state = value ? .on : .off
        checkboxActions[ObjectIdentifier(button)] = apply
        return button
    }

    @objc private func checkboxChanged(_ sender: NSButton) {
        checkboxActions[ObjectIdentifier(sender)]?(&settings, sender.state == .on)
        commit()
    }

    @objc private func autoCloseChanged(_ sender: NSPopUpButton) {
        settings.autoCloseSeconds = [0, 5, 10, 30][sender.indexOfSelectedItem]
        commit()
    }

    @objc private func closeAfterDragChanged(_ sender: NSButton) {
        settings.closeAfterDrag = sender.state == .on
        commit()
    }

    @objc private func soundChanged(_ sender: NSButton) {
        settings.playSound = sender.state == .on
        commit()
    }

    @objc private func loginChanged(_ sender: NSButton) {
        do {
            if sender.state == .on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            sender.state = SMAppService.mainApp.status == .enabled ? .on : .off
            showStatus("Open at login failed: \(error.localizedDescription)")
        }
    }
}
