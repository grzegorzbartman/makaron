import Carbon

struct KeyCombo: Hashable {
    let key: Int
    let modifiers: Int
}

// Carbon hot keys need no permission and swallow only their own key combination, unlike an event tap.
enum Hotkeys {
    private static var onPress: (Int) -> Void = { _ in }
    private static var registered: [EventHotKeyRef] = []

    static func install(_ handler: @escaping (Int) -> Void) {
        onPress = handler
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            Hotkeys.onPress(Int(id.id))
            return noErr
        }, 1, &pressed, nil, nil)
    }

    /// Replaces the registered combos. The handler receives the index of the pressed combo. Returns the combos
    /// that another app already owns.
    static func register(_ combos: [KeyCombo]) -> [KeyCombo] {
        registered.forEach { UnregisterEventHotKey($0) }
        registered = []
        var taken: [KeyCombo] = []
        for (index, combo) in combos.enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: Config.hotkeySignature, id: UInt32(index))
            let status = RegisterEventHotKey(UInt32(combo.key), UInt32(combo.modifiers), id, GetApplicationEventTarget(), 0, &ref)
            if let ref, status == noErr { registered.append(ref) } else { taken.append(combo) }
        }
        return taken
    }
}
