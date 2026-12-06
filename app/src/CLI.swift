import AppKit
import Carbon.HIToolbox

enum CLI {
    static let usage = """
    usage: makaron <command>

      list                         Spaces, windows with frames, tiled desktops, the ⌘⇥ list
      restore                      turn the system ⌘⇥ back on after a crash
      keys                         the shortcuts as tab-separated section, keys, and description
      desktop <n>                  switch to desktop n
      desktop next | previous      switch to the next or previous desktop
      desktop back                 switch to the desktop you came from
      desktop new                  add a desktop through Mission Control and switch to it
      move-to-desktop <n>          move the focused window to desktop n
      move-to-desktop next | previous
      frame <name>                 Move & Zoom the focused window, for example: frame left-half
      tile on | off | toggle       tiling for the current desktop
      tile focus|swap left|right|up|down
      tile dwindle | accordion | float | float-all | zoom | grow | shrink | balance
      tile status                  write the current desktop's layout to ~/Library/Logs/Makaron.log
      terminal                     open a new Ghostty window on this desktop
      name-desktop <n> [name]      name desktop n in the menu bar and the panel; no name removes it
      panel                        show or hide the Makaron panel
      shortcuts                    show the shortcuts in the Makaron panel
      help                         this text

    Commands other than list, restore, keys, and help go to the running app, which acts on the focused window.
    Exit status 0 means that the command was sent. ~/Library/Logs/Makaron.log shows what the app did.
    """

    static func send(_ arguments: [String]) -> Int32 {
        guard Command(arguments: arguments) != nil else {
            FileHandle.standardError.write(Data((usage + "\n").utf8))
            return 2
        }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: Config.bundleID)
        guard !running.isEmpty else {
            FileHandle.standardError.write(Data("makaron is not running\n".utf8))
            return 1
        }
        DistributedNotificationCenter.default().postNotificationName(Config.commandNotification, object: nil,
                                                                     userInfo: ["arguments": arguments], deliverImmediately: true)
        return 0
    }
}

extension Command {
    init?(arguments words: [String]) {
        if words.first == "name-desktop", words.count >= 2, let number = Int(words[1]) {
            let name = words.dropFirst(2).joined(separator: " ")
            self = .nameDesktop(number, name.isEmpty ? nil : name)
            return
        }
        let second = words.count > 1 ? words[1] : ""
        let third = words.count > 2 ? words[2] : ""
        let command: Command?
        let length: Int
        switch (words.first ?? "", second) {
        case ("desktop", "next"): (command, length) = (.adjacentDesktop(1), 2)
        case ("desktop", "previous"): (command, length) = (.adjacentDesktop(-1), 2)
        case ("desktop", "back"): (command, length) = (.lastDesktop, 2)
        case ("desktop", "new"): (command, length) = (.newDesktop, 2)
        case ("desktop", _): (command, length) = (Int(second).map(Command.desktop), 2)
        case ("move-to-desktop", "next"): (command, length) = (.moveToAdjacentDesktop(1), 2)
        case ("move-to-desktop", "previous"): (command, length) = (.moveToAdjacentDesktop(-1), 2)
        case ("move-to-desktop", _): (command, length) = (Int(second).map(Command.moveToDesktop), 2)
        case ("frame", _):
            let action = Config.frameActions.first { $0.name.lowercased().replacingOccurrences(of: " ", with: "-") == second }
            (command, length) = (action.map(Command.frame), 2)
        case ("tile", "on"): (command, length) = (.tiling(.on), 2)
        case ("tile", "off"): (command, length) = (.tiling(.off), 2)
        case ("tile", "toggle"): (command, length) = (.tiling(.toggle), 2)
        case ("tile", "focus"): (command, length) = (Direction(rawValue: third).map { .tile(.focus($0)) }, 3)
        case ("tile", "swap"): (command, length) = (Direction(rawValue: third).map { .tile(.swap($0)) }, 3)
        case ("tile", "dwindle"): (command, length) = (.tile(.layout(.dwindle)), 2)
        case ("tile", "accordion"): (command, length) = (.tile(.layout(.accordion)), 2)
        case ("tile", "float"): (command, length) = (.tile(.toggleFloat), 2)
        case ("tile", "float-all"): (command, length) = (.tile(.toggleFloatAll), 2)
        case ("tile", "zoom"): (command, length) = (.tile(.zoom), 2)
        case ("tile", "grow"): (command, length) = (.tile(.resize(Config.resizeStep)), 2)
        case ("tile", "shrink"): (command, length) = (.tile(.resize(-Config.resizeStep)), 2)
        case ("tile", "balance"): (command, length) = (.tile(.balance), 2)
        case ("tile", "status"): (command, length) = (.tile(.status), 2)
        case ("terminal", _): (command, length) = (.newTerminal, 1)
        case ("panel", _): (command, length) = (.panel(.windows), 1)
        case ("shortcuts", _): (command, length) = (.panel(.keys), 1)
        default: (command, length) = (nil, 0)
        }
        guard let command, words.count == length else { return nil }
        self = command
    }
}

struct Shortcut: Equatable {
    let section: String
    let keys: [String]
    let title: String
}

