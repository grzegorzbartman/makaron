import AppKit

enum Windows {
    static func focus(_ window: SpaceWindow) {
        frontWindow(window.id, of: window.pid)
        if let element = axWindows(window.pid)[window.id] {
            AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        }
    }

    static func title(_ window: SpaceWindow) -> String? {
        axWindows(window.pid)[window.id].flatMap { axString($0, kAXTitleAttribute) }
    }

    // Without SIP disabled, the "Switch to Desktop N" shortcut is the only way to reach an empty Space. It
    // exists for desktops 1 to 16 as symbolic hotkeys 118 to 133.
    static func switchToDesktop(_ number: Int) -> Bool {
        guard let press = desktopShortcut(number) else { return false }
        press()
        return true
    }

    // Without SIP disabled, macOS moves another app's window to a Space only while the user drags it. So this
    // holds the window by its title bar, just right of the zoom button, and presses "Switch to Desktop N"
    // (Amethyst's method). The user goes along with the window.
    static func move(_ window: SpaceWindow, toDesktop number: Int, returnTo returnDesktop: Int?) -> Bool {
        guard let press = desktopShortcut(number),
              let element = axWindows(window.pid)[window.id],
              let zoom = axElement(element, kAXZoomButtonAttribute), let zoomFrame = axFrame(zoom)
        else { return false }
        let grab = CGPoint(x: zoomFrame.maxX + Config.titleBarGrabOffset, y: zoomFrame.midY)
        let home = CGEvent(source: nil)?.location ?? grab
        let start = DispatchTime.now()
        for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseDragged] { postMouse(type, at: grab) }
        DispatchQueue.main.asyncAfter(deadline: start + Config.grabDelay, execute: press)
        DispatchQueue.main.asyncAfter(deadline: start + Config.grabDelay + Config.dragSwitchDelay) {
            postMouse(.leftMouseUp, at: grab)
            CGWarpMouseCursorPosition(home)
        }
        if let goBack = returnDesktop.flatMap(desktopShortcut) {
            DispatchQueue.main.asyncAfter(deadline: start + Config.grabDelay + Config.dragSwitchDelay + Config.returnDelay, execute: goBack)
        }
        return true
    }

    // macOS adds the "Switch to Desktop N" shortcut of a new desktop turned off, or leaves it out. makaron turns
    // on the missing ones as Ctrl+N, the keys macOS gives desktops 1 to 4. It keeps any key the user chose.
    static func turnOnDesktopShortcuts(upTo count: Int) {
        let domain = "com.apple.symbolichotkeys" as CFString
        let name = "AppleSymbolicHotKeys" as CFString
        CFPreferencesAppSynchronize(domain)
        var hotkeys = CFPreferencesCopyAppValue(name, domain) as? [String: Any] ?? [:]
        var turnedOn: [Int] = []
        for number in stride(from: 1, through: min(count, Config.desktopKeys.count), by: 1) {
            let id = 117 + number
            let existing = hotkeys[String(id)] as? [String: Any]
            guard existing?["enabled"] as? Bool != true else { continue }
            let defaultValue: [String: Any] = ["parameters": [Config.noCharacter, Config.desktopKeys[number - 1], Config.controlFlag],
                                               "type": "standard"]
            let value = existing?["value"] as? [String: Any] ?? defaultValue
            hotkeys[String(id)] = ["enabled": true, "value": value]
            if let parameters = value["parameters"] as? [Int], parameters.count == 3 {
                CGSSetSymbolicHotKeyValue(id, UInt16(parameters[0]), UInt16(parameters[1]), UInt32(parameters[2]))
            }
            CGSSetSymbolicHotKeyEnabled(id, true)
            turnedOn.append(number)
        }
        guard !turnedOn.isEmpty else { return }
        CFPreferencesSetAppValue(name, hotkeys as CFDictionary, domain)
        CFPreferencesAppSynchronize(domain)
        log("turned on Switch to Desktop shortcuts for desktops \(turnedOn.map(String.init).joined(separator: ", "))")
    }

    private static func desktopShortcut(_ number: Int) -> (() -> Void)? {
        let domain = "com.apple.symbolichotkeys" as CFString
        CFPreferencesAppSynchronize(domain)
        guard AXIsProcessTrusted(), (1...16).contains(number),
              let hotkeys = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, domain) as? [String: Any],
              let hotkey = hotkeys[String(117 + number)] as? [String: Any],
              hotkey["enabled"] as? Bool == true,
              let parameters = (hotkey["value"] as? [String: Any])?["parameters"] as? [Int], parameters.count == 3
        else { return nil }
        return {
            let source = CGEventSource(stateID: .hidSystemState)
            for keyDown in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(parameters[1]), keyDown: keyDown)
                event?.flags = CGEventFlags(rawValue: UInt64(parameters[2]))
                event?.post(tap: .cghidEventTap)
            }
        }
    }

    private static func postMouse(_ type: CGEventType, at point: CGPoint) {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
        event?.flags = []
        event?.post(tap: .cghidEventTap)
    }

    static func axWindows(_ pid: pid_t) -> [CGWindowID: AXUIElement] {
        var byID: [CGWindowID: AXUIElement] = [:]
        for element in axChildren(AXUIElementCreateApplication(pid), kAXWindowsAttribute) {
            var id: CGWindowID = 0
            if _AXUIElementGetWindow(element, &id) == .success { byID[id] = element }
        }
        return byID
    }
}

func axString(_ element: AXUIElement, _ attribute: String) -> String? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    return (value as? String).flatMap { $0.isEmpty ? nil : $0 }
}

func axChildren(_ element: AXUIElement, _ attribute: String = kAXChildrenAttribute) -> [AXUIElement] {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    return value as? [AXUIElement] ?? []
}

func axElement(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
          let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}

func axFrame(_ element: AXUIElement) -> CGRect? {
    var position: CFTypeRef?
    var size: CFTypeRef?
    var origin = CGPoint.zero
    var extent = CGSize.zero
    guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position) == .success,
          AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size) == .success,
          AXValueGetValue(position as! AXValue, .cgPoint, &origin),
          AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
    return CGRect(origin: origin, size: extent)
}
