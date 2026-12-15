import Foundation
import Testing
@testable import ScreenshotterCore

// Swift Testing. With only the Command Line Tools, run tests through `Scripts/test.sh`:
// it passes the macro plugin path that the CLT keep in a subfolder.
@Suite struct CaptureStoreTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func standardStoreLivesInCachesNotInAContainer() {
        let home = URL(fileURLWithPath: "/Users/test", isDirectory: true)
        let store = CaptureStore.standard(bundleIdentifier: "dev.screenshotter.app", home: home)
        #expect(store.directory.path == "/Users/test/Library/Caches/dev.screenshotter.app/captures")
        #expect(!store.directory.path.contains("/Library/Containers/"))
    }

    @Test func fileNameIsSortableAndStable() {
        let utc = TimeZone(identifier: "UTC")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 17, minute: 4, second: 7))!
        let name = CaptureStore.fileName(for: date, timeZone: utc)
        #expect(name == "Screenshot 2026-12-15 at 17.04.07.png")
    }

    @Test func newCaptureURLAvoidsCollisions() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = CaptureStore(directory: dir)
        let date = Date()
        let first = store.newCaptureURL(at: date)
        try Data().write(to: first)
        let second = store.newCaptureURL(at: date)
        #expect(first != second)
        #expect(second.lastPathComponent.hasSuffix(" (2).png"))
    }

    @Test func expiredCapturesFindsOnlyOldPNGs() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = Date()
        let old = dir.appendingPathComponent("old.png")
        let fresh = dir.appendingPathComponent("fresh.png")
        let other = dir.appendingPathComponent("old.txt")
        for url in [old, fresh, other] { try Data().write(to: url) }
        let eightDaysAgo = now.addingTimeInterval(-8 * 86_400)
        try FileManager.default.setAttributes([.modificationDate: eightDaysAgo], ofItemAtPath: old.path)
        try FileManager.default.setAttributes([.modificationDate: eightDaysAgo], ofItemAtPath: other.path)
        let expired = CaptureStore(directory: dir).expiredCaptures(olderThan: 7 * 86_400, now: now)
        #expect(expired.map(\.lastPathComponent) == ["old.png"])
    }
}