enum Shortcuts {
    static func all() -> [Shortcut] {
        let option = label(modifiers: optionKey)
        var list = [
            Shortcut(section: "Desktops", keys: option + ["1–0"], title: "Switch to desktop 1–10"),
            Shortcut(section: "Desktops", keys: label(modifiers: optionKey | shiftKey) + ["1–0"], title: "Move window to desktop 1–10"),
            row("Desktops", [Config.previousDesktopKey, Config.nextDesktopKey], "Previous / next desktop"),
            row("Desktops", [Config.moveToPreviousDesktopKey, Config.moveToNextDesktopKey], "Move window to previous / next desktop"),
            row("Desktops", [Config.backDesktopKey], "Back to the last desktop"),
            row("Desktops", [Config.toggleTilingKey], "Tile this desktop on / off"),
            row("Apps", [Config.newTerminalKey], "New terminal window"),
            row("Apps", [Config.panelKey], "Makaron panel: windows, actions, settings"),
            row("Apps", [Config.panelKeysKey], "Keyboard shortcuts"),
            Shortcut(section: "Apps", keys: label(modifiers: cmdKey) + ["⇥"], title: "Switch windows on all desktops"),
        ]
        let tiling = Config.tilingKeys
        for (title, matches) in tilingRows {
            let combos = tiling.filter { matches($0.1) }.map(\.0)
            if !combos.isEmpty { list.append(row("Tiled desktops", combos, title)) }
        }
        list += Config.frameActions.map { row("Move & Zoom", [$0.combo], $0.name) }
        return list
    }

    static func chips(_ combo: KeyCombo) -> [String] { label(modifiers: combo.modifiers) + [label(key: combo.key)] }

    static let panel = [
        ("Type", "Search windows, desktops, actions, settings"), ("↑ ↓", "Select, also ⌃N ⌃P and ⌃J ⌃K"),
        ("↩", "Focus the window or run the action"), ("⌘ ↩", "Bring the window to this desktop"),
        ("⌘ 1–0", "Switch to a desktop"), ("⌘ ⇧ 1–0", "Move the window to a desktop"), ("⌘ W", "Close the window"),
        ("⌘ M", "Minimize or restore the window"), ("⌘ Q", "Quit the window's app"), ("⌘ T", "Tile this desktop on / off"), ("⌘ R", "Name the desktop"),
        ("⌘ N", "New desktop"), ("⇥", "Windows, Settings, Keys"), ("⌘ ,", "Settings"), ("?", "This list"),
        ("esc", "Clear, back, close"),
    ].map { Shortcut(section: "In the Panel", keys: $0.0.split(separator: " ").map(String.init), title: $0.1) }

    static var text: String {
        all().map { "\($0.section)\t\($0.keys.joined(separator: " "))\t\($0.title)" }.joined(separator: "\n")
    }

    private static let tilingRows: [(String, (Command) -> Bool)] = [
        ("Focus neighbor window", { if case .tile(.focus) = $0 { true } else { false } }),
        ("Swap with neighbor window", { if case .tile(.swap) = $0 { true } else { false } }),
        ("Dwindle, again to turn the split", { if case .tile(.layout(.dwindle)) = $0 { true } else { false } }),
        ("Accordion", { if case .tile(.layout(.accordion)) = $0 { true } else { false } }),
        ("Float / tile window", { if case .tile(.toggleFloat) = $0 { true } else { false } }),
        ("Float / tile all windows", { if case .tile(.toggleFloatAll) = $0 { true } else { false } }),
        ("Zoom window", { if case .tile(.zoom) = $0 { true } else { false } }),
        ("Shrink / grow window", { if case .tile(.resize) = $0 { true } else { false } }),
        ("Balance sizes", { if case .tile(.balance) = $0 { true } else { false } }),
    ]

    private static func row(_ section: String, _ combos: [KeyCombo], _ title: String) -> Shortcut {
        var keys: [String] = []
        var last: Int?
        for combo in combos {
            if combo.modifiers != last { keys += label(modifiers: combo.modifiers) }
            keys.append(label(key: combo.key))
            last = combo.modifiers
        }
        return Shortcut(section: section, keys: keys, title: title)
    }

    private static func label(modifiers: Int) -> [String] {
        [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")].filter { modifiers & $0.0 != 0 }.map(\.1)
    }

    private static func label(key: Int) -> String {
        let names: [Int: String] = [
            kVK_Return: "↩", kVK_Space: "Space", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Tab: "⇥",
            kVK_ANSI_Grave: "`", kVK_ANSI_Slash: "/", kVK_ANSI_Comma: ",", kVK_ANSI_Minus: "−", kVK_ANSI_Equal: "=",
            kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
        ]
        let letters = [kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F, kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_I,
                       kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L, kVK_ANSI_M, kVK_ANSI_N, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R,
                       kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U, kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X, kVK_ANSI_Y, kVK_ANSI_Z]
        if let index = letters.firstIndex(of: key) { return String(UnicodeScalar(UInt8(65 + index))) }
        if let index = Config.desktopKeys.firstIndex(of: key) { return String((index + 1) % 10) }
        return names[key] ?? "?"
    }
}
