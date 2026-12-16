import AppKit
import PewPewCore

/// Menu item that keeps a global shortcut apart from its title. The native menu shows them
/// joined, as before; the themed panel right-aligns the shortcut.
@MainActor
final class ChromeMenuItem: NSMenuItem {
    private(set) var plainTitle: String?
    private(set) var shortcut: String?

    convenience init(_ title: String, shortcut: String?, action: Selector?, target: AnyObject?) {
        self.init(title: shortcut.map { "\(title)  \($0)" } ?? title, action: action, keyEquivalent: "")
        self.plainTitle = title
        self.shortcut = shortcut
        self.target = target
    }
}

extension NSMenuItem {
    @MainActor var chromeTitle: String { (self as? ChromeMenuItem)?.plainTitle ?? title }

    /// The global shortcut, or the key equivalent written the way menus show it.
    @MainActor var chromeShortcut: String? {
        if let shortcut = (self as? ChromeMenuItem)?.shortcut { return shortcut }
        guard !keyEquivalent.isEmpty else { return nil }
        var s = ""
        if keyEquivalentModifierMask.contains(.control) { s += "⌃" }
        if keyEquivalentModifierMask.contains(.option) { s += "⌥" }
        if keyEquivalentModifierMask.contains(.shift) { s += "⇧" }
        if keyEquivalentModifierMask.contains(.command) { s += "⌘" }
        return s + keyEquivalent.uppercased()
    }

    @MainActor var chromeSelectable: Bool { !isSeparatorItem && action != nil && isEnabled }
}

/// One row of the themed menu.
@MainActor
final class ChromeMenuRow: NSView {
    let item: NSMenuItem
    private let style: ChromeStyle
    var onPress: (() -> Void)?
    var isHighlighted = false { didSet { if oldValue != isHighlighted { needsDisplay = true } } }

