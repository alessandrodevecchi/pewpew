import AppKit
import ScreenshotterCore

enum EditorTool: Int, CaseIterable {
    case arrow, rectangle, ellipse, text, highlight, pixelate, counter

    var symbol: String {
        switch self {
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .text: return "textformat"
        case .highlight: return "highlighter"
        case .pixelate: return "mosaic"
        case .counter: return "1.circle"
        }
    }

    var title: String {
        switch self {
        case .arrow: return "Arrow (A)"
        case .rectangle: return "Rectangle (R)"
        case .ellipse: return "Ellipse (O)"
        case .text: return "Text (T)"
        case .highlight: return "Highlight (H)"
        case .pixelate: return "Pixelate (B)"
        case .counter: return "Counter (N)"
        }
    }

    var key: String {
        switch self {
        case .arrow: return "a"
        case .rectangle: return "r"
        case .ellipse: return "o"
        case .text: return "t"
        case .highlight: return "h"
        case .pixelate: return "b"
        case .counter: return "n"
        }
    }
}

/// Editor for one capture: annotations plus beautify options. "Done" writes a new PNG
/// next to the original in the captures folder and hands it back.
@MainActor
final class EditorWindowController: NSWindowController, NSWindowDelegate {
    private let sourceURL: URL
    private let base: CGImage
    private let dpi: CGFloat
    private let store: CaptureStore
    private let onDone: (URL) -> Void
    private let onClose: () -> Void
    private let canvas: CanvasView
    private let toolControl = NSSegmentedControl()
    private let colorWell = NSColorWell()
    private let widthPopup = NSPopUpButton()
    private let backgroundPopup = NSPopUpButton()
    private let cornerSlider = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
    private let paddingSlider = NSSlider(value: 0.08, minValue: 0.02, maxValue: 0.25, target: nil, action: nil)
    private let shadowCheck = NSButton(checkboxWithTitle: "Shadow", target: nil, action: nil)

