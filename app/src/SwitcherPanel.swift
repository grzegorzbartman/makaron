import AppKit

final class SwitcherPanel {
    var onPick: (Int) -> Void = { _ in }

    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: true)
    private let list = SwitcherListView()
    private var pending: DispatchWorkItem?

    init() {
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = Config.Switcher.panelCornerRadius
        background.layer?.masksToBounds = true
        background.addSubview(list)
        panel.contentView = background
        list.onPick = { [unowned self] in onPick($0) }
    }

    func scheduleShow(_ windows: [WindowInfo], selected: Int) {
        pending?.cancel()
        list.windows = windows
        list.selected = selected
        let work = DispatchWorkItem { [unowned self] in present() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.Switcher.showDelay, execute: work)
    }

    func select(_ index: Int) {
        list.selected = index
        list.scrollToSelection()
        list.needsDisplay = true
    }

    func hide() {
        pending?.cancel()
        pending = nil
        panel.orderOut(nil)
    }

    private func present() {
        let screen = SwitcherPanel.screenContaining(list.windows[0])
        let visible = screen.visibleFrame
        let usableWidth = visible.width * SwitcherPanel.comfortableWidth(screen)
        let width = min(max(list.contentWidth() + 2 * Config.Switcher.panelPadding, usableWidth * Config.Switcher.minUsableWidthShare),
                        usableWidth * Config.Switcher.maxUsableWidthShare)
        let maxViewportHeight = screen.frame.height * Config.Switcher.maxScreenHeightShare - 2 * Config.Switcher.panelPadding
        list.viewportHeight = min(list.contentHeight, maxViewportHeight)
        let height = list.viewportHeight + 2 * Config.Switcher.panelPadding
        let frame = NSRect(x: visible.midX - width / 2, y: visible.midY - height / 2, width: width, height: height)
        panel.setFrame(frame.integral, display: false)
        list.frame = NSRect(origin: .zero, size: panel.frame.size)
        list.scrollToSelection()
        list.needsDisplay = true
        panel.orderFrontRegardless()
    }

    private static func screenContaining(_ window: WindowInfo) -> NSScreen {
        let primary = NSScreen.screens[0]
        // CGWindowList bounds start at the top-left of the primary screen; NSScreen frames at its bottom-left.
        let center = NSPoint(x: window.cgBounds.midX, y: primary.frame.height - window.cgBounds.midY)
        return NSScreen.screens.first { $0.frame.contains(center) } ?? primary
    }

    private static func comfortableWidth(_ screen: NSScreen) -> CGFloat {
        let share = Config.Switcher.usableScreenWidthShare
        guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return share.upperBound }
        let millimeters = CGDisplayScreenSize(id).width
        guard millimeters > 0 else { return share.upperBound }
        return min(share.upperBound, max(share.lowerBound, Config.Switcher.readableWidthMillimeters / millimeters))
    }
}

private final class SwitcherListView: NSView {
    static let rowHeight = Config.Switcher.iconSize + 2 * Config.Switcher.rowPadding
    static let font = NSFont.systemFont(ofSize: Config.Switcher.fontSize)
    static let lineHeight = ceil(font.boundingRectForFont.height)

    var windows: [WindowInfo] = [] {
        didSet {
            showsDesktops = Set(windows.compactMap(\.desktop)).count > 1
            scrollY = 0
        }
    }
    var selected = 0
    var viewportHeight: CGFloat = 0
    var onPick: (Int) -> Void = { _ in }
    private var showsDesktops = false
    private var scrollY: CGFloat = 0

