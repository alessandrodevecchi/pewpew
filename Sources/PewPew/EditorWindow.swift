import AppKit
import PewPewCore
import UniformTypeIdentifiers

/// How the user finished editing; the preview manager decides what follows.
enum EditorExport {
    case done, copy, dragged, send
}

/// Editor for one capture: annotations, crop and beautify. Every export writes a new PNG in
/// the captures folder; the original file stays.
@MainActor
final class EditorWindowController: NSWindowController, NSWindowDelegate {
    private let dpi: CGFloat
    private let store: CaptureStore
    private let onFinish: (URL, EditorExport) -> Void
    private let onClose: () -> Void
    private let canvas: CanvasView
    private let toolControl = ChromeToolPicker(items: EditorTool.allCases.map { .init(symbol: $0.symbol, title: $0.title) })
    private var swatches: [NSButton] = []
    private let colorWell = ColorSwatchButton()
    private let fillPopup = ChromePopUpButton()
    private let widthPopup = ChromePopUpButton()
    private let backgroundPopup = ChromePopUpButton()
    private let framePopup = ChromePopUpButton()
    private let cornerSlider = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
    private let paddingSlider = NSSlider(value: 0.08, minValue: 0.02, maxValue: 0.25, target: nil, action: nil)
    private let shadowCheck = ChromeButton(checkboxWithTitle: "Shadow", target: nil, action: nil)
    private let expandCheck = ChromeButton(checkboxWithTitle: "Grow canvas", target: nil, action: nil)
    private var dragOut: DragOutView?
    private var lastBackgroundIndex = 0
    private var deleteButton: NSButton?
    private var exported: (state: EditorState, beautify: BeautifyOptions, url: URL)?

