import AppKit

/// The Makaron menu behind the M mark on the bar, and the update check for the amber Update pill.
final class Menu: NSObject, NSMenuDelegate {
    private enum Status {
        case checking, upToDate, available(String), devBuild, unreachable
    }

    let menu = NSMenu()
    var onUpdateChange: () -> Void = {}
    private let updateItem = ClosureItem("") { Menu.runInTerminal(Menu.script("makaron-update")) }
    private let permissionItem = ClosureItem("Grant Accessibility…") {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
    private let toggleItem: ClosureItem
    private let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
    private unowned let controller: Controller
    private var switcherItems: [(NSMenuItem, SwitcherSetting)] = []
    private var status = Status.checking { didSet { onUpdateChange() } }
    private var checking = false

    /// The release tag, or `main` on the edge channel, when the installed checkout is behind it.
    var availableUpdate: String? { if case .available(let target) = status { target } else { nil } }

    init(controller: Controller) {
        self.controller = controller
        toggleItem = ClosureItem("") { [unowned controller] in controller.setEnabled(!controller.isEnabled) }
        super.init()
        menu.delegate = self
        let versionItem = NSMenuItem(title: "Makaron \(version)", action: nil, keyEquivalent: "")
        versionItem.isEnabled = false
        menu.addItem(versionItem)
        menu.addItem(updateItem)
        menu.addItem(.separator())
        menu.addItem(ClosureItem("Shortcuts") { Menu.showShortcuts() })
        menu.addItem(ClosureItem("Doctor…") {
            Menu.runInTerminal("/bin/bash", "-c", "'\(Menu.script("makaron-doctor"))'; echo; read -n 1 -s -p 'Press any key to close'")
        })
        menu.addItem(.separator())
        for setting in SwitcherSetting.allCases {
            let item = ClosureItem(setting.title) { setting.isOn.toggle() }
            switcherItems.append((item, setting))
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(toggleItem)
        menu.addItem(permissionItem)
        menu.addItem(ClosureItem("Quit Makaron") { [unowned controller] in controller.quit() })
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

    static func showShortcuts() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: script("makaron-help"))
        try? process.run()
    }

    static func runUpdate() { runInTerminal(script("makaron-update")) }

    private func render() {
        updateItem.title = switch status {
        case .checking: "Checking for updates…"
        case .upToDate: "Up to date"
        case .available(let target): "Update to \(target)…"
        case .devBuild: "Updates: not installed with install.sh"
        case .unreachable: "Couldn't check for updates"
        }
        updateItem.isEnabled = availableUpdate != nil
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

    // The stable channel follows the newest vX.Y.Z tag, edge follows origin/main, like makaron-update.
    private static func compute() -> Status {
        guard FileManager.default.fileExists(atPath: Config.checkout.appendingPathComponent(".git").path) else { return .devBuild }
        guard git("-c", "http.lowSpeedLimit=1", "-c", "http.lowSpeedTime=15", "fetch", "-q", "--tags", "--force", "origin") != nil,
              let head = git("rev-parse", "HEAD") else { return .unreachable }
        if Config.setting("MAKARON_CHANNEL") == "edge" {
            guard let target = git("rev-parse", "origin/main") else { return .unreachable }
            return head == target ? .upToDate : .available("main")
        }
        guard let tags = git("tag", "-l", "v*") else { return .unreachable }
        let releases = tags.split(separator: "\n").map(String.init)
            .filter { $0.range(of: #"^v\d+\.\d+\.\d+$"#, options: .regularExpression) != nil }
        guard let latest = releases.max(by: { $0.compare($1, options: .numeric) == .orderedAscending }) else { return .upToDate }
        guard let target = git("rev-parse", "refs/tags/\(latest)^{commit}") else { return .unreachable }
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

    private static func script(_ name: String) -> String { Config.checkout.appendingPathComponent("bin/\(name)").path }

    /// A new Ghostty window, the Makaron terminal; Terminal when Ghostty is missing.
    private static func runInTerminal(_ command: String...) {
        if let ghostty = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Config.ghosttyBundleID) {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            configuration.arguments = ["-e"] + command
            NSWorkspace.shared.openApplication(at: ghostty, configuration: configuration)
        } else if let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
            NSWorkspace.shared.open([URL(fileURLWithPath: command[0])], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
