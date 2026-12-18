import AppKit
import PewPewCore

/// Shows capture previews: stacked in a corner, or as free windows next to the capture.
/// A preview the user moved stays where it was put.
@MainActor
final class PreviewManager: PreviewPanelDelegate {
    private var panels: [PreviewPanel] = []
    private let settings: () -> Settings
    private let store: CaptureStore
    private var editors: [EditorWindowController] = []
    private let margin: CGFloat = 16
    private let spacing: CGFloat = 10
    private var themeObserver: NSObjectProtocol?

    init(store: CaptureStore, settings: @escaping () -> Settings) {
        self.store = store
        self.settings = settings
        themeObserver = NotificationCenter.default.addObserver(forName: .themeChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.panels.forEach { $0.applyTheme() }
                self.layout()
            }
        }
    }

    /// `near`: screen point where the capture ended, used when previews open next to it.
    /// `origin`: exact place for the preview, used when it replaces a moved preview.
    @discardableResult
    func show(_ url: URL, near point: NSPoint? = nil, origin: NSPoint? = nil) -> PreviewPanel? {
        guard let image = PreviewPanel.thumbnail(of: url) else { return nil }
        let panel = PreviewPanel(fileURL: url, image: image)
        panel.previewDelegate = self
        panels.append(panel)
        if let origin {
            panel.isDetached = true
            panel.setFrameOrigin(origin)
        } else if settings().previewPlacement == .nearCapture, let point {
            panel.isDetached = true
            // Placed by its card; the theme's margin around the card hangs outside.
            let o = freeOrigin(for: panel.cardFrame.size, near: point)
            panel.setFrameOrigin(NSPoint(x: o.x - panel.cardInsets.left, y: o.y - panel.cardInsets.bottom))
        }
        layout()
        panel.orderFrontRegardless()
        panel.startAutoClose(after: settings().autoCloseSeconds)
        return panel
    }

    func relayout() { layout() }

    /// Next to the end of the selection, inside the screen, shifted when another preview is there.
    private func freeOrigin(for size: NSSize, near point: NSPoint) -> NSPoint {
        let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var x = point.x + 18
        var y = point.y - 18 - size.height
        if x + size.width > visible.maxX - 8 { x = point.x - 18 - size.width }
        if y < visible.minY + 8 { y = point.y + 18 }
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        y = min(max(y, visible.minY + 8), visible.maxY - size.height - 8)
        var candidate = NSPoint(x: x, y: y)
        while panels.contains(where: { $0.isDetached && hypot($0.cardFrame.minX - candidate.x, $0.cardFrame.minY - candidate.y) < 12 }) {
            candidate.x += 24
            candidate.y -= 24
        }
        return candidate
    }

    /// Stacked previews: newest nearest the corner, older ones stacked away from it.
    private func layout() {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let corner = settings().previewCorner
        var offset: CGFloat = 0
        for panel in panels.reversed() where !panel.isDetached {
            // Corners and spacing are measured on the card; the theme's plates and glow
            // around it hang into the margin.
            let size = panel.frame.size
            let inset = panel.cardInsets
            let x: CGFloat
            switch corner {
            case .bottomLeft, .topLeft: x = visible.minX + margin - inset.left
            case .bottomRight, .topRight: x = visible.maxX - margin - size.width + inset.right
            }
            let y: CGFloat
            switch corner {
            case .bottomLeft, .bottomRight: y = visible.minY + margin + offset - inset.bottom
            case .topLeft, .topRight: y = visible.maxY - margin - size.height - offset + inset.top
            }
            panel.setFrameOrigin(NSPoint(x: x, y: y))
            offset += panel.cardFrame.height + spacing + inset.top
        }
    }

    /// Closes the previews of `url`, for example after an automated test.
    func closePreviews(of url: URL) {
        let file = url.standardizedFileURL.resolvingSymlinksInPath()
        for panel in panels where panel.fileURL.standardizedFileURL.resolvingSymlinksInPath() == file {
            close(panel)
        }
    }

    private func close(_ panel: PreviewPanel) {
        panel.cancelAutoClose()
        panel.orderOut(nil)
        panels.removeAll { $0 === panel }
        layout()
    }

    // MARK: Shared actions

    /// The PNG file's bytes for apps that paste pictures (Claude Code with ⌃V, Slack, Mail),
    /// plus the file URL for apps that paste files (Finder). Writing an NSImage instead
    /// would put a large uncompressed TIFF on the pasteboard.
    func copyToPasteboard(_ url: URL) {
        let pb = NSPasteboard.general
        pb.clearContents()
        var objects: [NSPasteboardWriting] = [url as NSURL]
        if let png = Self.pngData(url) {
            let item = NSPasteboardItem()
            item.setData(png, forType: .png)
            objects.insert(item, at: 0)
        }
        pb.writeObjects(objects)
    }

    /// The file as is when it is a PNG, else re-encoded as PNG.
    private static func pngData(_ url: URL) -> Data? {
        if url.pathExtension.lowercased() == "png", let data = try? Data(contentsOf: url) { return data }
        guard let image = NSImage(contentsOf: url), let tiff = image.tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    }

    /// Copies the capture to the save folder and returns the new file.
    @discardableResult
    func saveCopy(_ url: URL) throws -> URL {
        let folder = settings().saveFolderURL()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = CaptureStore(directory: folder).newCaptureURL()
        try FileManager.default.copyItem(at: url, to: target)
        return target
    }

    /// Opens the editor; `panel` is the preview it replaces when done.
    func edit(_ url: URL, replacing panel: PreviewPanel? = nil) {
        panel?.cancelAutoClose()
        var editor: EditorWindowController?
        editor = EditorWindowController(
            fileURL: url, store: store,
            onFinish: { [weak self] newURL, action in
                self?.finishEdit(newURL, action, replacing: panel)
            },
            onClose: { [weak self] in
                self?.editors.removeAll { $0 === editor }
            })
        guard let editor else { return }
        editors.append(editor)
        NSApp.activate(ignoringOtherApps: true)
        editor.showWindow(nil)
    }

    /// The edited image replaces the original preview; the original file stays.
    private func finishEdit(_ url: URL, _ action: EditorExport, replacing panel: PreviewPanel?) {
        let origin = panel.flatMap { $0.isDetached ? $0.frame.origin : nil }
        if let panel { close(panel) }
        switch action {
        case .done:
            show(url, origin: origin)
        case .copy:
            copyToPasteboard(url)
            Toast.show("Copied")
            show(url, origin: origin)
        case .dragged:
            if !settings().closeAfterDrag { show(url, origin: origin) }
        case .send:
            if let shown = show(url, origin: origin) { previewDidRequestSend(shown, to: nil) }
        }
    }

    private func alert(_ title: String, _ error: Error) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }

    /// Sends the newest open preview, else `fallback`, to the focused Herdr agent.
    func sendLatest(fallback: URL?) {
        if let panel = panels.last {
            previewDidRequestSend(panel, to: nil, announce: true)
            return
        }
        guard let url = fallback else {
            Toast.show("No capture to send")
            return
        }
        if settings().sendAnimation {
            let m = NSEvent.mouseLocation
            SendEffect.play(from: NSRect(x: m.x - 20, y: m.y - 20, width: 40, height: 40))
        }
        HerdrSender.send(url, to: nil) { [weak self] error in
            if let error { self?.alert("Could not send to Herdr", error) } else { Toast.show("Sent to Herdr") }
        }
    }

    // MARK: PreviewPanelDelegate

    func previewDidRequestClose(_ panel: PreviewPanel) { close(panel) }

    func previewDidRequestCopy(_ panel: PreviewPanel) {
        copyToPasteboard(panel.fileURL)
        close(panel)
    }

    func previewDidRequestSave(_ panel: PreviewPanel) {
        do {
            try saveCopy(panel.fileURL)
            close(panel)
        } catch {
            alert("Could not save the capture", error)
        }
    }

    func previewDidRequestSend(_ panel: PreviewPanel, to terminal: String?) {
        previewDidRequestSend(panel, to: terminal, announce: false)
    }

    /// `announce`: show a toast on success, for sends started away from the preview.
    private func previewDidRequestSend(_ panel: PreviewPanel, to terminal: String?, announce: Bool) {
        if settings().sendAnimation { SendEffect.play(from: panel.cardFrame) }
        HerdrSender.send(panel.fileURL, to: terminal) { [weak self] error in
            guard let self else { return }
            if let error {
                self.alert("Could not send to Herdr", error)
                return
            }
            if announce { Toast.show("Sent to Herdr") }
            if self.settings().closeAfterDrag { self.close(panel) }
        }
    }

    func previewDidRequestEdit(_ panel: PreviewPanel) { edit(panel.fileURL, replacing: panel) }

    func previewDidFinishDrag(_ panel: PreviewPanel) {
        if settings().closeAfterDrag { close(panel) }
    }

    func previewDidMove(_ panel: PreviewPanel) {
        panel.isDetached = true
        layout()
    }
}
