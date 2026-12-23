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

/// How previews are placed on screen.
public enum PreviewPlacement: String, Codable, CaseIterable, Sendable {
    /// Stacked in `previewCorner`.
    case corner
    /// Free windows that open next to the captured area.
    case nearCapture
}

/// User settings. Stored as one JSON value so that new fields get defaults on upgrade.
public struct Settings: Codable, Equatable, Sendable {
    /// Shortcuts; `nil` leaves the command without one.
    public var areaHotkey: Hotkey?
    public var windowHotkey: Hotkey?
    public var textHotkey: Hotkey?
    public var sendLatestHotkey: Hotkey?
    public var scrollHotkey: Hotkey?
    /// Folder for "Save". `~` is expanded when used.
    public var saveFolder: String
    /// Days a temporary capture is kept. 0 keeps captures forever.
    public var retentionDays: Int
    public var previewCorner: PreviewCorner
    /// Seconds before a preview closes by itself. 0 keeps it until the user acts.
    public var autoCloseSeconds: Int
    public var closeAfterDrag: Bool
    public var playSound: Bool
    public var previewPlacement: PreviewPlacement
    /// After a capture: show the preview.
    public var showPreview: Bool
    /// After a capture: copy the image to the clipboard.
    public var copyAfterCapture: Bool
    /// After a capture: save a copy to `saveFolder`.
    public var saveAfterCapture: Bool
    /// After a capture: open the editor instead of the preview.
    public var openEditorAfterCapture: Bool
    /// Keep the window shadow in window captures.
    public var windowShadow: Bool
    /// OCR: join recognized lines with spaces instead of line breaks.
    public var ocrJoinLines: Bool
    public var theme: AppTheme
    /// Play the theme's animation when a capture is sent to Herdr.
    public var sendAnimation: Bool
    /// Show the theme's screen effect over pinned captures: scanlines, pixel grid.
    public var pinScreenEffect: Bool
    /// New handheld pins start with the slim body.
    public var pinSlim: Bool

    public static let `default` = Settings(
        areaHotkey: .defaultAreaCapture,
        windowHotkey: .defaultWindowCapture,
        textHotkey: .defaultTextCapture,
        sendLatestHotkey: .defaultSendLatest,
        scrollHotkey: .defaultScrollCapture,
        saveFolder: "~/Pictures/Screenshots",
        retentionDays: 7,
        previewCorner: .bottomLeft,
        autoCloseSeconds: 0,
        closeAfterDrag: true,
        playSound: false,
        previewPlacement: .corner,
        showPreview: true,
        copyAfterCapture: false,
        saveAfterCapture: false,
        openEditorAfterCapture: false,
        windowShadow: true,
        ocrJoinLines: false,
        theme: .pewpew,
        sendAnimation: true,
        pinScreenEffect: false,
        pinSlim: false
    )

    public init(
        areaHotkey: Hotkey?, windowHotkey: Hotkey?, textHotkey: Hotkey?, sendLatestHotkey: Hotkey? = nil,
        scrollHotkey: Hotkey? = nil, saveFolder: String, retentionDays: Int,
        previewCorner: PreviewCorner, autoCloseSeconds: Int, closeAfterDrag: Bool, playSound: Bool,
        previewPlacement: PreviewPlacement = .corner, showPreview: Bool = true, copyAfterCapture: Bool = false,
        saveAfterCapture: Bool = false, openEditorAfterCapture: Bool = false, windowShadow: Bool = true,
        ocrJoinLines: Bool = false, theme: AppTheme = .pewpew, sendAnimation: Bool = true,
        pinScreenEffect: Bool = false, pinSlim: Bool = false
    ) {
        self.areaHotkey = areaHotkey
        self.windowHotkey = windowHotkey
        self.textHotkey = textHotkey
        self.sendLatestHotkey = sendLatestHotkey
        self.scrollHotkey = scrollHotkey
        self.saveFolder = saveFolder
        self.retentionDays = retentionDays
        self.previewCorner = previewCorner
        self.autoCloseSeconds = autoCloseSeconds
        self.closeAfterDrag = closeAfterDrag
        self.playSound = playSound
        self.previewPlacement = previewPlacement
        self.showPreview = showPreview
        self.copyAfterCapture = copyAfterCapture
        self.saveAfterCapture = saveAfterCapture
        self.openEditorAfterCapture = openEditorAfterCapture
        self.windowShadow = windowShadow
        self.ocrJoinLines = ocrJoinLines
        self.theme = theme
        self.sendAnimation = sendAnimation
        self.pinScreenEffect = pinScreenEffect
        self.pinSlim = pinSlim
    }

