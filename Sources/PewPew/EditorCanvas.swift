import AppKit
import PewPewCore
import UniformTypeIdentifiers

enum EditorTool: Int, CaseIterable {
    case select, crop, arrow, line, rectangle, ellipse, text, highlight, pixelate, counter

    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .crop: return "crop"
        case .arrow: return "arrow.up.right"
        case .line: return "line.diagonal"
        case .rectangle: return "rectangle"
        case .ellipse: return "circle"
        case .text: return "character.textbox"
        case .highlight: return "highlighter"
        case .pixelate: return "mosaic"
        case .counter: return "1.circle"
        }
    }

    var title: String {
        switch self {
        case .select: return "Select and move (V)"
        case .crop: return "Crop (C)"
        case .arrow: return "Arrow (A)"
        case .line: return "Line (L)"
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
        case .select: return "v"
        case .crop: return "c"
        case .arrow: return "a"
        case .line: return "l"
        case .rectangle: return "r"
        case .ellipse: return "o"
        case .text: return "t"
        case .highlight: return "h"
        case .pixelate: return "b"
        case .counter: return "n"
        }
    }
}

/// Everything undo restores.
struct EditorState: Equatable {
    /// The board's images, bottom to top. The capture the editor opened is the first.
    var images: [ImageLayer]
    var annotations: [Annotation]
}

enum ImageOrder: Int {
    case forward, backward, front, back
}

/// Style for new annotations, and for the selected one when it changes.
struct EditorStyle {
    var color: RGBA = .red
    var fill: RGBA? = nil
    var level = 1
}

/// Shows the capture and keeps annotations as objects: draw, select, move, reshape,
/// recolor and delete them until export.
@MainActor
final class CanvasView: NSView, NSTextFieldDelegate {
    // MARK: Inputs

    var tool: EditorTool = .arrow {
        didSet {
            commitText()
            if tool == .crop { selection = nil }
            invalidateLayer()
        }
    }
    var style = EditorStyle()
    var beautify = BeautifyOptions.plain { didSet { invalidateLayer() } }
    var backgroundImage: CGImage? { didSet { invalidateLayer() } }

    var onToolKey: ((EditorTool) -> Void)?
    var onSelectionChanged: ((Annotation?) -> Void)?
    var onCancel: (() -> Void)?
    var onDone: (() -> Void)?
    /// Images were added, removed, restacked or selected.
    var onImagesChanged: (() -> Void)?

    // MARK: State

    let base: CGImage
    private let pixelScale: CGFloat
    private(set) var state: EditorState {
        didSet {
            if oldValue.images.map(\.id) != state.images.map(\.id) || oldValue.images.map(\.crop) != state.images.map(\.crop) {
                onImagesChanged?()
            }
        }
    }
    private var undoStack: [EditorState] = []
    private var redoStack: [EditorState] = []
    private(set) var selection: UUID? {
        didSet {
            if selection != nil { imageSelection = nil }
            if oldValue != selection { onSelectionChanged?(selected) }
        }
    }
    /// The selected image; only selectable when the board holds more than one.
    private(set) var imageSelection: UUID? {
        didSet {
            if imageSelection != nil { selection = nil }
            if oldValue != imageSelection { onSelectionChanged?(selected); onImagesChanged?() }
        }
    }
    /// Names for the layers panel, in the order images were added; they survive restacking.
    private(set) var imageNumbers: [UUID: Int] = [:]
    /// The image the crop tool works on.
    private var activeImageID: UUID?
    /// While an image moves, the view keeps its scale and the board origin stays put on screen.
    private var pinned: (scale: CGFloat, origin: CGPoint)?
    private var dropTargeted = false { didSet { needsDisplay = true } }

    private enum Drag {
        case draw(start: CGPoint, current: CGPoint)
        case move(id: UUID, last: CGPoint)
        case handle(id: UUID, index: Int)
        case crop(id: UUID, handle: Int, start: CGPoint, original: CGRect)
        case moveImage(id: UUID, start: CGPoint, original: CGPoint)
        case resizeImage(id: UUID, corner: Int, anchor: CGPoint, aspect: CGFloat)
    }
    /// Guides of the image being moved or resized, in board pixels.
    private var guides: [BoardGuide] = []
    private var drag: Drag?
    private var dragSnapshot: EditorState?
    /// Layout kept still while dragging, so a growing canvas does not move under the pointer.
    private var frozenLayout: Layout?

    private var textField: NSTextField?
    private var textOrigin: CGPoint = .zero
    private var editingID: UUID?

    private struct LayerKey: Equatable {
        var images: [ImageLayer]
        var insets: EdgeInsets
        var beautify: BeautifyOptions
        var cropMode: Bool
        var backgroundID: ObjectIdentifier?
    }
    private var layerCache: (key: LayerKey, layer: Composition)?

