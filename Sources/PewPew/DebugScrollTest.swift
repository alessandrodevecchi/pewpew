#if DEBUG
import AppKit
import PewPewCore

/// `--scroll-test <out.png>`: a real scrolling capture of a PewPew window with long text.
/// The code scrolls the text view itself; the mouse and keyboard are never used. The window
/// closes at the end and the result goes to `out.png`.
@MainActor
enum DebugScrollTest {
    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--scroll-test"), args.count > i + 1 else { return false }
        let out = URL(fileURLWithPath: args[i + 1])
        try? FileManager.default.removeItem(at: out)
        let screen = NSScreen.main!
        let size = NSSize(width: 520, height: 360)
        let window = NSWindow(contentRect: NSRect(x: screen.visibleFrame.midX - size.width / 2, y: screen.visibleFrame.midY - size.height / 2,
                                                  width: size.width, height: size.height),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "PewPew scroll test"
        window.level = .floating
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(origin: .zero, size: size)
        let text = scroll.documentView as! NSTextView
        text.font = .systemFont(ofSize: 14)
        text.string = (1...220).map { n in
            "Message \(n): " + String(repeating: ["lorem ", "ipsum ", "dolor ", "amet "][n % 4], count: 1 + n % 9)
        }.joined(separator: "\n")
        window.contentView = scroll
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))

        let clip = scroll.contentView
        let area = window.convertToScreen(scroll.convert(clip.frame, to: nil)).integral
        let session = ScrollCapture(url: out)
        var result: URL?
        var done = false
        session.start(rect: area, screen: screen) { url in
            result = url
            done = true
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let step: CGFloat = 70, steps = 20
        for _ in 0..<steps {
            clip.scroll(to: NSPoint(x: 0, y: clip.bounds.minY + step))
            scroll.reflectScrolledClipView(clip)
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        }
        let scrolled = clip.bounds.minY
        session.finish()
        let deadline = Date().addingTimeInterval(5)
        while !done && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        window.orderOut(nil)
        guard let result, let image = ImageComposer.loadImage(result) else {
            try? session.debugLog.joined(separator: "\n").write(to: out.appendingPathExtension("log"), atomically: true, encoding: .utf8)
            print("scroll-test failed: no image")
            return true
        }
        let scale = screen.backingScaleFactor
        let summary = "scroll-test area=\(NSStringFromRect(area)) scale=\(scale) scrolled=\(scrolled) expected height=\(area.height + scrolled) pt got=\(CGFloat(image.height) / scale) pt"
        print(summary)
        try? (session.debugLog + [summary]).joined(separator: "\n").write(to: out.appendingPathExtension("log"), atomically: true, encoding: .utf8)
        return true
    }
}
#endif