    private let titleAttributes: [NSAttributedString.Key: Any] = {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        return [.font: SwitcherListView.font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph]
    }()
    private let dimmedTitleAttributes: [NSAttributedString.Key: Any] = {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        return [.font: SwitcherListView.font, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: paragraph]
    }()
    private static let markerConfiguration = NSImage.SymbolConfiguration(pointSize: Config.Switcher.badgeFontSize, weight: .bold)
        .applying(.init(paletteColors: [.secondaryLabelColor]))
    private static let minimizedMarker = NSImage(systemSymbolName: "minus.circle", accessibilityDescription: "Minimized")?
        .withSymbolConfiguration(markerConfiguration)
    private static let windowlessMarker = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: "No windows")?
        .withSymbolConfiguration(markerConfiguration)
    private let badgeAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: Config.Switcher.badgeFontSize, weight: .bold),
        .foregroundColor: NSColor.labelColor,
    ]

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var contentHeight: CGFloat { CGFloat(windows.count) * SwitcherListView.rowHeight }

    func contentWidth() -> CGFloat {
        let widest = windows.map { ($0.title as NSString).size(withAttributes: titleAttributes).width }.max() ?? 0
        let badges = showsDesktops ? badgeSize("99").width + Config.Switcher.iconTitleSpacing : 0
        return widest + badges + Config.Switcher.iconSize + Config.Switcher.iconTitleSpacing + 2 * Config.Switcher.rowPadding
    }

    func scrollToSelection() {
        let top = CGFloat(selected) * SwitcherListView.rowHeight
        if top < scrollY { scrollY = top }
        if top + SwitcherListView.rowHeight > scrollY + viewportHeight { scrollY = top + SwitcherListView.rowHeight - viewportHeight }
        scrollY = max(0, min(scrollY, contentHeight - viewportHeight))
    }

    private func rowRect(_ index: Int) -> NSRect {
        NSRect(x: Config.Switcher.panelPadding, y: Config.Switcher.panelPadding + CGFloat(index) * SwitcherListView.rowHeight - scrollY,
               width: bounds.width - 2 * Config.Switcher.panelPadding, height: SwitcherListView.rowHeight)
    }

    override func draw(_ dirtyRect: NSRect) {
        let viewport = NSRect(x: 0, y: Config.Switcher.panelPadding, width: bounds.width, height: viewportHeight)
        NSBezierPath(rect: viewport).setClip()
        for index in windows.indices where rowRect(index).intersects(viewport) {
            drawWindow(index, in: rowRect(index))
        }
    }

    private func badgeSize(_ text: String) -> NSSize {
        let width = (text as NSString).size(withAttributes: badgeAttributes).width + 2 * Config.Switcher.badgePadding
        return NSSize(width: max(width, Config.Switcher.badgeHeight), height: Config.Switcher.badgeHeight)
    }

    private func drawWindow(_ index: Int, in row: NSRect) {
        if index == selected {
            let accent = NSColor.controlAccentColor
            let path = NSBezierPath(roundedRect: row.insetBy(dx: Config.Switcher.highlightBorder / 2, dy: Config.Switcher.highlightBorder / 2),
                                    xRadius: Config.Switcher.rowCornerRadius, yRadius: Config.Switcher.rowCornerRadius)
            accent.withAlphaComponent(Config.Switcher.highlightAlpha).setFill()
            path.fill()
            accent.setStroke()
            path.lineWidth = Config.Switcher.highlightBorder
            path.stroke()
        }
        let iconRect = NSRect(x: row.minX + Config.Switcher.rowPadding, y: row.midY - Config.Switcher.iconSize / 2,
                              width: Config.Switcher.iconSize, height: Config.Switcher.iconSize)
        windows[index].icon?.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1,
                                  respectFlipped: true, hints: nil)
        var textMaxX = row.maxX - Config.Switcher.rowPadding
        let marker = switch windows[index].kind {
        case .normal: nil as NSImage?
        case .minimized: SwitcherListView.minimizedMarker
        case .windowless: SwitcherListView.windowlessMarker
        }
        if let marker {
            let rect = NSRect(x: textMaxX - Config.Switcher.badgeHeight, y: row.midY - Config.Switcher.badgeHeight / 2,
                              width: Config.Switcher.badgeHeight, height: Config.Switcher.badgeHeight)
            marker.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            textMaxX = rect.minX - Config.Switcher.iconTitleSpacing
        } else if showsDesktops, let desktop = windows[index].desktop {
            let text = String(desktop)
            let size = badgeSize(text)
            let badge = NSRect(x: textMaxX - size.width, y: row.midY - size.height / 2, width: size.width, height: size.height)
            NSColor.labelColor.withAlphaComponent(Config.Switcher.badgeFillAlpha).setFill()
            NSBezierPath(roundedRect: badge, xRadius: size.height / 2, yRadius: size.height / 2).fill()
            let textSize = (text as NSString).size(withAttributes: badgeAttributes)
            (text as NSString).draw(at: NSPoint(x: badge.midX - textSize.width / 2, y: badge.midY - textSize.height / 2),
                                    withAttributes: badgeAttributes)
            textMaxX = badge.minX - Config.Switcher.iconTitleSpacing
        }
        let textX = iconRect.maxX + Config.Switcher.iconTitleSpacing
        let textRect = NSRect(x: textX, y: row.midY - SwitcherListView.lineHeight / 2, width: textMaxX - textX, height: SwitcherListView.lineHeight)
        let attributes = windows[index].kind == .normal ? titleAttributes : dimmedTitleAttributes
        (windows[index].title as NSString).draw(with: textRect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                                attributes: attributes)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let index = windows.indices.first(where: { rowRect($0).contains(point) }) { onPick(index) }
    }
}
