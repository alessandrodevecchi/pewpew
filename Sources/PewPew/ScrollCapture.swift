import AppKit
import PewPewCore
import ScreenCaptureKit

/// Scrolling capture: select an area, scroll it with the trackpad or the wheel, press Done.
///
/// While the user scrolls, the area is captured several times a second with ScreenCaptureKit
/// and `ScrollStitcher` joins the frames. PewPew never scrolls or moves the pointer itself,
/// so it needs only the Screen Recording permission it already has. Its own frame and bar
/// are left out of the frames.
@MainActor
final class ScrollCapture {
    private let url: URL
    private var completion: (@MainActor (URL?) -> Void)?
    private var selector: AreaSelector?
    private var frameWindow: NSWindow?
    private var bar: ScrollBarPanel?
    private var stitcher = ScrollStitcher()
    private var scale: CGFloat = 2
    private var running = false
    private var finishing = false
    private var previousApp: NSRunningApplication?
    #if DEBUG
    var debugLog: [String] = []
    let debugStart = Date()
    /// `--record-frames <dir>`: every frame is also written there, to replay it later
    /// with `--scroll-replay`.
    private let recordDir: URL? = {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--record-frames"), args.count > i + 1 else { return nil }
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
            .appendingPathComponent(ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-"))
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    private var recorded = 0
    private let recordQueue = DispatchQueue(label: "dev.pewpew.record-frames")
    #endif

    init(url: URL) {
        self.url = url
    }

    func start(completion: @escaping @MainActor (URL?) -> Void) {
        self.completion = completion
        previousApp = NSWorkspace.shared.frontmostApplication
        let selector = AreaSelector()
        self.selector = selector
        selector.select { [weak self] rect, screen in
            guard let self else { return }
            self.selector = nil
            // Give the focus back, so the area scrolls and looks as it did before.
            if let app = self.previousApp, app != NSRunningApplication.current { app.activate() }
            guard let rect, let screen else { return self.end(nil) }
            self.start(rect: rect, screen: screen)
        }
    }

    /// Starts capturing a known area; `start(completion:)` asks the user for it.
    func start(rect: NSRect, screen: NSScreen, completion: (@MainActor (URL?) -> Void)? = nil) {
        if let completion { self.completion = completion }
        scale = screen.backingScaleFactor
        showFrame(around: rect, on: screen)
        running = true
        Task { await self.run(rect: rect, screen: screen) }
    }

    /// Ends the capture and keeps what was joined so far.
    func finish() {
        guard running else { return }
        finishing = true
        running = false
    }

    func cancel() {
        running = false
        finishing = false
        if selector == nil && frameWindow == nil { return }
        end(nil)
    }

    // MARK: Capture loop

    private func run(rect: NSRect, screen: NSScreen) async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            guard let display = content.displays.first(where: { $0.displayID == number }) else {
                throw CocoaError(.featureUnsupported)
            }
            let ours = Set([frameWindow, bar].compactMap { $0.map { CGWindowID($0.windowNumber) } })
            let filter = SCContentFilter(display: display, excludingWindows: content.windows.filter { ours.contains($0.windowID) })
            let config = SCStreamConfiguration()
            // Display points, from the top left of the display.
            config.sourceRect = CGRect(x: rect.minX - screen.frame.minX, y: screen.frame.maxY - rect.maxY,
                                       width: rect.width, height: rect.height)
            config.width = Int((rect.width * scale).rounded())
            config.height = Int((rect.height * scale).rounded())
            config.showsCursor = false
            config.captureResolution = .best
            // The next frame is captured while this one is joined, so frames come as fast as
            // ScreenCaptureKit delivers them: the faster they come, the faster one can scroll.
            var next = Task { try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) }
            while running {
                let image = try await next.value
                guard running else { break }
                next = Task { try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) }
                #if DEBUG
                let started = Date()
                if let recordDir {
                    let file = recordDir.appendingPathComponent(String(format: "frame-%05d.png", recorded))
                    recorded += 1
                    nonisolated(unsafe) let frame = image
                    recordQueue.async { try? ImageComposer.writePNG(frame, to: file, dpi: 72) }
                }
                #endif
                let step = stitcher.add(image)
                #if DEBUG
                let ms = { (d: Date) in Int((Date().timeIntervalSince(d) * 1000).rounded()) }
                debugLog.append("t=\(ms(debugStart)) work=\(ms(started))ms \(step) height=\(stitcher.height) other=\(stitcher.otherColumnMoved) area=\(String(describing: stitcher.area)) \(ScrollStitcher.debugNote)")
                #endif
                show(step)
            }
            next.cancel()
        } catch {
            #if DEBUG
            print("scroll capture error: \(error)")
            #endif
            if running || finishing {
                Toast.show("Scrolling capture needs the Screen Recording permission")
                running = false
                finishing = false
            }
        }
        #if DEBUG
        if let recordDir {
            let log = (["scale=\(scale)"] + debugLog).joined(separator: "\n")
            recordQueue.async { try? log.write(to: recordDir.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8) }
        }
        #endif
        guard finishing, let image = stitcher.image() else { return end(nil) }
        do {
            try ImageComposer.writePNG(image, to: url, dpi: 72 * scale)
            end(url)
        } catch {
            Toast.show("Could not save the capture")
            end(nil)
        }
    }

    private func show(_ step: ScrollStitcher.Step) {
        let points = Int((CGFloat(stitcher.height) / scale).rounded())
        switch step {
        case .lost: bar?.set("Scrolled too fast: scroll back a little")
        case .full: bar?.set("Maximum height reached: \(points) pt")
        default:
            if stitcher.otherColumnMoved {
                bar?.set("\(points) pt. One column only: capture the other separately, then combine")
            } else {
                bar?.set(stitcher.height > Int(frameWindow.map { $0.frame.height * scale } ?? 0)
                    ? "\(points) pt captured" : "Scroll the area, then press Done")
            }
        }
    }

    private func end(_ result: URL?) {
        frameWindow?.orderOut(nil)
        frameWindow = nil
        bar?.orderOut(nil)
        bar = nil
        let completion = self.completion
        self.completion = nil
        completion?(result)
    }

    // MARK: Frame and bar

    private func showFrame(around rect: NSRect, on screen: NSScreen) {
        let border: CGFloat = 3
        let window = NSWindow(contentRect: rect.insetBy(dx: -border, dy: -border), styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        // Scrolling goes through to the app below.
        window.ignoresMouseEvents = true
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.contentView = ScrollFrameView(border: border)
        window.orderFrontRegardless()
        frameWindow = window

        let bar = ScrollBarPanel(done: { [weak self] in self?.finish() }, cancel: { [weak self] in self?.cancel() })
        bar.set("Scroll the area, then press Done")
        let visible = screen.visibleFrame
        let size = bar.frame.size
        var origin = NSPoint(x: rect.midX - size.width / 2, y: rect.minY - border - 10 - size.height)
        if origin.y < visible.minY { origin.y = rect.maxY + border + 10 }
        if origin.y + size.height > visible.maxY { origin.y = rect.minY + 12 }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        bar.setFrameOrigin(origin)
        bar.orderFrontRegardless()
        self.bar = bar
    }
}

