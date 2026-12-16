import Foundation
import Testing
@testable import PewPewCore

@Suite struct SettingsTests {
    @Test func hotkeyDisplayUsesMenuOrder() {
        #expect(Hotkey.defaultAreaCapture.displayString == "⌥⇧⌘4")
        let all = Hotkey(keyCode: 11, modifiers: Hotkey.command | Hotkey.shift | Hotkey.option | Hotkey.control)
        #expect(all.displayString == "⌃⌥⇧⌘B")
    }

    @Test func hotkeyNeedsCommandControlOrOption() {
        #expect(!Hotkey(keyCode: 0, modifiers: Hotkey.shift).isValid)
        #expect(Hotkey(keyCode: 0, modifiers: Hotkey.option).isValid)
    }

    @Test func hotkeyDropsIrrelevantModifierBits() {
        let capsLock: UInt = 1 << 16
        let key = Hotkey(keyCode: 0, modifiers: Hotkey.command | capsLock)
        #expect(key.modifiers == Hotkey.command)
    }

    @Test func saveFolderExpandsTilde() {
        var settings = Settings.default
        let home = URL(fileURLWithPath: "/Users/test", isDirectory: true)
        #expect(settings.saveFolderURL(home: home).path == "/Users/test/Pictures/Screenshots")
        settings.saveFolder = "/Volumes/Shots"
        #expect(settings.saveFolderURL(home: home).path == "/Volumes/Shots")
    }

    @Test func retentionZeroMeansForever() {
        var settings = Settings.default
        #expect(settings.retentionInterval == TimeInterval(604_800))
        settings.retentionDays = 0
        #expect(settings.retentionInterval == nil)
    }

    @Test func storeRoundTripsAndFillsMissingKeys() throws {
        let suite = "pewpew.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = SettingsStore(defaults: defaults)
        #expect(store.load() == .default)

        var changed = Settings.default
        changed.retentionDays = 30
        changed.previewCorner = .topRight
        store.save(changed)
        #expect(store.load() == changed)

        // Older stored JSON without newer keys still decodes, with defaults for the rest.
        defaults.set(Data(#"{"retentionDays": 3}"#.utf8), forKey: "settings.v1")
        let partial = store.load()
        #expect(partial.retentionDays == 3)
        #expect(partial.areaHotkey == Hotkey.defaultAreaCapture)
    }

    @Test func themeRoundTripsAndUnknownFallsBack() throws {
        var settings = Settings.default
        settings.theme = .tracer
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(Settings.self, from: data).theme == .tracer)
        let unknown = try JSONDecoder().decode(Settings.self, from: Data(#"{"theme": "neon"}"#.utf8))
        #expect(unknown.theme == .pewpew)
        #expect(AppTheme.allCases.count == 5)
    }

    @Test func pinScreenEffectIsOffWhenMissingAndRoundTrips() throws {
        #expect(!Settings.default.pinScreenEffect)
        let older = try JSONDecoder().decode(Settings.self, from: Data(#"{"theme": "tracer", "sendAnimation": false}"#.utf8))
        #expect(!older.pinScreenEffect)
        var settings = Settings.default
        settings.pinScreenEffect = true
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(Settings.self, from: data).pinScreenEffect)
    }

    @Test func clearedShortcutStaysClearedAfterReload() throws {
        let suite = "pewpew.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(defaults: defaults)
        var settings = Settings.default
        settings.textHotkey = nil
        store.save(settings)
        let loaded = store.load()
        #expect(loaded.textHotkey == nil)
        #expect(loaded.areaHotkey == Hotkey.defaultAreaCapture)
        #expect(loaded.sendLatestHotkey == Hotkey.defaultSendLatest)
    }

    @Test func migratesSettingsFromTheOldDomainOnce() throws {
        let old = try #require(UserDefaults(suiteName: "pewpew.tests.old.\(UUID().uuidString)"))
        let new = try #require(UserDefaults(suiteName: "pewpew.tests.new.\(UUID().uuidString)"))
        var stored = Settings.default
        stored.retentionDays = 30
        SettingsStore(defaults: old).save(stored)
        let store = SettingsStore(defaults: new)
        store.migrate(from: old)
        #expect(store.load().retentionDays == 30)
        // A second run keeps what the new app saved since.
        var changed = store.load()
        changed.retentionDays = 1
        store.save(changed)
        store.migrate(from: old)
        #expect(store.load().retentionDays == 1)
    }
}
