import AppKit
import ServiceManagement
import PewPewCore

/// Button that records a shortcut: click it, then press the new combination.
/// Delete while recording removes the shortcut.
@MainActor
final class HotkeyRecorderButton: ChromeButton {
    var hotkey: Hotkey? { didSet { refreshTitle() } }
    var onChange: ((Hotkey?) -> Void)?
    private var monitor: Any?

    init(hotkey: Hotkey?) {
        self.hotkey = hotkey
        super.init(frame: .zero)
        bezelStyle = .rounded
        target = self
        action = #selector(startRecording)
        kind = .keys
        refreshTitle()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func refreshTitle() {
        title = hotkey?.displayString ?? "None"
        contentTintColor = nil
        isRecording = false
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
        isRecording = true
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
    private let folderLabel = ChromeLabel(labelWithString: "")
    private let statusLabel = ChromeLabel(labelWithString: "")

    init(settings: Settings, onChange: @escaping (Settings) -> Void) {
        self.settings = settings
        self.onChange = onChange
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 560),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "PewPew Settings"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        folderLabel.role = .secondary
        folderLabel.lineBreakMode = .byTruncatingMiddle
        folderLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 240).isActive = true
        statusLabel.role = .secondary
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 3
        statusLabel.preferredMaxLayoutWidth = 520
        buildUI()
        window.center()
        NotificationCenter.default.addObserver(self, selector: #selector(themeDidChange), name: .themeChanged, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func showStatus(_ text: String) { statusLabel.stringValue = text }

    private func commit() { onChange(settings) }

    /// The layout differs between System and the themes, so a theme change rebuilds the
    /// window. Deferred: the change comes from a control this window is about to replace.
    @objc private func themeDidChange() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            let topLeft = NSPoint(x: window.frame.minX, y: window.frame.maxY)
            self.buildUI()
            window.setFrameTopLeftPoint(topLeft)
        }
    }

    private func push(_ title: String, _ action: Selector) -> ChromeButton {
        let button = ChromeButton(title: title, target: self, action: action)
        button.kind = .push
        return button
    }

    private func check(_ title: String, _ action: Selector) -> ChromeButton {
        let button = ChromeButton(checkboxWithTitle: title, target: self, action: action)
        button.kind = .checkbox
        return button
    }

    private func popup(_ titles: [String], selected: Int, _ action: Selector) -> ChromePopUpButton {
        let popup = ChromePopUpButton()
        popup.addItems(withTitles: titles)
        popup.selectItem(at: selected)
        popup.target = self
        popup.action = action
        popup.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        popup.refreshChrome()
        return popup
    }

    /// Row label: "Theme:" for System, "Theme" in the themed cards.
    private func label(_ text: String) -> ChromeLabel {
        let label = ChromeLabel(labelWithString: ChromeStyle.current == nil ? "\(text):" : text)
        label.role = .body
        return label
    }

