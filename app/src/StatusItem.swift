import AppKit

enum StatusSegment: String, CaseIterable {
    case cpu, memory, storage

    var title: String {
        switch self {
        case .cpu: "Show CPU in the Menu Bar"
        case .memory: "Show Memory in the Menu Bar"
        case .storage: "Show Storage in the Menu Bar"
        }
    }

    var symbol: String { Stats.slots[index].0 }
    var index: Int { Self.allCases.firstIndex(of: self)! }

    var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: "statusItem." + rawValue) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: "statusItem." + rawValue) }
    }
}

struct StatusModel: Equatable {
    let desktop: Int?
    /// The desktops of the display that holds the current one.
    let desktops: [Int]
    let name: String?
    let layout: TileLayout?
    let stats: [Stat]
    let hasUpdate: Bool
    let isEnabled: Bool
}

final class StatusItem: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let onClick: () -> Void
    private var shown: StatusModel?

    init(onClick: @escaping () -> Void) {
        self.onClick = onClick
        super.init()
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.toolTip = "Makaron (⌥Space)"
    }

    @objc private func clicked() { onClick() }

    func show(_ model: StatusModel) {
        guard model != shown else { return }
        shown = model
        let symbol = !model.isEnabled ? "pause.rectangle"
            : model.desktop == nil ? "arrow.up.left.and.arrow.down.right.rectangle" : StatusItem.layoutSymbol(model.layout)
        var parts: [Part] = [.symbol(symbol)]
        if let desktop = model.desktop, StatusItem.showsAllDesktops, !model.desktops.isEmpty {
            parts += StatusItem.desktopSymbols(model.desktops, current: desktop).map(Part.symbol)
            if let name = model.name { parts.append(.text(StatusItem.shorten(name))) }
        } else if let desktop = model.desktop {
            parts.append(.text(model.name.map(StatusItem.shorten) ?? "\(desktop)"))
        }
        for segment in StatusSegment.allCases where segment.isOn && model.stats.indices.contains(segment.index) {
            parts += [.gap, .symbol(segment.symbol), .text(model.stats[segment.index].text)]
        }
        if model.hasUpdate { parts += [.gap, .symbol("arrow.down.circle.fill")] }
        item.button?.image = StatusItem.render(parts)
        item.button?.setAccessibilityLabel(model.desktop.map { "Makaron, desktop \($0)\(model.name.map { ", \($0)" } ?? "")" } ?? "Makaron")
    }

    /// Every desktop number, like the SketchyBar workspaces once were. Off by default.
    static var showsAllDesktops: Bool {
        get { UserDefaults.standard.bool(forKey: "statusItem.allDesktops") }
        set { UserDefaults.standard.set(newValue, forKey: "statusItem.allDesktops") }
    }

    /// Numbered squares; the current desktop's is filled. SF Symbols numbers squares up to 50.
    static func desktopSymbols(_ desktops: [Int], current: Int) -> [String] {
        desktops.map { number in
            let square = number <= Config.maxNumberedSymbol ? "\(number).square" : "square"
            return number == current ? square + ".fill" : square
        }
    }

    static func shorten(_ name: String) -> String {
        name.count > Config.statusNameLimit ? name.prefix(Config.statusNameLimit - 1) + "…" : name
    }

    static func layoutSymbol(_ layout: TileLayout?) -> String {
        switch layout {
        case .dwindle: "rectangle.split.2x1.fill"
        case .accordion: "rectangle.stack.fill"
        case nil: "macwindow"
        }
    }

    private enum Part {
        case symbol(String), text(String), gap
    }

    // One template image, so the menu bar tints it for light, dark, and a highlighted button.
    private static func render(_ parts: [Part]) -> NSImage {
        let font = NSFont.monospacedDigitSystemFont(ofSize: Config.statusFontSize, weight: .medium)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let configuration = NSImage.SymbolConfiguration(pointSize: Config.statusFontSize, weight: .medium)
        let pieces: [(NSImage?, NSAttributedString?, CGFloat)] = parts.map { part in
            switch part {
            case .symbol(let name):
                let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
                return (image, nil, image?.size.width ?? 0)
            case .text(let text):
                let string = NSAttributedString(string: text, attributes: attributes)
                return (nil, string, ceil(string.size().width))
            case .gap:
                return (nil, nil, Config.statusGap)
            }
        }
        let height = Config.statusHeight
        let width = pieces.map(\.2).reduce(0, +) + Config.statusSpacing * CGFloat(max(pieces.count - 1, 0))
        let image = NSImage(size: NSSize(width: ceil(width), height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for (symbol, text, pieceWidth) in pieces {
                if let symbol {
                    symbol.draw(in: NSRect(x: x, y: (height - symbol.size.height) / 2, width: symbol.size.width, height: symbol.size.height))
                }
                if let text { text.draw(at: NSPoint(x: x, y: (height - text.size().height) / 2)) }
                x += pieceWidth + Config.statusSpacing
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