    init?(fileURL: URL, store: CaptureStore, onDone: @escaping (URL) -> Void, onClose: @escaping () -> Void) {
        guard let image = ImageComposer.loadImage(fileURL) else { return nil }
        self.sourceURL = fileURL
        self.base = image
        self.dpi = ImageComposer.dpi(of: fileURL)
        self.store = store
        self.onDone = onDone
        self.onClose = onClose
        self.canvas = CanvasView(base: image, pixelScale: max(1, dpi / 72))

        let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1400, height: 900)
        let pointSize = NSSize(width: CGFloat(image.width) * 72 / dpi, height: CGFloat(image.height) * 72 / dpi)
        let fit = min(1, (screen.width * 0.8) / max(pointSize.width, 1), (screen.height * 0.75) / max(pointSize.height, 1))
        let canvasSize = NSSize(width: max(560, pointSize.width * fit), height: max(320, pointSize.height * fit))

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: canvasSize.width + 32, height: canvasSize.height + 110),
            styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Edit \(fileURL.deletingPathExtension().lastPathComponent)"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 720, height: 420)
        super.init(window: window)
        window.delegate = self
        buildUI()
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func windowWillClose(_ notification: Notification) { onClose() }

    // MARK: UI

    private func buildUI() {
        toolControl.segmentCount = EditorTool.allCases.count
        toolControl.trackingMode = .selectOne
        for tool in EditorTool.allCases {
            toolControl.setImage(NSImage(systemSymbolName: tool.symbol, accessibilityDescription: tool.title), forSegment: tool.rawValue)
            toolControl.setToolTip(tool.title, forSegment: tool.rawValue)
            toolControl.setWidth(34, forSegment: tool.rawValue)
        }
        toolControl.selectedSegment = 0
        toolControl.target = self
        toolControl.action = #selector(toolChanged)

        colorWell.color = NSColor(srgbRed: RGBA.red.r, green: RGBA.red.g, blue: RGBA.red.b, alpha: 1)
        colorWell.target = self
        colorWell.action = #selector(colorChanged)
        colorWell.widthAnchor.constraint(equalToConstant: 44).isActive = true

        widthPopup.addItems(withTitles: ["Thin", "Medium", "Thick"])
        widthPopup.selectItem(at: 1)
        widthPopup.target = self
        widthPopup.action = #selector(widthChanged)

        let undo = NSButton(image: NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: "Undo")!, target: self, action: #selector(undoTapped))
        undo.toolTip = "Undo (⌘Z)"
        undo.bezelStyle = .rounded

        backgroundPopup.addItems(withTitles: BeautifyBackground.allCases.map(\.title))
        backgroundPopup.target = self
        backgroundPopup.action = #selector(beautifyChanged)
        cornerSlider.target = self
        cornerSlider.action = #selector(beautifyChanged)
        cornerSlider.toolTip = "Rounded corners"
        cornerSlider.widthAnchor.constraint(equalToConstant: 80).isActive = true
        paddingSlider.target = self
        paddingSlider.action = #selector(beautifyChanged)
        paddingSlider.toolTip = "Padding"
        paddingSlider.widthAnchor.constraint(equalToConstant: 80).isActive = true
        shadowCheck.state = .on
        shadowCheck.target = self
        shadowCheck.action = #selector(beautifyChanged)

        let copy = NSButton(title: "Copy", target: self, action: #selector(copyTapped))
        copy.keyEquivalent = "c"
        copy.keyEquivalentModifierMask = .command
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancelTapped))
        cancel.keyEquivalent = "\u{1b}"
        let done = NSButton(title: "Done", target: self, action: #selector(doneTapped))
        done.keyEquivalent = "\r"
        done.bezelColor = .controlAccentColor

        let tools = NSStackView(views: [toolControl, colorWell, widthPopup, undo])
        tools.spacing = 8
        let beautify = NSStackView(views: [
            NSTextField(labelWithString: "Background"), backgroundPopup,
            NSTextField(labelWithString: "Corners"), cornerSlider,
            NSTextField(labelWithString: "Padding"), paddingSlider, shadowCheck,
        ])
        beautify.spacing = 6
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let actions = NSStackView(views: [beautify, spacer, cancel, copy, done])
        actions.spacing = 8

        canvas.translatesAutoresizingMaskIntoConstraints = false
        let root = NSStackView(views: [tools, canvas, actions])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 10
        root.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
        root.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            root.topAnchor.constraint(equalTo: content.topAnchor),
            root.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            canvas.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            canvas.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            actions.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
        ])
        canvas.setContentHuggingPriority(.defaultLow, for: .vertical)
        window?.contentView = content
        window?.makeFirstResponder(canvas)
        canvas.onToolKey = { [weak self] tool in
            self?.toolControl.selectedSegment = tool.rawValue
            self?.toolChanged()
        }
        canvas.onUndo = { [weak self] in self?.undoTapped() }
        widthChanged()
        colorChanged()
    }

    // MARK: Actions

    @objc private func toolChanged() {
        canvas.tool = EditorTool(rawValue: toolControl.selectedSegment) ?? .arrow
        window?.makeFirstResponder(canvas)
    }

    @objc private func colorChanged() {
        let c = colorWell.color.usingColorSpace(.sRGB) ?? .red
        canvas.color = RGBA(c.redComponent, c.greenComponent, c.blueComponent, 1)
    }

    @objc private func widthChanged() {
        canvas.strokeLevel = widthPopup.indexOfSelectedItem
    }

    @objc private func undoTapped() { canvas.undo() }

    @objc private func beautifyChanged() {
        let background = BeautifyBackground.allCases[backgroundPopup.indexOfSelectedItem]
        let shorter = CGFloat(min(base.width, base.height))
        canvas.beautify = BeautifyOptions(
            background: background,
            padding: CGFloat(paddingSlider.doubleValue),
            cornerRadius: CGFloat(cornerSlider.doubleValue) * shorter * 0.08,
            shadow: shadowCheck.state == .on)
    }

    private func renderToFile() -> URL? {
        canvas.commitText()
        guard let image = ImageComposer.compose(base: base, annotations: canvas.annotations, beautify: canvas.beautify) else { return nil }
        let url = store.newCaptureURL()
        do {
            try ImageComposer.writePNG(image, to: url, dpi: dpi)
            return url
        } catch {
            NSAlert(error: error).runModal()
            return nil
        }
    }

    @objc private func copyTapped() {
        guard let url = renderToFile(), let image = NSImage(contentsOf: url) else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([image, url as NSURL])
        Toast.show("Copied")
        onDone(url)
        close()
    }

    @objc private func doneTapped() {
        guard let url = renderToFile() else { return }
        onDone(url)
        close()
    }

    @objc private func cancelTapped() { close() }
}

/// Shows the capture and turns mouse drags into annotations.
@MainActor
final class CanvasView: NSView, NSTextFieldDelegate {
    var tool: EditorTool = .arrow { didSet { commitText() } }
    var color: RGBA = .red
    var strokeLevel = 1
    var beautify = BeautifyOptions.plain { didSet { recompose() } }
    private(set) var annotations: [Annotation] = []
    var onToolKey: ((EditorTool) -> Void)?
    var onUndo: (() -> Void)?

    private let base: CGImage
    private let pixelScale: CGFloat
    private var composed: CGImage
    private var dragStart: CGPoint?
    private var dragCurrent: CGPoint?
    private var counter = 1
    private var textField: NSTextField?
    private var textPoint: CGPoint = .zero

