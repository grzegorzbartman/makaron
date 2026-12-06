import AppKit

struct BarModel: Equatable {
    let display: Display
    let isTiled: Bool
    let sticky: [Launcher]
    let frontmost: pid_t?
    let badges: [String: String]
    let launcherHasBadge: Bool
    let minimized: [MinimizedWindow]
    let update: String?
}

final class Bar {
    let screen: NSScreen
    private let panel: NSPanel
    private let row = NSStackView()
    private let appsButton = IconView(image: NSWorkspace.shared.icon(forFile: Config.appsApp.path), label: { "Apps" }) { _ in
        openApp(Config.appsApp)
    }
    private let favoritesImage = Bar.symbol(Config.favoritesSymbol)
    private let windowsButton: IconView
    private let separator = NSBox()
    private let statsView = StatsView()
    private let statusView = StatusView()
    private let logo: IconView
    private let cornerLine = NSBox()
    private let trailing: [NSView]
    private unowned let controller: Controller
    private var shown: BarModel?

    init(screen: NSScreen, controller: Controller) {
        self.screen = screen
        self.controller = controller
        let height = Bar.height(on: screen)
        let frame = NSRect(x: screen.frame.minX, y: screen.frame.maxY - height, width: screen.frame.width, height: height)
        panel = BarPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false

        let trash = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask)[0]
        let missionControl = IconView(image: Bar.symbol(Config.missionControlSymbol), label: { "Mission Control" },
                                      size: NSSize(width: Config.cornerWidth, height: height)) { _ in
            openApp(Config.missionControlApp)
        }
        windowsButton = IconView(image: Bar.symbol(Config.windowsSymbol), label: { "Windows" }) { [unowned controller] view in
            controller.showWindowMenu(from: view)
        }
        logo = IconView(image: Bar.logoImage(), label: { "Makaron: click for shortcuts, right-click for the menu" },
                        rightClick: { [unowned controller] view in controller.showMakaronMenu(from: view) }) { _ in Menu.showShortcuts() }
        cornerLine.boxType = .separator
        cornerLine.widthAnchor.constraint(equalToConstant: 1).isActive = true
        cornerLine.heightAnchor.constraint(equalToConstant: height).isActive = true
        trailing = [
            IconView(image: Bar.symbol(Config.trashSymbol), label: { "Trash" }) { _ in NSWorkspace.shared.open(trash) },
            windowsButton,
            statsView,
            statusView,
            cornerLine,
            missionControl,
        ]
        separator.boxType = .separator
        separator.widthAnchor.constraint(equalToConstant: 1).isActive = true
        separator.heightAnchor.constraint(equalToConstant: Config.separatorHeight).isActive = true

