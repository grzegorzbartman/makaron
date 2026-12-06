import AppKit
import Carbon.HIToolbox

struct FrameAction {
    let name: String
    /// Relative to the work area, with y measured from the top.
    let frame: CGRect
    let combo: KeyCombo
}

enum TileCommand: Equatable {
    case focus(Direction), swap(Direction), layout(TileLayout), toggleFloat, toggleFloatAll, zoom, resize(CGFloat), balance, status
}

enum Switch {
    case on, off, toggle
}

enum Command {
    case desktop(Int), adjacentDesktop(Int), lastDesktop, newDesktop, moveToDesktop(Int), moveToAdjacentDesktop(Int)
    case frame(FrameAction), tiling(Switch), tile(TileCommand), newTerminal, shortcuts
}

final class Controller {
    private(set) var isEnabled = !UserDefaults.standard.bool(forKey: "disabled")
    private var bars: [Bar] = []
    private var pinned = Apps.loadPinned()
    private var sticky = Apps.loadList(Config.stickyFile) ?? []
    private var displays: [Display] = []
    private let tiler = Tiler()
    private let switcher = Switcher()
    private var menu: Menu!
    private var volumeHighlight: DispatchWorkItem?
    private var bindings: [(KeyCombo, Command)] = []
    private var takenKeys: [KeyCombo] = []
    private var lastDesktop: Int?
    private var desktopCount = 0
    private var menuRequest = 0
    private var addingDesktop: (before: Set<CGSSpaceID>, deadline: Date)?
    private var focusAfterSpaceChange: (window: SpaceWindow, then: () -> Void, timeout: DispatchWorkItem)?

    private var spaces: [Space] { displays.flatMap(\.spaces) }

