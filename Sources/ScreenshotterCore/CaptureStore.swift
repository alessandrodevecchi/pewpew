import Foundation

/// Where captures live before the user saves them.
///
/// Captures go to `~/Library/Caches/<bundle id>/captures`, never to an app container.
/// Terminals started by Herdr Core are their own responsible process for macOS privacy
/// checks, so they cannot read `~/Library/Containers/*` without Full Disk Access, while
/// `~/Library/Caches` is readable. See docs/spec.md, "Temporary files".
public struct CaptureStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// The default store for a bundle identifier, under the user's Caches folder.
    public static func standard(
        bundleIdentifier: String,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> CaptureStore {
        let dir = home
            .appendingPathComponent("Library/Caches", isDirectory: true)
            .appendingPathComponent(bundleIdentifier, isDirectory: true)
            .appendingPathComponent("captures", isDirectory: true)
        return CaptureStore(directory: dir)
    }

    /// File name for a capture taken at `date`, for example `Screenshot 2026-12-15 at 18.04.07.png`.
    /// The name has no characters that need quoting in a shell except spaces, and it sorts by time.
    public static func fileName(for date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return "Screenshot \(formatter.string(from: date)).png"
    }

    /// A URL for a new capture that does not collide with an existing file.
    public func newCaptureURL(at date: Date = Date(), fileManager: FileManager = .default) -> URL {
        let base = Self.fileName(for: date)
        var candidate = directory.appendingPathComponent(base)
        var counter = 2
        while fileManager.fileExists(atPath: candidate.path) {
            let stem = (base as NSString).deletingPathExtension
            candidate = directory.appendingPathComponent("\(stem) (\(counter)).png")
            counter += 1
        }
        return candidate
    }

    /// Captures older than `maxAge`, which the app deletes on launch and once a day.
    public func expiredCaptures(
        olderThan maxAge: TimeInterval,
        now: Date = Date(),
        fileManager: FileManager = .default
    ) -> [URL] {
        guard let items = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return items.filter { url in
            guard url.pathExtension.lowercased() == "png",
                  let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                      .contentModificationDate
            else { return false }
            return now.timeIntervalSince(modified) > maxAge
        }
    }
}
