import AppKit
import PewPewCore
import Vision
import os

/// Short message that floats near the bottom of the screen and fades out.
@MainActor
enum Toast {
    private static var panel: NSPanel?

    static func show(_ message: String) {
        panel?.orderOut(nil)
        let content = ToastView(message: message)
        let size = content.frame.size
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.backgroundColor = .clear
        p.isOpaque = false
        p.ignoresMouseEvents = true
        // Themed toasts draw their own shadow or glow.
        p.hasShadow = content.usesWindowShadow
        p.collectionBehavior = [.canJoinAllSpaces, .transient]
        p.contentView = content
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.minY + 80 - content.margin))
        }
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.15
            p.animator().alphaValue = 1
        }
        panel = p
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            guard panel === p else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                p.animator().alphaValue = 0
            }, completionHandler: {
                MainActor.assumeIsolated {
                    p.orderOut(nil)
                    if panel === p { panel = nil }
                }
            })
        }
    }
}

/// The toast's body in the current theme: a glass capsule (System, Nock), a cream card
/// with an arrow (Quiver), a terminal line (Tracer), a yellow arcade plate (PewPew).
@MainActor
final class ToastView: NSView {
    private let theme = Theme.current
    private let text: NSAttributedString
    private let body: NSSize
    /// Room around the body for the drawn shadow or glow.
    let margin: CGFloat

    /// Width of the glyph before the text, including its gap.
    private let lead: CGFloat

    var usesWindowShadow: Bool { theme == .system || theme == .nock }

