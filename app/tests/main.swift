import AppKit
import Carbon.HIToolbox

var failures = 0

func expect(_ condition: Bool, _ name: String) {
    print("\(condition ? "ok  " : "FAIL") \(name)")
    if !condition { failures += 1 }
}

func log(_ message: String) {}

let raw: [[String: Any]] = [
    ["Display Identifier": "A", "Current Space": ["ManagedSpaceID": NSNumber(value: 2)],
     "Spaces": [["ManagedSpaceID": NSNumber(value: 1), "type": 0],
                ["ManagedSpaceID": NSNumber(value: 9), "type": 4],
                ["ManagedSpaceID": NSNumber(value: 2), "type": 0]]],
    ["Display Identifier": "B", "Current Space": ["ManagedSpaceID": NSNumber(value: 5)],
     "Spaces": [["ManagedSpaceID": NSNumber(value: 5), "type": 0]]],
]
let windowsBySpace: [CGSSpaceID: [SpaceWindow]] = [
    1: [SpaceWindow(id: 30, pid: 100), SpaceWindow(id: 10, pid: 200), SpaceWindow(id: 20, pid: 100)],
    9: [SpaceWindow(id: 40, pid: 300)],
]
let displays = Spaces.displays(raw) { windowsBySpace[$0] ?? [] }

expect(displays.map(\.uuid) == ["A", "B"], "displays keep their order")
expect(displays.map(\.current) == [2, 5], "current Space per display")
expect(displays[0].spaces.map(\.desktop) == [1, nil, 2], "a fullscreen Space has no desktop number")
expect(displays[1].spaces.map(\.desktop) == [3], "desktop numbers continue across displays")
let icons = displays[0].spaces[0].windowsByApp
expect(icons.map(\.pid) == [200, 100, 100], "one icon per window, apps ordered by their oldest window")
expect(icons.map(\.id) == [10, 20, 30], "an app's windows are ordered by when they opened")
expect(displays[0].spaces[2].windowsByApp.isEmpty, "an empty Space has no icons")
let renumbered = Spaces.displays([
    ["Display Identifier": "A", "Current Space": ["ManagedSpaceID": NSNumber(value: 1)],
     "Spaces": [["ManagedSpaceID": NSNumber(value: 1), "type": 0], ["ManagedSpaceID": NSNumber(value: 9), "type": 4],
                ["ManagedSpaceID": NSNumber(value: 2), "type": 0], ["ManagedSpaceID": NSNumber(value: 7), "type": 0]]],
    ["Display Identifier": "B", "Current Space": ["ManagedSpaceID": NSNumber(value: 5)],
     "Spaces": [["ManagedSpaceID": NSNumber(value: 5), "type": 0]]],
]) { _ in [] }
expect(Spaces.newDesktop(in: renumbered, notIn: [1, 9, 2, 5])?.id == 7,
       "the new desktop is found by ID, though the next display's desktop number grew")
expect(Spaces.newDesktop(in: displays, notIn: Set(displays.flatMap(\.spaces).map(\.id))) == nil, "no new desktop, no match")
let first = displays[0].spaces[0], fullscreen = displays[0].spaces[1], last = displays[0].spaces[2]
expect(displays[0].desktop(from: first, step: 1) == last, "next skips a fullscreen Space")
expect(displays[0].desktop(from: first, step: -1) == last, "previous from the first desktop wraps to the last")
expect(displays[0].desktop(from: last, step: 1) == first, "next from the last desktop wraps to the first")
expect(displays[0].desktop(from: fullscreen, step: -1) == first, "previous from a fullscreen Space finds a desktop")
expect(displays[1].desktop(from: displays[1].spaces[0], step: 1) == nil, "a single desktop has no neighbor")

let area = CGRect(x: 0, y: 30, width: 1000, height: 600)
expect(WindowFrame.frame(CGRect(x: 0, y: 0, width: 1, height: 1), in: area, gap: 6) == CGRect(x: 6, y: 36, width: 988, height: 588),
       "Fill Screen keeps the gap from every edge")
