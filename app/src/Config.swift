import AppKit
import Carbon.HIToolbox

/// A rect in units of the work area. The `CGFloat` parameters keep `1 / 2` from becoming integer division.
private func unit(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
    CGRect(x: x, y: y, width: width, height: height)
}

enum Config {
    static let barHeight: CGFloat = 40
    /// The autohidden menu bar slides out over the whole notch strip on hover and draws above every other window,
    /// so on a notched screen the bar reaches this far below the strip, and a click there still lands.
    static let notchOverhang: CGFloat = 8
    static let cellSize: CGFloat = 26
    static let iconSize: CGFloat = 20
    static let dotSize: CGFloat = 4
    static let dotAlpha: CGFloat = 0.7
    static let hoverAlpha: CGFloat = 0.1
    static let hoverCornerRadius: CGFloat = 6
    static let focusFillAlpha: CGFloat = 0.16
    static let focusLineWidth: CGFloat = 10
    static let focusLineHeight: CGFloat = 2
    static let focusLineAlpha: CGFloat = 0.85
    static let spaceHeight: CGFloat = 30
    static let spaceCornerRadius: CGFloat = 8
    static let spaceNumberSymbolSize: CGFloat = 14
    static let spaceNumberPadding: CGFloat = 5
    static let spaceNumberGap: CGFloat = 3
    // SF Symbols has numbered squares from 0.square to 50.square.
    static let maxNumberedSymbol = 50
    static let spaceIconPadding: CGFloat = 1
    static let currentSpaceFillAlpha: CGFloat = 0.12
    static let spaceSpacing: CGFloat = 4
    static let statsGap: CGFloat = 10
    static let cornerWidth: CGFloat = 32
    static let badgeFontSize: CGFloat = 9
    static let badgeHeight: CGFloat = 13
    static let badgeTextPadding: CGFloat = 6
    static let itemSpacing: CGFloat = 2
    static let groupSpacing: CGFloat = 6
    static let edgePadding: CGFloat = 8
    static let separatorHeight: CGFloat = 22
    static let menuOffset: CGFloat = 6
    static let hoverLabelFontSize: CGFloat = 13
    static let hoverLabelHeight: CGFloat = 24
    static let hoverLabelPadding: CGFloat = 10
    static let hoverLabelCornerRadius: CGFloat = 7
    static let hoverLabelGap: CGFloat = 6
    static let favoritesSymbol = "star"
    static let favoritesSymbolSize: CGFloat = 15
    static let menuIconSize: CGFloat = 18
    static let runningDotSize: CGFloat = 5
    // ⌥1 to ⌥9 switch to desktops 1 to 9, ⌥0 to desktop 10.
    static let desktopKeys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                              kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0]
    static let controlOption = controlKey | optionKey
    // The values macOS stores for its own Ctrl+1 shortcut: no character, then the event flag of Control.
    static let noCharacter = 65535
    static let controlFlag = 262144

    static let frameActions = [
        FrameAction(name: "Fill Screen", frame: unit(0, 0, 1, 1), combo: KeyCombo(key: kVK_Return, modifiers: controlOption)),
        FrameAction(name: "Left Half", frame: unit(0, 0, 1 / 2, 1), combo: KeyCombo(key: kVK_LeftArrow, modifiers: controlOption)),
        FrameAction(name: "Right Half", frame: unit(1 / 2, 0, 1 / 2, 1), combo: KeyCombo(key: kVK_RightArrow, modifiers: controlOption)),
        FrameAction(name: "Center Half", frame: unit(1 / 4, 0, 1 / 2, 1), combo: KeyCombo(key: kVK_ANSI_C, modifiers: controlOption)),
        FrameAction(name: "Center Large", frame: unit(1 / 12, 1 / 8, 10 / 12, 6 / 8), combo: KeyCombo(key: kVK_ANSI_M, modifiers: controlOption)),
        FrameAction(name: "Right Quarter Top", frame: unit(3 / 4, 0, 1 / 4, 1 / 2), combo: KeyCombo(key: kVK_ANSI_P, modifiers: controlOption)),
        FrameAction(name: "Right Quarter Bottom", frame: unit(3 / 4, 1 / 2, 1 / 4, 1 / 2), combo: KeyCombo(key: kVK_ANSI_L, modifiers: controlOption)),
        FrameAction(name: "Right Quarter", frame: unit(3 / 4, 0, 1 / 4, 1), combo: KeyCombo(key: kVK_ANSI_RightBracket, modifiers: controlOption)),
        FrameAction(name: "Left Quarter", frame: unit(0, 0, 1 / 4, 1), combo: KeyCombo(key: kVK_ANSI_LeftBracket, modifiers: controlOption)),
        FrameAction(name: "Left Two Thirds", frame: unit(0, 0, 2 / 3, 1), combo: KeyCombo(key: kVK_ANSI_W, modifiers: controlOption)),
        FrameAction(name: "Right Two Thirds", frame: unit(1 / 3, 0, 2 / 3, 1), combo: KeyCombo(key: kVK_ANSI_E, modifiers: controlOption)),
        FrameAction(name: "Right Third", frame: unit(2 / 3, 0, 1 / 3, 1), combo: KeyCombo(key: kVK_ANSI_D, modifiers: controlOption)),
        FrameAction(name: "Left Third", frame: unit(0, 0, 1 / 3, 1), combo: KeyCombo(key: kVK_ANSI_A, modifiers: controlOption)),
        FrameAction(name: "Center Third", frame: unit(1 / 3, 0, 1 / 3, 1), combo: KeyCombo(key: kVK_ANSI_S, modifiers: controlOption)),
        FrameAction(name: "Right Quarter", frame: unit(3 / 4, 0, 1 / 4, 1), combo: KeyCombo(key: kVK_ANSI_RightBracket, modifiers: optionKey | shiftKey)),
        FrameAction(name: "Top Right", frame: unit(1 / 2, 0, 1 / 2, 1 / 2), combo: KeyCombo(key: kVK_ANSI_T, modifiers: controlOption)),
        FrameAction(name: "Bottom Right", frame: unit(1 / 2, 1 / 2, 1 / 2, 1 / 2), combo: KeyCombo(key: kVK_ANSI_G, modifiers: controlOption)),
        FrameAction(name: "Top Left", frame: unit(0, 0, 1 / 2, 1 / 2), combo: KeyCombo(key: kVK_ANSI_R, modifiers: controlOption)),
        FrameAction(name: "Bottom Left", frame: unit(0, 1 / 2, 1 / 2, 1 / 2), combo: KeyCombo(key: kVK_ANSI_F, modifiers: controlOption)),
    ]
    // ⌥ with a, c, e, l, n, o, s, x, or z types a Polish letter and is never bound.
    static let tilingKeys: [(KeyCombo, Command)] = [
        (KeyCombo(key: kVK_LeftArrow, modifiers: controlOption), .tile(.focus(.left))),
        (KeyCombo(key: kVK_RightArrow, modifiers: controlOption), .tile(.focus(.right))),
        (KeyCombo(key: kVK_UpArrow, modifiers: controlOption), .tile(.focus(.up))),
        (KeyCombo(key: kVK_DownArrow, modifiers: controlOption), .tile(.focus(.down))),
        (KeyCombo(key: kVK_LeftArrow, modifiers: optionKey | shiftKey), .tile(.swap(.left))),
        (KeyCombo(key: kVK_RightArrow, modifiers: optionKey | shiftKey), .tile(.swap(.right))),
        (KeyCombo(key: kVK_UpArrow, modifiers: optionKey | shiftKey), .tile(.swap(.up))),
        (KeyCombo(key: kVK_DownArrow, modifiers: optionKey | shiftKey), .tile(.swap(.down))),
        (KeyCombo(key: kVK_ANSI_Slash, modifiers: optionKey), .tile(.layout(.dwindle))),
        (KeyCombo(key: kVK_ANSI_Comma, modifiers: optionKey), .tile(.layout(.accordion))),
        (KeyCombo(key: kVK_ANSI_F, modifiers: optionKey), .tile(.toggleFloat)),
        (KeyCombo(key: kVK_ANSI_F, modifiers: optionKey | shiftKey), .tile(.toggleFloatAll)),
        (KeyCombo(key: kVK_ANSI_M, modifiers: optionKey), .tile(.zoom)),
        (KeyCombo(key: kVK_ANSI_Minus, modifiers: optionKey), .tile(.resize(-resizeStep))),
        (KeyCombo(key: kVK_ANSI_Equal, modifiers: optionKey), .tile(.resize(resizeStep))),
        (KeyCombo(key: kVK_ANSI_B, modifiers: optionKey), .tile(.balance)),
    ]
    static let toggleTilingKey = KeyCombo(key: kVK_ANSI_T, modifiers: optionKey | shiftKey)
    static let newTerminalKey = KeyCombo(key: kVK_Return, modifiers: optionKey)
    static let shortcutsKey = KeyCombo(key: kVK_ANSI_Slash, modifiers: optionKey | shiftKey)
    static let newTerminalActivateDelay: TimeInterval = 0.3
    static let backDesktopKey = KeyCombo(key: kVK_ANSI_Grave, modifiers: optionKey)
    static let nextDesktopKey = KeyCombo(key: kVK_RightArrow, modifiers: optionKey)
    static let previousDesktopKey = KeyCombo(key: kVK_LeftArrow, modifiers: optionKey)
    static let moveToNextDesktopKey = KeyCombo(key: kVK_RightArrow, modifiers: cmdKey | optionKey)
    static let moveToPreviousDesktopKey = KeyCombo(key: kVK_LeftArrow, modifiers: cmdKey | optionKey)
    static let resizeStep: CGFloat = 50
    // Bundle.main is not the app when the binary runs through the ~/.local/bin/makaron link.
    static let bundleID = "io.github.grzegorzbartman.makaron"
    static let commandNotification = Notification.Name(bundleID + ".command")
    static let windowGap: CGFloat = 6
    static let accordionPadding: CGFloat = 30
    static let minSplitRatio: CGFloat = 0.1
    static let layoutDelay: TimeInterval = 0.04
    static let dockMenuDelay: TimeInterval = 0.2
    static let missionControlAttempts = 20
    static let missionControlPollInterval: TimeInterval = 0.1
    static let missionControlCloseDelay: TimeInterval = 0.3
    static let missionControlSearchDepth = 5
    static let newDesktopWait: TimeInterval = 2
    static let newDesktopPollInterval: TimeInterval = 0.1
    static let newDesktopSymbol = "plus"
    static let newDesktopSymbolSize: CGFloat = 11
    static let layoutRetryDelay: TimeInterval = 0.3
    static let edgeTolerance: CGFloat = 2
    static let ownChangeQuietTime: TimeInterval = 0.4
    static let dropCheckDelay: TimeInterval = 0.15
    static let trashSymbol = "trash"
    static let minimizedSymbol = "macwindow"
    static let minimizedAlpha: CGFloat = 0.55
    static let missionControlSymbol = "rectangle.3.group"
    static let windowsSymbol = "rectangle.on.rectangle"
    static let tiledWindowsSymbol = "rectangle.split.2x2"
    static let menuFrameIconSize = NSSize(width: 22, height: 14)
    static let hotkeySignature: OSType = 0x6D6B_726E
    static let spaceSwitchTimeout: TimeInterval = 1
    static let titleBarGrabOffset: CGFloat = 4
    static let raiseDelay: TimeInterval = 0.2
    static let returnDelay: TimeInterval = 0.1
    static let grabDelay: TimeInterval = 0.1
    static let dragSwitchDelay: TimeInterval = 0.5
    static let statsFontSize: CGFloat = 12
    static let statsSpacing: CGFloat = 7
    static let statsIconSpacing: CGFloat = 3
    static let statsInterval: TimeInterval = 5
    static let cpuAlertPercent = 80
    static let memoryAlertPercent: UInt64 = 80
    static let storageAlertPercent = 90
    static let minWindowSide: CGFloat = 50
    static let refreshInterval: TimeInterval = 1
    static let updateCheckInterval: TimeInterval = 4 * 3600
    static let clockFormat = "EEE d MMM HH:mm"
    static let clockFontSize: CGFloat = 13
    static let batteryLowPercent = 20
    static let volumeHighlightTime: TimeInterval = 3
    static let logoResource = "makaron-m"
    static let logoSize: CGFloat = 17
    static let updatePillColor = NSColor(srgbRed: 0xF5 / 255, green: 0x9E / 255, blue: 0x0B / 255, alpha: 1)
    static let updatePillTextColor = NSColor(srgbRed: 0x1C / 255, green: 0x1C / 255, blue: 0x1E / 255, alpha: 1)
    static let updatePillFontSize: CGFloat = 12
    static let updatePillHeight: CGFloat = 22
    static let updatePillPadding: CGFloat = 10
    static let ghosttyBundleID = "com.mitchellh.ghostty"
    static let soundSettings = "x-apple.systempreferences:com.apple.Sound-Settings.extension"
    static let networkSettings = "x-apple.systempreferences:com.apple.Network-Settings.extension"
    static let batterySettings = "x-apple.systempreferences:com.apple.Battery-Settings.extension"
    static let axTimeout: Float = 0.1

    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let pinnedFile = home.appendingPathComponent(".config/makaron/pinned")
    static let tilingFile = home.appendingPathComponent(".config/makaron/tiling")
    static let stickyFile = home.appendingPathComponent(".config/makaron/sticky")
    static let logFile = home.appendingPathComponent("Library/Logs/Makaron.log")
    static let checkout = home.appendingPathComponent(".local/share/makaron")
    static let appsApp = URL(fileURLWithPath: "/System/Applications/Apps.app")
    static let missionControlApp = URL(fileURLWithPath: "/System/Applications/Mission Control.app")
    static let activityMonitorApp = URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
    static let calendarApp = URL(fileURLWithPath: "/System/Applications/Calendar.app")
    static let settingsFile = home.appendingPathComponent(".config/makaron/makaron.conf")

    /// A `KEY=value` line from makaron.conf, a shell file that the bash scripts source.
    static func setting(_ key: String) -> String? {
        (try? String(contentsOf: settingsFile, encoding: .utf8)).flatMap { setting(key, in: $0) }
    }

    static func setting(_ key: String, in text: String) -> String? {
        text.split(separator: "\n").reversed().lazy.compactMap { line -> String? in
            guard line.hasPrefix(key + "=") else { return nil }
            let value = line.dropFirst(key.count + 1).split(separator: "#", maxSplits: 1).first ?? ""
            return value.trimmingCharacters(in: CharacterSet(charactersIn: "\"' ").union(.whitespaces))
        }.first
    }
}