    init(item: NSMenuItem, style: ChromeStyle) {
        self.item = item
        self.style = style
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    static func height(_ style: ChromeStyle) -> CGFloat {
        switch style.theme {
        case .tracer: return 29
        case .pewpew: return 30
        default: return 28
        }
    }

    private var inset: CGFloat { style.theme == .quiver || style.theme == .nock ? 10 : 8 }

    private func strings(highlighted: Bool) -> (title: NSAttributedString, shortcut: NSAttributedString?) {
        if !item.chromeSelectable {
            return (style.headingString(item.chromeTitle, size: 10.5), nil)
        }
        let strong = highlighted && (style.theme == .tracer || style.theme == .pewpew)
        let font = style.font(style.menuFontSize, strong ? .bold : .regular)
        let title = NSAttributedString(string: item.chromeTitle, attributes: [
            .font: font, .foregroundColor: highlighted ? style.onAccent : style.text,
        ])
        let shortcut = item.chromeShortcut.map {
            NSAttributedString(string: $0, attributes: [
                .font: NSFont.systemFont(ofSize: style.menuFontSize, weight: strong ? .bold : .regular),
                .foregroundColor: highlighted ? style.onAccent : style.secondary,
            ])
        }
        return (title, shortcut)
    }

    var fittingWidth: CGFloat {
        let s = strings(highlighted: true)
        let indent = CGFloat(item.indentationLevel) * 10
        return inset * 2 + indent + ceil(s.title.size().width) + (s.shortcut.map { ceil($0.size().width) + 36 } ?? 0)
    }

    override func draw(_ dirtyRect: NSRect) {
        let highlighted = isHighlighted && item.chromeSelectable
        if highlighted {
            style.accent.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: style.rowRadius, yRadius: style.rowRadius).fill()
        }
        let s = strings(highlighted: highlighted)
        let indent = CGFloat(item.indentationLevel) * 10
        let titleSize = s.title.size()
        var titleRect = NSRect(x: inset + indent, y: ((bounds.height - titleSize.height) / 2).rounded(),
                               width: bounds.width - inset * 2 - indent, height: titleSize.height)
        if let shortcut = s.shortcut {
            let size = shortcut.size()
            shortcut.draw(at: NSPoint(x: bounds.maxX - inset - size.width, y: ((bounds.height - size.height) / 2).rounded()))
            titleRect.size.width -= size.width + 12
        }
        s.title.draw(with: titleRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    // Accessibility: each row is a menu item that VoiceOver can press.
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { item.chromeSelectable ? .menuItem : .staticText }
    override func accessibilityLabel() -> String? {
        item.chromeShortcut.map { "\(item.chromeTitle), \($0)" } ?? item.chromeTitle
    }
    override func isAccessibilityEnabled() -> Bool { item.chromeSelectable }
    override func accessibilityPerformPress() -> Bool {
        guard item.chromeSelectable else { return false }
        onPress?()
        return true
    }
}

/// The themed menu: a card with the theme's mark, the rows of an `NSMenu` and its shadow.
/// It only draws and tracks; `ChromeMenuPanel` puts it on screen.
@MainActor
final class ChromeMenuView: NSView {
    /// Space around the card for the shadow.
    static let margin = NSEdgeInsets(top: 8, left: 30, bottom: 36, right: 30)

    private let style: ChromeStyle
    private(set) var rows: [ChromeMenuRow] = []
    private var cardRect = NSRect.zero
    private var separators: [NSRect] = []
    var onPick: ((NSMenuItem) -> Void)?
    var onCancel: (() -> Void)?

    var highlightedIndex: Int? {
        didSet {
            for (i, row) in rows.enumerated() { row.isHighlighted = i == highlightedIndex }
            if let highlightedIndex, highlightedIndex != oldValue {
                NSAccessibility.post(element: rows[highlightedIndex], notification: .focusedUIElementChanged)
            }
        }
    }

    init(menu: NSMenu, style: ChromeStyle) {
        self.style = style
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.menu)
        setAccessibilityLabel("PewPew")
        build(menu)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func build(_ menu: NSMenu) {
        let pad: CGFloat = 6 + (style.cardBorderWidth > 1 ? style.cardBorderWidth - 1 : 0)
        let headerHeight: CGFloat = 40
        rows = menu.items.filter { !$0.isSeparatorItem && !$0.isHidden }.map { ChromeMenuRow(item: $0, style: style) }
        let width = max(264, (rows.map(\.fittingWidth).max() ?? 0) + pad * 2).rounded(.up)
        let m = Self.margin

        // Header: mark, wordmark and the app name.
        let mark = NSImageView(image: ChromeMark.image(style.theme, size: 24))
        mark.setAccessibilityElement(false)
        let name = NSTextField(labelWithAttributedString: style.titleString(16))
        name.setAccessibilityElement(false)
        let app = NSTextField(labelWithAttributedString: style.headingString("PewPew", size: 10))
        app.setAccessibilityElement(false)
        // In the PewPew theme the wordmark already is the app name.
        app.isHidden = style.theme == .pewpew

        var y = pad
        let rowHeight = ChromeMenuRow.height(style)
        let gap: CGFloat = style.theme == .quiver || style.theme == .nock ? 1 : 2
        let separatorSpace = style.separatorWidth + (style.theme == .pewpew ? 6 : 8)
        let separatorInset: CGFloat = style.theme == .quiver || style.theme == .nock ? 10 : 0

        mark.frame = NSRect(x: pad + 6, y: y + (headerHeight - 26) / 2 - 1, width: mark.image!.size.width, height: mark.image!.size.height)
        let nameSize = name.fittingSize
        name.frame = NSRect(x: mark.frame.maxX + 6, y: y + (headerHeight - nameSize.height) / 2 - 2, width: nameSize.width + 8, height: nameSize.height + 4)
        let appSize = app.fittingSize
        app.frame = NSRect(x: width - pad - 8 - appSize.width, y: y + (headerHeight - appSize.height) / 2 - 1, width: appSize.width, height: appSize.height)
        y += headerHeight - 4
        separators.append(NSRect(x: pad + separatorInset, y: y + (separatorSpace - style.separatorWidth) / 2, width: width - (pad + separatorInset) * 2, height: style.separatorWidth))
        y += separatorSpace

        var rowIndex = 0
        var previousWasSeparator = true
        for item in menu.items where !item.isHidden {
            if item.isSeparatorItem {
                if !previousWasSeparator {
                    separators.append(NSRect(x: pad + separatorInset, y: y + (separatorSpace - style.separatorWidth) / 2 - gap / 2,
                                             width: width - (pad + separatorInset) * 2, height: style.separatorWidth))
                    y += separatorSpace - gap
                }
                previousWasSeparator = true
                continue
            }
            previousWasSeparator = false
            let row = rows[rowIndex]
            rowIndex += 1
            let height = item.chromeSelectable ? rowHeight : rowHeight - 6
            row.frame = NSRect(x: pad, y: y, width: width - pad * 2, height: height)
            row.onPress = { [weak self, weak row] in
                guard let self, let row else { return }
                self.onPick?(row.item)
            }
            y += height + gap
        }
        let height = y - gap + pad

        cardRect = NSRect(x: m.left, y: m.top, width: width, height: height)
        setFrameSize(NSSize(width: width + m.left + m.right, height: height + m.top + m.bottom))

        if style.theme == .nock {
            // Glass, as the native menu: blur what is behind, tinted by the card color.
            let glass = NSVisualEffectView(frame: cardRect)
            glass.material = .menu
            glass.blendingMode = .behindWindow
            glass.state = .active
            glass.maskImage = Self.mask(radius: style.cardRadius)
            addSubview(glass)
        }
        let face = ChromeMenuFace(frame: cardRect, style: style, separators: separators)
        addSubview(face)
        for view in [mark, name, app] + rows { face.addSubview(view) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    private static func mask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    /// Top-left corner of the card inside this view, in the view's flipped coordinates.
    var cardOrigin: NSPoint { cardRect.origin }
    var cardSize: NSSize { cardRect.size }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let path = NSBezierPath(roundedRect: cardRect, xRadius: style.cardRadius, yRadius: style.cardRadius)
        ctx.saveGState()
        // Only the shadow: keep the card's inside clear, so a translucent card stays clean.
        let outside = NSBezierPath(rect: bounds)
        outside.append(path)
        outside.windingRule = .evenOdd
        outside.addClip()
        switch style.menuShadow {
        case .soft(let color):
            ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color.cgColor)
            NSColor.black.setFill()
            path.fill()
        case .glow(let color):
            ctx.setShadow(offset: .zero, blur: 26, color: color.cgColor)
            NSColor.black.setFill()
            path.fill()
        case .hard(let color):
            color.setFill()
            NSBezierPath(roundedRect: cardRect.offsetBy(dx: 6, dy: 6), xRadius: style.cardRadius, yRadius: style.cardRadius).fill()
        }
        ctx.restoreGState()
    }

    // MARK: Mouse and keyboard

    private func index(at event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        return rows.firstIndex { $0.item.chromeSelectable && $0.convert($0.bounds, to: self).contains(point) }
    }

    override func mouseMoved(with event: NSEvent) { highlightedIndex = index(at: event) }
    override func mouseDragged(with event: NSEvent) { highlightedIndex = index(at: event) }
    override func mouseExited(with event: NSEvent) { highlightedIndex = nil }
    override func mouseDown(with event: NSEvent) { highlightedIndex = index(at: event) }

    override func mouseUp(with event: NSEvent) {
        if let i = index(at: event) { onPick?(rows[i].item) }
    }

    /// Moves the highlight to the next selectable row, wrapping around.
    func moveHighlight(_ step: Int) {
        let selectable = rows.indices.filter { rows[$0].item.chromeSelectable }
        guard !selectable.isEmpty else { return }
        guard let current = highlightedIndex, let position = selectable.firstIndex(of: current) else {
            highlightedIndex = step > 0 ? selectable.first : selectable.last
            return
        }
        highlightedIndex = selectable[(position + step + selectable.count) % selectable.count]
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 125: moveHighlight(1)
        case 126: moveHighlight(-1)
        case 36, 76, 49:
            if let highlightedIndex { onPick?(rows[highlightedIndex].item) }
        case 53: onCancel?()
        default:
            if !performKeyEquivalent(with: event) { super.keyDown(with: event) }
        }
    }

    /// `⌘,` and `⌘Q` work while the panel is open, as in a menu.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard let typed = event.charactersIgnoringModifiers?.lowercased(), !typed.isEmpty else { return false }
        for row in rows where row.item.chromeSelectable && !row.item.keyEquivalent.isEmpty {
            if row.item.keyEquivalent.lowercased() == typed, row.item.keyEquivalentModifierMask.intersection([.command, .option, .control, .shift]) == flags {
                onPick?(row.item)
                return true
            }
        }
        return false
    }

    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// The card itself: fill, border and separators, above the glass.
@MainActor
private final class ChromeMenuFace: NSView {
    private let style: ChromeStyle
    private let separators: [NSRect]

