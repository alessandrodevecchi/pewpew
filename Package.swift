// swift-tools-version: 6.2
import PackageDescription

// PewPew: a menu bar screenshot tool for macOS.
// Build with SwiftPM and the Command Line Tools (no full Xcode needed):
//   swift build -c release
//   swift test
//
// Layers:
//   PewPewCore: pure logic with no AppKit, testable with `swift test`
//                      (capture store, file naming, retention, Herdr targeting).
//   PewPew:     the menu bar app (capture, floating preview, drag out).

// Release builds optimize for size: the send animations run at the same frame rate as
// with -O and the binary is about 15% smaller.
let releaseSettings: [SwiftSetting] = [.unsafeFlags(["-Osize"], .when(configuration: .release))]
// The app exports no symbols: nothing loads it as a library. Without an export table,
// strip can also drop the symbol table, about 60 KB in all.
let releaseLinker: [LinkerSetting] = [
    .unsafeFlags(["-Xlinker", "-no_exported_symbols"], .when(configuration: .release))
]

let package = Package(
    name: "PewPew",
    platforms: [
        .macOS(.v15)
    ],
    targets: [
        .target(name: "PewPewCore", swiftSettings: releaseSettings),
        .executableTarget(
            name: "PewPew",
            dependencies: ["PewPewCore"],
            swiftSettings: releaseSettings,
            linkerSettings: releaseLinker
        ),
        .testTarget(
            name: "PewPewCoreTests",
            dependencies: ["PewPewCore"]
        ),
    ]
)
