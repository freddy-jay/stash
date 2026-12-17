import Carbon.HIToolbox

/// One global hotkey through Carbon. No extra permission needed.
enum Hotkey {
    private static var action: (() -> Void)?
    private static var ref: EventHotKeyRef?

    static func register(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            Hotkey.action?()
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x5354_4153), id: 1) // "STAS"
        let status = RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
        if status != noErr { log.error("hotkey: register failed, status=\(status, privacy: .public)") }
    }
}