    init(message: String) {
        let theme = Theme.current
        switch theme {
        case .system, .nock:
            text = NSAttributedString(string: message, attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: NSColor.labelColor])
        case .quiver:
            text = NSAttributedString(string: message, attributes: [.font: Theme.font(size: 14.5, weight: .semibold), .foregroundColor: Ink.quiverText])
        case .tracer:
            let line = NSMutableAttributedString(string: "> ", attributes: [.font: ThemeArt.monoFont(size: 13, weight: .bold), .foregroundColor: Ink.phosphor])
            line.append(NSAttributedString(string: message, attributes: [.font: ThemeArt.monoFont(size: 13, weight: .medium), .foregroundColor: Ink.tracerText]))
            text = line
        case .pewpew:
            text = NSAttributedString(string: message, attributes: [.font: Theme.font(size: 14, weight: .heavy), .foregroundColor: Ink.pewInk])
        }
        margin = theme == .system || theme == .nock ? 0 : 24
        lead = theme == .quiver ? 40 : (theme == .pewpew ? 28 : 0)
        let t = text.size()
        // Room for the glyph before the text, or for Tracer's cursor after it.
        let extra = lead + (theme == .tracer ? 14 : 0)
        body = NSSize(width: ceil(t.width) + extra + (theme == .pewpew ? 36 : 32), height: ceil(t.height) + (theme == .pewpew ? 22 : 18))
        super.init(frame: NSRect(x: 0, y: 0, width: body.width + margin * 2, height: body.height + margin * 2))
        if usesWindowShadow {
            let glass = NSVisualEffectView(frame: bounds)
            glass.material = .hudWindow
            glass.state = .active
            glass.blendingMode = .behindWindow
            glass.wantsLayer = true
            glass.layer?.cornerRadius = body.height / 2
            glass.layer?.masksToBounds = true
            glass.autoresizingMask = [.width, .height]
            let label = NSTextField(labelWithAttributedString: text)
            label.sizeToFit()
            label.frame.origin = NSPoint(x: 16, y: ((body.height - label.frame.height) / 2).rounded())
            glass.addSubview(label)
            addSubview(glass)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let rect = NSRect(x: margin, y: margin, width: body.width, height: body.height)
        let textSize = text.size()
        let textY = (rect.midY - textSize.height / 2).rounded()
        switch theme {
        case .system, .nock:
            #if DEBUG
            // Seen only where the visual effect view does not render (snapshots).
            let dark = effectiveAppearance.isDark
            ctx.addPath(ThemeArt.roundedPath(rect, radius: rect.height / 2))
            ctx.setFillColor((dark ? NSColor(white: 0.18, alpha: 0.85) : NSColor(white: 0.96, alpha: 0.85)).cgColor)
            ctx.fillPath()
            #endif
            break
        case .quiver:
            let path = ThemeArt.roundedPath(rect, radius: 12)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: NSColor(hex: 0x4a2a14, alpha: 0.32).cgColor)
            ctx.addPath(path)
            ctx.setFillColor(Ink.cream.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
            ctx.addPath(ThemeArt.roundedPath(rect.insetBy(dx: 0.5, dy: 0.5), radius: 11.5))
            ctx.setLineWidth(1)
            ctx.setStrokeColor(NSColor(hex: 0xdcc8ac).cgColor)
            ctx.strokePath()
            // A small fletched arrow, as in the send animation.
            let s: CGFloat = 0.3
            let tip = CGPoint(x: rect.minX + 16 + 96 * s, y: rect.midY)
            ctx.setStrokeColor(Ink.walnut.cgColor)
            ctx.setLineWidth(1.4)
            ctx.move(to: CGPoint(x: tip.x - 88 * s, y: tip.y)); ctx.addLine(to: CGPoint(x: tip.x - 12 * s, y: tip.y))
            ctx.strokePath()
            ctx.setFillColor(Ink.brass.cgColor)
            ctx.move(to: tip); ctx.addLine(to: CGPoint(x: tip.x - 20 * s, y: tip.y + 11 * s)); ctx.addLine(to: CGPoint(x: tip.x - 20 * s, y: tip.y - 11 * s))
            ctx.fillPath()
            ctx.setFillColor(Ink.fletch.cgColor)
            for offset in [CGFloat(0), 13] {
                let x = tip.x + (offset - 96) * s
                ctx.move(to: CGPoint(x: x, y: tip.y + 12 * s)); ctx.addLine(to: CGPoint(x: x + 14 * s, y: tip.y))
                ctx.addLine(to: CGPoint(x: x, y: tip.y - 12 * s)); ctx.addLine(to: CGPoint(x: x + 6 * s, y: tip.y))
                ctx.fillPath()
            }
            text.draw(at: NSPoint(x: rect.minX + 16 + lead, y: textY))
        case .tracer:
            let path = ThemeArt.roundedPath(rect, radius: 8)
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 16, color: Ink.phosphor.withAlphaComponent(0.3).cgColor)
            ctx.addPath(path)
            ctx.setFillColor(Ink.tracerPanel.cgColor)
            ctx.fillPath()
            ctx.restoreGState()
            ctx.addPath(ThemeArt.roundedPath(rect.insetBy(dx: 0.5, dy: 0.5), radius: 7.5))
            ctx.setLineWidth(1)
            ctx.setStrokeColor(Ink.phosphorMid.cgColor)
            ctx.strokePath()
            text.draw(at: NSPoint(x: rect.minX + 16, y: textY))
            // Block cursor after the line.
            ctx.saveGState()
            ctx.setShadow(offset: .zero, blur: 6, color: Ink.phosphor.withAlphaComponent(0.8).cgColor)
            ctx.setFillColor(Ink.phosphor.cgColor)
            ctx.fill(CGRect(x: rect.minX + 16 + textSize.width + 6, y: rect.midY - 7, width: 7, height: 14))
            ctx.restoreGState()
        case .pewpew:
            ctx.addPath(ThemeArt.roundedPath(rect.offsetBy(dx: 5, dy: -5), radius: 11))
            ctx.setFillColor(Ink.pewPink.cgColor)
            ctx.fillPath()
            ctx.addPath(ThemeArt.roundedPath(rect, radius: 11))
            ctx.setFillColor(Ink.pewYellow.cgColor)
            ctx.fillPath()
            ctx.addPath(ThemeArt.roundedPath(rect.insetBy(dx: 1.5, dy: 1.5), radius: 9.5))
            ctx.setLineWidth(3)
            ctx.setStrokeColor(Ink.pewInk.cgColor)
            ctx.strokePath()
            // A small burst, as in the send animation.
            ctx.saveGState()
            ctx.translateBy(x: rect.minX + 18 + 11, y: rect.midY)
            ctx.rotate(by: -0.12)
            ctx.addPath(ThemeArt.burstPath(scale: 22.0 / 56.0))
            ctx.setFillColor(Ink.pewPink.cgColor)
            ctx.setStrokeColor(Ink.pewInk.cgColor)
            ctx.setLineWidth(2)
            ctx.setLineJoin(.miter)
            ctx.drawPath(using: .fillStroke)
            ctx.restoreGState()
            text.draw(at: NSPoint(x: rect.minX + 18 + lead, y: textY))
        }
    }
}

