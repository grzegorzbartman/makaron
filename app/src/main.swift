import AppKit

func log(_ message: String) {
    let line = "\(Date().formatted(.iso8601)) \(message)\n"
    FileHandle.standardError.write(Data(line.utf8))
    if let handle = try? FileHandle(forWritingTo: Config.logFile) {
        handle.seekToEndOfFile()
        handle.write(Data(line.utf8))
        try? handle.close()
    } else {
        try? line.write(to: Config.logFile, atomically: false, encoding: .utf8)
    }
}

func printList() {
    let start = Date()
    let displays = Spaces.snapshot()
    let readTime = Int(Date().timeIntervalSince(start) * 1000)
    let tiled = Tiler.tiledDesktops()
    let bounds = Dictionary((CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? [])
        .compactMap { info -> (CGWindowID, CGRect)? in
            guard let id = info[kCGWindowNumber as String] as? CGWindowID, let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: dict) else { return nil }
            return (id, rect)
        }, uniquingKeysWith: { first, _ in first })
    for display in displays {
        print("display \(display.uuid)")
        for space in display.spaces {
            let label = space.desktop.map { "Desktop \($0)" } ?? "Full Screen"
            let flags = [space.id == display.current ? "current" : nil, tiled.contains(space.uuid) ? "tiled" : nil].compactMap { $0 }
            print("  \(label)\(flags.isEmpty ? "" : " (\(flags.joined(separator: ", ")))") id=\(space.id)")
            for window in space.windowsByApp {
                let frame = bounds[window.id].map { "x=\(Int($0.minX)) y=\(Int($0.minY)) w=\(Int($0.width)) h=\(Int($0.height))" } ?? ""
                print("    \(Apps.name(window.pid)) #\(window.id) \(frame) \(Windows.title(window) ?? "")")
            }
        }
    }
    let launchers = Apps.launchers(pinned: Apps.loadPinned(), sticky: Apps.loadList(Config.stickyFile) ?? [], displays: displays)
    print("on bar: " + launchers.sticky.map { Apps.name($0.url) + ($0.pid == nil ? "" : "•") }.joined(separator: " "))
    print("favorites: " + launchers.favorites.map { Apps.name($0.url) + ($0.pid == nil ? "" : "•") }.joined(separator: " "))
    print("running without windows: " + launchers.running.map { Apps.name($0.url) }.joined(separator: " "))
    print("badges: \(Apps.badges())")
    print("stats: " + Stats.read().map(\.text).joined(separator: "  "))
    let switcherStart = Date()
    let switcherWindows = SwitcherWindows.list()
    print("⌘⇥: \(switcherWindows.count) windows in \(Int(Date().timeIntervalSince(switcherStart) * 1000)) ms: "
          + switcherWindows.map { "[\($0.appName)] \($0.title)" }.joined(separator: ", "))
    print("AX trusted: \(AXIsProcessTrusted()), Spaces read in \(readTime) ms")
}

// Set on the system-wide element, the timeout applies to every AX call, including calls to hung apps.
AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), Config.axTimeout)

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case nil:
    // Through the ~/.local/bin link, a bare `makaron` would start a second copy with its own bars.
    // Opened from Finder or Spotlight, Launch Services lists this process already, so skip our own pid.
    if Bundle.main.bundleIdentifier != Config.bundleID
        || NSRunningApplication.runningApplications(withBundleIdentifier: Config.bundleID)
            .contains(where: { $0.processIdentifier != getpid() }) {
        print(CLI.usage)
        exit(2)
    }
case "list", "--list":
    printList()
    exit(0)
case "keys":
    print(Shortcuts.text)
    exit(0)
case "restore", "--restore":
    setSystemCommandTab(enabled: true)
    print("system ⌘⇥ enabled")
    exit(0)
case "help", "-h", "--help":
    print(CLI.usage)
    exit(0)
default:
    exit(CLI.send(arguments))
}

// The switcher turns the system ⌘⇥ off, and that outlives the process.
atexit { setSystemCommandTab(enabled: true) }
for sig in [SIGTERM, SIGINT, SIGHUP] {
    signal(sig) { _ in
        setSystemCommandTab(enabled: true)
        exit(0)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if !AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) {
    log("no Accessibility permission yet: the bar shows Spaces, but clicks cannot switch windows or Spaces")
}
if !NSRunningApplication.runningApplications(withBundleIdentifier: "bobko.aerospace").isEmpty {
    log("AeroSpace is running: it keeps every window on one macOS Space, so the bar shows a single desktop")
}
let controller = Controller()
log("ready")
app.run()
