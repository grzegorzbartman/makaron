import AppKit

struct WindowInfo {
    enum Kind { case normal, minimized, windowless }

    let id: CGWindowID
    let pid: pid_t
    let appName: String
    let title: String
    let icon: NSImage?
    let cgBounds: CGRect
    let element: AXUIElement?
    var kind = Kind.normal
    var desktop: Int? = nil
}

struct ListOptions {
    var allSpaces = SwitcherSetting.showAllSpaces.isOn
    var minimized = SwitcherSetting.showMinimizedWindows.isOn
    var windowless = SwitcherSetting.showWindowlessApps.isOn
}

enum SwitcherWindows {
    private struct Candidate {
        let id: CGWindowID
        let pid: pid_t
        let app: NSRunningApplication?
        let ownerName: String?
        let bounds: CGRect
        let onScreen: Bool

        var appName: String { app?.localizedName ?? ownerName ?? "?" }
    }

    // Normal windows come first, most recently used first. Minimized windows and apps without windows come after
    // them, so a quick ⌘⇥ never lands on one. Hidden (⌘H) apps and fullscreen windows stay out.
    static func list(_ options: ListOptions = ListOptions()) -> [WindowInfo] {
        let everywhere = options.allSpaces || options.minimized || options.windowless
        let cgOptions: CGWindowListOption = everywhere ? [.optionAll, .excludeDesktopElements] : [.optionOnScreenOnly, .excludeDesktopElements]
        noteFrontmostWindow()
        guard let raw = CGWindowListCopyWindowInfo(cgOptions, kCGNullWindowID) as? [[String: Any]] else { return [] }
        let candidates = raw.compactMap(candidate)
        let offscreen = offscreenStates(candidates.filter { !$0.onScreen }.map(\.id))
        let trusted = AXIsProcessTrusted()
        var axByPid: [pid_t: [CGWindowID: AXUIElement]] = [:]
        func axElement(_ c: Candidate) -> AXUIElement? {
            let byId = axByPid[c.pid] ?? Windows.axWindows(c.pid)
            axByPid[c.pid] = byId
            return byId[c.id]
        }

        var normal: [WindowInfo] = []
        for c in candidates where c.onScreen {
            let element = axElement(c)
            let isAppWindow = element != nil || !trusted
            guard isAppWindow else { continue }
            if let element, bool(element, "AXFullScreen") { continue }
            normal.append(info(c, element))
        }
        if options.allSpaces {
            let others = candidates.filter { offscreen[$0.id] == .onOtherSpace }
            let elements = trusted ? otherSpaceElements(others) : [:]
            normal += others.map { info($0, elements[$0.id]) }
        }
        var result = byRecentUse(normal)
        if options.allSpaces {
            let desktops = Dictionary(Spaces.snapshot().flatMap(\.spaces).flatMap { space in space.windows.map { ($0.id, space.desktop) } },
                                      uniquingKeysWith: { first, _ in first })
            for i in result.indices { result[i].desktop = desktops[result[i].id] ?? nil }
        }
        if options.minimized {
            // A minimized tab group tags every tab; kAXWindows lists only the active tab, so the others drop out.
            let minimized = candidates.filter { offscreen[$0.id] == .minimized }
                .compactMap { c in axElement(c).map { info(c, $0, kind: .minimized) } }
            result += byRecentUse(minimized)
        }
        if options.windowless {
            let pidsWithWindows = Set(candidates.filter { $0.onScreen || offscreen[$0.id] != nil }.map(\.pid))
            result += NSWorkspace.shared.runningApplications
                .filter { $0.activationPolicy == .regular && !$0.isHidden && $0.processIdentifier != getpid() }
                .filter { !pidsWithWindows.contains($0.processIdentifier) }
                .map { WindowInfo(id: 0, pid: $0.processIdentifier, appName: $0.localizedName ?? "?",
                                  title: $0.localizedName ?? "?", icon: $0.icon, cgBounds: .zero, element: nil, kind: .windowless) }
        }
        return result
    }

    private static func info(_ c: Candidate, _ element: AXUIElement?, kind: WindowInfo.Kind = .normal) -> WindowInfo {
        let title = element.flatMap { axString($0, kAXTitleAttribute) } ?? ""
        return WindowInfo(id: c.id, pid: c.pid, appName: c.appName, title: title.isEmpty ? c.appName : title,
                          icon: c.app?.icon, cgBounds: c.bounds, element: element, kind: kind)
    }