    // Missing keys fall back to the defaults, so older stored settings keep working.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings.default
        // A missing key gets the default; an explicit null means "no shortcut".
        func hotkey(_ key: CodingKeys, _ fallback: Hotkey?) throws -> Hotkey? {
            guard c.contains(key) else { return fallback }
            if try c.decodeNil(forKey: key) { return nil }
            return try c.decode(Hotkey.self, forKey: key)
        }
        areaHotkey = try hotkey(.areaHotkey, d.areaHotkey)
        windowHotkey = try hotkey(.windowHotkey, d.windowHotkey)
        textHotkey = try hotkey(.textHotkey, d.textHotkey)
        sendLatestHotkey = try hotkey(.sendLatestHotkey, d.sendLatestHotkey)
        scrollHotkey = try hotkey(.scrollHotkey, d.scrollHotkey)
        saveFolder = try c.decodeIfPresent(String.self, forKey: .saveFolder) ?? d.saveFolder
        retentionDays = try c.decodeIfPresent(Int.self, forKey: .retentionDays) ?? d.retentionDays
        previewCorner = try c.decodeIfPresent(PreviewCorner.self, forKey: .previewCorner) ?? d.previewCorner
        autoCloseSeconds = try c.decodeIfPresent(Int.self, forKey: .autoCloseSeconds) ?? d.autoCloseSeconds
        closeAfterDrag = try c.decodeIfPresent(Bool.self, forKey: .closeAfterDrag) ?? d.closeAfterDrag
        playSound = try c.decodeIfPresent(Bool.self, forKey: .playSound) ?? d.playSound
        previewPlacement = try c.decodeIfPresent(PreviewPlacement.self, forKey: .previewPlacement) ?? d.previewPlacement
        showPreview = try c.decodeIfPresent(Bool.self, forKey: .showPreview) ?? d.showPreview
        copyAfterCapture = try c.decodeIfPresent(Bool.self, forKey: .copyAfterCapture) ?? d.copyAfterCapture
        saveAfterCapture = try c.decodeIfPresent(Bool.self, forKey: .saveAfterCapture) ?? d.saveAfterCapture
        openEditorAfterCapture = try c.decodeIfPresent(Bool.self, forKey: .openEditorAfterCapture) ?? d.openEditorAfterCapture
        windowShadow = try c.decodeIfPresent(Bool.self, forKey: .windowShadow) ?? d.windowShadow
        ocrJoinLines = try c.decodeIfPresent(Bool.self, forKey: .ocrJoinLines) ?? d.ocrJoinLines
        // An unknown theme (from a newer build) falls back to the default.
        theme = (try? c.decodeIfPresent(AppTheme.self, forKey: .theme)) ?? d.theme
        sendAnimation = try c.decodeIfPresent(Bool.self, forKey: .sendAnimation) ?? d.sendAnimation
        pinScreenEffect = try c.decodeIfPresent(Bool.self, forKey: .pinScreenEffect) ?? d.pinScreenEffect
        pinSlim = try c.decodeIfPresent(Bool.self, forKey: .pinSlim) ?? d.pinSlim
    }

    enum CodingKeys: String, CodingKey {
        case areaHotkey, windowHotkey, textHotkey, sendLatestHotkey, scrollHotkey, saveFolder, retentionDays, previewCorner
        case autoCloseSeconds, closeAfterDrag, playSound, previewPlacement, showPreview, copyAfterCapture
        case saveAfterCapture, openEditorAfterCapture, windowShadow, ocrJoinLines, theme, sendAnimation, pinScreenEffect, pinSlim
    }

    // Written by hand so that a cleared shortcut is stored as null, not left out (which
    // would bring the default back on the next load).
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(areaHotkey, forKey: .areaHotkey)
        try c.encode(windowHotkey, forKey: .windowHotkey)
        try c.encode(textHotkey, forKey: .textHotkey)
        try c.encode(sendLatestHotkey, forKey: .sendLatestHotkey)
        try c.encode(scrollHotkey, forKey: .scrollHotkey)
        try c.encode(saveFolder, forKey: .saveFolder)
        try c.encode(retentionDays, forKey: .retentionDays)
        try c.encode(previewCorner, forKey: .previewCorner)
        try c.encode(autoCloseSeconds, forKey: .autoCloseSeconds)
        try c.encode(closeAfterDrag, forKey: .closeAfterDrag)
        try c.encode(playSound, forKey: .playSound)
        try c.encode(previewPlacement, forKey: .previewPlacement)
        try c.encode(showPreview, forKey: .showPreview)
        try c.encode(copyAfterCapture, forKey: .copyAfterCapture)
        try c.encode(saveAfterCapture, forKey: .saveAfterCapture)
        try c.encode(openEditorAfterCapture, forKey: .openEditorAfterCapture)
        try c.encode(windowShadow, forKey: .windowShadow)
        try c.encode(ocrJoinLines, forKey: .ocrJoinLines)
        try c.encode(theme, forKey: .theme)
        try c.encode(sendAnimation, forKey: .sendAnimation)
        try c.encode(pinScreenEffect, forKey: .pinScreenEffect)
        try c.encode(pinSlim, forKey: .pinSlim)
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

    /// Copies the stored settings from `domain` when this store has none yet. The app
    /// was called Screenshotter, with its settings in the `dev.screenshotter.app` domain.
    public func migrate(from domain: UserDefaults?) {
        guard defaults.data(forKey: key) == nil, let data = domain?.data(forKey: key) else { return }
        defaults.set(data, forKey: key)
    }

    public func save(_ settings: Settings) {
        if let data = try? JSONEncoder().encode(settings) {
            defaults.set(data, forKey: key)
        }
    }
}