    private struct Layout {
        var layer: Composition
        var rect: CGRect   // where the layer is drawn, in view points
        var scale: CGFloat // view points per image pixel
    }

    init(base: CGImage, pixelScale: CGFloat) {
        self.base = base
        self.pixelScale = pixelScale
        self.state = EditorState(images: [ImageLayer(image: base)], annotations: [])
        super.init(frame: .zero)
        registerForDraggedTypes([.fileURL, .png, .tiff])
        imageNumbers[state.images[0].id] = 1
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.underPageBackgroundColor.cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        layer?.backgroundColor = NSColor.underPageBackgroundColor.cgColor
        needsDisplay = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { false }

    var strokeWidth: CGFloat { [3, 6, 10][style.level] * pixelScale }
    var textSize: CGFloat { [18, 26, 38][style.level] * pixelScale }

    var selected: Annotation? { state.annotations.first { $0.id == selection } }
    var selectedImage: ImageLayer? { state.images.first { $0.id == imageSelection } }

    /// Shorter side of the first image, which sizes the rounded corners of every image.
    var cornerReference: CGFloat {
        guard let f = state.images.first?.frame else { return 0 }
        return min(f.width, f.height)
    }

    private var cropLayer: ImageLayer? {
        state.images.first { $0.id == activeImageID } ?? state.images.first
    }

    private func imageIndex(_ id: UUID) -> Int? { state.images.firstIndex { $0.id == id } }

    // MARK: Layout

    private func invalidateLayer() { needsDisplay = true }

    /// Annotations including the shape being drawn, used for canvas growth.
    private var liveAnnotations: [Annotation] {
        var list = state.annotations
        if let p = pendingAnnotation() { list.append(p) }
        return list
    }

    private func currentLayout() -> Layout? {
        if let frozenLayout { return frozenLayout }
        let cropMode = tool == .crop
        var layers = state.images
        // The image being cropped shows whole.
        if cropMode, let target = cropLayer, let i = layers.firstIndex(where: { $0.id == target.id }) {
            layers[i].crop = ImageComposer.fullRect(layers[i].image)
        }
        let options = cropMode ? BeautifyOptions.plain : beautify
        let insets = cropMode ? EdgeInsets.zero
            : ImageComposer.insets(board: ImageComposer.board(layers), annotations: liveAnnotations, beautify: options)
        let key = LayerKey(images: layers, insets: insets, beautify: options, cropMode: cropMode,
                           backgroundID: backgroundImage.map { ObjectIdentifier($0) })
        let layer: Composition
        if let cache = layerCache, cache.key == key {
            layer = cache.layer
        } else {
            guard let made = ImageComposer.layer(layers: layers, insets: insets, beautify: options,
                                                 backgroundImage: backgroundImage) else { return nil }
            layerCache = (key, made)
            layer = made
        }
        let w = CGFloat(layer.image.width), h = CGFloat(layer.image.height)
        if let pinned {
            let rect = CGRect(x: pinned.origin.x - layer.offset.x * pinned.scale, y: pinned.origin.y - layer.offset.y * pinned.scale,
                              width: w * pinned.scale, height: h * pinned.scale)
            return Layout(layer: layer, rect: rect, scale: pinned.scale)
        }
        let inset = bounds.insetBy(dx: 12, dy: 12)
        let scale = min(inset.width / w, inset.height / h)
        let size = CGSize(width: w * scale, height: h * scale)
        let rect = CGRect(x: inset.midX - size.width / 2, y: inset.midY - size.height / 2, width: size.width, height: size.height)
        return Layout(layer: layer, rect: rect, scale: scale)
    }

    private func docPoint(_ v: CGPoint, _ l: Layout) -> CGPoint {
        CGPoint(x: (v.x - l.rect.minX) / l.scale - l.layer.offset.x, y: (v.y - l.rect.minY) / l.scale - l.layer.offset.y)
    }

    private func viewPoint(_ d: CGPoint, _ l: Layout) -> CGPoint {
        CGPoint(x: l.rect.minX + (d.x + l.layer.offset.x) * l.scale, y: l.rect.minY + (d.y + l.layer.offset.y) * l.scale)
    }

    private func viewRect(_ r: CGRect, _ l: Layout) -> CGRect {
        let o = viewPoint(r.origin, l)
        return CGRect(x: o.x, y: o.y, width: r.width * l.scale, height: r.height * l.scale)
    }

    // MARK: History

    private func mutate(_ change: (inout EditorState) -> Void) {
        var next = state
        change(&next)
        guard next != state else { return }
        undoStack.append(state)
        redoStack.removeAll()
        state = next
        needsDisplay = true
    }

    func undo() {
        commitText()
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(state)
        state = previous
        if selected == nil { selection = nil }
        if selectedImage == nil { imageSelection = nil }
        needsDisplay = true
    }

    func redo() {
        commitText()
        guard let next = redoStack.popLast() else { return }
        undoStack.append(state)
        state = next
        if selected == nil { selection = nil }
        if selectedImage == nil { imageSelection = nil }
        needsDisplay = true
    }

    func deleteSelection() {
        if let id = imageSelection, state.images.count > 1 {
            mutate { $0.images.removeAll { $0.id == id } }
            imageSelection = nil
            return
        }
        guard let id = selection else { return }
        mutate { $0.annotations.removeAll { $0.id == id } }
        selection = nil
    }

    /// Applies the current style to the selected annotation.
    func applyStyleToSelection() {
        guard let id = selection else { return }
        let style = self.style, stroke = strokeWidth, text = textSize
        mutate { s in
            guard let i = s.annotations.firstIndex(where: { $0.id == id }) else { return }
            var a = s.annotations[i]
            a.color = style.color
            a.fill = style.fill
            switch a.kind {
            case .arrow, .line, .rectangle, .ellipse: a.width = stroke
            case .text: a.size = text
            case .counter: a.size = text * 1.3
            case .highlight, .pixelate: break
            }
            s.annotations[i] = a
        }
    }

    /// The level (0...2) that best matches an annotation's size, for the toolbar.
    func level(of a: Annotation) -> Int {
        let value: CGFloat, steps: [CGFloat]
        switch a.kind {
        case .text: value = a.size; steps = [18, 26, 38]
        case .counter: value = a.size / 1.3; steps = [18, 26, 38]
        default: value = a.width; steps = [3, 6, 10]
        }
        let px = value / pixelScale
        return steps.indices.min { abs(steps[$0] - px) < abs(steps[$1] - px) } ?? 1
    }

    func export() -> Composition? {
        commitText()
        return ImageComposer.compose(layers: state.images, annotations: state.annotations,
                                     beautify: beautify, backgroundImage: backgroundImage)
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let l = currentLayout() else { return }
        if beautify.background == .transparent || state.images.count > 1
            || (tool != .crop && !beautify.background.hasPadding && beautify.autoExpand) {
            Self.checkerColor.setFill()
            l.rect.fill()
        }
        ctx.interpolationQuality = .high
        ctx.draw(l.layer.image, in: l.rect)

        ctx.saveGState()
        ctx.clip(to: l.rect)
        ctx.translateBy(x: l.rect.minX, y: l.rect.minY)
        ctx.scaleBy(x: l.scale, y: l.scale)
        ctx.translateBy(x: l.layer.offset.x, y: l.layer.offset.y)
        let source = AnnotationRenderer.PixelSource(image: l.layer.image, offset: l.layer.offset)
        for a in state.annotations where a.id != editingID {
            AnnotationRenderer.draw(a, source: source, in: ctx)
        }
        if let p = pendingAnnotation() { AnnotationRenderer.draw(p, source: source, in: ctx) }
        ctx.restoreGState()

        if tool == .crop {
            drawCropOverlay(l)
        } else if let a = selected, a.id != editingID {
            drawSelection(a, l)
        } else if let image = selectedImage {
            drawFrame(viewRect(image.frame, l).insetBy(dx: -3, dy: -3))
            for p in cropHandles(image.frame).prefix(4) { drawHandle(at: viewPoint(p, l)) }
        }
        if !guides.isEmpty {
            let path = NSBezierPath()
            // A little past both ends, so a guide on an image's edge shows beyond its frame.
            for g in guides {
                let a = viewPoint(g.from, l), b = viewPoint(g.to, l)
                let len = max(hypot(b.x - a.x, b.y - a.y), 1), ux = (b.x - a.x) / len * 10, uy = (b.y - a.y) / len * 10
                path.move(to: CGPoint(x: a.x - ux, y: a.y - uy))
                path.line(to: CGPoint(x: b.x + ux, y: b.y + uy))
            }
            path.lineWidth = 1.5
            NSColor.systemPink.setStroke()
            path.stroke()
        }
        if dropTargeted {
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 7, yRadius: 7)
            ring.lineWidth = 3
            NSColor.controlAccentColor.setStroke()
            ring.stroke()
        }
    }

