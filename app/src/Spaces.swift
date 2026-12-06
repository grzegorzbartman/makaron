import AppKit

struct SpaceWindow: Equatable {
    let id: CGWindowID
    let pid: pid_t
}

struct Space: Equatable {
    let id: CGSSpaceID
    /// Stable across restarts, unlike `id`.
    let uuid: String
    /// "Desktop N" as Mission Control numbers it, counted across displays. A fullscreen Space has none.
    let desktop: Int?
    let windows: [SpaceWindow]

    /// Windows grouped by app, with apps and windows in the order they opened.
    var windowsByApp: [SpaceWindow] {
        let firstWindow = Dictionary(windows.map { ($0.pid, $0.id) }, uniquingKeysWith: min)
        return windows.sorted { (firstWindow[$0.pid]!, $0.id) < (firstWindow[$1.pid]!, $1.id) }
    }
}

struct Display: Equatable {
    /// "Main" for the single entry that macOS reports when "Displays have separate Spaces" is off.
    let uuid: String
    let current: CGSSpaceID
    let spaces: [Space]
}

extension Display {
    /// The nearest desktop in `step`'s direction, skipping fullscreen Spaces. Past the last desktop it wraps to
    /// the first, and before the first to the last.
    func desktop(from space: Space, step: Int) -> Space? {
        guard let start = spaces.firstIndex(of: space) else { return nil }
        let count = spaces.count
        return (1..<max(count, 1)).lazy
            .map { self.spaces[((start + $0 * step) % count + count) % count] }
            .first { $0.desktop != nil && $0 != space }
    }
}

enum Spaces {
    /// The first desktop that is not among `before`. Numbers shift on other displays, so only IDs are compared.
    static func newDesktop(in displays: [Display], notIn before: Set<CGSSpaceID>) -> Space? {
        displays.flatMap(\.spaces).first { $0.desktop != nil && !before.contains($0.id) }
    }

    static func snapshot() -> [Display] {
        let owners = windowOwners()
        let raw = CGSCopyManagedDisplaySpaces(cgsConnection) as? [[String: Any]] ?? []
        return displays(raw) { space in
            visibleWindowIDs(in: space).compactMap { id in owners[id].map { SpaceWindow(id: id, pid: $0) } }
        }
    }

    static func displays(_ raw: [[String: Any]], windows: (CGSSpaceID) -> [SpaceWindow]) -> [Display] {
        var desktop = 0
        return raw.map { display in
            let spaces = (display["Spaces"] as? [[String: Any]] ?? []).compactMap { space -> Space? in
                guard let id = (space["ManagedSpaceID"] as? NSNumber)?.uint64Value else { return nil }
                let isDesktop = (space["type"] as? Int) == 0
                if isDesktop { desktop += 1 }
                return Space(id: id, uuid: space["uuid"] as? String ?? "", desktop: isDesktop ? desktop : nil, windows: windows(id))
            }
            let current = ((display["Current Space"] as? [String: Any])?["ManagedSpaceID"] as? NSNumber)?.uint64Value ?? 0
            return Display(uuid: display["Display Identifier"] as? String ?? "Main", current: current, spaces: spaces)
        }
    }

    private static func windowOwners() -> [CGWindowID: pid_t] {
        let me = getpid()
        let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var shownApps: [pid_t: Bool] = [:]
        var owners: [CGWindowID: pid_t] = [:]
        for window in info {
            guard (window[kCGWindowLayer as String] as? Int) == 0,
                  let id = window[kCGWindowNumber as String] as? CGWindowID,
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let boundsDict = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width >= Config.minWindowSide, bounds.height >= Config.minWindowSide
            else { continue }
            let shown = shownApps[pid] ?? {
                let app = NSRunningApplication(processIdentifier: pid)
                return app?.activationPolicy == .regular && app?.isHidden == false
            }()
            shownApps[pid] = shown
            if shown { owners[id] = pid }
        }
        return owners
    }
}

/// Names the user gives desktops. Keyed by the Space UUID, which stays the same when Mission Control reorders
/// desktops or the Mac restarts, so a name follows its desktop.
enum DesktopNames {
    static func load() -> [String: String] {
        parse((try? String(contentsOf: Config.desktopNamesFile, encoding: .utf8)) ?? "")
    }

    static func set(_ name: String?, for uuid: String) {
        var names = load()
        names[uuid] = name.map(clean).flatMap { $0.isEmpty ? nil : $0 }
        try? FileManager.default.createDirectory(at: Config.desktopNamesFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? format(names).write(to: Config.desktopNamesFile, atomically: true, encoding: .utf8)
    }

    static func parse(_ text: String) -> [String: String] {
        Dictionary(text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            return parts.count == 2 && !parts[1].isEmpty ? (parts[0], parts[1]) : nil
        }, uniquingKeysWith: { _, last in last })
    }

    static func format(_ names: [String: String]) -> String {
        names.sorted { $0.key < $1.key }.map { "\($0.key)\t\($0.value)" }.joined(separator: "\n")
    }

    static func clean(_ name: String) -> String {
        name.components(separatedBy: .newlines).joined(separator: " ").replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespaces)
    }
}