    init?(fileURL: URL, store: CaptureStore, onFinish: @escaping (URL, EditorExport) -> Void, onClose: @escaping () -> Void) {
        guard let image = ImageComposer.loadImage(fileURL) else { return nil }
        self.dpi = ImageComposer.dpi(of: fileURL)
        self.store = store
        self.onFinish = onFinish
        self.onClose = onClose
        self.canvas = CanvasView(base: image, pixelScale: max(1, dpi / 72))

        let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1400, height: 900)
        let pointSize = NSSize(width: CGFloat(image.width) * 72 / dpi, height: CGFloat(image.height) * 72 / dpi)
        let fit = min(1, (screen.width * 0.8) / max(pointSize.width, 1), (screen.height * 0.7) / max(pointSize.height, 1))
        let canvasSize = NSSize(width: max(1058, pointSize.width * fit + 120), height: max(380, pointSize.height * fit + 120))

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: canvasSize.width + 32, height: canvasSize.height + 110),
            styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Edit \(fileURL.deletingPathExtension().lastPathComponent)"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 1090, height: 460)
        super.init(window: window)
        window.delegate = self
        buildUI()
        window.center()
        NotificationCenter.default.addObserver(self, selector: #selector(applyTheme), name: .themeChanged, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func windowWillClose(_ notification: Notification) {
        if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.orderOut(nil) }
        onClose()
    }

    // MARK: UI

    private func buildUI() {
        toolControl.selectedSegment = EditorTool.arrow.rawValue
        canvas.tool = .arrow
        toolControl.target = self
        toolControl.action = #selector(toolChanged)

        let palette = NSStackView()
        palette.spacing = 3
        for (i, color) in RGBA.presets.enumerated() {
            let b = NSButton(image: Self.swatch(color, selected: false), target: self, action: #selector(swatchTapped(_:)))
            b.isBordered = false
            b.tag = i
            b.toolTip = Self.colorNames[i]
            b.setAccessibilityLabel(Self.colorNames[i])
            b.setButtonType(.momentaryChange)
            swatches.append(b)
            palette.addArrangedSubview(b)
        }
        colorWell.onPick = { [weak self] _ in self?.colorWellChanged() }
        colorWell.toolTip = "Custom color"
        colorWell.setAccessibilityLabel("Custom color")
        palette.addArrangedSubview(colorWell)

        fillPopup.toolTip = "Fill: shape inside, text background, counter number"
        rebuildFillMenu()
        fillPopup.target = self
        fillPopup.action = #selector(fillChanged)

        fillPopup.bezelStyle = .toolbar
        widthPopup.bezelStyle = .toolbar
        widthPopup.addItems(withTitles: ["Thin", "Medium", "Thick"])
        widthPopup.selectItem(at: 1)
        widthPopup.target = self
        widthPopup.action = #selector(widthChanged)

        let undo = iconButton("arrow.uturn.backward", tip: "Undo (⌘Z)", action: #selector(undoTapped))
        let redo = iconButton("arrow.uturn.forward", tip: "Redo (⇧⌘Z)", action: #selector(redoTapped))
        let delete = iconButton("trash", tip: "Delete the selected object (⌫)", action: #selector(deleteTapped))
        delete.isEnabled = false
        deleteButton = delete
        let layers = iconButton("square.3.layers.3d", tip: "Layers: the board's images and their order", action: #selector(layersTapped(_:)))
        layers.isEnabled = false
        layersButton = layers
        let addImage = iconButton("photo.badge.plus", tip: "Add an image: pick a file, paste it (⌘V) or drag it in", action: #selector(addImageTapped))

        backgroundPopup.addItems(withTitles: BeautifyBackground.allCases.map(\.title))
        backgroundPopup.target = self
        backgroundPopup.action = #selector(backgroundChanged)
        framePopup.addItems(withTitles: BeautifyFrame.allCases.map(\.title))
        framePopup.target = self
        framePopup.action = #selector(beautifyChanged)
        framePopup.controlSize = .small
        framePopup.toolTip = "Frame: draws a pin frame around the capture"
        for control in [cornerSlider, paddingSlider] {
            control.target = self
            control.action = #selector(beautifyChanged)
            control.widthAnchor.constraint(equalToConstant: 70).isActive = true
            control.controlSize = .small
        }
        shadowCheck.controlSize = .small
        expandCheck.controlSize = .small
        shadowCheck.kind = .checkbox
        expandCheck.kind = .checkbox
        backgroundPopup.controlSize = .small
        cornerSlider.toolTip = "Rounded corners"
        paddingSlider.toolTip = "Padding"
        shadowCheck.state = .on
        shadowCheck.target = self
        shadowCheck.action = #selector(beautifyChanged)
        expandCheck.toolTip = "Add space around the capture when an object goes past its edge"
        expandCheck.target = self
        expandCheck.action = #selector(beautifyChanged)

        let drag = DragOutView { [weak self] in self?.exportURL() }
        drag.onDropped = { [weak self] url in self?.finish(url, .dragged) }
        dragOut = drag
        let copy = ChromeButton(title: "Copy", target: self, action: #selector(copyTapped))
        copy.keyEquivalent = "c"
        copy.keyEquivalentModifierMask = .command
        copy.controlSize = .large
        let cancel = ChromeButton(title: "Cancel", target: self, action: #selector(cancelTapped))
        cancel.controlSize = .large
        let done = ChromeButton(title: "Done", target: self, action: #selector(doneTapped))
        done.keyEquivalent = "\r"
        done.keyEquivalentModifierMask = .command
        done.toolTip = "Done (⌘↩)"
        done.bezelColor = .controlAccentColor
        done.controlSize = .large
        copy.kind = .push
        cancel.kind = .push
        done.kind = .primary

        let fillLabel = ChromeLabel(labelWithString: "Fill")
        fillLabel.role = .caption
        let tools = NSStackView(views: [toolControl, palette, fillLabel, fillPopup, widthPopup, undo, redo, delete, addImage, layers])
        tools.spacing = 8
        tools.setCustomSpacing(14, after: toolControl)
        tools.setCustomSpacing(14, after: palette)

        let backgroundLabel = ChromeLabel(labelWithString: "Background")
        backgroundLabel.controlSize = .small
        backgroundLabel.pointSize = NSFont.smallSystemFontSize
        backgroundLabel.role = .caption
        backgroundLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        let beautify = NSStackView(views: [
            backgroundLabel, backgroundPopup, symbolLabel("photo.artframe", tip: "Frame"), framePopup,
            symbolLabel("rectangle.roundedtop", tip: "Rounded corners"), cornerSlider,
            symbolLabel("square.dashed", tip: "Padding"), paddingSlider, shadowCheck, expandCheck,
        ])
        beautify.spacing = 6
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        var actionViews: [NSView] = [beautify, spacer, drag]
        if HerdrSender.isAvailable {
            let send = iconButton("paperplane", tip: "Send to the focused Herdr agent", action: #selector(sendTapped))
            send.isSystemTile = true
            sendButton = send
            actionViews.append(send)
        }
        actionViews += [cancel, copy, done]
        let actions = NSStackView(views: actionViews)
        actions.spacing = 8
        // Icon buttons share the height of the text buttons, so the row lines up.
        for view in actionViews where view === drag || view === sendButton || view === cancel || view === copy {
            view.heightAnchor.constraint(equalTo: done.heightAnchor).isActive = true
            if view === drag || view === sendButton {
                view.widthAnchor.constraint(equalTo: done.heightAnchor, constant: 2).isActive = true
            }
        }

        // Toolbars sit on a card in the themes; for System the cards are invisible.
        let toolsCard = ChromeCardView(views: [tools], padding: 8)
        let actionsCard = ChromeCardView(views: [actions], padding: 8)
        actionsCard.fillWidth()
        canvas.translatesAutoresizingMaskIntoConstraints = false
        let root = NSStackView(views: [toolsCard, canvas, actionsCard])
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 10
        root.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
        root.translatesAutoresizingMaskIntoConstraints = false
        let content = ChromeBackgroundView()
        content.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            root.topAnchor.constraint(equalTo: content.topAnchor),
            root.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            canvas.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            canvas.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            actionsCard.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
        ])
        canvas.setContentHuggingPriority(.defaultLow, for: .vertical)
        window?.contentView = content
        window?.makeFirstResponder(canvas)
        canvas.onToolKey = { [weak self] tool in
            self?.toolControl.selectedSegment = tool.rawValue
            self?.toolChanged()
        }
        canvas.onSelectionChanged = { [weak self] a in self?.selectionChanged(a) }
        canvas.onImagesChanged = { [weak self] in self?.imagesChanged() }
        canvas.onCancel = { [weak self] in self?.close() }
        canvas.onDone = { [weak self] in self?.doneTapped() }
        for popup in [fillPopup, widthPopup, backgroundPopup, framePopup] { popup.refreshChrome() }
        applyTheme()
    }

    /// Window frame, slider tint and swatch ring of the active theme. The controls restyle
    /// themselves; the canvas and the exported image never change with the theme.
    @objc private func applyTheme() {
        // The theme's own send glyph: Quiver looses an arrow.
        sendButton?.image = ThemeArt.sendGlyph()
        ChromeStyle.applyWindowChrome(window)
        let style = ChromeStyle.current
        for slider in [cornerSlider, paddingSlider] { slider.trackFillColor = style?.accent }
        dragOut?.updateFill()
        refreshSwatches()
    }

    private weak var sendButton: NSButton?

    private func iconButton(_ symbol: String, tip: String, action: Selector) -> ChromeButton {
        let b = ChromeButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!, target: self, action: action)
        b.toolTip = tip
        b.bezelStyle = .toolbar
        b.kind = .icon
        return b
    }

    private func symbolLabel(_ symbol: String, tip: String) -> NSImageView {
        let view = ChromeSymbolView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!)
        view.toolTip = tip
        view.refresh()
        return view
    }

    static let colorNames = ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Pink", "Black", "Gray", "White"]

    static func swatch(_ c: RGBA?, selected: Bool, size: CGFloat = 22) -> NSImage {
        let style = ChromeStyle.current
        return NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: size > 16 ? 4 : 2, dy: size > 16 ? 4 : 2))
            if let c {
                NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: c.a).setFill()
                circle.fill()
            } else {
                let slash = NSBezierPath()
                slash.move(to: CGPoint(x: rect.minX + 4, y: rect.minY + 4))
                slash.line(to: CGPoint(x: rect.maxX - 4, y: rect.maxY - 4))
                NSColor.systemRed.setStroke()
                slash.lineWidth = 1.5
                slash.stroke()
            }
            // The outline keeps black (and the empty "None") visible on a dark toolbar. Large
            // swatches sit on the toolbar card, small ones on a control face or in a menu.
            let outline: NSColor
            if let style {
                if size > 16 {
                    outline = style.isDark ? NSColor(white: 1, alpha: 0.5) : style.controlBorder
                } else {
                    outline = style.controlText.withAlphaComponent(0.5)
                }
            } else {
                outline = size > 16 ? .separatorColor : .tertiaryLabelColor
            }
            outline.setStroke()
            circle.lineWidth = 1
            circle.stroke()
            if selected {
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
                (style?.accent ?? .controlAccentColor).setStroke()
                ring.lineWidth = 2
                ring.stroke()
            }
            return true
        }
    }

    private func rebuildFillMenu() {
        fillPopup.removeAllItems()
        let menu = fillPopup.menu!
        let none = menu.addItem(withTitle: "None", action: nil, keyEquivalent: "")
        none.image = Self.swatch(nil, selected: false, size: 14)
        for c in RGBA.presets {
            let item = menu.addItem(withTitle: "", action: nil, keyEquivalent: "")
            item.image = Self.swatch(c, selected: false, size: 14)
            item.representedObject = c
        }
        menu.addItem(withTitle: "Custom…", action: nil, keyEquivalent: "")
        selectFill(canvas.style.fill)
    }

    private func selectFill(_ fill: RGBA?) {
        guard let fill else { fillPopup.selectItem(at: 0); return }
        if let i = RGBA.presets.firstIndex(of: fill) {
            fillPopup.selectItem(at: i + 1)
        } else {
            // A custom color shows as an extra item above "Custom…".
            let menu = fillPopup.menu!
            let customIndex = menu.numberOfItems - 1
            if customIndex == RGBA.presets.count + 2 { menu.removeItem(at: customIndex - 1) }
            let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
            item.image = Self.swatch(fill, selected: false, size: 14)
            item.representedObject = fill
            menu.insertItem(item, at: menu.numberOfItems - 1)
            fillPopup.selectItem(at: menu.numberOfItems - 2)
        }
    }

    private func refreshSwatches() {
        let current = canvas.style.color
        for (i, b) in swatches.enumerated() {
            b.image = Self.swatch(RGBA.presets[i], selected: RGBA.presets[i] == current)
        }
        colorWell.color = NSColor(srgbRed: current.r, green: current.g, blue: current.b, alpha: 1)
    }

    private func selectionChanged(_ a: Annotation?) {
        deleteButton?.isEnabled = a != nil || canvas.selectedImage != nil
        guard let a else { return }
        canvas.style.color = a.color
        canvas.style.fill = a.fill
        canvas.style.level = canvas.level(of: a)
        widthPopup.selectItem(at: canvas.style.level)
        selectFill(a.fill)
        refreshSwatches()
    }

    // MARK: Actions

    @objc private func toolChanged() {
        canvas.tool = EditorTool(rawValue: toolControl.selectedSegment) ?? .arrow
        window?.makeFirstResponder(canvas)
    }

    private func setColor(_ c: RGBA) {
        canvas.style.color = c
        refreshSwatches()
        canvas.applyStyleToSelection()
        window?.makeFirstResponder(canvas)
    }

    @objc private func swatchTapped(_ sender: NSButton) { setColor(RGBA.presets[sender.tag]) }

    private func colorWellChanged() {
        let c = colorWell.color.usingColorSpace(.sRGB) ?? .red
        setColor(RGBA(c.redComponent, c.greenComponent, c.blueComponent, 1))
    }

    @objc private func fillChanged() {
        let index = fillPopup.indexOfSelectedItem
        if index == 0 {
            canvas.style.fill = nil
        } else if index == fillPopup.numberOfItems - 1 {
            // Custom…: the shared color panel reports to this controller until the next pick.
            let panel = NSColorPanel.shared
            panel.setTarget(self)
            panel.setAction(#selector(fillPanelChanged(_:)))
            panel.color = canvas.style.fill.map { NSColor(srgbRed: $0.r, green: $0.g, blue: $0.b, alpha: 1) } ?? .white
            panel.orderFront(nil)
            selectFill(canvas.style.fill)
            return
        } else if let c = fillPopup.selectedItem?.representedObject as? RGBA {
            canvas.style.fill = c
        }
        canvas.applyStyleToSelection()
        window?.makeFirstResponder(canvas)
    }

    @objc private func fillPanelChanged(_ sender: NSColorPanel) {
        let c = sender.color.usingColorSpace(.sRGB) ?? .white
        let fill = RGBA(c.redComponent, c.greenComponent, c.blueComponent, 1)
        canvas.style.fill = fill
        selectFill(fill)
        canvas.applyStyleToSelection()
    }

    @objc private func widthChanged() {
        canvas.style.level = widthPopup.indexOfSelectedItem
        canvas.applyStyleToSelection()
        window?.makeFirstResponder(canvas)
    }

    @objc private func undoTapped() { canvas.undo() }
    @objc private func redoTapped() { canvas.redo() }
    @objc private func deleteTapped() { canvas.deleteSelection() }

    private weak var layersButton: NSButton?
    private var layersPopover: NSPopover?

    @objc private func layersTapped(_ sender: NSButton) {
        if let open = layersPopover, open.isShown { open.close(); return }
        let popover = NSPopover()
        popover.behavior = .semitransient
        popover.contentViewController = LayersPanel(canvas: canvas)
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
        layersPopover = popover
    }

    private func imagesChanged() {
        let several = canvas.state.images.count > 1
        layersButton?.isEnabled = several
        deleteButton?.isEnabled = canvas.selected != nil || canvas.selectedImage != nil
        if !several { layersPopover?.close() }
        (layersPopover?.contentViewController as? LayersPanel)?.reload()
    }

    @objc private func addImageTapped() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.message = "Choose images to add to the board"
        guard panel.runModal() == .OK else { return }
        canvas.addImages(CanvasView.images(from: panel.urls))
    }

    @objc private func backgroundChanged() {
        let choice = BeautifyBackground.allCases[backgroundPopup.indexOfSelectedItem]
        if choice == .custom {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.image]
            panel.message = "Choose a background image"
            guard panel.runModal() == .OK, let url = panel.url, let image = ImageComposer.loadImage(url) else {
                backgroundPopup.selectItem(at: lastBackgroundIndex)
                return
            }
            canvas.backgroundImage = image
        }
        lastBackgroundIndex = backgroundPopup.indexOfSelectedItem
        beautifyChanged()
    }

    @objc private func beautifyChanged() {
        let background = BeautifyBackground.allCases[backgroundPopup.indexOfSelectedItem]
        let shorter = canvas.cornerReference
        canvas.beautify = BeautifyOptions(
            background: background,
            padding: CGFloat(paddingSlider.doubleValue),
            cornerRadius: CGFloat(cornerSlider.doubleValue) * shorter * 0.08,
            shadow: shadowCheck.state == .on,
            autoExpand: expandCheck.state == .on,
            frame: BeautifyFrame.allCases[framePopup.indexOfSelectedItem],
            frameScale: dpi / 72)
        window?.makeFirstResponder(canvas)
    }

    /// Writes the edited image once per change and reuses the file.
    private func exportURL() -> URL? {
        if let exported, exported.state == canvas.state, exported.beautify == canvas.beautify,
           FileManager.default.fileExists(atPath: exported.url.path) {
            return exported.url
        }
        guard let composition = canvas.export() else { return nil }
        let url = store.newCaptureURL()
        do {
            try ImageComposer.writePNG(composition.image, to: url, dpi: dpi)
            exported = (canvas.state, canvas.beautify, url)
            return url
        } catch {
            NSAlert(error: error).runModal()
            return nil
        }
    }

    private func finish(_ url: URL, _ action: EditorExport) {
        onFinish(url, action)
        close()
    }

    @objc private func copyTapped() { if let url = exportURL() { finish(url, .copy) } }
    @objc private func doneTapped() { if let url = exportURL() { finish(url, .done) } }
    @objc private func sendTapped() { if let url = exportURL() { finish(url, .send) } }
    @objc private func cancelTapped() { close() }

    #if DEBUG
    func debugAddImages(_ urls: [URL]) {
        canvas.addImages(CanvasView.images(from: urls))
        cornerSlider.doubleValue = 0.5
        backgroundPopup.selectItem(at: BeautifyBackground.allCases.firstIndex(of: .ocean)!)
        beautifyChanged()
    }

    func debugExport() -> CGImage? { canvas.export()?.image }
    var debugCanvas: CanvasView { canvas }
    #endif
}

