import AppKit
import Carbon
import Foundation

@MainActor
final class ShortcutController {
    var onShortcut: (() -> Void)?

    private var hotKeyReference: EventHotKeyRef?
    private var handlerReference: EventHandlerRef?
    private(set) var registeredShortcut: MonitorShortcut?
    private var registrationID: UInt32 = 0

    @discardableResult
    func register(_ shortcut: MonitorShortcut) -> Bool {
        if registeredShortcut?.keyCode == shortcut.keyCode, registeredShortcut?.modifiers == shortcut.modifiers {
            registeredShortcut = shortcut
            return true
        }

        if handlerReference == nil {
            var eventType = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard),
                eventKind: UInt32(kEventHotKeyReleased)
            )

            let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
            let installStatus = InstallEventHandler(
                GetApplicationEventTarget(),
                Self.eventHandler,
                1,
                &eventType,
                context,
                &handlerReference
            )

            guard installStatus == noErr else {
                handlerReference = nil
                GetKbdLog.error("shortcut.register.failed", "InstallEventHandler status \(installStatus)")
                return false
            }
        }

        var newHotKeyReference: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x474B4244), id: registrationID &+ 1)
        let registerStatus = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive),
            &newHotKeyReference
        )

        guard registerStatus == noErr, let newHotKeyReference else {
            if registeredShortcut == nil {
                RemoveEventHandler(handlerReference)
                handlerReference = nil
            }
            GetKbdLog.error("shortcut.register.failed", "RegisterEventHotKey status \(registerStatus)")
            return false
        }

        if let hotKeyReference {
            UnregisterEventHotKey(hotKeyReference)
        }
        registrationID = hotKeyID.id
        hotKeyReference = newHotKeyReference
        registeredShortcut = shortcut
        return true
    }

    func unregister() {
        if let hotKeyReference {
            UnregisterEventHotKey(hotKeyReference)
            self.hotKeyReference = nil
        }

        if let handlerReference {
            RemoveEventHandler(handlerReference)
            self.handlerReference = nil
        }

        registeredShortcut = nil
    }

    private static let eventHandler: EventHandlerUPP = { _, event, userData in
        guard let event, let userData else { return OSStatus(eventNotHandledErr) }

        var hotKeyID = EventHotKeyID(signature: 0, id: 0)
        var actualType: EventParamType = 0
        var actualSize = MemoryLayout<EventHotKeyID>.size
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            &actualType,
            MemoryLayout<EventHotKeyID>.size,
            &actualSize,
            &hotKeyID
        )

        guard status == noErr, hotKeyID.signature == OSType(0x474B4244) else {
            return OSStatus(eventNotHandledErr)
        }

        let controller = Unmanaged<ShortcutController>
            .fromOpaque(userData)
            .takeUnretainedValue()
        // The application event target dispatches on the main thread.
        MainActor.assumeIsolated {
            if controller.registeredShortcut != nil, hotKeyID.id == controller.registrationID {
                controller.onShortcut?()
            }
        }

        return noErr
    }
}

extension MonitorShortcut {
    init?(event: NSEvent) {
        var modifiers: UInt32 = 0
        if event.modifierFlags.contains(.control) { modifiers |= UInt32(controlKey) }
        if event.modifierFlags.contains(.option) { modifiers |= UInt32(optionKey) }
        if event.modifierFlags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if event.modifierFlags.contains(.command) { modifiers |= UInt32(cmdKey) }

        let characters = event.charactersIgnoringModifiers ?? ""
        let functionKey = characters.unicodeScalars.first.map { Int($0.value) }
        let keyName: String
        if let functionKey, (NSF1FunctionKey...NSF35FunctionKey).contains(functionKey) {
            keyName = "F\(functionKey - NSF1FunctionKey + 1)"
        } else {
            guard modifiers != 0 else { return nil }
            switch Int(event.keyCode) {
            case kVK_Escape: keyName = "Esc"
            case kVK_Return, kVK_ANSI_KeypadEnter: keyName = "Return"
            case kVK_Tab: keyName = "Tab"
            case kVK_Space: keyName = "Space"
            case kVK_Delete: keyName = "Delete"
            case kVK_ForwardDelete: keyName = "Forward Delete"
            case kVK_LeftArrow: keyName = "Left Arrow"
            case kVK_RightArrow: keyName = "Right Arrow"
            case kVK_UpArrow: keyName = "Up Arrow"
            case kVK_DownArrow: keyName = "Down Arrow"
            case kVK_Home: keyName = "Home"
            case kVK_End: keyName = "End"
            case kVK_PageUp: keyName = "Page Up"
            case kVK_PageDown: keyName = "Page Down"
            default:
                let isPrintable = characters.unicodeScalars.contains { !CharacterSet.controlCharacters.contains($0) }
                keyName = isPrintable ? characters.uppercased() : "Key \(event.keyCode)"
            }
        }
        self.init(keyCode: UInt32(event.keyCode), modifiers: modifiers, keyName: keyName)
    }

    var displayName: String {
        var parts: [String] = []
        if modifiers & UInt32(controlKey) != 0 { parts.append("Control") }
        if modifiers & UInt32(optionKey) != 0 { parts.append("Option") }
        if modifiers & UInt32(shiftKey) != 0 { parts.append("Shift") }
        if modifiers & UInt32(cmdKey) != 0 { parts.append("Command") }
        parts.append(keyName)
        return parts.joined(separator: "-")
    }
}