        let glass = NSGlassEffectView()
        let content = BarContentView()
        glass.contentView = content
        panel.contentView = glass
        let line = NSBox()
        line.boxType = .separator
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = Config.itemSpacing
        row.edgeInsets = NSEdgeInsets(top: 0, left: Config.edgePadding, bottom: 0, right: 0)
        for view in [row, line] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            row.topAnchor.constraint(equalTo: content.topAnchor),
            row.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            line.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            line.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        panel.orderFrontRegardless()
        makeSticky(panel.windowNumber)
    }

    func close() {
        HoverLabel.hide()
        panel.close()
    }

    func showStats(_ stats: [Stat]) { statsView.show(stats) }

    func showStatus(clock: String, battery: Battery?, wifi: Bool) { statusView.show(clock: clock, battery: battery, wifi: wifi) }

    func showVolume(_ output: VolumeOutput, highlighted: Bool) { statusView.show(volume: output, highlighted: highlighted) }

    func show(_ model: BarModel) {
        guard model != shown else { return }
        shown = model
        windowsButton.image = Bar.symbol(model.isTiled ? Config.tiledWindowsSymbol : Config.windowsSymbol)
        let favoritesButton = IconView(image: favoritesImage, label: { "Favorites" }, badge: model.launcherHasBadge ? "" : nil) { [unowned controller] view in
            controller.showFavorites(from: view)
        }
        let sticky = model.sticky.map { launcher in
            let name = Apps.name(launcher.url)
            return IconView(image: Apps.icon(launcher.url), label: { name }, dot: launcher.pid != nil,
                            badge: model.badges[name],
                            rightClick: { [unowned controller] view in controller.showMenu(for: launcher, from: view) }) { _ in
                openApp(launcher.url)
            }
        }
        let spaces = model.display.spaces.map { spaceView($0, model) }
        let newDesktop = IconView(image: Bar.symbol(Config.newDesktopSymbol, size: Config.newDesktopSymbolSize, color: .secondaryLabelColor),
                                  label: { "New Desktop" }) { [unowned self] _ in
            controller.addDesktop(on: screen)
        }
        let minimized = model.minimized.enumerated().map { index, window in
            let occurrence = model.minimized[..<index].filter { $0.title == window.title }.count
            let icon = window.pid.flatMap { NSRunningApplication(processIdentifier: $0)?.icon }
            return IconView(image: icon ?? Bar.symbol(Config.minimizedSymbol),
                            label: { window.pid.map { "\(Apps.name($0)): \(window.title)" } ?? window.title },
                            alpha: Config.minimizedAlpha) { _ in Apps.restore(window, occurrence: occurrence) }
        }
        row.setViews(minimized + trailing, in: .trailing)
        minimized.last.map { row.setCustomSpacing(Config.statsGap, after: $0) }
        row.setCustomSpacing(Config.statsGap, after: windowsButton)
        row.setCustomSpacing(Config.statsGap, after: statsView)
        row.setCustomSpacing(Config.statsGap, after: statusView)
        row.setCustomSpacing(0, after: cornerLine)
        let update = model.update.map { target in UpdatePill(label: "Update to \(target)") { Menu.runUpdate() } }
        var leading: [NSView] = [logo]
        if let update { leading.append(update) }
        leading += [appsButton, favoritesButton] as [NSView]
        leading += sticky as [NSView]
        leading.append(separator)
        leading += spaces as [NSView]
        leading.append(newDesktop)
        row.setViews(leading, in: .leading)
        row.setCustomSpacing(Config.groupSpacing, after: update ?? logo)
        row.setCustomSpacing(Config.groupSpacing, after: sticky.last ?? favoritesButton)
        row.setCustomSpacing(Config.groupSpacing, after: separator)
        spaces.forEach { row.setCustomSpacing(Config.spaceSpacing, after: $0) }
    }

    static func height(on screen: NSScreen) -> CGFloat {
        height(notchStrip: screen.safeAreaInsets.top)
    }

    static func height(notchStrip: CGFloat) -> CGFloat {
        notchStrip > 0 ? notchStrip + Config.notchOverhang : Config.barHeight
    }

    // The outline M, drawn in the label color for light and dark mode.
    static func logoImage() -> NSImage {
        guard let image = Bundle.main.image(forResource: Config.logoResource) else { return symbol("m.square") }
        image.size = NSSize(width: Config.logoSize, height: Config.logoSize)
        image.isTemplate = true
        return image
    }

    static func symbol(_ name: String, size: CGFloat = Config.favoritesSymbolSize, color: NSColor = .labelColor) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)!
            .withSymbolConfiguration(.init(pointSize: size, weight: .medium).applying(.init(hierarchicalColor: color)))!
    }

    private func spaceView(_ space: Space, _ model: BarModel) -> SpaceView {
        let isCurrent = space.id == model.display.current
        let focused = isCurrent ? space.windows.first { $0.pid == model.frontmost } : nil
        let ordered = space.windowsByApp
        let icons = ordered.enumerated().map { index, window in
            let name = Apps.name(window.pid)
            let isFirstOfApp = index == 0 || ordered[index - 1].pid != window.pid
            return IconView(image: NSRunningApplication(processIdentifier: window.pid)?.icon ?? NSImage(),
                            label: { Windows.title(window).map { "\(name): \($0)" } ?? name },
                            isFocused: window == focused, badge: isFirstOfApp ? model.badges[name] : nil,
                            rightClick: { [unowned controller] view in controller.showMenu(for: window, in: space, of: model.display, from: view) }) { [unowned controller] _ in
                controller.focus(window)
            }
        }
        return SpaceView(number: space.desktop, isCurrent: isCurrent, icons: icons) { [unowned controller] in
            controller.switchTo(space)
        }
    }
}

