import AppKit
import Carbon.HIToolbox

struct Launcher: Equatable {
    let url: URL
    let pid: pid_t?
}

struct MinimizedWindow: Equatable {
    let title: String
    let pid: pid_t?
}

enum Apps {
    /// `running` holds the apps that are not favorites and have no window on any Space. A sticky app that is not a
    /// favorite, from a hand-edited file, is left out.
    static func launchers(pinned: [URL], sticky: [URL], displays: [Display])
        -> (sticky: [Launcher], favorites: [Launcher], running: [Launcher]) {
        let me = getpid()
        let withWindows = Set(displays.flatMap(\.spaces).flatMap(\.windows).map(\.pid))
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != me }
        let launcher = { (url: URL) in Launcher(url: url, pid: apps.first { isSameApp($0.bundleURL, url) }?.processIdentifier) }
        let kept = sticky.filter { url in pinned.contains { isSameApp(url, $0) } }
        let favorites = pinned.filter { url in !kept.contains { isSameApp(url, $0) } }.map(launcher)
        let running = apps.compactMap { app -> Launcher? in
            guard !withWindows.contains(app.processIdentifier), let url = app.bundleURL,
                  !pinned.contains(where: { isSameApp(url, $0) }) else { return nil }
            return Launcher(url: url, pid: app.processIdentifier)
        }
        return (kept.map(launcher), favorites, running)
    }

    // Safari runs from a Cryptex path while the Dock pins /Applications/Safari.app, so paths alone do not match.
    static func isSameApp(_ a: URL?, _ b: URL) -> Bool {
        guard let a else { return false }
        if a.standardizedFileURL == b.standardizedFileURL { return true }
        guard let idA = Bundle(url: a)?.bundleIdentifier else { return false }
        return idA == Bundle(url: b)?.bundleIdentifier
    }

    private static var icons: [URL: NSImage] = [:]

    static func icon(_ url: URL) -> NSImage {
        if let icon = icons[url] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icons[url] = icon
        return icon
    }

    static func name(_ url: URL) -> String {
        url.deletingPathExtension().lastPathComponent
    }

    static func name(_ pid: pid_t) -> String {
        NSRunningApplication(processIdentifier: pid)?.localizedName ?? "pid \(pid)"
    }

    static func loadPinned() -> [URL] {
        if let pinned = loadList(Config.pinnedFile) { return pinned }
        let dockPinned = dockPinned()
        saveList(dockPinned, to: Config.pinnedFile)
        return dockPinned
    }

    static func loadList(_ file: URL) -> [URL]? {
        (try? String(contentsOf: file, encoding: .utf8))?.split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
    }

    static func saveList(_ urls: [URL], to file: URL) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? urls.map(\.path).joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    private static func dockPinned() -> [URL] {
        let tiles = CFPreferencesCopyAppValue("persistent-apps" as CFString, "com.apple.dock" as CFString) as? [[String: Any]] ?? []
        return tiles.compactMap { tile in
            let file = (tile["tile-data"] as? [String: Any])?["file-data"] as? [String: Any]
            return (file?["_CFURLString"] as? String).flatMap(URL.init(string:))
        }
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
