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
    case frame(FrameAction), tiling(Switch), tile(TileCommand), newTerminal, panel(PanelScreen), nameDesktop(Int, String?)
}

final class Controller {
    private(set) var isEnabled = !UserDefaults.standard.bool(forKey: "disabled")
    let updater = Updater()
    private var displays: [Display] = []
    private let tiler = Tiler()
    private let switcher = Switcher()
    private var statusItem: StatusItem!
    private var panel: PanelController!
    private var stats: [Stat] = []
    private var names = DesktopNames.load()
    private var bindings: [(KeyCombo, Command)] = []
    private var takenKeys: [KeyCombo] = []
    private var lastDesktop: Int?
    private var desktopCount = 0
    private var addingDesktop: (before: Set<CGSSpaceID>, deadline: Date)?
    private var focusAfterSpaceChange: (window: SpaceWindow, then: () -> Void, timeout: DispatchWorkItem)?

    private var spaces: [Space] { displays.flatMap(\.spaces) }

    init() {
        panel = PanelController(host: self)
        statusItem = StatusItem { [unowned self] in if panel.isOpen { panel.close() } else { panel.open(.windows) } }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didHideApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [unowned self] note in
                quitIfAeroSpace(note)
                refresh()
            }
        }
        workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [unowned self] _ in
            refresh()
            registerKeys()
        }
        workspace.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [unowned self] note in
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { tiler.forget(app.processIdentifier) }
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
        // Also posted when the Dock shows, hides, or changes size: tiled desktops then fill the new visible frame.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil,
                                               queue: .main) { [unowned self] _ in relayout() }
        // No notification covers a window that opens, closes, or moves to another Space.
        Timer.scheduledTimer(withTimeInterval: Config.refreshInterval, repeats: true) { [unowned self] _ in refresh() }
        Timer.scheduledTimer(withTimeInterval: Config.statsInterval, repeats: true) { [unowned self] _ in readStats() }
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
        updater.onChange = { [unowned self] in statusChanged() }
        NSRunningApplication.runningApplications(withBundleIdentifier: Config.aeroSpaceBundleID).forEach(quitAeroSpace)
        readStats()
        relayout()
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        UserDefaults.standard.set(!enabled, forKey: "disabled")
        if enabled { switcher.start() } else {
            tiler.stop()
            switcher.stop()
        }
        relayout()
    }

    func desktopInfos() -> [DesktopInfo] {
        let current = Set(displays.map(\.current))
        return spaces.compactMap { space in
            space.desktop.map { DesktopInfo(number: $0, uuid: space.uuid, name: names[space.uuid], isCurrent: current.contains(space.id),
                                            layout: tiler.layout(space), windowCount: space.windows.count) }
        }
    }

    func showPanel() {
        if !panel.isOpen { panel.open(.windows) }
    }

    func renameDesktop(_ uuid: String, to name: String?) {
        DesktopNames.set(name, for: uuid)
        names = DesktopNames.load()
        refresh()
    }

    func moveWindow(_ window: WindowInfo, toDesktop desktop: Int) {
        let spaceWindow = SpaceWindow(id: window.id, pid: window.pid)
        let back = currentSpace()?.desktop
        focus(spaceWindow) { [unowned self] in move(spaceWindow, to: desktop, returnTo: back) }
    }

    func statusChanged() {
        refresh()
    }

    private func switchTo(_ space: Space) {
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
    private func focus(_ window: SpaceWindow, then completion: @escaping () -> Void) {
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

    func run(_ command: Command) {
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
        case .nameDesktop(let number, let name):
            guard let space = spaces.first(where: { $0.desktop == number }) else { return NSSound.beep() }
            renameDesktop(space.uuid, to: name)
        case .newTerminal:
            Apps.newTerminal()
        case .panel(let screen):
            panel.toggle(screen)
        }
    }

    private func addDesktop() {
        guard addingDesktop == nil else { return }
        refresh()
        addingDesktop = (Set(spaces.map(\.id)), Date().addingTimeInterval(Config.newDesktopWait))
        MissionControl.addDesktop(on: NSScreen.main ?? NSScreen.screens[0]) { [unowned self] pressed in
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
        list.append((Config.panelKey, .panel(.windows)))
        list.append((Config.panelKeysKey, .panel(.keys)))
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

    private func relayout() {
        refresh()
        if isEnabled { tiler.update(displays, force: true) }
        registerKeys()
    }

    private func refresh() {
        if isEnabled {
            displays = Spaces.snapshot()
            let count = spaces.compactMap(\.desktop).count
            if count != desktopCount {
                desktopCount = count
                Windows.turnOnDesktopShortcuts(upTo: count)
            }
            tiler.update(displays)
        }
        let space = isEnabled ? currentSpace() : nil
        let desktops = space.flatMap { space in displays.first { $0.spaces.contains(space) } }?.spaces.compactMap(\.desktop) ?? []
        statusItem.show(StatusModel(desktop: space?.desktop, desktops: desktops, name: space.flatMap { names[$0.uuid] },
                                    layout: space.flatMap(tiler.layout), stats: stats,
                                    hasUpdate: updater.availableUpdate != nil, isEnabled: isEnabled))
    }

    private func readStats() {
        stats = Stats.read()
        refresh()
    }

    // AeroSpace keeps every window on one macOS Space, which leaves Makaron nothing to show or tile.
    private func quitIfAeroSpace(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
              app.bundleIdentifier == Config.aeroSpaceBundleID else { return }
        quitAeroSpace(app)
    }

    private func quitAeroSpace(_ app: NSRunningApplication) {
        log("AeroSpace started: quitting it, because it keeps every window on one macOS Space")
        app.terminate()
    }
}