    private func buildUI() {
        checkboxActions.removeAll()
        let style = ChromeStyle.current
        ChromeStyle.applyWindowChrome(window)

        let area = hotkeyRow(settings.areaHotkey) { $0.areaHotkey = $1 }
        let window = hotkeyRow(settings.windowHotkey) { $0.windowHotkey = $1 }
        let text = hotkeyRow(settings.textHotkey) { $0.textHotkey = $1 }
        let send = hotkeyRow(settings.sendLatestHotkey) { $0.sendLatestHotkey = $1 }
        let scroll = hotkeyRow(settings.scrollHotkey) { $0.scrollHotkey = $1 }

        folderLabel.stringValue = settings.saveFolder
        let folderRow = NSStackView(views: [folderLabel, push("Choose…", #selector(chooseFolder))])

        let retentionOptions = [(1, "1 day"), (3, "3 days"), (7, "7 days"), (30, "30 days"), (0, "Forever")]
        let retention = popup(retentionOptions.map(\.1), selected: retentionOptions.firstIndex { $0.0 == settings.retentionDays } ?? 2,
                              #selector(retentionChanged(_:)))

        let corner = popup(
            PreviewCorner.allCases.map { "Stacked, \($0.title.lowercased())" } + ["Free, next to the capture"],
            selected: settings.previewPlacement == .nearCapture
                ? PreviewCorner.allCases.count
                : PreviewCorner.allCases.firstIndex(of: settings.previewCorner) ?? 0,
            #selector(cornerChanged(_:)))

        let autoCloseOptions = [(0, "Never"), (5, "After 5 seconds"), (10, "After 10 seconds"), (30, "After 30 seconds")]
        let autoClose = popup(autoCloseOptions.map(\.1), selected: autoCloseOptions.firstIndex { $0.0 == settings.autoCloseSeconds } ?? 0,
                              #selector(autoCloseChanged(_:)))

        let closeAfterDrag = check("Close the preview after dragging it", #selector(closeAfterDragChanged(_:)))
        closeAfterDrag.state = settings.closeAfterDrag ? .on : .off
        let sound = check("Play the capture sound", #selector(soundChanged(_:)))
        sound.state = settings.playSound ? .on : .off
        let login = check("Open at login", #selector(loginChanged(_:)))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off

        let showPreview = checkbox("Show preview", settings.showPreview) { $0.showPreview = $1 }
        let copyAfter = checkbox("Copy", settings.copyAfterCapture) { $0.copyAfterCapture = $1 }
        let saveAfter = checkbox("Save", settings.saveAfterCapture) { $0.saveAfterCapture = $1 }
        let editorAfter = checkbox("Open editor", settings.openEditorAfterCapture) { $0.openEditorAfterCapture = $1 }
        let afterRow = NSStackView(views: [showPreview, copyAfter, saveAfter, editorAfter])
        afterRow.spacing = 12
        let shadow = checkbox("Keep the window shadow in window captures", settings.windowShadow) { $0.windowShadow = $1 }
        let themePopup = popup(AppTheme.allCases.map { "\($0.title): \($0.tagline)" },
                               selected: AppTheme.allCases.firstIndex(of: settings.theme) ?? 0, #selector(themeChanged(_:)))
        let tryEffect = push("Try It", #selector(tryEffect(_:)))
        tryEffect.toolTip = "Play the send animation"
        let themeRow = NSStackView(views: [themePopup, tryEffect])
        themeRow.spacing = 8
        let sendAnimation = checkbox("Animate sending to Herdr", settings.sendAnimation) { $0.sendAnimation = $1 }
        let joinLines = checkbox("Join recognized lines (OCR) into one paragraph", settings.ocrJoinLines) { $0.ocrJoinLines = $1 }

        let stack: NSStackView
        if let style {
            /// Labeled rows with the labels in one column. The rows share any extra height.
            func rows(_ pairs: [(String, NSView)]) -> NSStackView {
                let labels = pairs.map { label($0.0) }
                let width = (labels.map(\.intrinsicContentSize.width).max() ?? 0).rounded(.up)
                let rows = zip(labels, pairs).map { label, pair -> NSView in
                    label.widthAnchor.constraint(equalToConstant: width).isActive = true
                    let row = NSStackView(views: [label, pair.1])
                    row.spacing = 14
                    return row
                }
                return spread(rows)
            }
            func spread(_ rows: [NSView]) -> NSStackView {
                let stack = NSStackView(views: rows)
                stack.orientation = .vertical
                stack.alignment = .leading
                stack.distribution = .equalSpacing
                stack.spacing = 9
                return stack
            }
            func column(_ cards: [ChromeCardView]) -> NSStackView {
                let column = NSStackView(views: cards)
                column.orientation = .vertical
                column.alignment = .leading
                column.spacing = 14
                for card in cards { card.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true }
                return column
            }
            let shortcutsCard = ChromeCardView(heading: "Shortcuts", views: [rows([
                ("Capture area", area), ("Capture window", window), ("Capture text (OCR)", text),
                ("Capture scrolling", scroll), ("Send latest to Herdr", send),
            ])])
            shortcutsCard.stretchLast()
            let optionsCard = ChromeCardView(heading: "Options", views: [spread([sound, shadow, joinLines, login])])
            optionsCard.stretchLast()
            let left = column([
                ChromeCardView(heading: "Theme", views: [themeRow, sendAnimation]),
                shortcutsCard,
                ChromeCardView(heading: "After capture", views: [afterRow]),
            ])
            let right = column([
                ChromeCardView(heading: "Storage", views: [rows([("Save to", folderRow), ("Keep unsaved captures", retention)])]),
                ChromeCardView(heading: "Previews", views: [rows([("Position", corner), ("Close", autoClose)]), closeAfterDrag]),
                optionsCard,
            ])
            let columns = NSStackView(views: [left, right])
            columns.alignment = .top
            columns.spacing = 14
            // Both columns end on the same line.
            if let a = left.arrangedSubviews.last, let b = right.arrangedSubviews.last {
                a.bottomAnchor.constraint(equalTo: b.bottomAnchor).isActive = true
            }
            let rule = ChromeRuleView()
            stack = NSStackView(views: [ChromeHeaderView(style: style, kicker: "PewPew · Settings"), rule, columns, statusLabel])
            stack.spacing = 14
            stack.edgeInsets = NSEdgeInsets(top: 14, left: 22, bottom: 20, right: 22)
            rule.widthAnchor.constraint(equalTo: columns.widthAnchor).isActive = true
            // Keep the right margin: without these the fitting width ignores the right inset
            // and the right column touches the window edge.
            columns.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -stack.edgeInsets.right).isActive = true
            statusLabel.widthAnchor.constraint(lessThanOrEqualTo: columns.widthAnchor).isActive = true
            // The themed window is wider than System's: the line wraps at the columns' width.
            statusLabel.preferredMaxLayoutWidth = 0
        } else {
            let grid = NSGridView(views: [
                [label("Theme"), themeRow],
                [NSGridCell.emptyContentView, sendAnimation],
                [label("Capture area"), area],
                [label("Capture window"), window],
                [label("Capture text (OCR)"), text],
                [label("Capture scrolling"), scroll],
                [label("Send latest to Herdr"), send],
                [label("After capture"), afterRow],
                [label("Save to"), folderRow],
                [label("Keep unsaved captures"), retention],
                [label("Previews"), corner],
                [label("Close previews"), autoClose],
                [NSGridCell.emptyContentView, closeAfterDrag],
                [NSGridCell.emptyContentView, sound],
                [NSGridCell.emptyContentView, shadow],
                [NSGridCell.emptyContentView, joinLines],
                [NSGridCell.emptyContentView, login],
            ])
            grid.column(at: 0).xPlacement = .trailing
            grid.rowAlignment = .firstBaseline
            // Groups: shortcuts, after capture, storage, previews, other options.
            for row in [2, 7, 8, 10, 13] { grid.row(at: row).topPadding = 10 }
            grid.rowSpacing = 12
            grid.columnSpacing = 10
            stack = NSStackView(views: [grid, statusLabel])
            statusLabel.preferredMaxLayoutWidth = 520
            stack.spacing = 16
            stack.edgeInsets = NSEdgeInsets(top: 24, left: 24, bottom: 24, right: 24)
        }
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.translatesAutoresizingMaskIntoConstraints = false

        let content = ChromeBackgroundView()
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
        self.window?.setContentSize(NSSize(width: style == nil ? max(fit.width, 640) : fit.width, height: fit.height))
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
        if ChromeStyle.current == nil { recorder.widthAnchor.constraint(equalToConstant: 250).isActive = true }
        recorder.onChange = { [weak self] key in
            guard let self else { return }
            apply(&self.settings, key)
            self.commit()
        }
        let clear = NSButton(image: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Remove shortcut")!,
                             target: recorder, action: #selector(HotkeyRecorderButton.clearTapped))
        clear.isBordered = false
        clear.contentTintColor = ChromeStyle.current?.secondary.withAlphaComponent(0.7) ?? .tertiaryLabelColor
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

    private func checkbox(_ title: String, _ value: Bool, _ apply: @escaping (inout Settings, Bool) -> Void) -> ChromeButton {
        let button = check(title, #selector(checkboxChanged(_:)))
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