/// Text and QR recognition with Apple Vision, on device.
///
/// Recognition runs in a child process (this binary with `--recognize-text <path>`),
/// stopped after a time limit. Vision can hang inside its text recognizer, and in one
/// process every later request then queues behind the stuck one; a child process also
/// keeps Vision's models out of the app's memory.
enum TextRecognizer {
    struct Result: Codable, Sendable {
        let text: String
        let codes: [String]
    }

    static let argument = "--recognize-text"

    static func isRequested(_ arguments: [String] = CommandLine.arguments) -> Bool {
        arguments.count >= 3 && arguments[1] == argument
    }

    /// Child process: recognizes the file and writes the result as JSON to stdout.
    static func runChild(_ arguments: [String] = CommandLine.arguments) -> Never {
        let url = URL(fileURLWithPath: arguments[2])
        let joinLines = arguments.dropFirst(3).contains("--join-lines")
        let handler = VNImageRequestHandler(url: url)
        let textRequest = VNRecognizeTextRequest()
        textRequest.recognitionLevel = .accurate
        textRequest.usesLanguageCorrection = true
        textRequest.automaticallyDetectsLanguage = true
        let codeRequest = VNDetectBarcodesRequest()
        try? handler.perform([textRequest, codeRequest])
        let lines = (textRequest.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        let codes = (codeRequest.results ?? []).compactMap(\.payloadStringValue)
        let result = Result(text: lines.joined(separator: joinLines ? " " : "\n"), codes: codes)
        FileHandle.standardOutput.write((try? JSONEncoder().encode(result)) ?? Data())
        exit(0)
    }

    /// Returns nil when recognition failed or did not finish within `timeout` seconds.
    static func recognize(_ url: URL, joinLines: Bool = false, timeout: TimeInterval = 45) async -> Result? {
        guard let executable = Bundle.main.executableURL else { return nil }
        return await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = [argument, url.path] + (joinLines ? ["--join-lines"] : [])
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                // Read while the child writes, so a long text never fills the pipe. The
                // read ends when the child exits or is stopped.
                DispatchQueue.global(qos: .userInitiated).async { [process] in
                    let data = output.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    let ok = process.terminationReason == .exit && process.terminationStatus == 0
                    continuation.resume(returning: ok ? try? JSONDecoder().decode(Result.self, from: data) : nil)
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [process] in
                    guard process.isRunning else { return }
                    log.error("text recognition timed out after \(Int(timeout)) s")
                    process.terminate()
                }
            } catch {
                log.error("text recognition could not start: \(error.localizedDescription, privacy: .public)")
                continuation.resume(returning: nil)
            }
        }
    }

    /// Recognizes `url` and copies the result: text first, else QR payloads.
    @MainActor static func copyText(from url: URL, joinLines: Bool = false) {
        Task {
            guard let result = await recognize(url, joinLines: joinLines) else {
                Toast.show("Text recognition failed")
                return
            }
            let output = result.text.isEmpty ? result.codes.joined(separator: "\n") : result.text
            guard !output.isEmpty else {
                Toast.show("No text found")
                return
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(output, forType: .string)
            let lines = output.split(separator: "\n").count
            Toast.show(result.text.isEmpty ? "QR code copied" : "Text copied (\(lines) \(lines == 1 ? "line" : "lines"))")
        }
    }

    private static let log = Logger(subsystem: "dev.pewpew.app", category: "ocr")
}

/// A capture pinned above other windows. Drag to move, scroll to change opacity,
/// right-click for options, Esc or double-click to close.
@MainActor
final class PinWindow: NSPanel {
    private static var open: [PinWindow] = []
    private let fileURL: URL
    /// Shown by frames that label their pin, such as "PIN 03".
    let number: Int
    private var frameView: PinFrameView?
    private weak var closeBadge: NSButton?

    /// Current settings. The app delegate points this at its own copy.
    static var settings: () -> Settings = { SettingsStore().load() }
    /// Remembers the screen effect switched on a pin. The app delegate replaces it to keep
    /// its own copy of the settings in step.
    static var storeScreenEffect: (Bool) -> Void = { on in
        let store = SettingsStore()
        var settings = store.load()
        settings.pinScreenEffect = on
        store.save(settings)
    }
    /// Remembers the body chosen on a handheld pin, for the next pins.
    static var storeSlim: (Bool) -> Void = { on in
        let store = SettingsStore()
        var settings = store.load()
        settings.pinSlim = on
        store.save(settings)
    }

