import AppKit
import ImageIO
import PewPewCore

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

    /// The thumbnail with its hover controls.
    let card: PreviewContentView
    /// Room the theme takes around the card, for the plates behind it or its glow.
    private(set) var cardInsets: NSEdgeInsets

    /// The card's frame on screen: what the user sees as "the preview".
    var cardFrame: NSRect {
        NSRect(x: frame.minX + cardInsets.left, y: frame.minY + cardInsets.bottom,
               width: frame.width - cardInsets.left - cardInsets.right, height: frame.height - cardInsets.top - cardInsets.bottom)
    }

    init(fileURL: URL, image: NSImage) {
        self.fileURL = fileURL
        let thumb = Self.thumbSize(for: image.size)
        let style = PreviewStyle.current
        let m = style.margins
        cardInsets = m
        card = PreviewContentView(frame: NSRect(x: m.left, y: m.bottom, width: thumb.width, height: thumb.height), image: image, fileURL: fileURL)
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: thumb.width + m.left + m.right, height: thumb.height + m.top + m.bottom),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = style.usesWindowShadow
        isReleasedWhenClosed = false

        let backdrop = PreviewBackdropView(frame: NSRect(origin: .zero, size: frame.size))
        card.panel = self
        backdrop.addSubview(card)
        contentView = backdrop
    }

    /// Redresses the preview after a theme change. The card stays where it is on screen.
    func applyTheme() {
        let style = PreviewStyle.current
        let origin = cardFrame.origin
        let size = card.frame.size
        let m = style.margins
        cardInsets = m
        setFrame(NSRect(x: origin.x - m.left, y: origin.y - m.bottom, width: size.width + m.left + m.right, height: size.height + m.top + m.bottom), display: false)
        card.frame.origin = NSPoint(x: m.left, y: m.bottom)
        hasShadow = style.usesWindowShadow
        card.applyTheme()
        contentView?.needsDisplay = true
        invalidateShadow()
    }

    override var canBecomeKey: Bool { true }

    /// The capture scaled down to at most `maxPixels` on its long side, about twice the
    /// largest card, decoded in memory only: the file stays the only full-size copy. The
    /// image keeps the capture's size in points, so the card is laid out as for the full
    /// image. Copy, edit and pin read the full image from the file when needed.
    static func thumbnail(of url: URL, maxPixels: Int = 560) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              var width = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              var height = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              width > 0, height > 0
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        // Points as NSImage counts them: pixels at 72 dpi, so a 144 dpi Retina capture is
        // half its pixel size.
        let dpiX = (props[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
        let dpiY = (props[kCGImagePropertyDPIHeight] as? NSNumber)?.doubleValue ?? 72
        width *= 72 / (dpiX > 0 ? dpiX : 72)
        height *= 72 / (dpiY > 0 ? dpiY : 72)
        // Orientations 5 to 8 turn the image a quarter.
        if let orientation = (props[kCGImagePropertyOrientation] as? NSNumber)?.intValue, orientation >= 5 {
            swap(&width, &height)
        }
        return NSImage(cgImage: thumb, size: NSSize(width: width, height: height))
    }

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

/// Thumbnail plus hover controls. Dragging the thumbnail drags the file. `image` is the
/// scaled-down copy from `PreviewPanel.thumbnail(of:)`.
///
/// On hover the capture dims and the controls appear as in the mockups: close, move and
/// pin along the top, send in the middle, copy, save, annotate and OCR along the bottom.
@MainActor
final class PreviewContentView: NSView, NSDraggingSource {
    weak var panel: PreviewPanel?
    #if DEBUG
    /// Shows the send button even without Herdr installed, for snapshots.
    static var alwaysShowsSend = false
    #endif

    private let image: NSImage
    private let fileURL: URL
    private let imageView = NSImageView()
    private let scrim = NSView()
    private var grip = MoveGripView()
    /// Everything that appears on hover.
    private var hoverViews: [NSView] = []
    private var controlsVisible = false
    private var mouseDownPoint: NSPoint?

    init(frame: NSRect, image: NSImage, fileURL: URL) {
        self.image = image
        self.fileURL = fileURL
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.unregisterDraggedTypes()
        addSubview(imageView)

        scrim.wantsLayer = true
        scrim.frame = bounds
        scrim.autoresizingMask = [.width, .height]
        addSubview(scrim)

        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        toolTip = "Drag into any app. Double-click to annotate."
        applyTheme()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Applies the current theme: card border and colors, then rebuilds the hover controls,
    /// because each theme has its own kind of button.
    func applyTheme() {
        let style = PreviewStyle.current
        layer?.cornerRadius = style.radius
        imageView.frame = bounds.insetBy(dx: style.borderWidth, dy: style.borderWidth)
        imageView.autoresizingMask = [.width, .height]
        updateColors()
        buildControls()
    }

    private func updateColors() {
        let style = PreviewStyle.current
        layer?.borderColor = style.border.cgColor
        layer?.borderWidth = style.borderWidth
        layer?.backgroundColor = style.background.cgColor
        scrim.layer?.backgroundColor = style.scrim.cgColor
    }

    private func makeButton(_ symbol: String, systemSymbol: String? = nil, role: PreviewButton.Role = .plain, tip: String, action: Selector) -> NSButton {
        if Theme.current == .system, role == .plain || role == .pin {
            let image = NSImage(systemSymbolName: systemSymbol ?? symbol, accessibilityDescription: tip) ?? NSImage()
            let button = NSButton(image: image, target: self, action: action)
            button.styleAsHoverControl()
            // The two sheets are drawn larger than the other symbols at the same point size.
            if (systemSymbol ?? symbol) == "doc.on.doc" { button.symbolConfiguration = .init(pointSize: 9.5, weight: .semibold) }
            button.toolTip = tip
            button.translatesAutoresizingMaskIntoConstraints = false
            return button
        }
        return PreviewButton(symbol: symbol, role: role, tip: tip, target: self, action: action)
    }

    private func buildControls() {
        hoverViews.filter { $0 !== scrim }.forEach { $0.removeFromSuperview() }
        let pad = PreviewStyle.current.padding
        // Short cards have no room for the big send button: it joins the bottom row.
        let compact = bounds.height < 126
        var canSend = HerdrSender.isAvailable
        #if DEBUG
        canSend = canSend || Self.alwaysShowsSend
        #endif

        let close = makeButton("xmark", tip: "Close (Esc)", action: #selector(closeTapped))
        let pin = makeButton("pin", role: .pin, tip: "Pin to screen", action: #selector(pinTapped))
        grip = MoveGripView()
        grip.translatesAutoresizingMaskIntoConstraints = false
        grip.onMoved = { [weak self] in
            guard let panel = self?.panel else { return }
            panel.previewDelegate?.previewDidMove(panel)
        }

        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = Theme.current == .pewpew ? 7 : 6
        row.translatesAutoresizingMaskIntoConstraints = false
        row.addArrangedSubview(makeButton("square.on.square", systemSymbol: "doc.on.doc", tip: "Copy (⌘C)", action: #selector(copyTapped)))
        row.addArrangedSubview(makeButton("arrow.down.to.line", systemSymbol: "square.and.arrow.down", tip: "Save (⌘S)", action: #selector(saveTapped)))
        row.addArrangedSubview(makeButton("pencil", systemSymbol: "pencil.tip.crop.circle", tip: "Annotate and beautify (double-click)", action: #selector(editTapped)))
        row.addArrangedSubview(makeButton("text.viewfinder", tip: "Copy text (OCR)", action: #selector(ocrTapped)))

        var views: [NSView] = [close, grip, pin, row]
        var constraints = [
            close.topAnchor.constraint(equalTo: topAnchor, constant: pad),
            close.leadingAnchor.constraint(equalTo: leadingAnchor, constant: pad),
            pin.topAnchor.constraint(equalTo: topAnchor, constant: pad),
            pin.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -pad),
            grip.centerXAnchor.constraint(equalTo: centerXAnchor),
            grip.centerYAnchor.constraint(equalTo: close.centerYAnchor),
            row.centerXAnchor.constraint(equalTo: centerXAnchor),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -pad),
        ]
        if canSend {
            let tip = "Send to the focused Herdr agent (⌘↩)"
            if compact {
                row.addArrangedSubview(makeButton("paperplane", role: .sendIcon, tip: tip, action: #selector(sendTapped)))
            } else {
                let send = makeButton("paperplane", role: .send, tip: tip, action: #selector(sendTapped))
                views.append(send)
                constraints += [
                    send.centerXAnchor.constraint(equalTo: centerXAnchor),
                    send.centerYAnchor.constraint(equalTo: centerYAnchor),
                ]
            }
        }
        views.forEach(addSubview)
        NSLayoutConstraint.activate(constraints)
        hoverViews = [scrim] + views
        for v in hoverViews { v.isHidden = !controlsVisible; v.alphaValue = 1 }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
        hoverViews.forEach { $0.needsDisplay = true }
    }

    #if DEBUG
    func showHoverControlsForSnapshot() {
        controlsVisible = true
        for v in hoverViews { v.isHidden = false; v.alphaValue = 1 }
    }
    #endif

    private func setHoverControls(visible: Bool) {
        controlsVisible = visible
        let views = hoverViews
        let grip = self.grip
        if visible { views.forEach { $0.alphaValue = 0; $0.isHidden = false } }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            for v in views where !(v === grip && grip.isDragging) { v.animator().alphaValue = visible ? 1 : 0 }
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !visible, !self.controlsVisible else { return }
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
        // Inside the app, an editor takes the capture.
        context == .outsideApplication ? [.copy, .generic] : .copy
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
            let sendItem = menu.addItem(withTitle: "Send to Herdr", action: nil, keyEquivalent: "")
            let sub = NSMenu()
            sub.addItem(withTitle: "Looking for agents…", action: nil, keyEquivalent: "").isEnabled = false
            sendItem.submenu = sub
            menu.addItem(.separator())
            // Asking Herdr runs two tools that can take seconds: the menu opens at once and
            // the agents fill in when they arrive.
            Task { [weak self, weak sub] in
                let (focused, targets) = await Task.detached { HerdrSender.targets() }.value
                guard let self, let sub else { return }
                self.fillSendMenu(sub, focused: focused, targets: targets)
            }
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

    private func fillSendMenu(_ sub: NSMenu, focused: String?, targets: [HerdrTerminal]) {
        sub.removeAllItems()
        if targets.isEmpty {
            sub.addItem(withTitle: "No agents open in Herdr", action: nil, keyEquivalent: "").isEnabled = false
        }
        for t in targets {
            let title = t.address == focused ? "\(t.label), focused" : t.label
            let item = sub.addItem(withTitle: title, action: #selector(sendToTarget(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = t.address
        }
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
    private let theme = Theme.current

    override init(frame: NSRect) {
        super.init(frame: frame)
        toolTip = "Drag to move the preview"
        setAccessibilityLabel("Move preview")
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// A pill with a row of dots in the System theme, a themed key with four dots elsewhere.
    override var intrinsicContentSize: NSSize {
        switch theme {
        case .system: return NSSize(width: 44, height: 18)
        case .quiver, .nock, .tracer, .pewpew: return NSSize(width: 28, height: 28)
        }
    }

    override var alignmentRectInsets: NSEdgeInsets {
        theme == .pewpew ? NSEdgeInsets(top: 0, left: 0, bottom: 2, right: 2) : NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let dark = effectiveAppearance.isDark
        if theme == .system {
            ctx.addPath(ThemeArt.roundedPath(bounds, radius: 9))
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.45).cgColor)
            ctx.fillPath()
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.9).cgColor)
            for i in 0..<4 {
                ctx.fillEllipse(in: CGRect(x: bounds.midX - 13.5 + CGFloat(i) * 8, y: bounds.midY - 1.5, width: 3, height: 3))
            }
            return
        }
        let i = alignmentRectInsets
        let art = PreviewButton.drawPlate(ctx, art: NSRect(x: i.left, y: i.bottom, width: bounds.width - i.left - i.right, height: bounds.height - i.top - i.bottom),
                                         theme: theme, accent: false, tinted: false, down: isDragging, dark: dark)
        ctx.setFillColor(PreviewButton.iconColor(theme: theme, accent: false, dark: dark).cgColor)
        for dx in [CGFloat(-1), 1] {
            for dy in [CGFloat(-1), 1] {
                if theme == .pewpew {
                    ctx.fill(CGRect(x: art.midX + dx * 2.4 - 1.7, y: art.midY + dy * 2.4 - 1.7, width: 3.4, height: 3.4))
                } else {
                    ctx.fillEllipse(in: CGRect(x: art.midX + dx * 2.2 - 1.3, y: art.midY + dy * 2.2 - 1.3, width: 2.6, height: 2.6))
                }
            }
        }
    }

    /// Follows the pointer until the button is released, even when the pointer leaves the
    /// preview. Hiding the grip on mouse-exit used to end the drag early.
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let start = NSEvent.mouseLocation
        let origin = window.frame.origin
        isDragging = true
        needsDisplay = true
        NSCursor.closedHand.push()
        window.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: .infinity, mode: .eventTracking) { event, stop in
            guard let event else { return }
            let p = NSEvent.mouseLocation
            window.setFrameOrigin(NSPoint(x: origin.x + p.x - start.x, y: origin.y + p.y - start.y))
            if event.type == .leftMouseUp { stop.pointee = true }
        }
        NSCursor.pop()
        isDragging = false
        needsDisplay = true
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
