import AppKit
import Observation
import SwiftUI

enum PanelScreen: Int, CaseIterable {
    case windows, settings, keys

    var title: String { ["Windows", "Settings", "Keys"][rawValue] }
}

struct DesktopInfo: Identifiable, Equatable {
    let number: Int
    let isCurrent: Bool
    let layout: TileLayout?
    let windowCount: Int

    var id: Int { number }
}

struct PanelRow: Identifiable {
    enum Kind {
        case header, window(WindowInfo), action(closes: Bool, run: () -> Void), toggle(isOn: Bool, run: () -> Void), key
    }

    let id: String
    let kind: Kind
    let title: String
    var subtitle = ""
    var icon: NSImage?
    var symbol: String?
    var keys: [String] = []
    var badge: String?
    var dimmed = false
    var keywords = ""

    var isHeader: Bool { if case .header = kind { true } else { false } }
    var searchText: String { "\(title) \(subtitle) \(badge ?? "") \(keywords)" }
}

/// What the panel needs from the controller.
protocol PanelHost: AnyObject {
    var isEnabled: Bool { get }
    var updater: Updater { get }
    func desktopInfos() -> [DesktopInfo]
    func run(_ command: Command)
    func focusWindow(_ window: WindowInfo)
    func moveWindow(_ window: WindowInfo, toDesktop desktop: Int)
    func setEnabled(_ enabled: Bool)
    func statusChanged()
    func quit()
}

@Observable final class PanelModel {
    var screen = PanelScreen.windows
    var query = ""
    var rows: [PanelRow] = []
    var selectedID: String?
    var desktops: [DesktopInfo] = []
    var stats: [Stat] = []
    var cpuHistory: [Double] = []
    var toast: String?
    var uptime = ""
    var version = ""
    var updateSummary = ""

    var selectedRow: PanelRow? { rows.first { $0.id == selectedID } }
}

/// Case- and accent-insensitive search: every word of the query must match, as a substring (best at a word start)
/// or as letters in order.
enum Fuzzy {
    static func score(_ query: String, in text: String) -> Int? {
        let haystack = normalize(text)
        var total = 0
        for word in normalize(query).split(separator: " ") {
            guard let score = score(word: String(word), in: haystack) else { return nil }
            total += score
        }
        return total
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).replacingOccurrences(of: "ł", with: "l")
    }

    private static func score(word: String, in text: String) -> Int? {
        if let range = text.range(of: word) {
            let offset = text.distance(from: text.startIndex, to: range.lowerBound)
            let atWordStart = range.lowerBound == text.startIndex || !text[text.index(before: range.lowerBound)].isLetter
            return 1000 - min(offset, 500) + (atWordStart ? 500 : 0)
        }
        var index = text.startIndex
        var gaps = 0
        for character in word {
            guard let found = text[index...].firstIndex(of: character) else { return nil }
            gaps += text.distance(from: index, to: found)
            index = text.index(after: found)
        }
        return max(1, 300 - gaps * 5)
    }
}

/// The Makaron panel: windows on every desktop, actions, system numbers, settings, and the shortcut list, all
/// driven from the keyboard. It is a non-activating panel, so the app the user came from keeps its focused window.
final class PanelController: NSObject, NSWindowDelegate {
    let model = PanelModel()
    private let panel: KeyPanel
    private unowned let host: PanelHost
    private var windows: [WindowInfo] = []
    private var monitor: Any?
    private var timer: Timer?
    private var toastWork: DispatchWorkItem?