    /// Transparency pattern, darker in Dark Mode.
    private static let checkerColor = NSColor(name: nil) { appearance in
        let dark = appearance.isDark
        return checker(light: dark ? 0.30 : 0.88, dark: dark ? 0.22 : 0.72)
    }

    private static func checker(light: CGFloat, dark: CGFloat) -> NSColor {
        let size = NSSize(width: 16, height: 16)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor(white: light, alpha: 1).setFill()
            NSRect(origin: .zero, size: size).fill()
            NSColor(white: dark, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 8, height: 8).fill()
            NSRect(x: 8, y: 8, width: 8, height: 8).fill()
            return true
        }
        return NSColor(patternImage: image)
    }

    /// Dark under-stroke then a light stroke, so outlines read on white and on black captures.
    private func strokeOutlined(_ path: NSBezierPath, width: CGFloat, color: NSColor = .white, dash: [CGFloat]? = nil) {
        let under = path.copy() as! NSBezierPath
        under.lineWidth = width + 1.5
        NSColor.black.withAlphaComponent(0.4).setStroke()
        under.stroke()
        path.lineWidth = width
        if let dash { path.setLineDash(dash, count: dash.count, phase: 0) }
        color.setStroke()
        path.stroke()
    }

    private func drawSelection(_ a: Annotation, _ l: Layout) {
        drawFrame(viewRect(a.bounds, l).insetBy(dx: -4, dy: -4))
        for h in a.handles { drawHandle(at: viewPoint(h, l)) }
    }

    private func drawFrame(_ frame: CGRect) {
        let white = NSBezierPath(rect: frame)
        white.lineWidth = 2
        NSColor.white.withAlphaComponent(0.9).setStroke()
        white.stroke()
        let path = NSBezierPath(rect: frame)
        path.lineWidth = 1
        path.setLineDash([4, 3], count: 2, phase: 0)
        NSColor.controlAccentColor.setStroke()
        path.stroke()
    }

    private func drawHandle(at p: CGPoint) {
        let r = CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)
        let circle = NSBezierPath(ovalIn: r)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 2
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
        shadow.set()
        NSColor.white.setFill()
        circle.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.controlAccentColor.setStroke()
        circle.lineWidth = 2
        circle.stroke()
    }

    private func drawCropOverlay(_ l: Layout) {
        guard let target = cropLayer else { return }
        let crop = viewRect(target.frame, l)
        let dim = NSBezierPath(rect: l.rect)
        dim.append(NSBezierPath(rect: crop).reversed)
        NSColor.black.withAlphaComponent(0.55).setFill()
        dim.fill()
        strokeOutlined(NSBezierPath(rect: crop), width: 1.5)
        let thirds = NSBezierPath()
        for i in 1...2 {
            let x = crop.minX + crop.width * CGFloat(i) / 3
            let y = crop.minY + crop.height * CGFloat(i) / 3
            thirds.move(to: CGPoint(x: x, y: crop.minY)); thirds.line(to: CGPoint(x: x, y: crop.maxY))
            thirds.move(to: CGPoint(x: crop.minX, y: y)); thirds.line(to: CGPoint(x: crop.maxX, y: y))
        }
        strokeOutlined(thirds, width: 0.5, color: NSColor.white.withAlphaComponent(0.7))
        for p in cropHandles(target.frame) { drawHandle(at: viewPoint(p, l)) }
    }

    /// Corners then edge midpoints: 0 bl, 1 br, 2 tr, 3 tl, 4 bottom, 5 right, 6 top, 7 left.
    private func cropHandles(_ r: CGRect) -> [CGPoint] {
        [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY),
         CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.minX, y: r.midY)]
    }

    private func pendingAnnotation() -> Annotation? {
        guard case let .draw(s, e)? = drag else { return nil }
        return makeAnnotation(from: s, to: e)
    }

    private func makeAnnotation(from s: CGPoint, to e: CGPoint) -> Annotation? {
        let r = Annotation.rect(from: s, to: e)
        let big = r.width > 2 && r.height > 2
        switch tool {
        case .arrow: return hypot(e.x - s.x, e.y - s.y) > 4 ? .arrow(from: s, to: e, color: style.color, width: strokeWidth) : nil
        case .line: return hypot(e.x - s.x, e.y - s.y) > 4 ? .line(from: s, to: e, color: style.color, width: strokeWidth) : nil
        case .rectangle: return big ? .rectangle(r, color: style.color, fill: style.fill, width: strokeWidth) : nil
        case .ellipse: return big ? .ellipse(r, color: style.color, fill: style.fill, width: strokeWidth) : nil
        case .highlight: return big ? .highlight(r, color: style.color) : nil
        case .pixelate: return r.width > 4 && r.height > 4 ? .pixelate(r) : nil
        case .select, .crop, .text, .counter: return nil
        }
    }

    // MARK: Mouse

    private func hitHandle(_ v: CGPoint, _ l: Layout) -> (UUID, Int)? {
        guard let a = selected else { return nil }
        for (i, h) in a.handles.enumerated() where hypot(viewPoint(h, l).x - v.x, viewPoint(h, l).y - v.y) <= 8 {
            return (a.id, i)
        }
        return nil
    }

    private func hitAnnotation(_ d: CGPoint, _ l: Layout) -> Annotation? {
        let tolerance = 6 / l.scale
        return state.annotations.reversed().first { $0.hitTest(d, tolerance: tolerance) }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard let l = currentLayout() else { return }
        let v = convert(event.locationInWindow, from: nil)
        let d = docPoint(v, l)
        dragSnapshot = state

        if tool == .crop {
            guard let target = cropLayer else { return }
            let frame = target.frame
            let handles = cropHandles(frame)
            if let i = handles.indices.first(where: { hypot(viewPoint(handles[$0], l).x - v.x, viewPoint(handles[$0], l).y - v.y) <= 10 }) {
                drag = .crop(id: target.id, handle: i, start: d, original: frame)
            } else if frame.contains(d) {
                drag = .crop(id: target.id, handle: -1, start: d, original: frame)
            } else if let other = state.images.last(where: { $0.id != target.id && $0.frame.contains(d) }) {
                // Another image: crop that one.
                activeImageID = other.id
                needsDisplay = true
            }
            return
        }

        commitText()

        // Corners of the selected image resize it, keeping its proportions.
        if tool == .select, let image = selectedImage {
            let corners = cropHandles(image.frame).prefix(4)
            if let i = corners.indices.first(where: { hypot(viewPoint(corners[$0], l).x - v.x, viewPoint(corners[$0], l).y - v.y) <= 8 }) {
                let anchor = corners[(i + 2) % 4]
                drag = .resizeImage(id: image.id, corner: i, anchor: anchor, aspect: image.frame.width / image.frame.height)
                pinned = (l.scale, viewPoint(.zero, l))
                return
            }
        }

        // Reshape or move the selection from any tool.
        if let (id, index) = hitHandle(v, l) {
            drag = .handle(id: id, index: index)
            frozenLayout = l
            return
        }
        let hit = hitAnnotation(d, l)
        if let hit, hit.id == selection || tool == .select {
            if event.clickCount == 2, hit.kind == .text {
                beginText(editing: hit, layout: l)
                return
            }
            selection = hit.id
            drag = .move(id: hit.id, last: d)
            frozenLayout = l
            needsDisplay = true
            return
        }

        if tool == .select, state.images.count > 1, let image = state.images.last(where: { $0.frame.contains(d) }) {
            imageSelection = image.id
            activeImageID = image.id
            drag = .moveImage(id: image.id, start: d, original: image.origin)
            pinned = (l.scale, viewPoint(.zero, l))
            needsDisplay = true
            return
        }
        imageSelection = nil

        switch tool {
        case .select:
            selection = nil
        case .text:
            if let hit, hit.kind == .text {
                beginText(editing: hit, layout: l)
            } else {
                selection = nil
                beginText(at: d, layout: l)
            }
        case .counter:
            let next = (state.annotations.filter { $0.kind == .counter }.map(\.number).max() ?? 0) + 1
            let counter = Annotation.counter(next, at: d, color: style.color, fill: style.fill, size: textSize * 1.3)
            mutate { $0.annotations.append(counter) }
            selection = counter.id
        default:
            selection = nil
            drag = .draw(start: d, current: d)
            frozenLayout = l
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag, let l = frozenLayout ?? currentLayout() else { return }
        let d = docPoint(convert(event.locationInWindow, from: nil), l)
        switch drag {
        case let .draw(start, _):
            self.drag = .draw(start: start, current: event.modifierFlags.contains(.shift) ? constrained(start, d) : d)
        case let .move(id, last):
            update(id) { $0.moved(by: CGVector(dx: d.x - last.x, dy: d.y - last.y)) }
            self.drag = .move(id: id, last: d)
        case let .handle(id, index):
            update(id) { $0.movingHandle(index, to: d) }
        case let .crop(id, handle, start, original):
            guard let i = imageIndex(id) else { break }
            let full = state.images[i].fullFrame
            state.images[i].setCrop(board: cropped(original, handle: handle, delta: CGVector(dx: d.x - start.x, dy: d.y - start.y), within: full))
        case let .moveImage(id, start, original):
            guard let i = imageIndex(id) else { break }
            var dx = d.x - start.x, dy = d.y - start.y
            var xs = BoardSnap.moving, ys = BoardSnap.moving
            // Shift keeps the move on one axis.
            if event.modifierFlags.contains(.shift) {
                if abs(dx) > abs(dy) { dy = 0; ys = [] } else { dx = 0; xs = [] }
            }
            state.images[i].origin = CGPoint(x: (original.x + dx).rounded(), y: (original.y + dy).rounded())
            let snap = snapped(i, l, event, x: xs, y: ys)
            state.images[i].origin.x += snap.offset.dx
            state.images[i].origin.y += snap.offset.dy
            guides = snap.guides
        case let .resizeImage(id, corner, anchor, aspect):
            guard let i = imageIndex(id) else { break }
            let right = corner == 1 || corner == 2, top = corner == 2 || corner == 3
            func frame(width w: CGFloat) -> CGRect {
                let h = w / aspect
                return CGRect(x: right ? anchor.x : anchor.x - w, y: top ? anchor.y : anchor.y - h, width: w, height: h)
            }
            // The pointer projected on the image's diagonal, so either direction resizes.
            var w = max((abs(d.x - anchor.x) * aspect + abs(d.y - anchor.y)) / (aspect * aspect + 1) * aspect, 16)
            state.images[i].fit(frame(width: w))
            // The dragged corner snaps on the axis that is closer; the other follows the proportions.
            let snap = snapped(i, l, event, x: [right ? 1 : 0], y: [top ? 1 : 0])
            let byX = snap.offset.dx != 0 && (snap.offset.dy == 0 || abs(snap.offset.dx) <= abs(snap.offset.dy))
            if byX {
                w += right ? snap.offset.dx : -snap.offset.dx
            } else if snap.offset.dy != 0 {
                w += (top ? snap.offset.dy : -snap.offset.dy) * aspect
            }
            state.images[i].fit(frame(width: max(w, 16)))
            guides = snapped(i, l, event, x: [right ? 1 : 0], y: [top ? 1 : 0], threshold: 0.5).guides
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            drag = nil
            frozenLayout = nil
            pinned = nil
            guides = []
            needsDisplay = true
        }
        if case .draw? = drag, let a = pendingAnnotation() {
            state.annotations.append(a)
            selection = a.id
        }
        if drag != nil, let snapshot = dragSnapshot, snapshot != state {
            undoStack.append(snapshot)
            redoStack.removeAll()
        }
        dragSnapshot = nil
    }

    /// Shift-drag: lines snap to 45°, boxes become squares.
    private func constrained(_ s: CGPoint, _ e: CGPoint) -> CGPoint {
        let dx = e.x - s.x, dy = e.y - s.y
        if tool == .arrow || tool == .line {
            let angle = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
            let len = hypot(dx, dy)
            return CGPoint(x: s.x + len * cos(angle), y: s.y + len * sin(angle))
        }
        let side = max(abs(dx), abs(dy))
        return CGPoint(x: s.x + (dx < 0 ? -side : side), y: s.y + (dy < 0 ? -side : side))
    }

    /// How far image `i` should move to snap to the other images; none while ⌘ is down.
    private func snapped(_ i: Int, _ l: Layout, _ event: NSEvent, x: BoardSnap.Features, y: BoardSnap.Features,
                         threshold: CGFloat? = nil) -> BoardSnap.Result {
        if event.modifierFlags.contains(.command) { return BoardSnap.Result(offset: .zero, guides: []) }
        let others = state.images.indices.filter { $0 != i }.map { state.images[$0].frame }
        return BoardSnap.snap(state.images[i].frame, others: others, threshold: threshold ?? 6 / l.scale, x: x, y: y)
    }

    private func update(_ id: UUID, _ change: (Annotation) -> Annotation) {
        guard let i = state.annotations.firstIndex(where: { $0.id == id }) else { return }
        state.annotations[i] = change(state.annotations[i])
    }

    private func cropped(_ r: CGRect, handle: Int, delta: CGVector, within full: CGRect) -> CGRect {
        let minSide: CGFloat = 16
        if handle < 0 {
            var moved = r.offsetBy(dx: delta.dx, dy: delta.dy)
            moved.origin.x = min(max(moved.minX, full.minX), full.maxX - r.width)
            moved.origin.y = min(max(moved.minY, full.minY), full.maxY - r.height)
            return moved.integral
        }
        var minX = r.minX, minY = r.minY, maxX = r.maxX, maxY = r.maxY
        let left = [0, 3, 7].contains(handle), right = [1, 2, 5].contains(handle)
        let bottom = [0, 1, 4].contains(handle), top = [2, 3, 6].contains(handle)
        if left { minX = min(max(full.minX, r.minX + delta.dx), maxX - minSide) }
        if right { maxX = max(min(full.maxX, r.maxX + delta.dx), minX + minSide) }
        if bottom { minY = min(max(full.minY, r.minY + delta.dy), maxY - minSide) }
        if top { maxY = max(min(full.maxY, r.maxY + delta.dy), minY + minSide) }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).integral
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let ch = event.charactersIgnoringModifiers?.lowercased() ?? ""
        switch event.keyCode {
        case 51, 117: // Delete, Forward Delete
            deleteSelection()
            return
        case 53: // Esc
            if tool == .crop { onToolKey?(.select) } else if selection != nil { selection = nil; needsDisplay = true } else { onCancel?() }
            return
        case 36, 76: // Return
            if tool == .crop { onToolKey?(.select) } else if mods == .command { onDone?() }
            return
        case 123, 124, 125, 126: // arrows nudge the selection
            guard selection != nil || imageSelection != nil else { break }
            let step: CGFloat = mods.contains(.shift) ? 10 : 1
            let v: CGVector = [123: CGVector(dx: -step, dy: 0), 124: CGVector(dx: step, dy: 0),
                               125: CGVector(dx: 0, dy: -step), 126: CGVector(dx: 0, dy: step)][event.keyCode]!
            let id = selection, imageID = imageSelection
            mutate { s in
                if let i = s.annotations.firstIndex(where: { $0.id == id }) { s.annotations[i] = s.annotations[i].moved(by: v) }
                if let i = s.images.firstIndex(where: { $0.id == imageID }) {
                    s.images[i].origin = CGPoint(x: s.images[i].origin.x + v.dx, y: s.images[i].origin.y + v.dy)
                }
            }
            return
        case 30, 33 where imageSelection != nil && (mods == .command || mods == [.command, .option]): // ] and [
            let up = event.keyCode == 30
            reorderImage(mods == .command ? (up ? .forward : .backward) : (up ? .front : .back))
            return
        default: break
        }
        if mods == .command, ch == "z" { undo(); return }
        if mods == .command, ch == "v" { paste(nil); return }
        if mods == [.command, .shift], ch == "z" { redo(); return }
        if mods.isEmpty, let tool = EditorTool.allCases.first(where: { $0.key == ch }) {
            onToolKey?(tool)
            return
        }
        super.keyDown(with: event)
    }

    // MARK: Text

    private func beginText(at d: CGPoint, layout l: Layout) {
        editingID = nil
        textOrigin = d
        showField(text: "", topLeft: d, color: style.color, size: textSize, layout: l)
    }

    private func beginText(editing a: Annotation, layout l: Layout) {
        selection = a.id
        editingID = a.id
        textOrigin = a.start
        showField(text: a.text, topLeft: a.start, color: a.color, size: a.size, layout: l)
        needsDisplay = true
    }

    private func showField(text: String, topLeft: CGPoint, color: RGBA, size: CGFloat, layout l: Layout) {
        let field = NSTextField(string: text)
        field.placeholderString = "Text, then Return"
        field.font = NSFont(name: "HelveticaNeue-Bold", size: max(12, size * l.scale)) ?? .boldSystemFont(ofSize: max(12, size * l.scale))
        field.textColor = NSColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: 1)
        field.backgroundColor = NSColor.black.withAlphaComponent(0.25)
        field.drawsBackground = true
        field.isBordered = false
        field.focusRingType = .none
        field.delegate = self
        field.target = self
        field.action = #selector(textEntered)
        field.sizeToFit()
        let v = viewPoint(topLeft, l)
        let height = field.frame.height
        field.frame = NSRect(x: v.x - 2, y: v.y - height, width: max(260, field.frame.width + 40), height: height)
        addSubview(field)
        window?.makeFirstResponder(field)
        textField = field
    }

    @objc private func textEntered() { commitText() }

    func controlTextDidEndEditing(_ obj: Notification) { commitText() }

    func commitText() {
        guard let field = textField else { return }
        textField = nil
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.removeFromSuperview()
        let editing = editingID
        editingID = nil
        if let id = editing {
            if text.isEmpty {
                mutate { $0.annotations.removeAll { $0.id == id } }
                selection = nil
            } else {
                mutate { s in
                    if let i = s.annotations.firstIndex(where: { $0.id == id }) { s.annotations[i].text = text }
                }
            }
        } else if !text.isEmpty {
            let a = Annotation.text(text, topLeft: textOrigin, color: style.color, fill: style.fill, size: textSize)
            mutate { $0.annotations.append(a) }
            selection = a.id
        }
        needsDisplay = true
        window?.makeFirstResponder(self)
    }
}

