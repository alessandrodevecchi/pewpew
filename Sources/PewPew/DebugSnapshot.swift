#if DEBUG
import AppKit
import PewPewCore

/// `PewPew --snapshot <folder> <sample.png>` renders the settings window, the editor
/// at its minimum size, a preview with its hover controls and a pin to PNG files, then
/// exits. Used to check layout without clicking through the app.
@MainActor
enum DebugSnapshot {
    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), args.count > i + 2 else { return false }
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        let sample = URL(fileURLWithPath: args[i + 2])
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let scratch = CaptureStore(directory: dir.appendingPathComponent("scratch", isDirectory: true))

        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            NSApp.appearance = NSAppearance(named: appearance)
            let settings = SettingsWindowController(settings: .default) { _ in }
            write(settings.window, to: dir.appendingPathComponent("settings-\(name).png"))

            if let editor = EditorWindowController(fileURL: sample, store: scratch, onFinish: { _, _ in }, onClose: {}),
               let window = editor.window {
                window.setContentSize(NSSize(width: window.minSize.width, height: 560))
                write(window, to: dir.appendingPathComponent("editor-min-\(name).png"))
            }

            // A board of two images: the sample and, when given, a second file.
            let second = args.count > i + 3 && !args[i + 3].hasPrefix("-") ? URL(fileURLWithPath: args[i + 3]) : sample
            if let editor = EditorWindowController(fileURL: sample, store: scratch, onFinish: { _, _ in }, onClose: {}),
               let window = editor.window {
                window.setContentSize(NSSize(width: 1200, height: 760))
                editor.debugAddImages([second])
                write(window, to: dir.appendingPathComponent("editor-board-\(name).png"))
                if let out = editor.debugExport() {
                    try? ImageComposer.writePNG(out, to: dir.appendingPathComponent("board-export-\(name).png"))
                }
                if name == "light" { scriptBoard(editor, window: window, dir: dir) }
            }

            if let image = PreviewPanel.thumbnail(of: sample) {
                let panel = PreviewPanel(fileURL: sample, image: image)
                panel.card.showHoverControlsForSnapshot()
                write(panel, to: dir.appendingPathComponent("preview-\(name).png"))
                let small = PreviewPanel(fileURL: sample, image: NSImage(size: NSSize(width: 300, height: 900)))
                small.card.showHoverControlsForSnapshot()
                write(small, to: dir.appendingPathComponent("preview-narrow-\(name).png"))
            }
        }
        snapshotObjects(dir: dir, sample: sample)
        DebugSnapshotChrome.run(dir: dir, sample: sample, scratch: scratch)
        return true
    }

    /// Moves, restacks, crops and undoes on a two-image board with events sent to the canvas.
    private static func scriptBoard(_ editor: EditorWindowController, window: NSWindow, dir: URL) {
        let canvas = editor.debugCanvas
        func describe(_ step: String) {
            let images = canvas.state.images.map { "origin \($0.origin) crop \($0.crop)" }
            print("board \(step): \(images.joined(separator: " | "))")
        }
        func send(_ type: NSEvent.EventType, _ p: CGPoint, _ mods: NSEvent.ModifierFlags = []) {
            let w = canvas.convert(p, to: nil)
            let e = NSEvent.mouseEvent(with: type, location: w, modifierFlags: mods, timestamp: 0, windowNumber: window.windowNumber,
                                       context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            switch type {
            case .leftMouseDown: canvas.mouseDown(with: e)
            case .leftMouseDragged: canvas.mouseDragged(with: e)
            default: canvas.mouseUp(with: e)
            }
        }
        func drag(_ from: CGPoint, by d: CGVector, _ mods: NSEvent.ModifierFlags = []) {
            send(.leftMouseDown, from)
            for i in 1...5 { send(.leftMouseDragged, CGPoint(x: from.x + d.dx * CGFloat(i) / 5, y: from.y + d.dy * CGFloat(i) / 5), mods) }
            send(.leftMouseUp, CGPoint(x: from.x + d.dx, y: from.y + d.dy), mods)
        }
        describe("start")
        guard let second = canvas.state.images.last, let c = canvas.debugViewPoint(board: CGPoint(x: second.frame.midX, y: second.frame.midY))
        else { return }
        drag(c, by: CGVector(dx: 160, dy: 40))
        describe("moved")
        write(window, to: dir.appendingPathComponent("editor-board-moved.png"))
        canvas.reorderImage(.back)
        describe("sent back")
        write(window, to: dir.appendingPathComponent("editor-board-back.png"))
        let panel = LayersPanel(canvas: canvas)
        let holder = NSWindow(contentViewController: panel)
        write(holder, to: dir.appendingPathComponent("layers-panel.png"))
        canvas.tool = .crop
        if let target = canvas.state.images.first(where: { $0.id == second.id }),
           let left = canvas.debugViewPoint(board: CGPoint(x: target.frame.minX, y: target.frame.midY)) {
            drag(left, by: CGVector(dx: 120, dy: 0))
        }
        describe("cropped")
        write(window, to: dir.appendingPathComponent("editor-board-crop.png"))
        canvas.tool = .select
        write(window, to: dir.appendingPathComponent("editor-board-cropped.png"))
        canvas.undo(); canvas.undo(); canvas.undo()
        describe("undone x3")
        canvas.redo()
        describe("redo")

        // Snap: move the second image 3 px from the first's left edge, then resize its top
        // right corner 3 px past the first's right edge; both should land on the edge.
        func boardDrag(_ from: CGPoint, to: CGPoint, snapshot: String) {
            guard let a = canvas.debugViewPoint(board: from), let b = canvas.debugViewPoint(board: to) else { return }
            send(.leftMouseDown, a)
            for i in 1...6 { send(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * CGFloat(i) / 6, y: a.y + (b.y - a.y) * CGFloat(i) / 6)) }
            write(window, to: dir.appendingPathComponent(snapshot))
            send(.leftMouseUp, b)
        }
        if let moving = canvas.state.images.first(where: { $0.id == second.id }), let first = canvas.state.images.first(where: { $0.id != second.id }) {
            let c = CGPoint(x: moving.frame.midX, y: moving.frame.midY)
            boardDrag(c, to: CGPoint(x: c.x - moving.frame.minX + first.frame.minX + 3, y: c.y), snapshot: "editor-board-snap-move.png")
            describe("snapped move (x should be \(first.frame.minX))")
            if let m = canvas.state.images.first(where: { $0.id == second.id }) {
                let corner = CGPoint(x: m.frame.maxX, y: m.frame.maxY)
                boardDrag(corner, to: CGPoint(x: first.frame.maxX + 3, y: corner.y), snapshot: "editor-board-snap-resize.png")
                if let r = canvas.state.images.first(where: { $0.id == second.id }) {
                    print("board snapped resize: frame \(r.frame) scale \(r.scale) aspect before \(m.frame.width / m.frame.height) after \(r.frame.width / r.frame.height), right edge should be \(first.frame.maxX)")
                }
            }
        }

        // Paste and drop read a private pasteboard here, never the user's.
        let pb = NSPasteboard(name: .init("dev.pewpew.snapshot"))
        let file = dir.appendingPathComponent("board-export-light.png")
        pb.clearContents(); pb.writeObjects([file as NSURL])
        print("board pasteboard file: readable \(CanvasView.canRead(pb)) images \(CanvasView.images(from: pb).map { "\($0.image.width)px@\($0.pixelsPerPoint)" })")
        pb.clearContents(); pb.setData(try? Data(contentsOf: file), forType: .png)
        print("board pasteboard png: readable \(CanvasView.canRead(pb)) images \(CanvasView.images(from: pb).map { "\($0.image.width)px@\($0.pixelsPerPoint)" })")
        pb.clearContents(); pb.setString("hello", forType: .string)
        print("board pasteboard text: readable \(CanvasView.canRead(pb))")
        pb.releaseGlobally()
    }

    private static func write(_ window: NSWindow?, to url: URL) {
        guard let window, let content = window.contentView else { return }
        window.layoutIfNeeded()
        content.layoutSubtreeIfNeeded()
        // The frame view, where there is one, brings the window background: the content alone
        // is transparent, and a dark window came out white on white.
        let view = window.styleMask.contains(.titled) ? (content.superview ?? content) : content
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("\(url.lastPathComponent) \(Int(view.bounds.width))x\(Int(view.bounds.height))")
    }
}
#endif