    init(host: PanelHost) {
        self.host = host
        panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: Config.Panel.width, height: Config.Panel.height),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        super.init()
        panel.level = .modalPanel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.delegate = self
        let background = NSVisualEffectView()
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = Config.Panel.cornerRadius
        background.layer?.masksToBounds = true
        let hosting = NSHostingView(rootView: PanelView(model: model, controller: self))
        hosting.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: background.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])
        panel.contentView = background
    }

    var isOpen: Bool { panel.isVisible }

    /// A second press of the same key, or a click on the menu bar item, closes the panel.
    func toggle(_ screen: PanelScreen, anchor: NSRect? = nil) {
        if isOpen && (model.screen == screen || anchor != nil) { return close() }
        open(screen, anchor: anchor)
    }

    func open(_ screen: PanelScreen, anchor: NSRect? = nil) {
        model.screen = screen
        model.query = ""
        model.toast = nil
        model.cpuHistory = []
        reload(windowsToo: true)
        selectDefault()
        refreshStats()
        place(anchor: anchor)
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        monitor = monitor ?? NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [unowned self] event in
            guard event.window === panel else { return event }
            return handle(event) ? nil : event
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: Config.Panel.statsInterval, repeats: true) { [unowned self] _ in refreshStats() }
    }

    func close() {
        guard isOpen else { return }
        panel.orderOut(nil)
        timer?.invalidate()
        timer = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    // MARK: Rows

    private func reload(windowsToo: Bool) {
        model.desktops = host.desktopInfos()
        if windowsToo { windows = SwitcherWindows.list(ListOptions(allSpaces: true, minimized: true, windowless: false)) }
        model.version = host.updater.version
        model.updateSummary = host.updater.summary
        rebuild()
    }

    private func rebuild() {
        let previous = model.selectedID
        let all: [PanelRow] = switch model.screen {
        case .windows: model.query.isEmpty ? groupedWindowRows() + actionRows() : windowRows(badged: true) + actionRows()
        case .settings: settingRows()
        case .keys: keyRows()
        }
        model.rows = model.query.isEmpty ? all : search(all)
        if let previous, model.rows.contains(where: { $0.id == previous && !$0.isHeader }) { return }
        model.selectedID = model.rows.first { !$0.isHeader }?.id
    }

    private func search(_ rows: [PanelRow]) -> [PanelRow] {
        rows.filter { !$0.isHeader }
            .compactMap { row in Fuzzy.score(model.query, in: row.searchText).map { (row, $0) } }
            .enumerated()
            .sorted { ($0.element.1, -$0.offset) > ($1.element.1, -$1.offset) }
            .map(\.element.0)
    }

    // With an empty query ↩ goes back to the window used before the current one, like a quick ⌘⇥.
    private func selectDefault() {
        guard model.screen == .windows, let index = SwitcherWindows.previousWindowIndex(in: windows) else { return }
        model.selectedID = windowRow(windows[index]).id
    }

    private func groupedWindowRows() -> [PanelRow] {
        var rows: [PanelRow] = []
        for desktop in model.desktops {
            let members = windows.filter { $0.kind == .normal && $0.desktop == desktop.number }
            var subtitle = [desktop.isCurrent ? "current" : nil, layoutName(desktop.layout)].compactMap { $0 }.joined(separator: " · ")
            if members.isEmpty { subtitle += subtitle.isEmpty ? "empty" : " · empty" }
            rows.append(PanelRow(id: "desktop-\(desktop.number)", kind: .header, title: "Desktop \(desktop.number)", subtitle: subtitle))
            rows += members.map { windowRow($0) }
        }
        let others = windows.filter { $0.kind == .normal && !model.desktops.map(\.number).contains($0.desktop ?? 0) }
        if !others.isEmpty {
            rows.append(PanelRow(id: "other", kind: .header, title: "Full Screen and Other Spaces"))
            rows += others.map { windowRow($0) }
        }
        let minimized = windows.filter { $0.kind == .minimized }
        if !minimized.isEmpty {
            rows.append(PanelRow(id: "minimized", kind: .header, title: "Minimized"))
            rows += minimized.map { windowRow($0) }
        }
        return rows
    }

    private func windowRows(badged: Bool) -> [PanelRow] { windows.map { windowRow($0, badged: badged) } }

    private func windowRow(_ window: WindowInfo, badged: Bool = false) -> PanelRow {
        let badge = window.kind == .minimized ? "Minimized" : badged ? window.desktop.map { "Desktop \($0)" } : nil
        return PanelRow(id: "window-\(window.id)-\(window.pid)", kind: .window(window), title: window.title,
                        subtitle: window.title == window.appName ? "" : window.appName, icon: window.icon, badge: badge,
                        dimmed: window.kind == .minimized, keywords: "\(window.appName) desktop \(window.desktop ?? 0)")
    }

    private func layoutName(_ layout: TileLayout?) -> String? {
        switch layout {
        case .dwindle: "tiled, dwindle"
        case .accordion: "tiled, accordion"
        case nil: nil
        }
    }

    private func actionRows() -> [PanelRow] {
        var rows = [PanelRow(id: "actions", kind: .header, title: "Actions")]
        func add(_ id: String, _ title: String, _ symbol: String, _ keys: [String] = [], keywords: String = "", closes: Bool = true,
                 _ run: @escaping () -> Void) {
            rows.append(PanelRow(id: "action-\(id)", kind: .action(closes: closes, run: run), title: title, symbol: symbol, keys: keys,
                                 keywords: keywords))
        }
        let host = host
        if let current = model.desktops.first(where: \.isCurrent) {
            if current.layout == nil {
                add("tile", "Tile Desktop \(current.number)", "rectangle.split.2x1", ["⌘", "T"], keywords: "tiling on", closes: false) {
                    [unowned self] in toggleTiling()
                }
                for action in Config.frameActions {
                    add("frame-\(action.name)", action.name, "macwindow", Shortcuts.chips(action.combo), keywords: "move zoom window frame") {
                        host.run(.frame(action))
                    }
                }
            } else {
                add("untile", "Stop Tiling Desktop \(current.number)", "macwindow", ["⌘", "T"], keywords: "tiling off float", closes: false) {
                    [unowned self] in toggleTiling()
                }
                for (title, symbol, command) in [("Dwindle", "rectangle.split.2x1", TileCommand.layout(.dwindle)),
                                                 ("Accordion", "rectangle.stack", .layout(.accordion)),
                                                 ("Balance Sizes", "equal.square", .balance),
                                                 ("Float or Tile All Windows", "square.on.square.dashed", .toggleFloatAll)] {
                    let combo = Config.tilingKeys.first { if case .tile(command) = $0.1 { true } else { false } }?.0
                    add("tile-\(title)", title, symbol, combo.map(Shortcuts.chips) ?? [], keywords: "tiling layout") { host.run(.tile(command)) }
                }
            }
        }
        for desktop in model.desktops where !desktop.isCurrent {
            add("go-\(desktop.number)", "Switch to Desktop \(desktop.number)", "\(desktop.number).square",
                ["⌘", desktop.number == 10 ? "0" : "\(desktop.number)"], keywords: "go workspace") { host.run(.desktop(desktop.number)) }
        }
        add("new-desktop", "New Desktop", "plus.rectangle.on.rectangle", ["⌘", "N"], keywords: "add workspace space") { host.run(.newDesktop) }
        add("terminal", "New Terminal Window", "terminal", Shortcuts.chips(Config.newTerminalKey), keywords: "ghostty shell") {
            host.run(.newTerminal)
        }
        add("mission-control", "Mission Control", "rectangle.3.group", keywords: "expose spaces") { openApp(Config.missionControlApp) }
        let dockHidden = CoreDockGetAutoHideEnabled()
        add("dock", dockHidden ? "Show the Dock" : "Hide the Dock", "dock.rectangle", keywords: "autohide", closes: false) {
            [unowned self] in setDockHidden(!dockHidden)
        }
        add("activity", "Activity Monitor", "chart.bar.xaxis", keywords: "cpu memory processes") { openApp(Config.activityMonitorApp) }
        if let update = host.updater.availableUpdate {
            add("update", "Update Makaron to \(update)", "arrow.down.circle", keywords: "upgrade") { Updater.runUpdate() }
        } else {
            add("check", "Check for Updates", "arrow.triangle.2.circlepath", keywords: "update upgrade", closes: false) { [unowned self] in
                host.updater.check()
                showToast("Checking for updates…")
            }
        }
        add("doctor", "Run Makaron Doctor", "stethoscope", keywords: "health check fix") { Updater.runDoctor() }
        add("settings", "Settings", "gearshape", ["⌘", ","], keywords: "preferences options", closes: false) { [unowned self] in show(.settings) }
        add("keys", "Keyboard Shortcuts", "keyboard", ["?"], keywords: "help keys cheat sheet", closes: false) { [unowned self] in show(.keys) }
        add("quit", "Quit Makaron", "power", keywords: "exit stop") { host.quit() }
        return rows
    }

    private func settingRows() -> [PanelRow] {
        var rows: [PanelRow] = []
        func header(_ title: String) { rows.append(PanelRow(id: "header-\(title)", kind: .header, title: title)) }
        func toggle(_ id: String, _ title: String, _ subtitle: String, _ isOn: Bool, _ run: @escaping () -> Void) {
            rows.append(PanelRow(id: "setting-\(id)", kind: .toggle(isOn: isOn, run: run), title: title, subtitle: subtitle))
        }
        let host = host
        header("Menu Bar")
        for segment in StatusSegment.allCases {
            toggle(segment.rawValue, segment.title, "Next to the desktop number", segment.isOn) {
                segment.isOn.toggle()
                host.statusChanged()
            }
        }
        header("⌘⇥ Window Switcher")
        for setting in SwitcherSetting.allCases {
            toggle(setting.rawValue, setting.title.replacingOccurrences(of: "⌘⇥: ", with: ""), "In the ⌘⇥ list", setting.isOn) {
                setting.isOn.toggle()
            }
        }
        header("Desktop")
        toggle("dock", "Hide the Dock Automatically", "Tiling and Move & Zoom use the space it frees", CoreDockGetAutoHideEnabled()) {
            [unowned self] in setDockHidden(!CoreDockGetAutoHideEnabled())
        }
        if let current = model.desktops.first(where: \.isCurrent) {
            toggle("tile", "Tile Desktop \(current.number)", "New windows split the focused one", current.layout != nil) {
                [unowned self] in toggleTiling()
            }
        }
        header("Makaron \(model.version)")
        toggle("enabled", "Makaron Enabled", "Tiling, desktop keys, and ⌘⇥; off gives the system ⌘⇥ back", host.isEnabled) {
            host.setEnabled(!host.isEnabled)
        }
        rows.append(PanelRow(id: "setting-update", kind: .action(closes: false) { [unowned self] in
            if host.updater.availableUpdate != nil { close(); Updater.runUpdate() } else { host.updater.check(); showToast("Checking for updates…") }
        }, title: host.updater.availableUpdate.map { "Update to \($0)" } ?? "Check for Updates", subtitle: model.updateSummary,
                             symbol: "arrow.down.circle"))
        rows.append(PanelRow(id: "setting-quit", kind: .action(closes: true) { host.quit() }, title: "Quit Makaron", symbol: "power"))
        return rows
    }

    private func keyRows() -> [PanelRow] {
        var rows: [PanelRow] = []
        var section = ""
        for shortcut in Shortcuts.all() + Shortcuts.panel {
            if shortcut.section != section {
                section = shortcut.section
                rows.append(PanelRow(id: "keys-\(section)", kind: .header, title: section))
            }
            rows.append(PanelRow(id: "key-\(section)-\(shortcut.title)", kind: .key, title: shortcut.title, keys: shortcut.keys,
                                 keywords: section))
        }
        return rows
    }

    // MARK: Actions

    func show(_ screen: PanelScreen) {
        model.screen = screen
        model.query = ""
        model.selectedID = nil
        rebuild()
    }

    func click(_ row: PanelRow) {
        model.selectedID = row.id
        perform(row, secondary: false)
    }

    func switchToDesktop(_ number: Int) {
        close()
        host.run(.desktop(number))
    }

    private func perform(_ row: PanelRow, secondary: Bool) {
        switch row.kind {
        case .window(let window):
            close()
            if secondary, let current = model.desktops.first(where: \.isCurrent), window.desktop != current.number {
                host.moveWindow(window, toDesktop: current.number)
            } else {
                host.focusWindow(window)
            }
        case .action(let closes, let run):
            if closes { close() }
            run()
            if !closes { reload(windowsToo: false) }
        case .toggle(_, let run):
            run()
            reload(windowsToo: false)
        case .header, .key:
            break
        }
    }

    private func toggleTiling() {
        let wasTiled = model.desktops.first(where: \.isCurrent)?.layout != nil
        host.run(.tiling(.toggle))
        reload(windowsToo: false)
        showToast(wasTiled ? "Tiling off for this desktop" : "Tiling on for this desktop")
    }

    private func setDockHidden(_ hidden: Bool) {
        CoreDockSetAutoHideEnabled(hidden)
        showToast(hidden ? "The Dock hides automatically" : "The Dock stays visible")
    }

    private func windowAction(_ action: (WindowInfo) -> String?) {
        guard case .window(let window)? = model.selectedRow?.kind else { return NSSound.beep() }
        guard let message = action(window) else { return NSSound.beep() }
        showToast(message)
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.Panel.reloadDelay) { [weak self] in
            guard let self, isOpen else { return }
            reload(windowsToo: true)
        }
    }

    private func element(of window: WindowInfo) -> AXUIElement? {
        window.element ?? axWindowsByBruteForce(pid: window.pid, wids: [window.id])[window.id]
    }

    private func closeWindow(_ window: WindowInfo) -> String? {
        guard let button = element(of: window).flatMap({ axElement($0, kAXCloseButtonAttribute) }),
              AXUIElementPerformAction(button, kAXPressAction as CFString) == .success else { return nil }
        return "Closed \(window.title)"
    }

    private func minimizeWindow(_ window: WindowInfo) -> String? {
        guard let element = element(of: window) else { return nil }
        let minimize = window.kind != .minimized
        AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, minimize as CFBoolean)
        return minimize ? "Minimized \(window.title)" : "Restored \(window.title)"
    }

    private func quitApp(_ window: WindowInfo) -> String? {
        guard NSRunningApplication(processIdentifier: window.pid)?.terminate() == true else { return nil }
        return "Quit \(window.appName)"
    }

    private func showToast(_ text: String) {
        model.toast = text
        toastWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.model.toast = nil }
        toastWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.Panel.toastTime, execute: work)
    }

    private func refreshStats() {
        model.stats = Stats.read()
        model.cpuHistory = Array((model.cpuHistory + [model.stats.first?.fraction ?? 0]).suffix(Config.Panel.cpuHistory))
        model.desktops = host.desktopInfos()
        let minutes = Int(ProcessInfo.processInfo.systemUptime / 60)
        model.uptime = minutes >= 1440 ? "\(minutes / 1440) d \(minutes % 1440 / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }

    private func moveSelection(_ step: Int) {
        let selectable = model.rows.filter { !$0.isHeader }
        guard !selectable.isEmpty else { return }
        let index = selectable.firstIndex { $0.id == model.selectedID } ?? (step > 0 ? -1 : selectable.count)
        model.selectedID = selectable[min(max(index + step, 0), selectable.count - 1)].id
    }

    // MARK: Keyboard

    private func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let command = flags.contains(.command), control = flags.contains(.control), option = flags.contains(.option)
        let key = Int(event.keyCode)
        if command, let index = Config.desktopKeys.firstIndex(of: key) {
            if flags.contains(.shift) {
                guard case .window(let window)? = model.selectedRow?.kind else { NSSound.beep(); return true }
                close()
                host.moveWindow(window, toDesktop: index + 1)
            } else {
                switchToDesktop(index + 1)
            }
            return true
        }
        switch (key, command, control) {
        case (Keys.escape, _, _):
            if !model.query.isEmpty { model.query = ""; rebuild() } else if model.screen != .windows { show(.windows) } else { close() }
        case (Keys.down, _, _), (Keys.n, false, true), (Keys.j, false, true): moveSelection(1)
        case (Keys.up, _, _), (Keys.p, false, true), (Keys.k, false, true): moveSelection(-1)
        case (Keys.pageDown, _, _): moveSelection(Config.Panel.pageStep)
        case (Keys.pageUp, _, _): moveSelection(-Config.Panel.pageStep)
        case (Keys.home, _, _): moveSelection(-model.rows.count)
        case (Keys.end, _, _): moveSelection(model.rows.count)
        case (Keys.returnKey, _, _), (Keys.enter, _, _): model.selectedRow.map { perform($0, secondary: command) }
        case (Keys.tab, _, _):
            let count = PanelScreen.allCases.count
            show(PanelScreen(rawValue: (model.screen.rawValue + (flags.contains(.shift) ? count - 1 : 1)) % count)!)
        case (Keys.delete, _, _):
            if command { model.query = "" } else if option {
                model.query = String(model.query.trimmingCharacters(in: .whitespaces).reversed().drop { $0 != " " }.reversed())
            } else { model.query = String(model.query.dropLast()) }
            rebuild()
        case (Keys.w, true, _): windowAction(closeWindow)
        case (Keys.m, true, _): windowAction(minimizeWindow)
        case (Keys.q, true, _): windowAction(quitApp)
        case (Keys.t, true, _): toggleTiling()
        case (Keys.n, true, _): close(); host.run(.newDesktop)
        case (Keys.comma, true, _): show(.settings)
        case (Keys.slash, true, _): show(.keys)
        case (Keys.space, false, false) where model.query.isEmpty && model.screen != .windows:
            model.selectedRow.map { perform($0, secondary: false) }
        default:
            guard !command, !control, let characters = event.characters, !characters.isEmpty,
                  characters.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) && $0.value < 0xF700 })
            else { return false }
            if characters == "?" && model.query.isEmpty && model.screen == .windows { show(.keys); return true }
            model.query += characters
            rebuild()
        }
        return true
    }

    private func place(anchor: NSRect?) {
        let size = NSSize(width: Config.Panel.width, height: Config.Panel.height)
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(anchor.map { NSPoint(x: $0.midX, y: $0.midY) } ?? pointer) }
            ?? NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        var origin = NSPoint(x: visible.midX - size.width / 2, y: visible.maxY - visible.height * Config.Panel.topShare - size.height)
        if let anchor {
            origin = NSPoint(x: anchor.midX - size.width / 2, y: anchor.minY - Config.Panel.anchorGap - size.height)
        }
        origin.x = min(max(origin.x, visible.minX + Config.Panel.anchorGap), visible.maxX - size.width - Config.Panel.anchorGap)
        origin.y = max(origin.y, visible.minY + Config.Panel.anchorGap)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }
}

/// A borderless panel that takes the keyboard without activating Makaron, like Spotlight.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private enum Keys {
    static let returnKey = 36, enter = 76, tab = 48, space = 49, delete = 51, escape = 53
    static let left = 123, right = 124, down = 125, up = 126, pageUp = 116, pageDown = 121, home = 115, end = 119
    static let w = 13, t = 17, q = 12, m = 46, n = 45, j = 38, k = 40, p = 35, comma = 43, slash = 44
}
