import AppKit
import Carbon.HIToolbox
import ScreenshotterCore

/// A system-wide shortcut registered with Carbon `RegisterEventHotKey`.
///
/// Carbon hotkeys work from any app and need no Accessibility or Input Monitoring
/// permission. Adapted from TalkieTalkie's `GlobalHotkey`.
@MainActor
final class GlobalHotkey {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private let hotKeyIDValue: UInt32
    private let onPress: () -> Void

    /// `id` must be unique per instance: all hotkeys share the application event target,
    /// so the callback filters on it.
    init(id: UInt32, onPress: @escaping () -> Void) {
        self.hotKeyIDValue = id
        self.onPress = onPress
    }

    /// Registers the shortcut, replacing any previous one. Returns `false` when the
    /// combination is invalid or already taken by another app.
    @discardableResult
    func register(_ hotkey: Hotkey) -> Bool {
        unregister()
        guard hotkey.isValid else { return false }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        guard InstallEventHandler(
            GetApplicationEventTarget(), Self.eventCallback, 1, &eventType, selfPtr, &eventHandlerRef
        ) == noErr else { return false }

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: hotKeyIDValue)
        let status = RegisterEventHotKey(
            hotkey.keyCode, Self.carbonModifiers(hotkey.modifiers), hotKeyID,
            GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr {
            unregister()
            return false
        }
        return true
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    // 'SSHT'
    private static let signature: OSType = 0x5353_4854

    private static let eventCallback: EventHandlerUPP = { _, event, userData in
        guard let event, let userData else { return noErr }
        let instance = Unmanaged<GlobalHotkey>.fromOpaque(userData).takeUnretainedValue()
        var firedID = EventHotKeyID()
        let status = GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
            nil, MemoryLayout<EventHotKeyID>.size, nil, &firedID)
        return MainActor.assumeIsolated {
            // Not ours: let the event reach the handler of the other hotkey.
            guard status == noErr, firedID.id == instance.hotKeyIDValue else {
                return OSStatus(eventNotHandledErr)
            }
            instance.onPress()
            return noErr
        }
    }

    static func carbonModifiers(_ raw: UInt) -> UInt32 {
        var carbon: UInt32 = 0
        if raw & Hotkey.command != 0 { carbon |= UInt32(cmdKey) }
        if raw & Hotkey.option != 0 { carbon |= UInt32(optionKey) }
        if raw & Hotkey.control != 0 { carbon |= UInt32(controlKey) }
        if raw & Hotkey.shift != 0 { carbon |= UInt32(shiftKey) }
        return carbon
    }
}