/// The items sit on the bar's middle line. A click above or below one, such as in the strip below the notch that
/// the revealed menu bar leaves free, goes to the item in that column.
final class BarContentView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        return super.hitTest(convert(NSPoint(x: local.x, y: bounds.midY), to: superview)) ?? super.hitTest(point)
    }
}

// AppKit moves a window out of the menu bar strip, which on a notched screen is never empty.
final class BarPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

final class IconView: NSView {
    var image: NSImage { didSet { needsDisplay = true } }
    private let label: () -> String
    private let dot: Bool
    private let isFocused: Bool
    private let alpha: CGFloat
    private let badge: String?
    private let onClick: (NSView) -> Void
    private let rightClick: ((NSView) -> Void)?
    private var hovering = false { didSet { needsDisplay = true } }

    init(image: NSImage, label: @escaping () -> String, size: NSSize = NSSize(width: Config.cellSize, height: Config.cellSize),
         dot: Bool = false, isFocused: Bool = false, alpha: CGFloat = 1, badge: String? = nil,
         rightClick: ((NSView) -> Void)? = nil, onClick: @escaping (NSView) -> Void) {
        self.image = image
        self.label = label
        self.dot = dot
        self.isFocused = isFocused
        self.alpha = alpha
        self.badge = badge
        self.rightClick = rightClick
        self.onClick = onClick
        super.init(frame: NSRect(origin: .zero, size: size))
        widthAnchor.constraint(equalToConstant: size.width).isActive = true
        heightAnchor.constraint(equalToConstant: size.height).isActive = true
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) {
        hovering = true
        HoverLabel.show(label(), below: self)
    }

    // A view rebuilt under a resting pointer gets no mouseEntered, and AppKit may deliver a neighbor's
    // mouseExited after this mouseEntered, so a move shows the label again when it belongs to another view.
    override func mouseMoved(with event: NSEvent) {
        if HoverLabel.owner !== self { mouseEntered(with: event) }
    }

    override func mouseExited(with event: NSEvent) {
        hovering = false
        HoverLabel.hide(from: self)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { HoverLabel.hide(from: self) }
    }

    override func mouseDown(with event: NSEvent) {
        HoverLabel.hide()
        onClick(self)
    }

    override func rightMouseDown(with event: NSEvent) {
        HoverLabel.hide()
        rightClick?(self)
    }

    override func draw(_ dirtyRect: NSRect) {
        if hovering || isFocused {
            NSColor.labelColor.withAlphaComponent(isFocused ? Config.focusFillAlpha : Config.hoverAlpha).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: Config.hoverCornerRadius, yRadius: Config.hoverCornerRadius).fill()
        }
        let side = image.size.width < Config.iconSize ? image.size : NSSize(width: Config.iconSize, height: Config.iconSize)
        image.draw(in: NSRect(x: (bounds.width - side.width) / 2, y: (bounds.height - side.height) / 2 + 1,
                              width: side.width, height: side.height), from: .zero, operation: .sourceOver, fraction: alpha)
        if isFocused {
            NSColor.labelColor.withAlphaComponent(Config.focusLineAlpha).setFill()
            NSBezierPath(roundedRect: NSRect(x: bounds.midX - Config.focusLineWidth / 2, y: 0,
                                             width: Config.focusLineWidth, height: Config.focusLineHeight),
                         xRadius: Config.focusLineHeight / 2, yRadius: Config.focusLineHeight / 2).fill()
        }
        if dot {
            NSColor.labelColor.withAlphaComponent(Config.dotAlpha).setFill()
            NSBezierPath(ovalIn: NSRect(x: bounds.midX - Config.dotSize / 2, y: 0, width: Config.dotSize, height: Config.dotSize)).fill()
        }
        if let badge { drawBadge(badge) }
    }

    private func drawBadge(_ text: String) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: Config.badgeFontSize, weight: .semibold), .foregroundColor: NSColor.white,
        ]
        let size = (text as NSString).size(withAttributes: attributes)
        let width = max(Config.badgeHeight, size.width + Config.badgeTextPadding)
        let rect = NSRect(x: bounds.maxX - width, y: bounds.maxY - Config.badgeHeight, width: width, height: Config.badgeHeight)
        NSColor.systemRed.setFill()
        NSBezierPath(roundedRect: rect, xRadius: Config.badgeHeight / 2, yRadius: Config.badgeHeight / 2).fill()
        (text as NSString).draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2), withAttributes: attributes)
    }
}