    init() {
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [unowned self] _ in
            refresh()
        }
        // Hide turns into Show in the Dock menu.
        for name in [NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [unowned self] note in
                if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { DockMenu.forget(app.processIdentifier) }
                refresh()
            }
        }
        workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [unowned self] _ in
            refresh()
            registerKeys()
        }
        workspace.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [unowned self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                tiler.forget(app.processIdentifier)
                DockMenu.forget(app.processIdentifier)
            }
            refresh()
        }
        workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [unowned self] _ in
            let before = displays
            focusWaitingWindow()
            refresh()
            for display in displays {
                guard let old = before.first(where: { $0.uuid == display.uuid }), old.current != display.current,
                      let desktop = old.currentSpace?.desktop else { continue }
                lastDesktop = desktop
            }
            registerKeys()
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil,
                                               queue: .main) { [unowned self] _ in placeBars() }
        // No notification covers a window that opens, closes, or moves to another Space.
        Timer.scheduledTimer(withTimeInterval: Config.refreshInterval, repeats: true) { [unowned self] _ in
            refresh()
            showStatus()
        }
        SystemStatus.observeVolume { [unowned self] in showVolume(highlighted: true) }
        Timer.scheduledTimer(withTimeInterval: Config.statsInterval, repeats: true) { [unowned self] _ in showStats() }
        DistributedNotificationCenter.default().addObserver(forName: Config.commandNotification, object: nil, queue: .main) { [unowned self] note in
            guard let arguments = note.userInfo?["arguments"] as? [String], let command = Command(arguments: arguments) else { return }
            guard isEnabled else { return log("command ignored, makaron is disabled: \(arguments.joined(separator: " "))") }
            log("command: \(arguments.joined(separator: " "))")
            run(command)
        }
        Hotkeys.install { [unowned self] index in
            guard bindings.indices.contains(index) else { return }
            run(bindings[index].1)
        }
        if isEnabled { switcher.start() }
        menu = Menu(controller: self)
        menu.onUpdateChange = { [unowned self] in refresh() }
        placeBars()
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        UserDefaults.standard.set(!enabled, forKey: "disabled")
        if enabled { switcher.start() } else {
            tiler.stop()
            switcher.stop()
        }
        placeBars()
    }

    func quit() {
        NSApp.terminate(nil)
    }

    func switchTo(_ space: Space) {
        guard !isCurrent(space) else { return }
        if let desktop = space.desktop, Windows.switchToDesktop(desktop) { return }
        if let front = space.windows.first {
            Windows.focus(front)
            return
        }
        NSSound.beep()
        log("cannot switch to an empty Space: grant Accessibility, and turn on Keyboard Shortcuts > Mission Control > Switch to Desktop \(space.desktop ?? 0)")
    }

    // A window on another Space has no Accessibility element, and fronting its process does not switch Spaces.
    func focus(_ window: SpaceWindow, then completion: @escaping () -> Void = {}) {
        focusAfterSpaceChange?.timeout.cancel()
        focusAfterSpaceChange = nil
        guard let space = spaces.first(where: { $0.windows.contains(window) }), !isCurrent(space),
              let desktop = space.desktop, Windows.switchToDesktop(desktop)
        else {
            Windows.focus(window)
            return completion()
        }
        let timeout = DispatchWorkItem { [unowned self] in focusWaitingWindow() }
        focusAfterSpaceChange = (window, completion, timeout)
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.spaceSwitchTimeout, execute: timeout)
    }

    func showFavorites(from view: NSView) {
        let launchers = Apps.launchers(pinned: pinned, sticky: sticky, displays: displays)
        let badges = Apps.badges()
        let menu = NSMenu()
        launchers.favorites.forEach { launcherItems($0, badge: badges[Apps.name($0.url)]).forEach(menu.addItem) }
        if !launchers.favorites.isEmpty && !launchers.running.isEmpty { menu.addItem(.separator()) }
        launchers.running.forEach { launcherItems($0, badge: badges[Apps.name($0.url)]).forEach(menu.addItem) }
        popUp(menu, from: view)
    }

    /// Move & Zoom on a desktop without tiling, the tiling commands on a tiled desktop, nothing on a fullscreen Space.
    func showWindowMenu(from view: NSView) {
        let menu = NSMenu()
        if let space = currentSpace(), let desktop = space.desktop {
            if let layout = tiler.layout(space) {
                addTilingItems(to: menu, desktop: desktop, layout: layout)
            } else {
                addMoveAndZoomItems(to: menu, desktop: desktop)
            }
        } else {
            let note = NSMenuItem(title: "No window management on a full-screen Space", action: nil, keyEquivalent: "")
            note.isEnabled = false
            menu.addItem(note)
        }
        if !takenKeys.isEmpty {
            menu.addItem(.separator())
            let taken = NSMenuItem(title: "\(takenKeys.count) shortcuts are used by another app, such as Moom", action: nil, keyEquivalent: "")
            taken.isEnabled = false
            menu.addItem(taken)
        }
        popUp(menu, from: view)
    }

    private func addMoveAndZoomItems(to menu: NSMenu, desktop: Int) {
        menu.addItem(.sectionHeader(title: "Move & Zoom"))
        for action in Config.frameActions {
            let item = commandItem(action.name, .frame(action), combo: action.combo)
            item.image = frameIcon(action.frame)
            item.preferredImageVisibility = .visible
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(commandItem("Tile Desktop \(desktop)", .tiling(.on), combo: Config.toggleTilingKey))
    }

    private func addTilingItems(to menu: NSMenu, desktop: Int, layout: TileLayout) {
        menu.addItem(.sectionHeader(title: "Tiling · Desktop \(desktop)"))
        for (title, value) in [("Dwindle", TileLayout.dwindle), ("Accordion", .accordion)] {
            let item = tileItem(title, .layout(value))
            item.state = layout == value ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(tileItem("Grow Window", .resize(Config.resizeStep)))
        menu.addItem(tileItem("Shrink Window", .resize(-Config.resizeStep)))
        menu.addItem(tileItem("Balance Sizes", .balance))
        menu.addItem(.separator())
        menu.addItem(commandItem("Stop Tiling Desktop \(desktop)", .tiling(.off), combo: Config.toggleTilingKey))
    }

    private func tileItem(_ title: String, _ command: TileCommand) -> NSMenuItem {
        let combo = Config.tilingKeys.first { if case .tile(command) = $0.1 { true } else { false } }?.0
        return commandItem(title, .tile(command), combo: combo)
    }

    private func commandItem(_ title: String, _ command: Command, combo: KeyCombo?) -> NSMenuItem {
        let item = ClosureItem(title) { [unowned self] in run(command) }
        if let combo, bindings.contains(where: { $0.0 == combo }) {
            item.keyEquivalent = keyEquivalent(combo.key)
            item.keyEquivalentModifierMask = modifierFlags(combo.modifiers)
        }
        return item
    }

    func showMenu(for window: SpaceWindow, in space: Space, of display: Display, from view: NSView) {
        var header: [NSMenuItem] = []
        if let title = Windows.title(window) {
            let titleItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            titleItem.isEnabled = false
            header += [titleItem, .separator()]
        }
        if space.desktop != nil {
            let userDesktop = display.spaces.first { $0.id == display.current }?.desktop
            for desktop in display.spaces.compactMap(\.desktop) where desktop != space.desktop {
                header.append(ClosureItem("Move to Desktop \(desktop)") { [unowned self] in
                    focus(window) { self.move(window, to: desktop, returnTo: userDesktop) }
                })
            }
        }
        let url = NSRunningApplication(processIdentifier: window.pid)?.bundleURL
        showAppMenu(pid: window.pid, url: url, header: header, from: view)
    }

    func showMenu(for launcher: Launcher, from view: NSView) {
        showAppMenu(pid: launcher.pid, url: launcher.url, header: [], from: view)
    }

    /// `header`, then the app's own Dock menu, then the bar and favorites items.
    private func showAppMenu(pid: pid_t?, url: URL?, header: [NSMenuItem], from view: NSView) {
        menuRequest += 1
        let request = menuRequest
        guard let clickPoint = menuLocation(below: view) else { return }
        let show = { [unowned self] (entries: [DockMenuEntry]) in
            guard request == menuRequest, !bars.isEmpty else { return }
            let dockItems = pid.map { dockMenuItems(entries, path: [], pid: $0) } ?? []
            let quit = pid.flatMap { pid in
                dockItems.isEmpty ? ClosureItem("Quit \(Apps.name(pid))") { NSRunningApplication(processIdentifier: pid)?.terminate() } : nil
            }
            let appItems = dockItems + (quit.map { [$0] } ?? [])
            let barItems = url.map { [stickyItem($0), favoriteItem($0)] } ?? []
            let menu = NSMenu()
            menu.autoenablesItems = false
            for section in [header, appItems, barItems] where !section.isEmpty {
                if !menu.items.isEmpty && menu.items.last?.isSeparatorItem == false { menu.addItem(.separator()) }
                section.forEach(menu.addItem)
            }
            popUp(menu, at: clickPoint)
        }
        guard let pid else { return show([]) }
        DockMenu.entries(of: pid, windows: spaces.flatMap(\.windows).filter { $0.pid == pid }.map(\.id).sorted(), show)
    }

    private func dockMenuItems(_ entries: [DockMenuEntry], path: [(title: String, index: Int)], pid: pid_t) -> [NSMenuItem] {
        var items: [NSMenuItem] = []
        for entry in entries {
            guard case .item(let title, let index, let isEnabled, let isChecked, let isAlternate, let children) = entry else {
                if items.last?.isSeparatorItem == false { items.append(.separator()) }
                continue
            }
            let step = path + [(title, index)]
            let item: NSMenuItem
            if children.isEmpty {
                item = ClosureItem(title) { DockMenu.press(step, of: pid) }
            } else {
                item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                item.submenu = NSMenu()
                item.submenu?.autoenablesItems = false
                dockMenuItems(children, path: step, pid: pid).forEach { item.submenu?.addItem($0) }
            }
            item.isEnabled = isEnabled
            item.state = isChecked ? .on : .off
            if isAlternate, let primary = items.last, !primary.isSeparatorItem, !primary.isAlternate {
                item.isAlternate = true
                item.keyEquivalentModifierMask = .option
            }
            items.append(item)
        }
        while items.first?.isSeparatorItem == true { items.removeFirst() }
        while items.last?.isSeparatorItem == true { items.removeLast() }
        return items
    }

    private func run(_ command: Command) {
        switch command {
        case .desktop(let number):
            guard let space = spaces.first(where: { $0.desktop == number }) else { return NSSound.beep() }
            switchTo(space)
        case .adjacentDesktop(let step):
            guard let space = adjacentDesktop(step) else { return NSSound.beep() }
            switchTo(space)
        case .moveToAdjacentDesktop(let step):
            guard let window = WindowFrame.focusedWindow()?.window, let desktop = adjacentDesktop(step)?.desktop else { return NSSound.beep() }
            move(window, to: desktop, returnTo: currentSpace()?.desktop)
        case .newDesktop:
            addDesktop()
        case .lastDesktop:
            guard let lastDesktop, let space = spaces.first(where: { $0.desktop == lastDesktop }) else { return NSSound.beep() }
            switchTo(space)
        case .moveToDesktop(let number):
            guard let window = WindowFrame.focusedWindow()?.window else { return NSSound.beep() }
            move(window, to: number, returnTo: currentSpace()?.desktop)
        case .frame(let action):
            guard let (element, window) = WindowFrame.focusedWindow(), let current = axFrame(element) else { return NSSound.beep() }
            tiler.float(window.id)
            let area = WindowFrame.workArea(of: WindowFrame.screen(containing: current))
            WindowFrame.withEnhancedUserInterfaceOff([window.pid]) {
                WindowFrame.set(element, to: WindowFrame.frame(action.frame, in: area, gap: Config.windowGap))
            }
        case .tiling(let change):
            let space = currentSpace()
            guard let space, let desktop = space.desktop else {
                log("tiling: no desktop to tile, the current Space is \(space == nil ? "unknown" : "fullscreen")")
                return NSSound.beep()
            }
            let wanted = change == .on || (change == .toggle && !tiler.isTiled(space))
            if wanted != tiler.isTiled(space) { tiler.toggle(space) }
            log("tiling \(wanted ? "on" : "off") for desktop \(desktop)")
            refresh()
            registerKeys()
        case .tile(let tileCommand):
            guard let space = currentSpace() else { return }
            tiler.perform(tileCommand, in: space)
        case .newTerminal:
            Apps.newTerminal()
        case .shortcuts:
            Menu.showShortcuts()
        }
    }

    func addDesktop(on screen: NSScreen? = nil) {
        guard addingDesktop == nil else { return }
        refresh()
        addingDesktop = (Set(spaces.map(\.id)), Date().addingTimeInterval(Config.newDesktopWait))
        MissionControl.addDesktop(on: screen ?? NSScreen.main ?? NSScreen.screens[0]) { [unowned self] pressed in
            guard pressed else {
                addingDesktop = nil
                log("cannot add a desktop: Mission Control's Add Desktop button was not found")
                return NSSound.beep()
            }
            waitForDesktop()
        }
    }

    private func waitForDesktop() {
        guard let adding = addingDesktop else { return }
        refresh()
        if let space = Spaces.newDesktop(in: displays, notIn: adding.before) {
            addingDesktop = nil
            return switchTo(space)
        }
        guard Date() < adding.deadline else {
            addingDesktop = nil
            return log("added a desktop, but macOS did not list it within \(Int(Config.newDesktopWait)) s")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.newDesktopPollInterval) { [unowned self] in waitForDesktop() }
    }

    private func move(_ window: SpaceWindow, to desktop: Int, returnTo userDesktop: Int?) {
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.raiseDelay) {
            guard !Windows.move(window, toDesktop: desktop, returnTo: userDesktop) else { return }
            NSSound.beep()
            log("cannot move the window: it has no zoom button, or Switch to Desktop \(desktop) is off")
        }
    }

    private func adjacentDesktop(_ step: Int) -> Space? {
        guard let current = currentSpace() else { return nil }
        return displays.first { $0.current == current.id }?.desktop(from: current, step: step)
    }

    /// The current Space of the display that holds the focused window, or else the pointer.
    private func currentSpace() -> Space? {
        let current = displays.compactMap(\.currentSpace)
        if let focused = WindowFrame.focusedWindow()?.window, let space = current.first(where: { $0.windows.contains(focused) }) {
            return space
        }
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) }
        return displays.first { $0.uuid == screen?.uuid }?.currentSpace ?? current.first
    }

    private func registerKeys() {
        guard isEnabled else {
            bindings = []
            takenKeys = Hotkeys.register([])
            return
        }
        var list: [(KeyCombo, Command)] = Config.desktopKeys.enumerated().flatMap { index, key in
            [(KeyCombo(key: key, modifiers: optionKey), Command.desktop(index + 1)),
             (KeyCombo(key: key, modifiers: optionKey | shiftKey), Command.moveToDesktop(index + 1))]
        }
        list.append((Config.backDesktopKey, .lastDesktop))
        list.append((Config.toggleTilingKey, .tiling(.toggle)))
        list.append((Config.nextDesktopKey, .adjacentDesktop(1)))
        list.append((Config.previousDesktopKey, .adjacentDesktop(-1)))
        list.append((Config.moveToNextDesktopKey, .moveToAdjacentDesktop(1)))
        list.append((Config.moveToPreviousDesktopKey, .moveToAdjacentDesktop(-1)))
        list.append((Config.newTerminalKey, .newTerminal))
        list.append((Config.shortcutsKey, .shortcuts))
        if let space = currentSpace(), tiler.isTiled(space) { list += Config.tilingKeys }
        for action in Config.frameActions where !list.contains(where: { $0.0 == action.combo }) {
            list.append((action.combo, .frame(action)))
        }
        guard list.map(\.0) != bindings.map(\.0) else { return }
        bindings = list
        takenKeys = Hotkeys.register(list.map(\.0))
        if !takenKeys.isEmpty { log("\(takenKeys.count) shortcuts are taken by another app, such as Moom") }
    }

    private func focusWaitingWindow() {
        guard let waiting = focusAfterSpaceChange else { return }
        waiting.timeout.cancel()
        focusAfterSpaceChange = nil
        Windows.focus(waiting.window)
        waiting.then()
    }

    private func isCurrent(_ space: Space) -> Bool {
        displays.contains { $0.current == space.id }
    }

    private func placeBars() {
        bars.forEach { $0.close() }
        bars = isEnabled ? NSScreen.screens.map { Bar(screen: $0, controller: self) } : []
        refresh()
        if isEnabled { tiler.update(displays, force: true) }
        registerKeys()
        showStats()
        showStatus()
        showVolume(highlighted: false)
    }

    private func refresh() {
        guard isEnabled else { return }
        displays = Spaces.snapshot()
        let count = spaces.compactMap(\.desktop).count
        if count != desktopCount {
            desktopCount = count
            Windows.turnOnDesktopShortcuts(upTo: count)
        }
        tiler.update(displays)
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let badges = Apps.badges()
        let launchers = Apps.launchers(pinned: pinned, sticky: sticky, displays: displays)
        let launcherHasBadge = (launchers.favorites + launchers.running).contains { badges[Apps.name($0.url)] != nil }
        let minimized = Apps.minimized()
        for bar in bars {
            guard let display = displays.first(where: { $0.uuid == bar.screen.uuid }) ?? displays.first else { continue }
            let isTiled = display.currentSpace.map(tiler.isTiled) ?? false
            bar.show(BarModel(display: display, isTiled: isTiled, sticky: launchers.sticky, frontmost: frontmost, badges: badges,
                              launcherHasBadge: launcherHasBadge, minimized: minimized, update: menu?.availableUpdate))
        }
    }

    private func showStats() {
        guard !bars.isEmpty else { return }
        let stats = Stats.read()
        bars.forEach { $0.showStats(stats) }
    }

    func showMakaronMenu(from view: NSView) { popUp(menu.menu, from: view) }

    private func showStatus() {
        let clock = SystemStatus.clock(), battery = SystemStatus.battery(), wifi = SystemStatus.wifiConnected()
        bars.forEach { $0.showStatus(clock: clock, battery: battery, wifi: wifi) }
    }

    private func showVolume(highlighted: Bool) {
        let output = SystemStatus.volume()
        bars.forEach { $0.showVolume(output, highlighted: highlighted) }
        volumeHighlight?.cancel()
        guard highlighted else { return }
        let fade = DispatchWorkItem { [unowned self] in showVolume(highlighted: false) }
        volumeHighlight = fade
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.volumeHighlightTime, execute: fade)
    }

    private func popUp(_ menu: NSMenu, from view: NSView) {
        guard let point = menuLocation(below: view) else { return }
        popUp(menu, at: point)
    }

    private func popUp(_ menu: NSMenu, at location: NSPoint) {
        menuRequest += 1
        menu.popUp(positioning: nil, at: location, in: nil)
    }

    private func menuLocation(below view: NSView) -> NSPoint? {
        view.window?.convertPoint(toScreen: view.convert(NSPoint(x: 0, y: view.bounds.minY - Config.menuOffset), to: nil))
    }

    private func frameIcon(_ frame: CGRect) -> NSImage {
        let icon = NSImage(size: Config.menuFrameIconSize, flipped: true) { rect in
            let outline = rect.insetBy(dx: 0.5, dy: 0.5)
            NSColor.black.setStroke()
            NSBezierPath(roundedRect: outline, xRadius: 2, yRadius: 2).stroke()
            let inner = outline.insetBy(dx: 2, dy: 2)
            NSColor.black.setFill()
            NSBezierPath(rect: CGRect(x: inner.minX + frame.minX * inner.width, y: inner.minY + frame.minY * inner.height,
                                      width: frame.width * inner.width, height: frame.height * inner.height)).fill()
            return true
        }
        icon.isTemplate = true
        return icon
    }

    private func keyEquivalent(_ key: Int) -> String {
        let special: [Int: Int] = [kVK_Return: 0x0D, kVK_LeftArrow: NSLeftArrowFunctionKey, kVK_RightArrow: NSRightArrowFunctionKey]
        if let scalar = special[key].flatMap(UnicodeScalar.init) { return String(Character(scalar)) }
        let letters: [Int: String] = [
            kVK_ANSI_A: "a", kVK_ANSI_C: "c", kVK_ANSI_D: "d", kVK_ANSI_E: "e", kVK_ANSI_F: "f", kVK_ANSI_G: "g",
            kVK_ANSI_L: "l", kVK_ANSI_M: "m", kVK_ANSI_P: "p", kVK_ANSI_R: "r", kVK_ANSI_S: "s", kVK_ANSI_T: "t",
            kVK_ANSI_W: "w", kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]", kVK_ANSI_B: "b",
            kVK_ANSI_Slash: "/", kVK_ANSI_Comma: ",", kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=",
        ]
        return letters[key] ?? ""
    }

    private func modifierFlags(_ modifiers: Int) -> NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers & controlKey != 0 { flags.insert(.control) }
        if modifiers & optionKey != 0 { flags.insert(.option) }
        if modifiers & shiftKey != 0 { flags.insert(.shift) }
        return flags
    }

    private func launcherItems(_ launcher: Launcher, badge: String?) -> [NSMenuItem] {
        let name = Apps.name(launcher.url)
        let open = ClosureItem(name) { openApp(launcher.url) }
        open.image = NSWorkspace.shared.icon(forFile: launcher.url.path)
        open.image?.size = NSSize(width: Config.menuIconSize, height: Config.menuIconSize)
        open.preferredImageVisibility = .visible
        open.badge = badge.map(NSMenuItemBadge.init(string:))
        if launcher.pid != nil {
            open.state = .on
            open.onStateImage = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: "running")?
                .withSymbolConfiguration(.init(pointSize: Config.runningDotSize, weight: .regular))
        }
        let favorite = favoriteItem(launcher.url, name: name)
        favorite.keyEquivalentModifierMask = .option
        let keep = stickyItem(launcher.url, name: name)
        keep.keyEquivalentModifierMask = .shift
        for alternate in [favorite, keep] {
            alternate.image = open.image
            alternate.preferredImageVisibility = .visible
            alternate.isAlternate = true
        }
        return [open, favorite, keep]
    }

    private func favoriteItem(_ url: URL, name: String? = nil) -> ClosureItem {
        let index = pinned.firstIndex { Apps.isSameApp(url, $0) }
        let app = name.map { " \($0)" } ?? ""
        return ClosureItem(index == nil ? "Add\(app) to Favorites" : "Remove\(app) from Favorites") { [unowned self] in
            if index == nil {
                pinned.append(url)
            } else {
                pinned.removeAll { Apps.isSameApp(url, $0) }
                sticky.removeAll { Apps.isSameApp(url, $0) }
            }
            saveFavorites()
        }
    }

    private func stickyItem(_ url: URL, name: String? = nil) -> ClosureItem {
        let isSticky = sticky.contains { Apps.isSameApp(url, $0) }
        let app = name.map { " \($0)" } ?? ""
        return ClosureItem(isSticky ? "Remove\(app) from Bar" : "Keep\(app) on Bar") { [unowned self] in
            if isSticky {
                sticky.removeAll { Apps.isSameApp(url, $0) }
            } else {
                if !pinned.contains(where: { Apps.isSameApp(url, $0) }) { pinned.append(url) }
                sticky.append(pinned.first { Apps.isSameApp(url, $0) } ?? url)
            }
            saveFavorites()
        }
    }

    private func saveFavorites() {
        Apps.saveList(pinned, to: Config.pinnedFile)
        Apps.saveList(sticky, to: Config.stickyFile)
        refresh()
    }
}

final class ClosureItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, _ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func run() { handler() }
}