let left = WindowFrame.frame(CGRect(x: 0, y: 0, width: 0.5, height: 1), in: area, gap: 6)
let right = WindowFrame.frame(CGRect(x: 0.5, y: 0, width: 0.5, height: 1), in: area, gap: 6)
expect(right.minX - left.maxX == 6, "two halves leave one gap between them")

let withDock = CGRect(x: 0, y: 70, width: 1710, height: 1112 - 38 - 70)
expect(WindowFrame.workArea(visible: withDock, mainHeight: 1112) == CGRect(x: 0, y: 38, width: 1710, height: 1004),
       "the work area leaves out the menu bar and a visible Dock")
let secondScreen = CGRect(x: 1710, y: 100, width: 1920, height: 1080 - 24)
expect(WindowFrame.workArea(visible: secondScreen, mainHeight: 1112).minY == 1112 - 1156,
       "a second screen converts to window server coordinates of the main screen")
expect(left.minX == 6 && right.maxX == 994, "halves keep the gap at the screen edges")
let moomFrames = Config.frameActions.map(\.frame)
expect(moomFrames.allSatisfy { $0.width > 0 && $0.height > 0 && $0.maxX <= 1.0001 && $0.maxY <= 1.0001 },
       "every Move & Zoom action has a real size inside the work area")
expect(moomFrames[1] == CGRect(x: 0, y: 0, width: 0.5, height: 1) && moomFrames[4].minX > 0.08 && moomFrames[13].width > 0.33,
       "the halves, the large center, and the thirds keep their fractions")
expect(WindowFrame.relative(right, in: area, gap: 6) == CGRect(x: 0.5, y: 0, width: 0.5, height: 1), "relative undoes frame")

var desk = TiledDesktop()
desk.reconcile(with: [1], existing: [1, 2, 3], focused: nil)
expect(desk.frames(aspect: 16 / 9, accordionStep: 0.03)[1] == CGRect(x: 0, y: 0, width: 1, height: 1), "one window fills the area")
desk.reconcile(with: [1, 2], existing: [1, 2, 3], focused: 1)
var frames = desk.frames(aspect: 16 / 9, accordionStep: 0.03)
expect(frames[1] == CGRect(x: 0, y: 0, width: 0.5, height: 1) && frames[2] == CGRect(x: 0.5, y: 0, width: 0.5, height: 1),
       "a second window splits a wide area side by side")
desk.reconcile(with: [1, 2, 3], existing: [1, 2, 3], focused: 2)
frames = desk.frames(aspect: 16 / 9, accordionStep: 0.03)
expect(frames[2] == CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5) && frames[3] == CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5),
       "a third window splits the focused tall half top and bottom")
expect(TiledDesktop.neighbor(of: 1, .right, in: frames) == 2, "the right neighbor of the left half is the upper right window")
expect(TiledDesktop.neighbor(of: 3, .up, in: frames) == 2, "the window above the lower right is the upper right")
expect(TiledDesktop.neighbor(of: 1, .left, in: frames) == nil, "nothing is left of the left half")
desk.reconcile(with: [1, 3], existing: [1, 3], focused: 1)
expect(desk.frames(aspect: 16 / 9, accordionStep: 0.03)[3] == CGRect(x: 0.5, y: 0, width: 0.5, height: 1),
       "a closed window gives its place to its sibling")
