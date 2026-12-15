import AppKit
import ScreenshotterCore

/// Shows capture previews and stacks them in the chosen corner of the screen.
@MainActor
final class PreviewManager: PreviewPanelDelegate {
    private var panels: [PreviewPanel] = []
    private let settings: () -> Settings
    private let store: CaptureStore
    private var editors: [EditorWindowController] = []
    private let margin: CGFloat = 16
    private let spacing: CGFloat = 10

    init(store: CaptureStore, settings: @escaping () -> Settings) {
        self.store = store
        self.settings = settings
    }

    func show(_ url: URL) {
        guard let image = NSImage(contentsOf: url) else { return }
        let panel = PreviewPanel(fileURL: url, image: image)
        panel.previewDelegate = self
        panels.append(panel)
        layout()
        panel.orderFrontRegardless()
        panel.startAutoClose(after: settings().autoCloseSeconds)
    }

    func relayout() { layout() }

    /// Newest preview nearest the corner, older ones stacked away from it.
    private func layout() {
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let corner = settings().previewCorner
        var offset: CGFloat = 0
        for panel in panels.reversed() {
            let size = panel.frame.size
            let x: CGFloat
            switch corner {
            case .bottomLeft, .topLeft: x = visible.minX + margin
            case .bottomRight, .topRight: x = visible.maxX - margin - size.width
            }
            let y: CGFloat
            switch corner {
            case .bottomLeft, .bottomRight: y = visible.minY + margin + offset
            case .topLeft, .topRight: y = visible.maxY - margin - size.height - offset
            }
            panel.setFrameOrigin(NSPoint(x: x, y: y))
            offset += size.height + spacing
        }
    }

    private func close(_ panel: PreviewPanel) {
        panel.cancelAutoClose()
        panel.orderOut(nil)
        panels.removeAll { $0 === panel }
        layout()
    }

    // MARK: PreviewPanelDelegate

    func previewDidRequestClose(_ panel: PreviewPanel) { close(panel) }

    func previewDidRequestCopy(_ panel: PreviewPanel) {
        let pb = NSPasteboard.general
        pb.clearContents()
        // Image data for apps that paste pictures (Claude Code with ⌃V, Slack, Mail),
        // plus the file URL for apps that paste files (Finder).
        var objects: [NSPasteboardWriting] = [panel.fileURL as NSURL]
        if let image = NSImage(contentsOf: panel.fileURL) { objects.insert(image, at: 0) }
        pb.writeObjects(objects)
        close(panel)
    }

    func previewDidRequestSave(_ panel: PreviewPanel) {
        let folder = settings().saveFolderURL()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let target = CaptureStore(directory: folder).newCaptureURL()
            try FileManager.default.copyItem(at: panel.fileURL, to: target)
            close(panel)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not save the capture"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    func previewDidRequestSend(_ panel: PreviewPanel, to terminal: String?) {
        HerdrSender.send(panel.fileURL, to: terminal) { [weak self] error in
            guard let self else { return }
            if let error {
                let alert = NSAlert()
                alert.messageText = "Could not send to Herdr"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            } else if self.settings().closeAfterDrag {
                self.close(panel)
            }
        }
    }

    func previewDidRequestEdit(_ panel: PreviewPanel) {
        panel.cancelAutoClose()
        var editor: EditorWindowController?
        editor = EditorWindowController(
            fileURL: panel.fileURL, store: store,
            onDone: { [weak self] newURL in
                guard let self else { return }
                // The edited image replaces the original preview; the original file stays.
                self.close(panel)
                self.show(newURL)
            },
            onClose: { [weak self] in
                self?.editors.removeAll { $0 === editor }
            })
        guard let editor else { return }
        editors.append(editor)
        NSApp.activate(ignoringOtherApps: true)
        editor.showWindow(nil)
    }

    func previewDidFinishDrag(_ panel: PreviewPanel) {
        if settings().closeAfterDrag { close(panel) }
    }
}
