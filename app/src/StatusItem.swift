import AppKit

/// Optional numbers next to the desktop number in the menu bar. Off by default, turned on in the panel's settings.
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
    /// nil on a full-screen Space.
    let desktop: Int?
    /// nil when the desktop does not tile.
    let layout: TileLayout?
    let stats: [Stat]
    let hasUpdate: Bool
    let isEnabled: Bool
}

/// The menu bar item: the tiling state, the desktop number, the chosen numbers, and an update arrow.
final class StatusItem: NSObject {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let onClick: (NSRect?) -> Void
    private var shown: StatusModel?

    init(onClick: @escaping (NSRect?) -> Void) {
        self.onClick = onClick
        super.init()
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.toolTip = "Makaron (⌥Space)"
    }

    @objc private func clicked() {
        onClick(item.button?.window.map { $0.frame })
    }

    func show(_ model: StatusModel) {
        guard model != shown else { return }
        shown = model
        var parts: [Part] = [.symbol(StatusItem.layoutSymbol(model))]
        if let desktop = model.desktop { parts.append(.text("\(desktop)")) }
        for segment in StatusSegment.allCases where segment.isOn && model.stats.indices.contains(segment.index) {
            parts += [.gap, .symbol(segment.symbol), .text(model.stats[segment.index].text)]
        }
        if model.hasUpdate { parts += [.gap, .symbol("arrow.down.circle.fill")] }
        item.button?.image = StatusItem.render(parts)
        item.button?.setAccessibilityLabel(model.desktop.map { "Makaron, desktop \($0)" } ?? "Makaron")
    }

    static func layoutSymbol(_ model: StatusModel) -> String {
        guard model.isEnabled else { return "pause.rectangle" }
        guard model.desktop != nil else { return "arrow.up.left.and.arrow.down.right.rectangle" }
        return switch model.layout {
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