    init(frame: NSRect, style: ChromeStyle, separators: [NSRect]) {
        self.style = style
        self.separators = separators
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        style.drawCard(in: bounds)
        style.separator.setFill()
        for rect in separators { rect.fill(using: .sourceOver) }
    }
}

/// The themed replacement for the status item's menu: a borderless panel under the menu
/// bar icon, built from the same `NSMenu` the System theme shows.
@MainActor
final class ChromeMenuPanel: NSPanel {
    private(set) static var current: ChromeMenuPanel?
    private static var closedAt: TimeInterval = 0

    static var isOpen: Bool { current != nil }

    /// Opens the panel under `button`, or closes it when it is open.
    static func toggle(menu: NSMenu, style: ChromeStyle, button: NSStatusBarButton) {
        if let current {
            current.dismiss()
            return
        }
        // The click that closed the panel (it lost key) must not open it again.
        guard ProcessInfo.processInfo.systemUptime - closedAt > 0.25 else { return }
        let panel = ChromeMenuPanel(menu: menu, style: style, button: button)
        current = panel
        button.highlight(true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(panel.menuView)
    }

    static func closeCurrent() { current?.dismiss() }

    let menuView: ChromeMenuView
    private weak var button: NSStatusBarButton?
    private var monitors: [Any] = []

    private init(menu: NSMenu, style: ChromeStyle, button: NSStatusBarButton) {
        menuView = ChromeMenuView(menu: menu, style: style)
        self.button = button
        super.init(contentRect: NSRect(origin: .zero, size: menuView.frame.size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .popUpMenu
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary]
        appearance = style.theme == .nock ? nil : NSAppearance(named: style.isDark ? .darkAqua : .aqua)
        contentView = menuView
        setAccessibilityRole(.popover)

        menuView.onCancel = { [weak self] in self?.dismiss() }
        menuView.onPick = { [weak self] item in
            self?.dismiss()
            // After the panel is gone, as a menu does.
            DispatchQueue.main.async {
                if let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
            }
        }
        position(under: button)

        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] event in
            let window = event.window
            MainActor.assumeIsolated {
                guard let self, window !== self, window !== self.button?.window else { return }
                self.dismiss()
            }
            return event
        }) { monitors.append(monitor) }
    }

    override var canBecomeKey: Bool { true }

    private func position(under button: NSStatusBarButton) {
        guard let buttonWindow = button.window else { return }
        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let card = menuView.cardSize
        let origin = menuView.cardOrigin
        var cardX = anchor.minX
        if let screen = buttonWindow.screen ?? NSScreen.main {
            cardX = max(screen.visibleFrame.minX + 8, min(cardX, screen.visibleFrame.maxX - card.width - 8))
        }
        // Just under the menu bar, whatever the button's own height.
        let cardTop = min(anchor.minY, buttonWindow.frame.minY) - 4
        setFrameOrigin(NSPoint(x: cardX - origin.x, y: cardTop + origin.y - frame.height))
    }

    override func resignKey() {
        super.resignKey()
        dismiss()
    }

    func dismiss() {
        guard ChromeMenuPanel.current === self else { return }
        ChromeMenuPanel.current = nil
        ChromeMenuPanel.closedAt = ProcessInfo.processInfo.systemUptime
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        button?.highlight(false)
        orderOut(nil)
    }
}
