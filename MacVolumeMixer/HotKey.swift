//
//  HotKey.swift
//  MacVolumeMixer
//
//  Created by Meer Patel on 8/6/26.
//

#if os(macOS)
import Carbon.HIToolbox
import Foundation

/// A system-wide hotkey registered through the Carbon Event Manager.
///
/// This is deliberately *not* `NSEvent.addGlobalMonitorForEvents`: that route requires
/// Accessibility permission, which is re-prompted on every rebuild under ad-hoc signing
/// and silently no-ops when absent. `RegisterEventHotKey` needs no permission and
/// consumes the keystroke, so it never leaks through to the focused app.
///
/// Everything here runs on the main thread — Carbon dispatches hotkey events on the
/// main run loop, and instances are only created from the app delegate.
nonisolated final class HotKey {
    private var hotKeyRef: EventHotKeyRef?
    private let id: UInt32

    /// The Carbon callback is a bare C function pointer that can't capture context, so
    /// actions are looked up by the id stamped into the registration.
    nonisolated(unsafe) private static var registry: [UInt32: () -> Void] = [:]
    nonisolated(unsafe) private static var nextID: UInt32 = 1
    /// One process-wide handler. Installing a second on the same target returns
    /// `eventHandlerAlreadyInstalledErr`, which used to break re-registration whenever
    /// the shortcut was changed.
    nonisolated(unsafe) private static var handlerRef: EventHandlerRef?

    /// - Parameters:
    ///   - keyCode: a virtual key code, e.g. `kVK_ANSI_B`.
    ///   - modifiers: Carbon modifier mask, e.g. `optionKey | cmdKey`.
    init?(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        guard HotKey.installSharedHandler() else { return nil }

        self.id = HotKey.nextID
        HotKey.nextID += 1
        HotKey.registry[id] = action

        let hotKeyID = EventHotKeyID(signature: OSType(0x424C4E44 /* 'BLND' */), id: id)
        let status = RegisterEventHotKey(
            keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)

        guard status == noErr else {
            HotKey.registry[id] = nil
            MixerLog.write("hotkey: RegisterEventHotKey failed (\(status)), combination may be taken")
            return nil
        }
        MixerLog.write("hotkey registered (keyCode=\(keyCode), modifiers=\(modifiers))")
    }

    private static func installSharedHandler() -> Bool {
        if handlerRef != nil { return true }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed))

        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ -> OSStatus in
                guard let event else { return OSStatus(eventNotHandledErr) }
                var firedID = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &firedID)
                guard status == noErr, let action = HotKey.registry[firedID.id] else {
                    return OSStatus(eventNotHandledErr)
                }
                action()
                return noErr
            },
            1, &eventType, nil, &handlerRef)

        guard status == noErr else {
            MixerLog.write("hotkey: InstallEventHandler failed (\(status))")
            return false
        }
        return true
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        HotKey.registry[id] = nil
    }
}
#endif
