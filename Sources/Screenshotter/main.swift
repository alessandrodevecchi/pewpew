import AppKit
import ScreenshotterCore

// Placeholder entry point. The menu bar app, capture and floating preview come in
// phase 3 of docs/plan.md, after the validation spikes in phase 2.
let store = CaptureStore.standard(bundleIdentifier: "dev.screenshotter.app")
print("Captures directory: \(store.directory.path)")
