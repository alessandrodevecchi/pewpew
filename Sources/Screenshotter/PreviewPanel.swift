import AppKit
import ScreenshotterCore

/// Actions a preview asks its owner to perform.
@MainActor
protocol PreviewPanelDelegate: AnyObject {
    func previewDidRequestClose(_ panel: PreviewPanel)
    func previewDidRequestSave(_ panel: PreviewPanel)
    func previewDidRequestCopy(_ panel: PreviewPanel)
    func previewDidFinishDrag(_ panel: PreviewPanel)
    /// `terminal` nil means the focused Herdr agent.
    func previewDidRequestSend(_ panel: PreviewPanel, to terminal: String?)
    func previewDidRequestEdit(_ panel: PreviewPanel)
    /// The user moved the preview with its grip.
    func previewDidMove(_ panel: PreviewPanel)
}

/// Floating, non-activating window that shows one capture.
///
/// It never activates the app, so the frontmost app keeps focus. Clicking it makes it key
/// so that Esc and ⌘C work.
@MainActor
final class PreviewPanel: NSPanel {
    let fileURL: URL
    weak var previewDelegate: PreviewPanelDelegate?
    /// Placed freely instead of in the corner stack.
    var isDetached = false
    private var autoCloseTimer: Timer?

    static let maxThumb = NSSize(width: 260, height: 170)

    init(fileURL: URL, image: NSImage) {
        self.fileURL = fileURL
        let thumb = Self.thumbSize(for: image.size)
        super.init(
            contentRect: NSRect(origin: .zero, size: thumb),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isReleasedWhenClosed = false

        let content = PreviewContentView(frame: NSRect(origin: .zero, size: thumb), image: image, fileURL: fileURL)
        content.panel = self
        contentView = content
    }

    override var canBecomeKey: Bool { true }

    static func thumbSize(for size: NSSize) -> NSSize {
        guard size.width > 0, size.height > 0 else { return maxThumb }
        let scale = min(maxThumb.width / size.width, maxThumb.height / size.height, 1)
        // Wide enough for the grip on the left and the four buttons on the right.
        return NSSize(width: max(190, (size.width * scale).rounded()), height: max(90, (size.height * scale).rounded()))
    }

    func startAutoClose(after seconds: Int) {
        autoCloseTimer?.invalidate()
        guard seconds > 0 else { return }
        autoCloseTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(seconds), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.previewDelegate?.previewDidRequestClose(self)
            }
        }
    }

    func cancelAutoClose() {
        autoCloseTimer?.invalidate()
        autoCloseTimer = nil
    }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 53 { // Esc
            previewDelegate?.previewDidRequestClose(self)
        } else if mods == .command, event.charactersIgnoringModifiers == "c" {
            previewDelegate?.previewDidRequestCopy(self)
        } else if mods == .command, event.charactersIgnoringModifiers == "s" {
            previewDelegate?.previewDidRequestSave(self)
        } else if mods == .command, event.keyCode == 36 { // ⌘↩
            previewDelegate?.previewDidRequestSend(self, to: nil)
        } else {
            super.keyDown(with: event)
        }
    }
}

/// Thumbnail plus hover buttons. Dragging the thumbnail drags the file.
@MainActor
final class PreviewContentView: NSView, NSDraggingSource {
    weak var panel: PreviewPanel?
    private let image: NSImage
    private let fileURL: URL
    private let imageView = NSImageView()
    private let buttons = NSStackView()
    private let tools = NSStackView()
    private let grip = MoveGripView()
    private var mouseDownPoint: NSPoint?

