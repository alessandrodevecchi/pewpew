// swift-tools-version: 6.2
import PackageDescription

// Screenshotter (working name): a menu bar screenshot tool for macOS.
// Build with SwiftPM and the Command Line Tools (no full Xcode needed):
//   swift build -c release
//   swift test
//
// Layers:
//   ScreenshotterCore: pure logic with no AppKit, testable with `swift test`
//                      (capture store, file naming, retention, Herdr targeting).
//   Screenshotter:     the menu bar app (capture, floating preview, drag out).

// Release builds optimize for size: the send animations run at the same frame rate as
// with -O and the binary is about 15% smaller.
let releaseSettings: [SwiftSetting] = [.unsafeFlags(["-Osize"], .when(configuration: .release))]

let package = Package(
    name: "Screenshotter",
    platforms: [
        .macOS(.v15)
    ],
    targets: [
        .target(name: "ScreenshotterCore", swiftSettings: releaseSettings),
        .executableTarget(
            name: "Screenshotter",
            dependencies: ["ScreenshotterCore"],
            swiftSettings: releaseSettings
        ),
        .testTarget(
            name: "ScreenshotterCoreTests",
            dependencies: ["ScreenshotterCore"]
        ),
    ]
)
