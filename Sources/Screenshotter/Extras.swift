import AppKit
import Vision

/// Short message that floats near the bottom of the screen and fades out.
@MainActor
enum Toast {
    private static var panel: NSPanel?

    static func show(_ message: String) {
        panel?.orderOut(nil)
        let label = NSTextField(labelWithString: message)
        label.font = Theme.font(size: 14, weight: .semibold)
        label.textColor = Theme.palette.text?.nsColor ?? .labelColor
        label.sizeToFit()
        let size = NSSize(width: label.frame.width + 32, height: label.frame.height + 18)
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .statusBar
        p.backgroundColor = .clear
        p.isOpaque = false
        p.ignoresMouseEvents = true
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .transient]
        let box = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        box.material = .hudWindow
        box.state = .active
        box.blendingMode = .behindWindow
        box.wantsLayer = true
        box.layer?.cornerRadius = size.height / 2
        box.layer?.masksToBounds = true
        if let surface = Theme.palette.surface {
            // Themed toasts are solid, with the theme's border.
            box.state = .inactive
            box.layer?.backgroundColor = surface.nsColor.cgColor
            box.layer?.borderColor = Theme.border.cgColor
            box.layer?.borderWidth = Theme.palette.borderWidth
        }
        label.frame.origin = NSPoint(x: 16, y: 9)
        box.addSubview(label)
        p.contentView = box
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.minY + 80))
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

/// Text and QR recognition with Apple Vision, on device.
enum TextRecognizer {
    struct Result: Sendable {
        let text: String
        let codes: [String]
    }

    static func recognize(_ url: URL, joinLines: Bool = false) async -> Result {
        await Task.detached(priority: .userInitiated) {
            let handler = VNImageRequestHandler(url: url)
            let textRequest = VNRecognizeTextRequest()
            textRequest.recognitionLevel = .accurate
            textRequest.usesLanguageCorrection = true
            textRequest.automaticallyDetectsLanguage = true
            let codeRequest = VNDetectBarcodesRequest()
            try? handler.perform([textRequest, codeRequest])
            let lines = (textRequest.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            let codes = (codeRequest.results ?? []).compactMap(\.payloadStringValue)
            return Result(text: lines.joined(separator: joinLines ? " " : "\n"), codes: codes)
        }.value
    }

    /// Recognizes `url` and copies the result: text first, else QR payloads.
    @MainActor static func copyText(from url: URL, joinLines: Bool = false) {
        Task {
            let result = await recognize(url, joinLines: joinLines)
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
}

/// A capture pinned above other windows. Drag to move, scroll to change opacity,
/// right-click for options, Esc or double-click to close.
@MainActor
final class PinWindow: NSPanel {
    private static var open: [PinWindow] = []
    private let fileURL: URL

    static func pin(_ url: URL) {
        guard let image = NSImage(contentsOf: url) else { return }
        let window = PinWindow(fileURL: url, image: image)
        open.append(window)
        window.makeKeyAndOrderFront(nil)
    }

    init(fileURL: URL, image: NSImage) {
        self.fileURL = fileURL
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        var size = image.size
        let fit = min(1, screen.width * 0.5 / max(size.width, 1), screen.height * 0.5 / max(size.height, 1))
        size = NSSize(width: size.width * fit, height: size.height * fit)
        let style = Theme.palette.pinFrame
        let inset = PinFrameView.insets(for: style)
        let imageSize = size
        size = NSSize(width: size.width + inset.left + inset.right, height: size.height + inset.top + inset.bottom)
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
        level = .floating
        isMovableByWindowBackground = true
        hasShadow = true
        backgroundColor = .clear
        isOpaque = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentAspectRatio = size
        let view = PinImageView(frame: NSRect(origin: .zero, size: imageSize))
        view.image = image
        view.imageScaling = .scaleProportionallyUpOrDown
        view.autoresizingMask = [.width, .height]
        view.wantsLayer = true
        view.layer?.cornerRadius = [.plain: 12, .glass: 12, .metalBoard: 3, .crt: 10, .handheld: 5][style] ?? 12
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        view.layer?.borderWidth = style == .plain ? 1 : 0
        view.layer?.borderColor = NSColor.separatorColor.cgColor
        view.owner = self
        let frameView = PinFrameView(frame: NSRect(origin: .zero, size: size), style: style, imageView: view)
        let close = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close")!, target: self, action: #selector(closeTapped))
        close.styleAsHoverControl()
        close.toolTip = "Close (Esc)"
        close.frame = NSRect(x: 8, y: imageSize.height - 30, width: 22, height: 22)
        close.autoresizingMask = [.maxXMargin, .minYMargin]
        close.isHidden = true
        view.addSubview(close)
        view.closeButton = close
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

    func closePin() {
        orderOut(nil)
        PinWindow.open.removeAll { $0 === self }
    }

    func menu() -> NSMenu {
        let menu = NSMenu()
        for (title, value) in [("Opacity 100%", 1.0), ("Opacity 75%", 0.75), ("Opacity 50%", 0.5)] {
            let item = menu.addItem(withTitle: title, action: #selector(setOpacity(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = value
            item.state = abs(alphaValue - value) < 0.01 ? .on : .off
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Copy", action: #selector(copyImage), keyEquivalent: "").target = self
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