    init(frame: NSRect, image: NSImage, fileURL: URL) {
        self.image = image
        self.fileURL = fileURL
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        NotificationCenter.default.addObserver(self, selector: #selector(updateColors), name: .themeChanged, object: nil)

        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.frame = bounds
        imageView.autoresizingMask = [.width, .height]
        imageView.unregisterDraggedTypes()
        addSubview(imageView)

        buttons.orientation = .horizontal
        buttons.spacing = 6
        if HerdrSender.isAvailable {
            buttons.addArrangedSubview(makeButton("paperplane", tip: "Send to the focused Herdr agent (⌘↩)", action: #selector(sendTapped)))
        }
        buttons.addArrangedSubview(makeButton("doc.on.doc", tip: "Copy (⌘C)", action: #selector(copyTapped)))
        buttons.addArrangedSubview(makeButton("square.and.arrow.down", tip: "Save (⌘S)", action: #selector(saveTapped)))
        buttons.addArrangedSubview(makeButton("xmark", tip: "Close (Esc)", action: #selector(closeTapped)))
        buttons.translatesAutoresizingMaskIntoConstraints = false
        buttons.isHidden = true
        addSubview(buttons)

        tools.orientation = .horizontal
        tools.spacing = 6
        tools.addArrangedSubview(makeButton("pencil.tip.crop.circle", tip: "Annotate and beautify (double-click)", action: #selector(editTapped)))
        tools.addArrangedSubview(makeButton("text.viewfinder", tip: "Copy text (OCR)", action: #selector(ocrTapped)))
        tools.addArrangedSubview(makeButton("pin", tip: "Pin to screen", action: #selector(pinTapped)))
        tools.translatesAutoresizingMaskIntoConstraints = false
        tools.isHidden = true
        addSubview(tools)
        grip.translatesAutoresizingMaskIntoConstraints = false
        grip.isHidden = true
        grip.onMoved = { [weak self] in
            guard let panel = self?.panel else { return }
            panel.previewDelegate?.previewDidMove(panel)
        }
        addSubview(grip)
        NSLayoutConstraint.activate([
            grip.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            grip.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            grip.widthAnchor.constraint(equalToConstant: 44),
            grip.heightAnchor.constraint(equalToConstant: 18),
            buttons.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            buttons.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            tools.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            tools.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
        ])

        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        toolTip = "Drag into any app. Double-click to annotate."
        updateColors()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private func makeButton(_ symbol: String, tip: String, action: Selector) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip) ?? NSImage()
        let button = NSButton(image: image, target: self, action: action)
        button.styleAsHoverControl()
        button.toolTip = tip
        return button
    }

    @objc private func updateColors() {
        layer?.borderColor = Theme.border.cgColor
        layer?.borderWidth = Theme.palette.borderWidth
        layer?.backgroundColor = Theme.surface.cgColor
        let tint: NSColor? = Theme.palette.accent == nil ? nil : Theme.accent
        for case let button as NSButton in buttons.arrangedSubviews + tools.arrangedSubviews { button.contentTintColor = tint }
        grip.layer?.backgroundColor = (Theme.palette.accent.map { $0.nsColor.withAlphaComponent(0.85) }
            ?? NSColor.black.withAlphaComponent(0.45)).cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
    }

    func showHoverControlsForSnapshot() {
        for v in [buttons, tools, grip] as [NSView] { v.isHidden = false; v.alphaValue = 1 }
    }

    private func setHoverControls(visible: Bool) {
        let views: [NSView] = [buttons, tools, grip]
        if visible { views.forEach { $0.alphaValue = 0; $0.isHidden = false } }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            for v in views where !(v === grip && grip.isDragging) { v.animator().alphaValue = visible ? 1 : 0 }
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !visible else { return }
                for v in views where v.alphaValue == 0 { v.isHidden = true }
            }
        })
    }

    override func mouseEntered(with event: NSEvent) {
        setHoverControls(visible: true)
        panel?.cancelAutoClose()
    }

    override func mouseExited(with event: NSEvent) {
        setHoverControls(visible: false)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDownPoint = event.locationInWindow
        panel?.makeKey()
        if event.clickCount == 2 {
            editTapped()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint else { return }
        let p = event.locationInWindow
        guard hypot(p.x - start.x, p.y - start.y) > 3 else { return }
        mouseDownPoint = nil

        // A plain file URL, like a drag from Finder: terminals get the path, Slack, Mail
        // and browsers get an attachment. A file promise would not give terminals a path.
        let item = NSDraggingItem(pasteboardWriter: fileURL as NSURL)
        item.setDraggingFrame(bounds, contents: image)
        let session = beginDraggingSession(with: [item], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    nonisolated func draggingSession(
        _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .generic] : []
    }

    nonisolated func draggingSession(
        _ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation
    ) {
        guard operation != [] else { return }
        MainActor.assumeIsolated {
            guard let panel else { return }
            panel.previewDelegate?.previewDidFinishDrag(panel)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        if HerdrSender.isAvailable {
            let (focused, targets) = HerdrSender.targets()
            let sendItem = menu.addItem(withTitle: "Send to Herdr", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            if targets.isEmpty {
                sub.addItem(withTitle: "No agents open in Herdr", action: nil, keyEquivalent: "").isEnabled = false
            }
            for t in targets {
                let title = t.address == focused ? "\(t.label), focused" : t.label
                let item = sub.addItem(withTitle: title, action: #selector(sendToTarget(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = t.address
            }
            sendItem.submenu = sub
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: "Annotate and Beautify…", action: #selector(editTapped), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Copy Text (OCR)", action: #selector(ocrTapped), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Pin to Screen", action: #selector(pinTapped), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Copy", action: #selector(copyTapped), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Save", action: #selector(saveTapped), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Show in Finder", action: #selector(revealTapped), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Open in Default App", action: #selector(openTapped), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Copy Path", action: #selector(copyPathTapped), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Close", action: #selector(closeTapped), keyEquivalent: "").target = self
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func sendTapped() { if let panel { panel.previewDelegate?.previewDidRequestSend(panel, to: nil) } }
    @objc private func sendToTarget(_ sender: NSMenuItem) {
        guard let panel, let terminal = sender.representedObject as? String else { return }
        panel.previewDelegate?.previewDidRequestSend(panel, to: terminal)
    }
    @objc private func editTapped() { if let panel { panel.previewDelegate?.previewDidRequestEdit(panel) } }
    @objc private func ocrTapped() { TextRecognizer.copyText(from: fileURL) }
    @objc private func pinTapped() { PinWindow.pin(fileURL) }
    @objc private func copyTapped() { if let panel { panel.previewDelegate?.previewDidRequestCopy(panel) } }
    @objc private func saveTapped() { if let panel { panel.previewDelegate?.previewDidRequestSave(panel) } }
    @objc private func closeTapped() { if let panel { panel.previewDelegate?.previewDidRequestClose(panel) } }
    @objc private func revealTapped() { NSWorkspace.shared.activateFileViewerSelecting([fileURL]) }
    @objc private func openTapped() { NSWorkspace.shared.open(fileURL) }
    @objc private func copyPathTapped() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(fileURL.path, forType: .string)
    }
}

/// Dots at the top of a preview: drag them to move the window. Dragging the image itself
/// drags the file.
@MainActor
final class MoveGripView: NSView {
    var onMoved: (() -> Void)?
    /// True while the user drags; the preview keeps the grip visible meanwhile.
    private(set) var isDragging = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.45).cgColor
        toolTip = "Drag to move the preview"
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.withAlphaComponent(0.9).setFill()
        let y = bounds.midY - 1.5
        for i in 0..<4 {
            let x = bounds.midX - 13.5 + CGFloat(i) * 8
            NSBezierPath(ovalIn: NSRect(x: x, y: y, width: 3, height: 3)).fill()
        }
    }

    /// Follows the pointer until the button is released, even when the pointer leaves the
    /// preview. Hiding the grip on mouse-exit used to end the drag early.
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let start = NSEvent.mouseLocation
        let origin = window.frame.origin
        isDragging = true
        NSCursor.closedHand.push()
        window.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: .infinity, mode: .eventTracking) { event, stop in
            guard let event else { return }
            let p = NSEvent.mouseLocation
            window.setFrameOrigin(NSPoint(x: origin.x + p.x - start.x, y: origin.y + p.y - start.y))
            if event.type == .leftMouseUp { stop.pointee = true }
        }
        NSCursor.pop()
        isDragging = false
        let p = NSEvent.mouseLocation
        if hypot(p.x - start.x, p.y - start.y) > 2 { onMoved?() }
    }
}

extension NSButton {
    /// Small round button shown over a capture: Liquid Glass on macOS 26, circular before.
    @MainActor func styleAsHoverControl() {
        controlSize = .small
        symbolConfiguration = .init(pointSize: 11, weight: .semibold)
        if #available(macOS 26.0, *) {
            bezelStyle = .glass
            borderShape = .circle
        } else {
            bezelStyle = .circular
        }
    }
}
