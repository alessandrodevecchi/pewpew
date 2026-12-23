import AppKit

// Menu bar app: no Dock icon (LSUIElement in Info.plist, accessory policy here for
// `swift run`).
// Started by Chrome as the native messaging host of the PewPew extension.
if ChromeHost.isRequested() { ChromeHost.run() }
// Started by the app itself to recognize text in a capture (see TextRecognizer).
if TextRecognizer.isRequested() { TextRecognizer.runChild() }

MainActor.assumeIsolated {
    let app = NSApplication.shared
    BeautifyFrames.install()
    #if DEBUG
    if DebugSnapshot.runIfRequested() || DebugExtensionIcons.runIfRequested() || DebugScrollTest.runIfRequested() { exit(0) }
    #endif
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
