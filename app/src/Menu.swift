import AppKit

final class Menu: NSObject, NSMenuDelegate {
    private enum Status {
        case checking, upToDate, available(String), devBuild, unreachable
    }

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let updateItem = ClosureItem("") { Menu.runUpdateInTerminal() }
    private let permissionItem = ClosureItem("Grant Accessibility…") {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    private let toggleItem: ClosureItem
    private let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    private let controller: Controller
    private var status = Status.checking
    private var checking = false
    private var switcherItems: [(NSMenuItem, SwitcherSetting)] = []

    init(controller: Controller) {
        self.controller = controller
        toggleItem = ClosureItem("") { controller.setEnabled(!controller.isEnabled) }
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        let versionItem = NSMenuItem(title: "Makaron \(version)", action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        menu.addItem(versionItem)
        menu.addItem(updateItem)
        menu.addItem(.separator())
        menu.addItem(toggleItem)
        menu.addItem(permissionItem)
        menu.addItem(.separator())
        for setting in SwitcherSetting.allCases {
            let item = ClosureItem(setting.title) { setting.isOn.toggle() }
            switcherItems.append((item, setting))
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(ClosureItem("Quit Makaron") { controller.quit() })
        statusItem.menu = menu
        render()
        check()
        Timer.scheduledTimer(withTimeInterval: Config.updateCheckInterval, repeats: true) { [unowned self] _ in check() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [unowned self] _ in
            check()
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        render()
        check()
    }

    private func render() {
        let hasUpdate = if case .available = status { true } else { false }
        statusItem.button?.image = NSImage(systemSymbolName: hasUpdate ? "arrow.down.circle" : "dock.rectangle",
                                     accessibilityDescription: "Makaron")
        updateItem.title = switch status {
        case .checking: "Checking for updates…"
        case .upToDate: "Up to date"
        case .available(let tag): "Update to \(tag)…"
        case .devBuild: "Updates: not installed with install.sh"
        case .unreachable: "Couldn't check for updates"
        }
        updateItem.isEnabled = hasUpdate
        toggleItem.title = controller.isEnabled ? "Disable Makaron" : "Enable Makaron"
        permissionItem.isHidden = AXIsProcessTrusted()
        for (item, setting) in switcherItems { item.state = setting.isOn ? .on : .off }
    }

    private func check() {
        guard !checking else { return }
        checking = true
        DispatchQueue.global(qos: .utility).async { [unowned self] in
            let result = Menu.compute()
            DispatchQueue.main.async { [self] in
                checking = false
                switch result {
                case .unreachable: if case .checking = status { status = result }
                default: status = result
                }
                render()
            }
        }
    }

    private static func compute() -> Status {
        guard FileManager.default.fileExists(atPath: Config.checkout.appendingPathComponent(".git").path) else { return .devBuild }
        guard git("-c", "http.lowSpeedLimit=1", "-c", "http.lowSpeedTime=15", "fetch", "-q", "--tags", "--force", "origin") != nil,
              let tags = git("tag", "-l", "v*") else { return .unreachable }
        let releases = tags.split(separator: "\n").map(String.init)
            .filter { $0.range(of: #"^v\d+\.\d+\.\d+$"#, options: .regularExpression) != nil }
        guard let latest = releases.max(by: { $0.compare($1, options: .numeric) == .orderedAscending }) else { return .upToDate }
        guard let head = git("rev-parse", "HEAD"), let target = git("rev-parse", "refs/tags/\(latest)^{commit}") else { return .unreachable }
        return head == target ? .upToDate : .available(latest)
    }

    private static func git(_ args: String...) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", Config.checkout.path] + args
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func runUpdateInTerminal() {
        let script = Config.checkout.appendingPathComponent("bin/makaron-update")
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return }
        NSWorkspace.shared.open([script], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }
}