// MARK: - Images on the board

extension CanvasView {
    /// An image to add and its pixels per point, so it keeps its size on screen.
    typealias Incoming = (image: CGImage, pixelsPerPoint: CGFloat)

    private static let imageURLOptions: [NSPasteboard.ReadingOptionKey: Any] = [
        .urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier],
    ]

    static func images(from urls: [URL]) -> [Incoming] {
        urls.compactMap { url in ImageComposer.loadImage(url).map { ($0, ImageComposer.dpi(of: url) / 72) } }
    }

    /// Image files first, as PewPew and Finder put them; else image data.
    static func images(from pb: NSPasteboard) -> [Incoming] {
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: imageURLOptions) as? [URL], !urls.isEmpty {
            return images(from: urls)
        }
        if let image = NSImage(pasteboard: pb), image.size.width > 0,
           let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return [(cg, CGFloat(cg.width) / image.size.width)]
        }
        return []
    }

    static func canRead(_ pb: NSPasteboard) -> Bool {
        pb.canReadObject(forClasses: [NSURL.self], options: imageURLOptions) || NSImage.canInit(with: pb)
    }

    /// Adds images centered on `point`, or under the board when there is none, then selects
    /// the last one with the Select tool.
    func addImages(_ list: [Incoming], at point: CGPoint? = nil) {
        guard !list.isEmpty else { return }
        commitText()
        var board = ImageComposer.board(state.images)
        var added: [ImageLayer] = []
        for (i, item) in list.enumerated() {
            let ratio = pixelScale / max(item.pixelsPerPoint, 0.1)
            var layer = ImageLayer(image: item.image, scale: abs(ratio - 1) < 0.01 ? 1 : ratio)
            let size = layer.frame.size
            if let point {
                let step = CGFloat(i) * 24 * pixelScale
                layer.origin = CGPoint(x: (point.x - size.width / 2 + step).rounded(), y: (point.y - size.height / 2 - step).rounded())
            } else {
                layer.origin = CGPoint(x: board.minX, y: (board.minY - size.height).rounded())
            }
            board = board.union(layer.frame)
            added.append(layer)
            imageNumbers[layer.id] = (imageNumbers.values.max() ?? 0) + 1
        }
        if tool != .select { onToolKey?(.select) }
        mutate { $0.images += added }
        imageSelection = added.last?.id
        activeImageID = imageSelection
        window?.makeFirstResponder(self)
    }

    /// Selects an image from the layers panel.
    func selectImage(_ id: UUID) {
        guard state.images.count > 1 else { return }
        commitText()
        if tool != .select { onToolKey?(.select) }
        imageSelection = id
        activeImageID = id
        needsDisplay = true
    }

    func reorderImage(_ order: ImageOrder) {
        guard let id = imageSelection else { return }
        mutate { s in
            guard let i = s.images.firstIndex(where: { $0.id == id }) else { return }
            let item = s.images.remove(at: i)
            let j: Int
            switch order {
            case .forward: j = min(i + 1, s.images.count)
            case .backward: j = max(i - 1, 0)
            case .front: j = s.images.count
            case .back: j = 0
            }
            s.images.insert(item, at: j)
        }
    }

    @objc func paste(_ sender: Any?) {
        addImages(Self.images(from: .general))
    }

    @objc private func reorderFromMenu(_ sender: NSMenuItem) {
        if let order = ImageOrder(rawValue: sender.tag) { reorderImage(order) }
    }

    @objc private func removeFromMenu(_ sender: NSMenuItem) { deleteSelection() }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard state.images.count > 1, tool != .crop, let l = currentLayout() else { return nil }
        let d = docPoint(convert(event.locationInWindow, from: nil), l)
        guard let image = state.images.last(where: { $0.frame.contains(d) }) else { return nil }
        commitText()
        imageSelection = image.id
        activeImageID = image.id
        needsDisplay = true
        let menu = NSMenu()
        let items: [(String, String, NSEvent.ModifierFlags, ImageOrder)] = [
            ("Bring to Front", "]", [.command, .option], .front), ("Bring Forward", "]", .command, .forward),
            ("Send Backward", "[", .command, .backward), ("Send to Back", "[", [.command, .option], .back),
        ]
        for (title, key, mods, order) in items {
            let item = menu.addItem(withTitle: title, action: #selector(reorderFromMenu(_:)), keyEquivalent: key)
            item.keyEquivalentModifierMask = mods
            item.tag = order.rawValue
            item.target = self
        }
        menu.addItem(.separator())
        let remove = menu.addItem(withTitle: "Remove Image", action: #selector(removeFromMenu(_:)), keyEquivalent: "")
        remove.target = self
        return menu
    }

    // MARK: Drop

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { dropOperation(sender) }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { dropOperation(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { dropTargeted = false }
    override func draggingEnded(_ sender: NSDraggingInfo) { dropTargeted = false }

    private func dropOperation(_ sender: NSDraggingInfo) -> NSDragOperation {
        // The editor's own grip would drop the board onto itself.
        if let grip = sender.draggingSource as? DragOutView, grip.window === window { return [] }
        let ok = Self.canRead(sender.draggingPasteboard)
        dropTargeted = ok
        return ok ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropTargeted = false
        let list = Self.images(from: sender.draggingPasteboard)
        guard !list.isEmpty else { return false }
        if tool != .select { onToolKey?(.select) }
        guard let l = currentLayout() else { return false }
        addImages(list, at: docPoint(convert(sender.draggingLocation, from: nil), l))
        return true
    }
}

#if DEBUG
extension CanvasView {
    /// Where a board point shows in the view, for scripted checks.
    func debugViewPoint(board p: CGPoint) -> CGPoint? {
        guard let l = currentLayout() else { return nil }
        return viewPoint(p, l)
    }
}
#endif