/// Swatch of the custom color; a click opens the color panel. It stands in for `NSColorWell`,
/// whose native bezel does not take the themes.
@MainActor
final class ColorSwatchButton: NSButton {
    var color: NSColor = .red { didSet { needsDisplay = true } }
    /// The user picked a color in the panel.
    var onPick: ((NSColor) -> Void)?

    init() {
        super.init(frame: .zero)
        title = ""
        isBordered = false
        setButtonType(.momentaryChange)
        target = self
        action = #selector(openPanel)
        NotificationCenter.default.addObserver(self, selector: #selector(themeChanged), name: .themeChanged, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func themeChanged() {
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }

    /// As tall as the pop-ups beside it in the themes, the size of a color well for System.
    override var intrinsicContentSize: NSSize {
        guard let style = ChromeStyle.current else { return NSSize(width: 34, height: 22) }
        return NSSize(width: 34, height: 26 + style.controlDrop)
    }

    override func draw(_ dirtyRect: NSRect) {
        let chip: NSRect
        if let style = ChromeStyle.current {
            chip = style.drawControl(in: bounds, pressed: isHighlighted).insetBy(dx: 5, dy: 5)
        } else {
            chip = bounds.insetBy(dx: 1, dy: 1)
        }
        let path = NSBezierPath(roundedRect: chip.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4)
        color.setFill()
        path.fill()
        (ChromeStyle.current == nil ? NSColor.separatorColor : NSColor(white: 0, alpha: 0.18)).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    @objc private func openPanel() {
        let panel = NSColorPanel.shared
        panel.setTarget(self)
        panel.setAction(#selector(panelChanged(_:)))
        panel.color = color
        panel.orderFront(nil)
    }

    @objc private func panelChanged(_ sender: NSColorPanel) {
        color = sender.color
        onPick?(sender.color)
    }
}

/// Grip the user drags straight into another app; it exports the edited image on the fly.
@MainActor
final class DragOutView: NSView, NSDraggingSource {
    private let provider: () -> URL?
    var onDropped: ((URL) -> Void)?
    private var url: URL?

    init(provider: @escaping () -> URL?) {
        self.provider = provider
        super.init(frame: NSRect(x: 0, y: 0, width: 34, height: 26))
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        toolTip = "Drag the edited image into any app"
        updateFill()
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        icon.frame = bounds.insetBy(dx: 7, dy: 4)
        icon.autoresizingMask = [.width, .height]
        addSubview(icon)
        updateFill()
    }

    // ChromeStyle.drawControl lays the drop shadow out in flipped coordinates, like NSButton.
    override var isFlipped: Bool { true }

    /// The same size as the editor's other icon buttons.
    override var intrinsicContentSize: NSSize {
        guard let style = ChromeStyle.current else { return NSSize(width: 34, height: 26) }
        return NSSize(width: 32, height: 26 + style.controlDrop)
    }
    private var pressed = false { didSet { needsDisplay = true } }

    required init?(coder: NSCoder) { fatalError("not used") }

    private let icon = NSImageView(image: NSImage(systemSymbolName: "hand.raised.fingers.spread", accessibilityDescription: "Drag out")!)
    private var hovering = false { didSet { updateFill() } }

    func updateFill() {
        if let style = ChromeStyle.current {
            // Themed: drawn like the editor's other icon buttons, same height and edge.
            layer?.backgroundColor = nil
            layer?.borderWidth = 0
            layer?.cornerRadius = 0
            icon.isHidden = true
            invalidateIntrinsicContentSize()
            needsDisplay = true
        } else {
            icon.isHidden = false
            invalidateIntrinsicContentSize()
            layer?.backgroundColor = SystemTile.fill(for: self, hovering: hovering)
            layer?.borderWidth = 0
            layer?.cornerRadius = SystemTile.radius
            icon.contentTintColor = SystemTile.ink
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let style = ChromeStyle.current, let symbol = icon.image else { return }
        let hover = hovering ? (style.control.blended(withFraction: 0.25, of: style.accent) ?? style.control) : nil
        let face = style.drawControl(in: bounds, fill: hover, border: nil, pressed: pressed)
        let size = symbol.size
        symbol.chromeTinted(style.controlText).draw(
            in: NSRect(x: (face.midX - size.width / 2).rounded(), y: (face.midY - size.height / 2).rounded(), width: size.width, height: size.height),
            from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateFill()
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false; pressed = false }
    override func mouseDown(with event: NSEvent) { pressed = true; NSCursor.closedHand.set() }
    override func mouseUp(with event: NSEvent) { pressed = false }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }

    override func mouseDragged(with event: NSEvent) {
        pressed = false
        guard let url = provider(), let image = PreviewPanel.thumbnail(of: url) else { return }
        self.url = url
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let thumb = PreviewPanel.thumbSize(for: image.size)
        let origin = convert(event.locationInWindow, from: nil)
        item.setDraggingFrame(NSRect(x: origin.x - thumb.width / 2, y: origin.y - thumb.height / 2, width: thumb.width, height: thumb.height), contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    // Inside the app, another editor takes the image.
    nonisolated func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .generic] : .copy
    }

    nonisolated func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        guard operation != [] else { return }
        MainActor.assumeIsolated {
            guard let url else { return }
            DispatchQueue.main.async { [weak self] in self?.onDropped?(url) }
        }
    }
}
