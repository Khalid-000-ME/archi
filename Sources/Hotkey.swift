import Carbon.HIToolbox
import AppKit

/// Global shortcuts, registered through Carbon's `RegisterEventHotKey`.
///
/// This is deliberately *not* an `NSEvent` global monitor or a CGEventTap:
/// those require the Accessibility permission, which would let this app observe
/// every keystroke you type anywhere. `RegisterEventHotKey` needs no permission
/// and can only ever tell us that one of these combinations was pressed.
///
/// All hotkeys share a single Carbon handler that dispatches by id. Installing
/// one handler per hotkey does not work: Carbon calls handlers in a chain and
/// stops at the first one that returns `noErr`, so the last-installed handler
/// swallows every hotkey event and the others never fire.
final class Hotkey {

    private static var actions: [UInt32: () -> Void] = [:]
    private static var handler: EventHandlerRef?
    private static let signature: OSType = 0x53524643 // 'SRFC'

    private let id: UInt32
    private var ref: EventHotKeyRef?

    /// `keyCode` is a virtual key code; `modifiers` are Carbon modifier masks.
    /// `id` must be unique per hotkey.
    init?(id: UInt32, keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        self.id = id
        Hotkey.installSharedHandler()

        let eventID = EventHotKeyID(signature: Hotkey.signature, id: id)
        let registered = RegisterEventHotKey(keyCode, modifiers, eventID, GetApplicationEventTarget(), 0, &ref)
        guard registered == noErr, ref != nil else { return nil }

        Hotkey.actions[id] = action
    }

    deinit {
        Hotkey.actions[id] = nil
        if let ref { UnregisterEventHotKey(ref) }
    }

    private static func installSharedHandler() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard id.signature == Hotkey.signature, let action = Hotkey.actions[id.id] else {
                // Not ours: say so, so the next handler in the chain still gets it.
                return OSStatus(eventNotHandledErr)
            }
            action()
            return noErr
        }, 1, &spec, nil, &handler)
    }
}