    init(base: CGImage, pixelScale: CGFloat) {
        self.base = base
        self.pixelScale = pixelScale
        self.composed = base
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.underPageBackgroundColor.cgColor
        layer?.cornerRadius = 6
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { false }

    private var strokeWidth: CGFloat { [3, 6, 10][strokeLevel] * pixelScale }
    private var textSize: CGFloat { [18, 26, 38][strokeLevel] * pixelScale }

    /// Padding the beautify step adds around the capture, in image pixels.
    private var padding: CGFloat {
        beautify.background == .none ? 0 : (CGFloat(min(base.width, base.height)) * beautify.padding).rounded()
    }

    /// Where the composed image is drawn, and its scale from image pixels to view points.
    private var layout: (rect: CGRect, scale: CGFloat) {
        let w = CGFloat(composed.width), h = CGFloat(composed.height)
        let inset = bounds.insetBy(dx: 8, dy: 8)
        let scale = min(inset.width / w, inset.height / h)
        let size = CGSize(width: w * scale, height: h * scale)
        let origin = CGPoint(x: inset.midX - size.width / 2, y: inset.midY - size.height / 2)
        return (CGRect(origin: origin, size: size), scale)
    }

    private func imagePoint(_ viewPoint: CGPoint) -> CGPoint {
        let (rect, scale) = layout
        return CGPoint(x: (viewPoint.x - rect.minX) / scale - padding, y: (viewPoint.y - rect.minY) / scale - padding)
    }

    private func recompose() {
        composed = ImageComposer.compose(base: base, annotations: annotations, beautify: beautify) ?? base
        needsDisplay = true
    }

    func undo() {
        commitText()
        guard !annotations.isEmpty else { return }
        if case .counter = annotations.removeLast() { counter = max(1, counter - 1) }
        recompose()
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let (rect, scale) = layout
        ctx.interpolationQuality = .high
        ctx.draw(composed, in: rect)
        // The shape being dragged, drawn over the cached composition.
        if let a = pendingAnnotation() {
            ctx.saveGState()
            ctx.translateBy(x: rect.minX, y: rect.minY)
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: padding, y: padding)
            ctx.clip(to: CGRect(x: 0, y: 0, width: base.width, height: base.height))
            AnnotationRenderer.draw(a, base: base, in: ctx)
            ctx.restoreGState()
        }
    }

    private func pendingAnnotation() -> Annotation? {
        guard let s = dragStart, let e = dragCurrent else { return nil }
        return makeAnnotation(from: s, to: e)
    }

    private func makeAnnotation(from s: CGPoint, to e: CGPoint) -> Annotation? {
        let r = Annotation.rect(from: s, to: e)
        switch tool {
        case .arrow: return hypot(e.x - s.x, e.y - s.y) > 4 ? .arrow(from: s, to: e, color: color, width: strokeWidth) : nil
        case .rectangle: return r.width > 2 && r.height > 2 ? .rectangle(r, color: color, width: strokeWidth) : nil
        case .ellipse: return r.width > 2 && r.height > 2 ? .ellipse(r, color: color, width: strokeWidth) : nil
        case .highlight: return r.width > 2 && r.height > 2 ? .highlight(r, color: color) : nil
        case .pixelate: return r.width > 4 && r.height > 4 ? .pixelate(r) : nil
        case .text, .counter: return nil
        }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let p = imagePoint(convert(event.locationInWindow, from: nil))
        switch tool {
        case .counter:
            annotations.append(.counter(counter, at: p, color: color, size: textSize * 1.3))
            counter += 1
            recompose()
        case .text:
            commitText()
            beginText(at: convert(event.locationInWindow, from: nil), imagePoint: p)
        default:
            dragStart = p
            dragCurrent = p
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragStart != nil else { return }
        dragCurrent = imagePoint(convert(event.locationInWindow, from: nil))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer { dragStart = nil; dragCurrent = nil; needsDisplay = true }
        guard let s = dragStart else { return }
        let e = imagePoint(convert(event.locationInWindow, from: nil))
        if let a = makeAnnotation(from: s, to: e) {
            annotations.append(a)
            recompose()
        }
    }

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if mods == .command, event.charactersIgnoringModifiers == "z" {
            onUndo?()
            return
        }
        if mods.isEmpty, let ch = event.charactersIgnoringModifiers?.lowercased(),
           let tool = EditorTool.allCases.first(where: { $0.key == ch }) {
            onToolKey?(tool)
            return
        }
        super.keyDown(with: event)
    }

    // MARK: Text

    private func beginText(at viewPoint: CGPoint, imagePoint: CGPoint) {
        let field = NSTextField(string: "")
        field.placeholderString = "Text, then Return"
        field.font = .boldSystemFont(ofSize: max(13, textSize * layout.scale))
        field.textColor = NSColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: 1)
        field.backgroundColor = NSColor.black.withAlphaComponent(0.25)
        field.drawsBackground = true
        field.isBordered = false
        field.focusRingType = .none
        field.delegate = self
        field.target = self
        field.action = #selector(textEntered)
        field.sizeToFit()
        field.frame = NSRect(x: viewPoint.x, y: viewPoint.y, width: 260, height: field.frame.height)
        addSubview(field)
        window?.makeFirstResponder(field)
        textField = field
        textPoint = imagePoint
    }

    @objc private func textEntered() { commitText() }

    func controlTextDidEndEditing(_ obj: Notification) { commitText() }

    func commitText() {
        guard let field = textField else { return }
        textField = nil
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.removeFromSuperview()
        if !text.isEmpty {
            annotations.append(.text(text, at: textPoint, color: color, size: textSize))
            recompose()
        }
        window?.makeFirstResponder(self)
    }
}
