import AppKit
import PewPewCore

/// Sends a capture to a Herdr agent: the capture's file goes on the clipboard, the agent's
/// pane gets focus, and Herdr's `terminal.paste` drops the file into the prompt (as a path,
/// without pressing Enter). The previous clipboard comes back afterwards.
@MainActor
enum HerdrSender {
    enum SendError: LocalizedError {
        case herdrNotFound
        case noFocusedAgent
        case focusFailed(String)
        case pasteFailed(String)

        var errorDescription: String? {
            switch self {
            case .herdrNotFound: return "Herdr is not installed or `herdr-app` is not on the usual paths."
            case .noFocusedAgent: return "No agent is focused in the Herdr window."
            case .focusFailed(let t): return "Herdr did not focus \(t)."
            case .pasteFailed(let m): return "Herdr could not paste: \(m)"
            }
        }
    }

    static var isAvailable: Bool { Shell.find("herdr-app") != nil }

    /// Focused agent, then the other agents. Empty when Herdr is not running. Runs two
    /// tools with a timeout each: call it off the main thread.
    nonisolated static func targets() -> (focused: String?, list: [HerdrTerminal]) {
        let focused = focusedAgent()
        guard let hc = Shell.find("hc"), let out = Shell.run(hc, ["ls"]), out.status == 0,
              let terminals = HerdrParsing.terminals(fromListJSON: out.stdout)
        else { return (focused, []) }
        return (focused, HerdrParsing.sendTargets(terminals, focused: focused))
    }

    nonisolated static func focusedAgent() -> String? {
        guard let app = Shell.find("herdr-app"), let out = Shell.run(app, ["status"]), out.status == 0 else { return nil }
        return HerdrParsing.focusedAgent(fromStatusJSON: out.stdout)
    }

    /// Sends `url` to `terminal`, or to the focused agent when `terminal` is nil.
    static func send(_ url: URL, to terminal: String?, completion: @escaping @MainActor (Error?) -> Void) {
        guard let app = Shell.find("herdr-app") else { return completion(SendError.herdrNotFound) }
        let saved = ClipboardSnapshot.take()
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([url as NSURL])

        Task.detached {
            let error = Self.focusAndPaste(app: app, terminal: terminal)
            // Report at once, so the preview closes as soon as the paste is done.
            await MainActor.run { completion(error) }
            // Give Herdr time to read the clipboard before restoring it.
            try? await Task.sleep(for: .milliseconds(700))
            await MainActor.run { saved.restore() }
        }
    }

    nonisolated private static func focusAndPaste(app: String, terminal: String?) -> Error? {
        let target: String
        if let terminal {
            target = terminal
        } else if let out = Shell.run(app, ["status"]), out.status == 0,
                  let focused = HerdrParsing.focusedAgent(fromStatusJSON: out.stdout) {
            target = focused
        } else {
            return SendError.noFocusedAgent
        }
        _ = Shell.run(app, ["do", "agent.focus", "--terminal", target])
        _ = Shell.run(app, ["do", "pane.focus", "--terminal", target])
        // Never paste into a terminal other than the target.
        guard let status = Shell.run(app, ["status"]),
              HerdrParsing.focusedAgent(fromStatusJSON: status.stdout) == target
        else { return SendError.focusFailed(target) }
        guard let paste = Shell.run(app, ["do", "terminal.paste"]) else {
            return SendError.pasteFailed("herdr-app did not run")
        }
        let text = String(decoding: paste.stdout, as: UTF8.self)
        if paste.status != 0 || text.contains("\"error\"") {
            return SendError.pasteFailed(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }
}

/// Copy of every item and type on the general pasteboard, to put it back later.
struct ClipboardSnapshot: Sendable {
    private let items: [[String: Data]]

    @MainActor static func take() -> ClipboardSnapshot {
        let items = (NSPasteboard.general.pasteboardItems ?? []).map { item in
            var types: [String: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) { types[type.rawValue] = data }
            }
            return types
        }
        return ClipboardSnapshot(items: items)
    }

    @MainActor func restore() {
        let pb = NSPasteboard.general
        pb.clearContents()
        guard !items.isEmpty else { return }
        let restored = items.map { types -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in types { item.setData(data, forType: NSPasteboard.PasteboardType(type)) }
            return item
        }
        pb.writeObjects(restored)
    }
}

/// Runs command-line tools. GUI apps start with a minimal PATH, so tools are looked up in
/// the usual install folders.
enum Shell {
    struct Output: Sendable {
        let status: Int32
        let stdout: Data
    }

    nonisolated static func find(_ name: String) -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let envPath = ProcessInfo.processInfo.environment["PATH"]?.split(separator: ":").map(String.init) ?? []
        let dirs = ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "\(home)/bin"] + envPath
        return dirs.map { "\($0)/\(name)" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Runs `path` with `args` and a timeout. Returns nil when it cannot start or times out.
    nonisolated static func run(_ path: String, _ args: [String], timeout: TimeInterval = 5) -> Output? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }

        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        if done.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            return nil
        }
        return Output(status: process.terminationStatus, stdout: data)
    }
}
