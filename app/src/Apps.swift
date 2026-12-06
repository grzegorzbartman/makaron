import AppKit
import Carbon.HIToolbox

struct MinimizedWindow: Equatable {
    let title: String
    let pid: pid_t?
}

enum Apps {
    // Safari runs from a Cryptex path while the Dock pins /Applications/Safari.app, so paths alone do not match.
    static func isSameApp(_ a: URL?, _ b: URL) -> Bool {
        guard let a else { return false }
        if a.standardizedFileURL == b.standardizedFileURL { return true }
        guard let idA = Bundle(url: a)?.bundleIdentifier else { return false }
        return idA == Bundle(url: b)?.bundleIdentifier
    }

    static func name(_ pid: pid_t) -> String {
        NSRunningApplication(processIdentifier: pid)?.localizedName ?? "pid \(pid)"
    }


    // Badges come from the Dock's Accessibility tree, which lists them while the Dock is hidden.
    static func badges() -> [String: String] {
        var badges: [String: String] = [:]
        for item in dockItems() {
            if let title = axString(item, kAXTitleAttribute), let label = axString(item, "AXStatusLabel") { badges[title] = label }
        }
        return badges
    }

    // The hidden Dock lists each minimized window with its title but not its app, so the app is found by title.
    static func minimized() -> [MinimizedWindow] {
        let titles = minimizedItems().compactMap { axString($0, kAXTitleAttribute) }
        owners = owners.filter { titles.contains($0.key) }
        return titles.map { title in
            let pid = owners[title] ?? owner(ofMinimized: title)
            owners.updateValue(pid, forKey: title)
            return MinimizedWindow(title: title, pid: pid)
        }
    }

    /// Presses the Dock item, which restores the window the way a click in the Dock does. `occurrence` tells
    /// windows with equal titles apart.
    static func restore(_ window: MinimizedWindow, occurrence: Int) {
        let matches = minimizedItems().filter { axString($0, kAXTitleAttribute) == window.title }
        guard occurrence < matches.count else { return }
        AXUIElementPerformAction(matches[occurrence], kAXPressAction as CFString)
    }

    private static var owners: [String: pid_t?] = [:]

    private static func minimizedItems() -> [AXUIElement] {
        dockItems().filter { axString($0, kAXSubroleAttribute) == "AXMinimizedWindowDockItem" }
    }

    private static func owner(ofMinimized title: String) -> pid_t? {
        NSWorkspace.shared.runningApplications.first { app in
            app.activationPolicy == .regular
                && axChildren(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute).contains { window in
                    var minimized: CFTypeRef?
                    AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimized)
                    return minimized as? Bool == true && axString(window, kAXTitleAttribute) == title
                }
        }?.processIdentifier
    }

    static func dockItems() -> [AXUIElement] {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return [] }
        return axChildren(AXUIElementCreateApplication(dock.processIdentifier)).flatMap { axChildren($0) }
    }
}

func openApp(_ url: URL) {
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
}

extension Apps {
    // Activating Ghostty first would switch to a desktop that has a Ghostty window. ⌘N goes to Ghostty in the
    // background instead, and Ghostty activates once its new window is on this desktop.
    static func newTerminal() {
        guard let ghostty = NSRunningApplication.runningApplications(withBundleIdentifier: Config.ghosttyBundleID).first else {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: Config.ghosttyBundleID).map(openApp)
            return
        }
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_N), keyDown: down)
            event?.flags = .maskCommand
            event?.postToPid(ghostty.processIdentifier)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.newTerminalActivateDelay) { ghostty.activate() }
    }
}