    static func warmUp() { _ = list() }

    // Most recently used first. The z-order is not usable for this: activating an app brings all of its windows
    // forward, so a second window of the same app would land between the current window and the previous one.
    private static var recentlyUsed: [CGWindowID] = []
    private static let recentlyUsedLimit = 200
    private static var focusedWindow: CGWindowID?
    private static var recentRank: [CGWindowID: Int] {
        Dictionary(recentlyUsed.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    }

    static func noteUsed(_ wid: CGWindowID) {
        recentlyUsed.removeAll { $0 == wid }
        recentlyUsed.insert(wid, at: 0)
        if recentlyUsed.count > recentlyUsedLimit { recentlyUsed.removeLast() }
    }

    static func noteFrontmostWindow() {
        focusedWindow = nil
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return }
        var wid: CGWindowID = 0
        guard _AXUIElementGetWindow(value as! AXUIElement, &wid) == .success else { return }
        focusedWindow = wid
        noteUsed(wid)
    }

    // A quick ⌘⇥ must land on the window used before the focused one, even when the focused window is not listed
    // first (it can be missing from the list, or recent-use data can be incomplete right after launch).
    static func previousWindowIndex(in windows: [WindowInfo]) -> Int? {
        let rank = recentRank
        return windows.indices
            .filter { windows[$0].kind == .normal && windows[$0].id != focusedWindow }
            .min { (rank[windows[$0].id] ?? .max, $0) < (rank[windows[$1].id] ?? .max, $1) }
    }

    private static func byRecentUse(_ windows: [WindowInfo]) -> [WindowInfo] {
        let rank = recentRank
        return windows.enumerated()
            .sorted { (rank[$0.element.id] ?? .max, $0.offset) < (rank[$1.element.id] ?? .max, $1.offset) }
            .map(\.element)
    }

    private static var otherSpaceCache: [CGWindowID: AXUIElement] = [:]
    private static var otherSpaceMisses: Set<CGWindowID> = []

    // The brute-force lookup costs up to its budget per app, so each window is looked up once and remembered
    // for as long as it stays on another Space.
    private static func otherSpaceElements(_ candidates: [Candidate]) -> [CGWindowID: AXUIElement] {
        let wids = Set(candidates.map(\.id))
        otherSpaceCache = otherSpaceCache.filter { wids.contains($0.key) }
        otherSpaceMisses.formIntersection(wids)
        let missing = candidates.filter { otherSpaceCache[$0.id] == nil && !otherSpaceMisses.contains($0.id) }
        for (pid, group) in Dictionary(grouping: missing, by: \.pid) {
            let wanted = Set(group.map(\.id))
            let found = axWindowsByBruteForce(pid: pid, wids: wanted)
            otherSpaceCache.merge(found) { _, new in new }
            otherSpaceMisses.formUnion(wanted.subtracting(found.keys))
        }
        return otherSpaceCache
    }

    static func focus(_ window: WindowInfo) {
        if window.kind == .windowless { return reopen(window.pid) }
        noteUsed(window.id)
        guard let element = window.element ?? axWindowsByBruteForce(pid: window.pid, wids: [window.id])[window.id] else { return }
        if window.kind == .minimized {
            AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(window.pid), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(element, kAXRaiseAction as CFString)
        NSRunningApplication(processIdentifier: window.pid)?.activate()
    }

    // Like a Dock click: the app gets a reopen event, and most apps answer it with a new window.
    private static func reopen(_ pid: pid_t) {
        guard let url = NSRunningApplication(processIdentifier: pid)?.bundleURL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    private static func candidate(_ w: [String: Any]) -> Candidate? {
        guard (w[kCGWindowLayer as String] as? Int) == 0,
              let id = w[kCGWindowNumber as String] as? CGWindowID,
              let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
              (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
              let boundsDict = w[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: boundsDict),
              bounds.width >= 50, bounds.height >= 50
        else { return nil }
        let app = NSRunningApplication(processIdentifier: pid)
        guard app?.activationPolicy == .regular else { return nil }
        return Candidate(id: id, pid: pid, app: app, ownerName: w[kCGWindowOwnerName as String] as? String,
                         bounds: bounds, onScreen: w[kCGWindowIsOnscreen as String] as? Bool ?? false)
    }



    private static func bool(_ element: AXUIElement, _ attribute: String) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return false }
        return (value as? Bool) ?? false
    }
}