    static func pin(_ url: URL) {
        guard let image = NSImage(contentsOf: url) else { return }
        let window = PinWindow(fileURL: url, image: image)
        open.append(window)
        window.makeKeyAndOrderFront(nil)
    }

    /// `number`: forces the pin number, for snapshots. `slim`: the handheld's body; nil
    /// takes the last one chosen.
    init(fileURL: URL, image: NSImage, number: Int? = nil, slim: Bool? = nil) {
        self.fileURL = fileURL
        // Running pin number: one more than the highest pin still open.
        self.number = number ?? (PinWindow.open.map(\.number).max() ?? 0) + 1
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        var size = image.size
        let fit = min(1, screen.width * 0.5 / max(size.width, 1), screen.height * 0.5 / max(size.height, 1))
        size = NSSize(width: size.width * fit, height: size.height * fit)
        let style = Theme.palette.pinFrame
        let slim = style == .handheld && (slim ?? PinWindow.settings().pinSlim)
        let inset = PinFrameView.insets(for: style, slim: slim)
        // Small captures get a frame big enough for its details; the image is centered in it.
        let minImage = PinFrameView.minImageSize(for: style, slim: slim)
        let imageSize = NSSize(width: max(size.width, minImage.width), height: max(size.height, minImage.height))
        size = NSSize(width: imageSize.width + inset.left + inset.right, height: imageSize.height + inset.top + inset.bottom)
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        level = .floating
        isMovableByWindowBackground = true
        hasShadow = !PinFrameView.drawsOwnShadow(style)
        backgroundColor = .clear
        isOpaque = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentAspectRatio = size
        contentMinSize = NSSize(width: minImage.width + inset.left + inset.right,
                                height: (minImage.width + inset.left + inset.right) * size.height / size.width)
        let view = PinImageView(frame: NSRect(origin: .zero, size: imageSize))
        view.image = image
        view.imageScaling = .scaleProportionallyUpOrDown
        view.wantsLayer = true
        view.layer?.cornerRadius = PinFrameView.imageCornerRadius(for: style)
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        view.layer?.borderWidth = style == .plain ? 1 : 0
        view.layer?.borderColor = NSColor.separatorColor.cgColor
        view.owner = self
        let frameView = PinFrameView(frame: NSRect(origin: .zero, size: size), style: style, imageView: view, number: self.number, slim: slim)
        frameView.onClose = { [weak self] in self?.closePin() }
        frameView.onCopy = { [weak self] in self?.copyImage() }
        frameView.onSend = { [weak self] in self?.sendToHerdr() }
        frameView.onToggleEffect = { [weak self] in
            guard let self else { return }
            let on = !self.screenEffect
            PinWindow.storeScreenEffect(on)
            // One switch for every pin on screen.
            for pin in PinWindow.open where pin !== self { pin.screenEffect = on }
            self.screenEffect = on
        }
        frameView.screenEffect = PinWindow.settings().pinScreenEffect
        frameView.onToggleSlim = { [weak self] in
            guard let self, let frameView = self.frameView else { return }
            self.setSlim(!frameView.slim)
            PinWindow.storeSlim(frameView.slim)
        }
        self.frameView = frameView
        frameView.onNudge = { [weak self] dx, dy in
            guard let self else { return }
            self.setFrameOrigin(NSPoint(x: self.frame.minX + dx, y: self.frame.minY + dy))
        }
        frameView.menuProvider = { [weak self] in self?.menu() ?? NSMenu() }
        // The frame view has sized the image view by now.
        let close = PinCloseBadge(target: self, action: #selector(closeTapped))
        close.toolTip = "Close (Esc)"
        close.frame.origin = NSPoint(x: 5, y: view.bounds.height - PinCloseBadge.side - 5)
        close.autoresizingMask = [.maxXMargin, .minYMargin]
        close.isHidden = true
        view.addSubview(close)
        view.closeButton = close
        closeBadge = close
        contentView = frameView
        center()
    }

    override var canBecomeKey: Bool { true }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { closePin() } else { super.keyDown(with: event) }
    }

    override func scrollWheel(with event: NSEvent) {
        alphaValue = min(1, max(0.2, alphaValue + event.scrollingDeltaY * 0.01))
    }

