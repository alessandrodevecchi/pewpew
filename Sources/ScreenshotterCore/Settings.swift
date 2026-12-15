import Foundation

/// Corner of the screen where capture previews appear.
public enum PreviewCorner: String, Codable, CaseIterable, Sendable {
    case bottomLeft, bottomRight, topLeft, topRight

    public var title: String {
        switch self {
        case .bottomLeft: return "Bottom left"
        case .bottomRight: return "Bottom right"
        case .topLeft: return "Top left"
        case .topRight: return "Top right"
        }
    }
}

/// User settings. Stored as one JSON value so that new fields get defaults on upgrade.
public struct Settings: Codable, Equatable, Sendable {
    public var areaHotkey: Hotkey
    public var windowHotkey: Hotkey
    public var textHotkey: Hotkey
    /// Folder for "Save". `~` is expanded when used.
    public var saveFolder: String
    /// Days a temporary capture is kept. 0 keeps captures forever.
    public var retentionDays: Int
    public var previewCorner: PreviewCorner
    /// Seconds before a preview closes by itself. 0 keeps it until the user acts.
    public var autoCloseSeconds: Int
    public var closeAfterDrag: Bool
    public var playSound: Bool

    public static let `default` = Settings(
        areaHotkey: .defaultAreaCapture,
        windowHotkey: .defaultWindowCapture,
        textHotkey: .defaultTextCapture,
        saveFolder: "~/Pictures/Screenshots",
        retentionDays: 7,
        previewCorner: .bottomLeft,
        autoCloseSeconds: 0,
        closeAfterDrag: true,
        playSound: false
    )

    public init(
        areaHotkey: Hotkey, windowHotkey: Hotkey, textHotkey: Hotkey, saveFolder: String, retentionDays: Int,
        previewCorner: PreviewCorner, autoCloseSeconds: Int, closeAfterDrag: Bool, playSound: Bool
    ) {
        self.areaHotkey = areaHotkey
        self.windowHotkey = windowHotkey
        self.textHotkey = textHotkey
        self.saveFolder = saveFolder
        self.retentionDays = retentionDays
        self.previewCorner = previewCorner
        self.autoCloseSeconds = autoCloseSeconds
        self.closeAfterDrag = closeAfterDrag
        self.playSound = playSound
    }

    // Missing keys fall back to the defaults, so older stored settings keep working.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings.default
        areaHotkey = try c.decodeIfPresent(Hotkey.self, forKey: .areaHotkey) ?? d.areaHotkey
        windowHotkey = try c.decodeIfPresent(Hotkey.self, forKey: .windowHotkey) ?? d.windowHotkey
        textHotkey = try c.decodeIfPresent(Hotkey.self, forKey: .textHotkey) ?? d.textHotkey
        saveFolder = try c.decodeIfPresent(String.self, forKey: .saveFolder) ?? d.saveFolder
        retentionDays = try c.decodeIfPresent(Int.self, forKey: .retentionDays) ?? d.retentionDays
        previewCorner = try c.decodeIfPresent(PreviewCorner.self, forKey: .previewCorner) ?? d.previewCorner
        autoCloseSeconds = try c.decodeIfPresent(Int.self, forKey: .autoCloseSeconds) ?? d.autoCloseSeconds
        closeAfterDrag = try c.decodeIfPresent(Bool.self, forKey: .closeAfterDrag) ?? d.closeAfterDrag
        playSound = try c.decodeIfPresent(Bool.self, forKey: .playSound) ?? d.playSound
    }

    /// `saveFolder` with `~` expanded.
    public func saveFolderURL(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        if saveFolder.hasPrefix("~") {
            let rest = saveFolder.dropFirst().drop(while: { $0 == "/" })
            return home.appendingPathComponent(String(rest), isDirectory: true)
        }
        return URL(fileURLWithPath: saveFolder, isDirectory: true)
    }

    /// Retention as a time interval, or `nil` when captures are kept forever.
    public var retentionInterval: TimeInterval? {
        retentionDays > 0 ? TimeInterval(retentionDays) * 86_400 : nil
    }
}

/// Loads and saves `Settings` in a `UserDefaults` domain.
public final class SettingsStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "settings.v1"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> Settings {
        guard let data = defaults.data(forKey: key),
              let settings = try? JSONDecoder().decode(Settings.self, from: data)
        else { return .default }
        return settings
    }

    public func save(_ settings: Settings) {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: key)
        }
    }
}