/// The ring around the area being captured.
private final class ScrollFrameView: NSView {
    let border: CGFloat
    init(border: CGFloat) {
        self.border = border
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        Theme.accent.setStroke()
        let path = NSBezierPath(rect: bounds.insetBy(dx: border / 2, dy: border / 2))
        path.lineWidth = border - 1
        path.stroke()
    }
}

/// Status and buttons under the area. It never takes the focus from the app being scrolled.
private final class ScrollBarPanel: NSPanel {
    private let label = NSTextField(labelWithString: "")
    private let done: () -> Void
    private let cancelAction: () -> Void

    init(done: @escaping () -> Void, cancel: @escaping () -> Void) {
        self.done = done
        cancelAction = cancel
        super.init(contentRect: NSRect(x: 0, y: 0, width: 600, height: 44),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let effect = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: 600, height: 44))
        effect.material = .hudWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 12
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.lineBreakMode = .byTruncatingTail
        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(cancelTapped))
        let doneButton = NSButton(title: "Done", target: self, action: #selector(doneTapped))
        doneButton.keyEquivalent = "\r"
        cancelButton.keyEquivalent = "\u{1b}"
        let stack = NSStackView(views: [label, cancelButton, doneButton])
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 0, right: 8)
        stack.frame = effect.bounds
        stack.autoresizingMask = [.width, .height]
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        effect.addSubview(stack)
        contentView = effect
    }

    func set(_ text: String) {
        if label.stringValue != text { label.stringValue = text }
    }

    @objc private func doneTapped() { done() }
    @objc private func cancelTapped() { cancelAction() }
}

