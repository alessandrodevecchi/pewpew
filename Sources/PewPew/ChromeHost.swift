import AppKit
import PewPewCore

/// Chrome native messaging host for the PewPew Chrome extension.
///
/// Chrome starts the PewPew binary with the extension origin as its first argument and
/// writes one length-prefixed JSON message to stdin: `{"type":"capture","png":"<base64>"}`,
/// with an optional `"action":"edit"`, or `{"type":"ping"}` to check the connection.
/// The host saves the PNG in the captures folder and tells the running app, which shows
/// the preview. When the app is not running, the image opens in the editor instead.
/// Every reply carries the app's theme, which the extension uses for its own look.
enum ChromeHost {
    static let captureNotification = Notification.Name("dev.pewpew.app.chrome-capture")
    /// Closes the preview of the file in `object`; tests use it to clean up after themselves.
    static let closeNotification = Notification.Name("dev.pewpew.app.close-preview")

    static func isRequested(_ arguments: [String] = CommandLine.arguments) -> Bool {
        arguments.dropFirst().first?.hasPrefix("chrome-extension://") == true
    }

    static func run() -> Never {
        do {
            let message = try readMessage()
            if message["type"] as? String == "ping" {
                let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
                writeMessage(["ok": true, "version": version, "theme": theme])
                exit(0)
            }
            guard message["type"] as? String == "capture",
                  let base64 = message["png"] as? String,
                  let png = Data(base64Encoded: base64), png.starts(with: [0x89, 0x50, 0x4E, 0x47])
            else { throw HostError("expected a PNG capture") }

            var store = CaptureStore.standard(bundleIdentifier: "dev.pewpew.app")
            #if DEBUG
            // Automated tests write to their own folder and leave the running app alone.
            if let dir = ProcessInfo.processInfo.environment["PEWPEW_TEST_CAPTURES"] {
                store = CaptureStore(directory: URL(fileURLWithPath: dir))
                try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
                let url = store.newCaptureURL()
                try png.write(to: url)
                writeMessage(["ok": true, "path": url.path])
                exit(0)
            }
            #endif
            try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
            let url = store.newCaptureURL()
            try png.write(to: url)

            if NSRunningApplication.runningApplications(withBundleIdentifier: "dev.pewpew.app").isEmpty {
                let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "dev.pewpew.app")
                    ?? URL(fileURLWithPath: NSHomeDirectory() + "/Applications/PewPew.app")
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                process.arguments = ["-a", app.path, url.path]
                try process.run()
                process.waitUntilExit()
            } else {
                // "edit" opens the editor; anything else follows the app's settings.
                let action = message["action"] as? String == "edit" ? "edit" : "app"
                DistributedNotificationCenter.default().postNotificationName(
                    captureNotification, object: url.path, userInfo: ["action": action],
                    deliverImmediately: true)
            }
            writeMessage(["ok": true, "path": url.path, "theme": theme])
        } catch {
            writeMessage(["ok": false, "error": "\(error)"])
        }
        exit(0)
    }

    /// The theme chosen in PewPew's settings.
    private static var theme: String { SettingsStore().load().theme.rawValue }

    private struct HostError: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    private static func readMessage() throws -> [String: Any] {
        let stdin = FileHandle.standardInput
        let header = stdin.readData(ofLength: 4)
        guard header.count == 4 else { throw HostError("no message") }
        let length = header.withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self).littleEndian) }
        guard length > 0, length < 64 << 20 else { throw HostError("bad message length") }
        var body = Data()
        while body.count < length {
            let chunk = stdin.readData(ofLength: length - body.count)
            if chunk.isEmpty { break }
            body.append(chunk)
        }
        guard body.count == length,
              let object = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        else { throw HostError("bad message") }
        return object
    }

    private static func writeMessage(_ object: [String: Any]) {
        guard let body = try? JSONSerialization.data(withJSONObject: object) else { return }
        var length = UInt32(body.count).littleEndian
        let out = FileHandle.standardOutput
        out.write(Data(bytes: &length, count: 4))
        out.write(body)
    }
}