desk.root = desk.root?.swapping(1, 3)
expect(desk.frames(aspect: 16 / 9, accordionStep: 0.03)[3] == CGRect(x: 0, y: 0, width: 0.5, height: 1), "swapping exchanges places")
desk.root = desk.root?.resizing(3, vertical: false, aspect: 16 / 9) { _, _, _ in 0.6 }
expect(desk.frames(aspect: 16 / 9, accordionStep: 0.03)[3]!.width > 0.59, "resizing moves the split")
desk.floating = [1]
desk.reconcile(with: [1, 3], existing: [1, 3], focused: 3)
expect(desk.tiled == [3], "a floating window leaves the tree")
desk.reconcile(with: [3], existing: [1, 3], focused: 3)
expect(desk.floating == [1], "a hidden floating window stays floating")
var nested = TiledDesktop()
nested.reconcile(with: [1, 2, 3], existing: [1, 2, 3], focused: nil)
nested.root = nested.root?.resizing(3, vertical: false, aspect: 16 / 9) { _, _, _ in 0.7 }
expect(nested.frames(aspect: 16 / 9, accordionStep: 0)[1]!.width > 0.69,
       "resizing the lower right window across moves the outer split")
nested.root = nested.root?.resizing(3, vertical: true, aspect: 16 / 9) { _, _, _ in 0.7 }.flatMap { $0.removing(1) }
expect(nested.frames(aspect: 16 / 9, accordionStep: 0)[2]!.width < 0.99,
       "a resized split still picks its direction from its area")
nested.root = nested.root?.flipping(3, aspect: 16 / 9)
expect(nested.frames(aspect: 16 / 9, accordionStep: 0)[2]!.height < 0.99, "flipping puts the windows one above the other")
desk.layout = .accordion
desk.floating = []
desk.reconcile(with: [1, 3], existing: [1, 3], focused: 3)
frames = desk.frames(aspect: 16 / 9, accordionStep: 0.03)
expect(frames.values.allSatisfy { $0.width > 0.96 && $0.height == 1 }, "accordion windows overlap with a small offset")

func parses(_ line: String, _ matches: (Command) -> Bool) -> Bool {
    Command(arguments: line.split(separator: " ").map(String.init)).map(matches) ?? false
}
expect(parses("desktop 3") { if case .desktop(3) = $0 { true } else { false } }, "cli: desktop 3")
expect(parses("desktop next") { if case .adjacentDesktop(1) = $0 { true } else { false } }, "cli: desktop next")
expect(parses("frame left-half") { if case .frame(let action) = $0 { action.name == "Left Half" } else { false } }, "cli: frame by name")
expect(parses("tile on") { if case .tiling(.on) = $0 { true } else { false } }, "cli: tile on")
expect(parses("desktop back") { if case .lastDesktop = $0 { true } else { false } }, "cli: desktop back")
expect(parses("desktop new") { if case .newDesktop = $0 { true } else { false } }, "cli: desktop new")
expect(parses("tile swap left") { if case .tile(.swap(.left)) = $0 { true } else { false } }, "cli: tile swap left")
expect(Command(arguments: ["tile", "sideways"]) == nil && Command(arguments: ["desktop", "x"]) == nil, "cli: unknown commands fail")
expect(Command(arguments: ["tile", "on", "off"]) == nil && Command(arguments: ["desktop", "3", "4"]) == nil, "cli: extra words fail")

let menuCommands: [TileCommand] = [.layout(.dwindle), .layout(.accordion), .resize(Config.resizeStep),
                                   .resize(-Config.resizeStep), .balance]
expect(menuCommands.allSatisfy { command in Config.tilingKeys.contains { if case .tile(command) = $0.1 { true } else { false } } },
       "every tiling item in the windows menu has a shortcut")


Windows.turnOnDesktopShortcuts(upTo: 0)
expect(true, "no desktops turns on no shortcuts and does not trap")


let conf = "# comment\nMAKARON_CHANNEL=stable\nBATTERY_LOW_THRESHOLD=20 # warn\nMAKARON_CHANNEL=\"edge\"  # user value\n"
expect(Config.setting("MAKARON_CHANNEL", in: conf) == "edge", "makaron.conf: the last assignment wins, quotes and comments drop")
expect(Config.setting("BATTERY_LOW_THRESHOLD", in: conf) == "20", "makaron.conf: a trailing comment drops")
expect(Config.setting("MISSING", in: conf) == nil, "makaron.conf: a missing key is nil")

