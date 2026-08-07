//
//  HotKey.swift
//  Blendr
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
final class HotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private let action: () -> Void

    /// Carbon dispatches to a C function pointer that can't capture context, so live
    /// instances are looked up by the id stamped into the hotkey registration.
    private static var registry: [UInt32: HotKey] = [:]
    private static var nextID: UInt32 = 1

    /// - Parameters:
    ///   - keyCode: a virtual key code, e.g. `kVK_ANSI_B`.
    ///   - modifiers: Carbon modifier mask, e.g. `optionKey | cmdKey`.
    init?(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        self.action = action

        let id = HotKey.nextID
        HotKey.nextID += 1
        HotKey.registry[id] = self

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed))

        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ -> OSStatus in
                guard let event else { return OSStatus(eventNotHandledErr) }
                var firedID = EventHotKeyID()
                let status = GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    nil, MemoryLayout<EventHotKeyID>.size, nil, &firedID)
                guard status == noErr, let hotKey = HotKey.registry[firedID.id] else {
                    return OSStatus(eventNotHandledErr)
                }
                hotKey.action()
                return noErr
            },
            1, &eventType, nil, &eventHandlerRef)

        guard handlerStatus == noErr else {
            HotKey.registry[id] = nil
            BlendrLog.write("hotkey: InstallEventHandler failed (\(handlerStatus))")
            return nil
        }

        let hotKeyID = EventHotKeyID(signature: OSType(0x424C4E44 /* 'BLND' */), id: id)
        let registerStatus = RegisterEventHotKey(
            keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)

        guard registerStatus == noErr else {
            HotKey.registry[id] = nil
            BlendrLog.write("hotkey: RegisterEventHotKey failed (\(registerStatus)) — likely already taken")
            return nil
        }
        BlendrLog.write("hotkey registered (keyCode=\(keyCode), modifiers=\(modifiers))")
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let eventHandlerRef { RemoveEventHandler(eventHandlerRef) }
    }
}
#endif