extension Config {
    /// The ⌘⇥ switcher, sized like AltTab's "Titles" style at size "Small".
    enum Switcher {
        static let showDelay: TimeInterval = 0.1
        static let permissionPollInterval: TimeInterval = 2
        static let iconSize: CGFloat = 18
        static let fontSize: CGFloat = 13
        static let rowPadding: CGFloat = 7
        static let panelPadding: CGFloat = 18
        static let panelCornerRadius: CGFloat = 23
        static let rowCornerRadius: CGFloat = 10
        static let iconTitleSpacing: CGFloat = 5
        static let badgeFontSize: CGFloat = 12
        static let badgeFillAlpha: CGFloat = 0.25
        static let badgeHeight: CGFloat = 16
        static let badgePadding: CGFloat = 5
        static let highlightBorder: CGFloat = 2
        static let highlightAlpha: CGFloat = 0.2
        static let readableWidthMillimeters: CGFloat = 600
        static let usableScreenWidthShare: ClosedRange<CGFloat> = 0.45...0.9
        static let minUsableWidthShare: CGFloat = 0.6
        static let maxUsableWidthShare: CGFloat = 0.9
        static let maxScreenHeightShare: CGFloat = 0.8
    }
}

enum SwitcherSetting: String, CaseIterable {
    case showAllSpaces, showMinimizedWindows, showWindowlessApps

    var title: String {
        switch self {
        case .showAllSpaces: "⌘⇥: Show Windows from All Desktops"
        case .showMinimizedWindows: "⌘⇥: Show Minimized Windows"
        case .showWindowlessApps: "⌘⇥: Show Apps Without Windows"
        }
    }

    /// ⌘⇥ lists every desktop unless the user turns it off.
    var isOn: Bool {
        get { UserDefaults.standard.object(forKey: rawValue) as? Bool ?? (self == .showAllSpaces) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: rawValue) }
    }
}