/// The amber pill next to the M mark, shown while an update is available.
final class UpdatePill: NSView {
    private let text: NSAttributedString
    private let onClick: () -> Void

    init(label: String, onClick: @escaping () -> Void) {
        text = NSAttributedString(string: label, attributes: [
            .font: NSFont.systemFont(ofSize: Config.updatePillFontSize, weight: .semibold), .foregroundColor: Config.updatePillTextColor,
        ])
        self.onClick = onClick
        super.init(frame: .zero)
        widthAnchor.constraint(equalToConstant: ceil(text.size().width) + 2 * Config.updatePillPadding).isActive = true
        heightAnchor.constraint(equalToConstant: Config.updatePillHeight).isActive = true
        toolTip = "Run makaron-update"
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick() }

    override func draw(_ dirtyRect: NSRect) {
        Config.updatePillColor.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        let size = text.size()
        text.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }
}

final class SpaceView: NSView {
    private let isCurrent: Bool
    private let onClick: () -> Void

    init(number: Int?, isCurrent: Bool, icons: [IconView], onClick: @escaping () -> Void) {
        self.isCurrent = isCurrent
        self.onClick = onClick
        super.init(frame: .zero)
        let stack = NSStackView(views: icons)
        stack.spacing = 0
        if let number {
            let name = number <= Config.maxNumberedSymbol ? "\(number).square" : "square"
            let color: NSColor = isCurrent ? .labelColor : icons.isEmpty ? .tertiaryLabelColor : .secondaryLabelColor
            let glyph = NSImageView(image: Bar.symbol(isCurrent ? name + ".fill" : name, size: Config.spaceNumberSymbolSize, color: color))
            stack.insertArrangedSubview(glyph, at: 0)
            stack.setCustomSpacing(Config.spaceNumberGap, after: glyph)
        }
        let edge = number == nil ? Config.spaceIconPadding : Config.spaceNumberPadding
        stack.edgeInsets = NSEdgeInsets(top: 0, left: edge, bottom: 0, right: icons.isEmpty ? edge : Config.spaceIconPadding)
        stack.setHuggingPriority(.required, for: .horizontal)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: Config.spaceHeight),
        ])
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick() }

    // An NSImageView keeps the click, so a click on the number glyph would not switch desktops.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let view = super.hitTest(point)
        return view == nil || view is IconView ? view : self
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isCurrent else { return }
        NSColor.labelColor.withAlphaComponent(Config.currentSpaceFillAlpha).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: Config.spaceCornerRadius, yRadius: Config.spaceCornerRadius).fill()
    }
}

/// Names the hovered icon below the bar, the way the Dock names its icons.
enum HoverLabel {
    private(set) static weak var owner: NSView?
    private static let text: NSTextField = {
        let text = NSTextField(labelWithString: "")
        text.font = .systemFont(ofSize: Config.hoverLabelFontSize, weight: .medium)
        text.translatesAutoresizingMaskIntoConstraints = false
        return text
    }()

    private static let panel: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        let background = NSVisualEffectView()
        background.material = .toolTip
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = Config.hoverLabelCornerRadius
        background.layer?.masksToBounds = true
        background.addSubview(text)
        NSLayoutConstraint.activate([
            text.centerXAnchor.constraint(equalTo: background.centerXAnchor),
            text.centerYAnchor.constraint(equalTo: background.centerYAnchor),
        ])
        panel.contentView = background
        return panel
    }()

    static func show(_ string: String, below view: NSView) {
        guard let window = view.window, let screen = window.screen else { return }
        owner = view
        text.stringValue = string
        let anchor = window.convertToScreen(view.convert(view.bounds, to: nil))
        let width = text.intrinsicContentSize.width + 2 * Config.hoverLabelPadding
        let x = min(max(anchor.midX - width / 2, screen.frame.minX), screen.frame.maxX - width)
        panel.setFrame(NSRect(x: x, y: window.frame.minY - Config.hoverLabelGap - Config.hoverLabelHeight, width: width,
                              height: Config.hoverLabelHeight),
                       display: true)
        panel.orderFrontRegardless()
    }

    static func hide() {
        owner = nil
        panel.orderOut(nil)
    }

    static func hide(from view: NSView) {
        if owner === view { hide() }
    }
}
