import AppKit

enum DockMenuEntry {
    case separator
    case item(title: String, index: Int, isEnabled: Bool, isChecked: Bool, isAlternate: Bool, children: [DockMenuEntry])
}

// The hidden Dock still builds each app's Dock menu, with the app's own items such as New Private Window. The
// Dock builds it only on screen, so reading it shows the menu for a moment.
enum DockMenu {
    private static var cache: [pid_t: (windows: [CGWindowID], entries: [DockMenuEntry])] = [:]

    static func entries(of pid: pid_t, windows: [CGWindowID], _ completion: @escaping ([DockMenuEntry]) -> Void) {
        if let cached = cache[pid], cached.windows == windows { return completion(cached.entries) }
        guard let item = dockItem(of: pid) else { return completion([]) }
        AXUIElementPerformAction(item, kAXShowMenuAction as CFString)
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.dockMenuDelay) {
            guard let menu = axChildren(item).first else { return completion([]) }
            let entries = read(axChildren(menu))
            AXUIElementPerformAction(menu, kAXCancelAction as CFString)
            if !entries.isEmpty { cache[pid] = (windows, entries) }
            completion(entries)
        }
    }

    /// `path` holds the title and the index of the entry at each menu level, from the top down. The Dock's
    /// window list moves the indices when windows open or close, so an entry counts only when its title matches.
    static func press(_ path: [(title: String, index: Int)], of pid: pid_t) {
        cache[pid] = nil
        guard let item = dockItem(of: pid) else { return NSSound.beep() }
        AXUIElementPerformAction(item, kAXShowMenuAction as CFString)
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.dockMenuDelay) {
            guard let menu = axChildren(item).first else { return NSSound.beep() }
            var level = axChildren(menu)
            var target: AXUIElement?
            for step in path {
                let matches = level.indices.filter { axString(level[$0], kAXTitleAttribute) == step.title }
                guard let index = matches.min(by: { abs($0 - step.index) < abs($1 - step.index) }) else { target = nil; break }
                target = level[index]
                level = axChildren(level[index]).first.map { axChildren($0) } ?? []
            }
            guard let target, AXUIElementPerformAction(target, kAXPressAction as CFString) == .success else {
                AXUIElementPerformAction(menu, kAXCancelAction as CFString)
                return NSSound.beep()
            }
        }
    }

    static func forget(_ pid: pid_t) { cache[pid] = nil }

    private static func read(_ elements: [AXUIElement]) -> [DockMenuEntry] {
        elements.enumerated().map { index, element in
            guard let title = axString(element, kAXTitleAttribute) else { return .separator }
            var enabled: CFTypeRef?
            var modifiers: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXEnabledAttribute as CFString, &enabled)
            AXUIElementCopyAttributeValue(element, kAXMenuItemCmdModifiersAttribute as CFString, &modifiers)
            let isAlternate = AXMenuItemModifiers(rawValue: UInt32((modifiers as? Int) ?? 0)).contains(.option)
            return .item(title: title, index: index, isEnabled: enabled as? Bool ?? false,
                         isChecked: axString(element, kAXMenuItemMarkCharAttribute) != nil, isAlternate: isAlternate,
                         children: axChildren(element).first.map { read(axChildren($0)) } ?? [])
        }
    }

    private static func dockItem(of pid: pid_t) -> AXUIElement? {
        guard let app = NSRunningApplication(processIdentifier: pid), let url = app.bundleURL else { return nil }
        return Apps.dockItems().first { item in
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(item, kAXURLAttribute as CFString, &value)
            return (value as? URL).map { Apps.isSameApp($0, url) } ?? (axString(item, kAXTitleAttribute) == app.localizedName)
        }
    }
}
