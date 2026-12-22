import AppKit
import PewPewCore

/// The board's images, top layer first: click a row to select, buttons restack or remove.
@MainActor
final class LayersPanel: NSViewController {
    private let canvas: CanvasView
    private let stack = NSStackView()

    init(canvas: CanvasView) {
        self.canvas = canvas
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        view = stack
        reload()
    }

    func reload() {
        guard isViewLoaded else { return }
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let images = canvas.state.images
        for (index, layer) in images.enumerated().reversed() {
            let number = canvas.imageNumbers[layer.id] ?? index + 1
            stack.addArrangedSubview(row(layer, number: number, isTop: index == images.count - 1, isBottom: index == 0))
        }
    }

    private func row(_ layer: ImageLayer, number: Int, isTop: Bool, isBottom: Bool) -> NSView {
        let thumb = NSImageView()
        if let image = layer.croppedImage {
            thumb.image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        }
        thumb.imageScaling = .scaleProportionallyUpOrDown
        thumb.widthAnchor.constraint(equalToConstant: 64).isActive = true
        thumb.heightAnchor.constraint(equalToConstant: 36).isActive = true
        let size = layer.frame.size
        let label = NSTextField(labelWithString: "Image \(number)  \(Int(size.width))×\(Int(size.height))")
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        let up = button("chevron.up", "Bring forward (⌘])", #selector(forward(_:)), layer, enabled: !isTop)
        let down = button("chevron.down", "Send backward (⌘[)", #selector(backward(_:)), layer, enabled: !isBottom)
        let remove = button("xmark", "Remove the image", #selector(remove(_:)), layer, enabled: true)
        let row = LayerRow(views: [thumb, label, up, down, remove])
        row.spacing = 6
        row.edgeInsets = NSEdgeInsets(top: 3, left: 4, bottom: 3, right: 4)
        row.widthAnchor.constraint(equalToConstant: 300).isActive = true
        row.setCustomSpacing(12, after: label)
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        row.wantsLayer = true
        row.layer?.cornerRadius = 6
        if canvas.selectedImage?.id == layer.id {
            row.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.25).cgColor
        }
        row.onClick = { [weak self] in self?.canvas.selectImage(layer.id) }
        return row
    }

    private func button(_ symbol: String, _ tip: String, _ action: Selector, _ layer: ImageLayer, enabled: Bool) -> NSButton {
        let b = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: tip)!, target: self, action: action)
        b.bezelStyle = .accessoryBarAction
        b.isBordered = false
        b.toolTip = tip
        b.isEnabled = enabled
        b.identifier = NSUserInterfaceItemIdentifier(layer.id.uuidString)
        return b
    }

    private func act(_ sender: NSButton, _ change: () -> Void) {
        guard let raw = sender.identifier?.rawValue, let id = UUID(uuidString: raw) else { return }
        canvas.selectImage(id)
        change()
    }

    @objc private func forward(_ sender: NSButton) { act(sender) { canvas.reorderImage(.forward) } }
    @objc private func backward(_ sender: NSButton) { act(sender) { canvas.reorderImage(.backward) } }
    @objc private func remove(_ sender: NSButton) { act(sender) { canvas.deleteSelection() } }
}

/// A row that selects its image when clicked outside its buttons.
private final class LayerRow: NSStackView {
    var onClick: (() -> Void)?
    override func mouseDown(with event: NSEvent) { onClick?() }
}