/// Full-screen overlays where the user drags out an area. Esc cancels.
@MainActor
final class AreaSelector {
    private var windows: [NSWindow] = []
    private var completion: ((NSRect?, NSScreen?) -> Void)?

    func select(_ completion: @escaping (NSRect?, NSScreen?) -> Void) {
        self.completion = completion
        for screen in NSScreen.screens {
            let window = SelectorWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let view = AreaSelectorView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.onDone = { [weak self, weak window] rect in
                guard let self else { return }
                let global = rect.flatMap { r in window.map { $0.convertToScreen(r) } }
                self.done(global?.integral, global == nil ? nil : screen)
            }
            window.contentView = view
            window.setFrame(screen.frame, display: false)
            windows.append(window)
        }
        NSApp.activate()
        for window in windows { window.orderFrontRegardless() }
        let mouse = NSEvent.mouseLocation
        let first = windows.first { NSMouseInRect(mouse, $0.frame, false) } ?? windows.first
        first?.makeKey()
        first.map { $0.makeFirstResponder($0.contentView) }
    }

    private func done(_ rect: NSRect?, _ screen: NSScreen?) {
        for window in windows { window.orderOut(nil) }
        windows = []
        let completion = self.completion
        self.completion = nil
        completion?(rect, screen)
    }
}

private final class SelectorWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

private final class AreaSelectorView: NSView {
    var onDone: ((NSRect?) -> Void)?
    private var start: NSPoint?
    private var current: NSPoint?

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    private var selection: NSRect? {
        guard let start, let current else { return nil }
        return NSRect(x: min(start.x, current.x), y: min(start.y, current.y),
                      width: abs(current.x - start.x), height: abs(current.y - start.y))
    }

    override func draw(_ dirtyRect: NSRect) {
        let shade = NSBezierPath(rect: bounds)
        if let r = selection {
            shade.append(NSBezierPath(rect: r))
            shade.windingRule = .evenOdd
        }
        NSColor.black.withAlphaComponent(0.25).setFill()
        shade.fill()
        if let r = selection {
            NSColor.white.setStroke()
            NSBezierPath(rect: r.insetBy(dx: -0.5, dy: -0.5)).stroke()
        } else {
            let text = NSAttributedString(string: "Drag over the area to scroll. Esc cancels.", attributes: [
                .font: NSFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: NSColor.white,
            ])
            let size = text.size()
            text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
        }
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        current = start
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        current = NSPoint(x: min(max(p.x, 0), bounds.maxX), y: min(max(p.y, 0), bounds.maxY))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let r = selection, r.width >= 20, r.height >= 20 else {
            start = nil
            current = nil
            needsDisplay = true
            return
        }
        onDone?(r)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onDone?(nil) } else { super.keyDown(with: event) }
    }
}
