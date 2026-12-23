#if DEBUG
import AppKit
import PewPewCore

/// `--scroll-test <out.png> [step] [interval-ms]`: a real scrolling capture of a PewPew
/// window like a chat app: a header, a still column with text, and a column the code
/// scrolls. The mouse and keyboard are never used. The window closes at the end; the
/// result goes to `out.png` and a log of every frame to `out.png.log`.
@MainActor
enum DebugScrollTest {
    /// `--scroll-replay <frames-dir> <out.png>`: joins frames written by `--record-frames`
    /// again, with the stitcher as it is now, and prints a line per frame.
    static func replay(_ dir: URL, to out: URL) {
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { $0.hasPrefix("frame-") && $0.hasSuffix(".png") }.sorted()
        var stitcher = ScrollStitcher()
        for (n, name) in files.enumerated() {
            guard let source = CGImageSourceCreateWithURL(dir.appendingPathComponent(name) as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { continue }
            let started = Date()
            let step = stitcher.add(image)
            let ms = Int((Date().timeIntervalSince(started) * 1000).rounded())
            print("\(n) \(ms)ms \(step) height=\(stitcher.height) other=\(stitcher.otherColumnMoved) area=\(String(describing: stitcher.area)) \(ScrollStitcher.debugNote)")
        }
        if let image = stitcher.image() { try? ImageComposer.writePNG(image, to: out, dpi: 72) }
        print("replayed \(files.count) frames -> \(out.path)")
    }

    static func runIfRequested() -> Bool {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--scroll-replay"), args.count > i + 2 {
            replay(URL(fileURLWithPath: args[i + 1], isDirectory: true), to: URL(fileURLWithPath: args[i + 2]))
            return true
        }
        guard let i = args.firstIndex(of: "--scroll-test"), args.count > i + 1 else { return false }
        let out = URL(fileURLWithPath: args[i + 1])
        let step = args.count > i + 2 ? CGFloat(Double(args[i + 2]) ?? 70) : 70
        let interval = args.count > i + 3 ? (Double(args[i + 3]) ?? 150) / 1000 : 0.15
        try? FileManager.default.removeItem(at: out)
        let screen = NSScreen.main!
        let size = NSSize(width: 860, height: 420)
        let window = NSWindow(contentRect: NSRect(x: screen.visibleFrame.midX - size.width / 2, y: screen.visibleFrame.midY - size.height / 2,
                                                  width: size.width, height: size.height),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "PewPew scroll test"
        window.level = .floating
        let content = NSView(frame: NSRect(origin: .zero, size: size))
        let header = NSTextField(labelWithString: "# team-test  ·  header that stays still")
        header.font = .boldSystemFont(ofSize: 16)
        header.frame = NSRect(x: 12, y: size.height - 34, width: 600, height: 24)
        content.addSubview(header)
        func column(_ x: CGFloat, _ width: CGFloat, _ prefix: String) -> NSScrollView {
            let scroll = NSTextView.scrollableTextView()
            scroll.frame = NSRect(x: x, y: 0, width: width, height: size.height - 44)
            let text = scroll.documentView as! NSTextView
            text.font = .systemFont(ofSize: 14)
            text.string = (1...220).map { n in
                "\(prefix) \(n): " + String(repeating: ["lorem ", "ipsum ", "dolor ", "amet "][n % 4], count: 1 + n % 7)
            }.joined(separator: "\n")
            content.addSubview(scroll)
            return scroll
        }
        let left = column(0, 400, "Channel")
        // "both": the left column also scrolls, up and by half the amount.
        let both = args.contains("both")
        let scroll = column(401, size.width - 401, "Reply")
        window.contentView = content
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        if both {
            // After layout: before it the text view cannot scroll that far.
            left.contentView.scroll(to: NSPoint(x: 0, y: 1200))
            left.reflectScrolledClipView(left.contentView)
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }

        let clip = scroll.contentView
        let area = window.convertToScreen(content.convert(content.bounds, to: nil)).integral
        let session = ScrollCapture(url: out)
        var result: URL?
        var done = false
        session.start(rect: area, screen: screen) { url in
            result = url
            done = true
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        while clip.bounds.minY < 1400 {
            clip.scroll(to: NSPoint(x: 0, y: clip.bounds.minY + step))
            scroll.reflectScrolledClipView(clip)
            if both {
                left.contentView.scroll(to: NSPoint(x: 0, y: max(0, left.contentView.bounds.minY - step / 2)))
                left.reflectScrolledClipView(left.contentView)
            }
            RunLoop.main.run(until: Date().addingTimeInterval(interval))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let scrolled = clip.bounds.minY
        if both { session.debugLog.append("left column at \(left.contentView.bounds.minY), started at 1200") }
        session.finish()
        let deadline = Date().addingTimeInterval(5)
        while !done && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        window.orderOut(nil)
        let scale = screen.backingScaleFactor
        var summary = "scroll-test failed: no image"
        if let result, let image = ImageComposer.loadImage(result) {
            summary = "scroll-test scale=\(scale) step=\(step) interval=\(interval) scrolled=\(scrolled) " +
                "image=\(CGFloat(image.width) / scale)x\(CGFloat(image.height) / scale) pt, column \(size.width - 401) pt wide"
        }
        print(summary)
        try? (session.debugLog + [summary]).joined(separator: "\n").write(to: out.appendingPathExtension("log"), atomically: true, encoding: .utf8)
        return true
    }
}
#endif
