import Foundation

/// A global keyboard shortcut: a virtual key code plus modifier flags.
///
/// `modifiers` stores raw `NSEvent.ModifierFlags` values. The constants are repeated here so
/// that Core stays free of AppKit and can be unit tested.
public struct Hotkey: Codable, Equatable, Sendable {
    public var keyCode: UInt32
    public var modifiers: UInt

    public static let shift: UInt = 1 << 17
    public static let control: UInt = 1 << 18
    public static let option: UInt = 1 << 19
    public static let command: UInt = 1 << 20
    public static let relevantModifiers: UInt = shift | control | option | command

    public init(keyCode: UInt32, modifiers: UInt) {
        self.keyCode = keyCode
        self.modifiers = modifiers & Self.relevantModifiers
    }

    /// `⇧⌘2`. macOS uses `⇧⌘3/4/5` and `⌃⇧⌘3/4/5` for its own screenshots, not `⇧⌘1/2`.
    public static let defaultAreaCapture = Hotkey(keyCode: 19, modifiers: shift | command)
    /// `⇧⌘1`.
    public static let defaultWindowCapture = Hotkey(keyCode: 18, modifiers: shift | command)
    /// `⌥⇧⌘2`: select an area and copy its text.
    public static let defaultTextCapture = Hotkey(keyCode: 19, modifiers: option | shift | command)
    /// `⌥⇧⌘1`: send the latest capture to the focused Herdr agent.
    public static let defaultSendLatest = Hotkey(keyCode: 18, modifiers: option | shift | command)
    /// `⌥⇧⌘3`: select an area and scroll it. `⇧⌘3` is the system's screen capture.
    public static let defaultScrollCapture = Hotkey(keyCode: 20, modifiers: option | shift | command)

    /// A shortcut needs at least one of Command, Control or Option, so typing never triggers it.
    public var isValid: Bool {
        modifiers & (Self.command | Self.control | Self.option) != 0
    }

    /// Human-readable form in the order macOS menus use, for example `⌃⌥⇧⌘4`.
    public var displayString: String {
        var s = ""
        if modifiers & Self.control != 0 { s += "⌃" }
        if modifiers & Self.option != 0 { s += "⌥" }
        if modifiers & Self.shift != 0 { s += "⇧" }
        if modifiers & Self.command != 0 { s += "⌘" }
        return s + Self.keyName(for: keyCode)
    }

    /// Name of a key on the ANSI layout, used for display only.
    public static func keyName(for keyCode: UInt32) -> String {
        keyNames[keyCode] ?? "Key \(keyCode)"
    }

    private static let keyNames: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
        11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
        18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
        27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
        36: "↩", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/",
        45: "N", 46: "M", 47: ".", 48: "⇥", 49: "Space", 50: "`", 51: "⌫", 53: "⎋",
        96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8", 101: "F9", 103: "F11",
        109: "F10", 111: "F12", 118: "F4", 120: "F2", 122: "F1",
        123: "←", 124: "→", 125: "↓", 126: "↑",
    ]
}