let shortcuts = Shortcuts.all()
expect(!shortcuts.contains { $0.keys.contains("?") }, "every shortcut key has a label")
expect(shortcuts.contains { $0.keys == ["⌥", "↩"] } && shortcuts.contains { $0.keys == ["⌥", "Space"] }, "new terminal and panel are listed")
let globalCombos = [Config.backDesktopKey, Config.toggleTilingKey, Config.nextDesktopKey, Config.previousDesktopKey,
                    Config.moveToNextDesktopKey, Config.moveToPreviousDesktopKey, Config.newTerminalKey, Config.panelKey, Config.panelKeysKey]
expect(Set(globalCombos).count == globalCombos.count, "global shortcuts do not collide")
expect(Set(globalCombos).isDisjoint(with: Config.tilingKeys.map(\.0)), "tiling shortcuts do not take a global one")
let polish = [kVK_ANSI_A, kVK_ANSI_C, kVK_ANSI_E, kVK_ANSI_L, kVK_ANSI_N, kVK_ANSI_O, kVK_ANSI_S, kVK_ANSI_X, kVK_ANSI_Z]
let optionOnly = [optionKey, optionKey | shiftKey]
let allCombos = globalCombos + Config.tilingKeys.map(\.0) + Config.frameActions.map(\.combo)
expect(!allCombos.contains { optionOnly.contains($0.modifiers) && polish.contains($0.key) }, "no ⌥ shortcut takes a Polish letter")
expect(Fuzzy.score("saf", in: "Safari Apple") != nil, "search: a prefix matches")
expect(Fuzzy.score("zolw", in: "Żółw w Safari") != nil, "search: Polish letters match without accents")
expect(Fuzzy.score("sfr", in: "Safari") != nil && Fuzzy.score("xyz", in: "Safari") == nil, "search: letters in order match, others do not")
expect(Fuzzy.score("desk 3", in: "Mail desktop 3") != nil && Fuzzy.score("desk 4", in: "Mail desktop 3") == nil, "search: every word must match")
expect(Fuzzy.score("term", in: "New Terminal Window")! > Fuzzy.score("term", in: "Determine")!, "search: a word start ranks first")
expect(StatusItem.layoutSymbol(.dwindle) != StatusItem.layoutSymbol(nil), "the menu bar item shows whether the desktop tiles")
let names = DesktopNames.parse("UUID-A\tDevelopment\nUUID-B\tKomunikacja\nbroken line\nUUID-C\t\n")
expect(names == ["UUID-A": "Development", "UUID-B": "Komunikacja"], "desktop names: parsed by UUID, broken and empty lines skipped")
expect(DesktopNames.parse(DesktopNames.format(names)) == names, "desktop names: format and parse round-trip")
expect(DesktopNames.clean("  Dev\tWork\nTwo ") == "Dev Work Two", "desktop names: tabs and new lines cannot break the file")
expect(parses("name-desktop 2 Komunikacja i mail") { if case .nameDesktop(2, "Komunikacja i mail") = $0 { true } else { false } },
       "cli: name-desktop with a name of several words")
expect(parses("name-desktop 2") { if case .nameDesktop(2, nil) = $0 { true } else { false } }, "cli: name-desktop without a name removes it")
expect(StatusItem.shorten(String(repeating: "x", count: 40)).count == Config.statusNameLimit, "a long desktop name is shortened in the menu bar")
expect(StatusItem.desktopSymbols([1, 2, 3], current: 2) == ["1.square", "2.square.fill", "3.square"],
       "all desktops in the menu bar: numbered squares, the current one filled")
expect(StatusItem.desktopSymbols([51], current: 51) == ["square.fill"], "a desktop past 50 gets a plain square")
exit(failures == 0 ? 0 : 1)
