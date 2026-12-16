import Foundation
import ScreenshotterCore

/// Takes a capture with the system `screencapture` tool.
///
/// `screencapture -i` gives the native selection UI on every display: drag for an area,
/// Space to switch to window mode, Esc to cancel. A custom ScreenCaptureKit overlay can
/// replace it later if it turns out to be too slow (docs/plan.md, phase 2).
enum CaptureMode {
    case area
    case window
}

enum Capturer {
    /// Runs the capture and calls `completion` on the main actor with the file URL,
    /// or `nil` when the user cancelled or the capture failed.
    static func capture(
        _ mode: CaptureMode,
        to url: URL,
        playSound: Bool,
        windowShadow: Bool = true,
        completion: @escaping @MainActor (URL?) -> Void
    ) {
        var args = ["-i"]
        if mode == .window { args.append("-W") }
        if !windowShadow { args.append("-o") }
        if !playSound { args.append("-x") }
        args.append(url.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = args
        process.terminationHandler = { _ in
            let exists = FileManager.default.fileExists(atPath: url.path)
            Task { @MainActor in completion(exists ? url : nil) }
        }
        do {
            try process.run()
        } catch {
            Task { @MainActor in completion(nil) }
        }
    }
}
