import AppKit

// Menu bar app: no Dock icon (LSUIElement in Info.plist, accessory policy here for
// `swift run`).
MainActor.assumeIsolated {
    let app = NSApplication.shared
    if DebugSnapshot.runIfRequested() { exit(0) }
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