    /// Switches the handheld between its full and slim body. The image keeps its size and
    /// its place on screen; the frame grows or shrinks around it.
    func setSlim(_ on: Bool) {
        guard let frameView, frameView.style == .handheld, frameView.slim != on else { return }
        let old = PinFrameView.insets(for: .handheld, slim: frameView.slim)
        let new = PinFrameView.insets(for: .handheld, slim: on)
        let image = frameView.imageArea.size
        let size = NSSize(width: image.width + new.left + new.right, height: image.height + new.top + new.bottom)
        let origin = NSPoint(x: frame.minX + old.left - new.left, y: frame.minY + old.bottom - new.bottom)
        frameView.slim = on
        let minImage = PinFrameView.minImageSize(for: .handheld, slim: on)
        contentAspectRatio = size
        contentMinSize = NSSize(width: minImage.width + new.left + new.right,
                                height: (minImage.width + new.left + new.right) * size.height / size.width)
        setFrame(NSRect(origin: origin, size: size), display: true)
    }

    var isSlim: Bool { frameView?.slim ?? false }

    /// Scanlines or pixel grid over the image, in the frames that have one.
    var screenEffect: Bool {
        get { frameView?.screenEffect ?? false }
        set { frameView?.screenEffect = newValue }
    }

    #if DEBUG
    /// Draws the send, copy or close control (0, 1, 2) as pressed, for snapshots.
    func pressControlForSnapshot(_ index: Int) { frameView?.pressControlForSnapshot(index) }
    #endif

    /// Shows the close badge without a pointer over the pin, for snapshots.
    func showHoverControlsForSnapshot() { closeBadge?.isHidden = false }

    func closePin() {
        orderOut(nil)
        PinWindow.open.removeAll { $0 === self }
    }

    func menu() -> NSMenu {
        let menu = NSMenu()
        let style = frameView?.style ?? .plain
        for (title, value) in [("Opacity 100%", 1.0), ("Opacity 75%", 0.75), ("Opacity 50%", 0.5)] {
            let item = menu.addItem(withTitle: title, action: #selector(setOpacity(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = value
            item.state = abs(alphaValue - value) < 0.01 ? .on : .off
        }
        menu.addItem(.separator())
        if style == .crt || style == .handheld {
            let effect = menu.addItem(withTitle: style == .crt ? "Scanlines" : "Pixel Grid", action: #selector(toggleEffectFromMenu), keyEquivalent: "")
            effect.target = self
            effect.state = screenEffect ? .on : .off
            if style == .handheld {
                let slim = menu.addItem(withTitle: "Slim Body", action: #selector(toggleSlimFromMenu), keyEquivalent: "")
                slim.target = self
                slim.state = isSlim ? .on : .off
            }
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: "Copy", action: #selector(copyImage), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Send to Herdr", action: #selector(sendToHerdr), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Close", action: #selector(closeTapped), keyEquivalent: "").target = self
        return menu
    }

    @objc private func setOpacity(_ sender: NSMenuItem) {
        if let value = sender.representedObject as? Double { alphaValue = value }
    }

    @objc private func copyImage() {
        guard let image = NSImage(contentsOf: fileURL) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image, fileURL as NSURL])
        Toast.show("Copied")
    }

    @objc private func toggleEffectFromMenu() { frameView?.onToggleEffect?() }
    @objc private func toggleSlimFromMenu() { frameView?.onToggleSlim?() }

    /// Drops the capture into the focused Herdr agent, as the preview's send button does.
    /// The pin stays open.
    @objc private func sendToHerdr() {
        if PinWindow.settings().sendAnimation {
            let source = frameView.map { convertToScreen($0.imageView.frame) } ?? frame
            SendEffect.play(from: source)
        }
        HerdrSender.send(fileURL, to: nil) { error in
            guard let error else { return Toast.show("Sent to Herdr") }
            let alert = NSAlert()
            alert.messageText = "Could not send to Herdr"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    @objc private func closeTapped() { closePin() }
}

@MainActor
final class PinImageView: NSImageView {
    weak var owner: PinWindow?
    weak var closeButton: NSButton?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { closeButton?.isHidden = false }
    override func mouseExited(with event: NSEvent) { closeButton?.isHidden = true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        layer?.borderColor = NSColor.separatorColor.cgColor
    }

    override var mouseDownCanMoveWindow: Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            owner?.closePin()
        } else {
            super.mouseDown(with: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let owner else { return }
        NSMenu.popUpContextMenu(owner.menu(), with: event, for: self)
    }
}
