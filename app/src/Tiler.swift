import AppKit

/// Tiles the current desktop of each display when the user turned tiling on for it. macOS gives no
/// Accessibility element for a window on another Space, so a desktop is laid out when it becomes current.
final class Tiler {
    private var enabled = Tiler.tiledDesktops()
    private var desktops: [String: TiledDesktop] = [:]
    private var laidOut: [String: Set<CGWindowID>] = [:]
    private var lastFocused: [String: CGWindowID] = [:]
    private var placed: [CGWindowID: CGRect] = [:]
    private var observers: [pid_t: AXObserver] = [:]
    private var quietUntil = Date.distantPast
    private var pendingLayout: [DispatchWorkItem] = []
    private var pendingDrop: DispatchWorkItem?

    static func tiledDesktops() -> Set<String> {
        Set((try? String(contentsOf: Config.tilingFile, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? [])
    }

    func isTiled(_ space: Space) -> Bool { enabled.contains(space.uuid) }

    func layout(_ space: Space) -> TileLayout? {
        isTiled(space) ? desktops[space.uuid, default: TiledDesktop()].layout : nil
    }

    func toggle(_ space: Space) {
        if enabled.remove(space.uuid) == nil { enabled.insert(space.uuid) } else { desktops[space.uuid] = nil }
        try? FileManager.default.createDirectory(at: Config.tilingFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? enabled.sorted().joined(separator: "\n").write(to: Config.tilingFile, atomically: true, encoding: .utf8)
        update(Spaces.snapshot(), force: true)
    }

    /// Lays out every current, tiled desktop whose set of windows changed, or every one when `force` is set.
    func update(_ displays: [Display], force: Bool = false) {
        for display in displays {
            guard let space = display.currentSpace, isTiled(space) else { continue }
            let ids = Set(space.windows.map(\.id))
            guard force || laidOut[space.uuid] != ids else { continue }
            laidOut[space.uuid] = ids
            apply(space, on: display)
        }
        placed = placed.filter { id, _ in desktops.values.contains { $0.tiled.contains(id) } }
    }

    func perform(_ command: TileCommand, in space: Space) {
        let displays = Spaces.snapshot()
        guard var desk = desktops[space.uuid], let display = displays.first(where: { $0.current == space.id }) else {
            return log("tiling: desktop \(space.desktop ?? 0) is not tiled or not current")
        }
        let focused = WindowFrame.focusedWindow()?.window.id
        let area = WindowFrame.workArea(of: screen(of: display))
        let aspect = area.width / area.height
        switch command {
        case .focus(let direction):
            guard let focused, let next = neighbor(of: focused, direction, in: desk),
                  let window = display.currentSpace?.windows.first(where: { $0.id == next }) else { return }
            return Windows.focus(window)
        case .swap(let direction):
            guard let focused, let other = neighbor(of: focused, direction, in: desk) else { return }
            desk.root = desk.root?.swapping(focused, other)
        case .layout(let layout):
            if let focused, desk.layout == .dwindle && layout == .dwindle {
                desk.root = desk.root?.flipping(focused, aspect: aspect)
            }
            desk.layout = layout
        case .toggleFloat:
            guard let focused else { return }
            if desk.floating.remove(focused) == nil { desk.floating.insert(focused) }
        case .toggleFloatAll:
            desk.floating = desk.tiled.isEmpty ? [] : desk.floating.union(desk.tiled)
        case .zoom:
            desk.zoomed = desk.zoomed == focused ? nil : focused
        case .resize(let points):
            guard let focused else { return }
            let inner = area.insetBy(dx: Config.windowGap, dy: Config.windowGap)
            for vertical in [false, true] {
                let resized = desk.root?.resizing(focused, vertical: vertical, aspect: aspect) { isFirst, parent, ratio in
                    let step = points / (vertical ? inner.height * parent.height : inner.width * parent.width)
                    return ratio + (isFirst ? step : -step)
                }
                if let resized { desk.root = resized; break }
            }
        case .balance:
            desk.root = desk.root?.balanced
        case .status:
            let names = { (ids: [CGWindowID]) in
                ids.map { id in "\(space.windows.first { $0.id == id }.map { Apps.name($0.pid) } ?? "gone") #\(id)" }
                    .joined(separator: ", ")
            }
            return log("tiling status, desktop \(space.desktop ?? 0): \(desk.layout), tiled [\(names(desk.tiled))], "
                + "floating [\(names(Array(desk.floating)))], zoomed \(desk.zoomed.map { names([$0]) } ?? "none"), "
                + "not tileable [\(names(space.windows.map(\.id).filter { !desk.tiled.contains($0) && !desk.floating.contains($0) }))]")
        }
        desktops[space.uuid] = desk
        update(displays, force: true)
    }

    /// Takes a window out of the tiles before a Move & Zoom action gives it a frame of its own.
    func float(_ window: CGWindowID) {
        let displays = Spaces.snapshot()
        guard let space = displays.compactMap(\.currentSpace).first(where: { $0.windows.contains { $0.id == window } }),
              desktops[space.uuid]?.tiled.contains(window) == true else { return }
        desktops[space.uuid]?.floating.insert(window)
        update(displays, force: true)
    }

    func stop() {
        observers.keys.forEach(forget)
        desktops = [:]
        laidOut = [:]
    }

    func forget(_ pid: pid_t) {
        guard let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }

    private func apply(_ space: Space, on display: Display) {
        var desk = desktops[space.uuid, default: TiledDesktop()]
        var elements: [CGWindowID: (element: AXUIElement, pid: pid_t)] = [:]
        for pid in Set(space.windows.map(\.pid)) {
            observe(pid)
            for (id, element) in Windows.axWindows(pid) where isTileable(element) { elements[id] = (element, pid) }
        }
        if let focused = WindowFrame.focusedWindow()?.window.id, desk.tiled.contains(focused) { lastFocused[space.uuid] = focused }
        let existing = Set((CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]] ?? [])
            .compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
        desk.reconcile(with: space.windows.map(\.id).filter { elements[$0] != nil }, existing: existing, focused: lastFocused[space.uuid])
        desktops[space.uuid] = desk

        let area = WindowFrame.workArea(of: screen(of: display))
        let frames = desk.frames(aspect: area.width / area.height, accordionStep: Config.accordionPadding / area.width)
        WindowFrame.withEnhancedUserInterfaceOff(Set(frames.keys.compactMap { elements[$0]?.pid })) {
            for (id, relative) in frames {
                guard let window = elements[id] else { continue }
                placed[id] = WindowFrame.set(window.element, to: WindowFrame.frame(relative, in: area, gap: Config.windowGap))
            }
        }
        if desk.layout == .accordion || desk.zoomed != nil, let focused = lastFocused[space.uuid], let window = elements[focused] {
            AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        }
        quietUntil = Date().addingTimeInterval(Config.ownChangeQuietTime)
    }

    private func neighbor(of window: CGWindowID, _ direction: Direction, in desk: TiledDesktop) -> CGWindowID? {
        guard desk.layout == .accordion else {
            return TiledDesktop.neighbor(of: window, direction, in: placed.filter { desk.tiled.contains($0.key) && $0.key != desk.zoomed })
        }
        guard let index = desk.tiled.firstIndex(of: window) else { return nil }
        switch direction {
        case .left, .up: return index > 0 ? desk.tiled[index - 1] : nil
        case .right, .down: return index + 1 < desk.tiled.count ? desk.tiled[index + 1] : nil
        }
    }

    private func isTileable(_ window: AXUIElement) -> Bool {
        var settable: DarwinBoolean = false
        AXUIElementIsAttributeSettable(window, kAXSizeAttribute as CFString, &settable)
        var fullScreen: CFTypeRef?
        AXUIElementCopyAttributeValue(window, "AXFullScreen" as CFString, &fullScreen)
        return axString(window, kAXSubroleAttribute) == kAXStandardWindowSubrole && settable.boolValue
            && fullScreen as? Bool != true
    }

    private func screen(of display: Display) -> NSScreen {
        NSScreen.screens.first { $0.uuid == display.uuid } ?? NSScreen.screens[0]
    }

    // MARK: Window events

    private static let notifications = [
        kAXWindowCreatedNotification, kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification, kAXFocusedWindowChangedNotification, kAXWindowMovedNotification,
        kAXWindowResizedNotification,
    ]

    private func observe(_ pid: pid_t) {
        guard observers[pid] == nil else { return }
        var observer: AXObserver?
        let callback: AXObserverCallback = { _, element, notification, refcon in
            Unmanaged<Tiler>.fromOpaque(refcon!).takeUnretainedValue().handle(notification as String, element)
        }
        guard AXObserverCreate(pid, callback, &observer) == .success, let observer else { return }
        let app = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        Tiler.notifications.forEach { AXObserverAddNotification(observer, app, $0 as CFString, refcon) }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        observers[pid] = observer
    }

    private func handle(_ notification: String, _ element: AXUIElement) {
        switch notification {
        case kAXWindowMovedNotification, kAXWindowResizedNotification:
            guard Date() > quietUntil else { return }
            scheduleDrop(element)
        case kAXFocusedWindowChangedNotification:
            var id: CGWindowID = 0
            guard _AXUIElementGetWindow(element, &id) == .success,
                  let uuid = desktops.first(where: { $0.value.tiled.contains(id) })?.key else { return }
            lastFocused[uuid] = id
        default:
            scheduleLayout()
        }
    }

    // A new window can reach the window server's list after its Accessibility event, so a second, later check
    // catches it. Both checks lay out only when the set of windows changed.
    private func scheduleLayout() {
        pendingLayout.forEach { $0.cancel() }
        pendingLayout = [Config.layoutDelay, Config.layoutRetryDelay].map { delay in
            let work = DispatchWorkItem { [unowned self] in update(Spaces.snapshot()) }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            return work
        }
    }

    private func scheduleDrop(_ element: AXUIElement) {
        pendingDrop?.cancel()
        let work = DispatchWorkItem { [unowned self] in
            if NSEvent.pressedMouseButtons != 0 { return scheduleDrop(element) }
            drop(element)
        }
        pendingDrop = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.dropCheckDelay, execute: work)
    }

    /// A window dropped on another tiled window swaps with it. A window whose edge moved moves the split along
    /// that edge. Anything else snaps back into place.
    private func drop(_ element: AXUIElement) {
        var id: CGWindowID = 0
        let displays = Spaces.snapshot()
        guard _AXUIElementGetWindow(element, &id) == .success, let frame = axFrame(element), let before = placed[id],
              let display = displays.first(where: { $0.currentSpace?.windows.contains { $0.id == id } == true }),
              let space = display.currentSpace, isTiled(space), var desk = desktops[space.uuid], desk.tiled.contains(id)
        else { return }
        let area = WindowFrame.workArea(of: screen(of: display))
        let tolerance = Config.edgeTolerance
        let movedX = abs(frame.minX - before.minX) > tolerance || abs(frame.maxX - before.maxX) > tolerance
        let movedY = abs(frame.minY - before.minY) > tolerance || abs(frame.maxY - before.maxY) > tolerance
        let resizedX = abs(frame.width - before.width) > tolerance
        let resizedY = abs(frame.height - before.height) > tolerance
        if (resizedX || resizedY) && desk.layout == .dwindle {
            let relative = WindowFrame.relative(frame, in: area, gap: Config.windowGap)
            desk.root = desk.root?.resizing(id, vertical: resizedY && !resizedX, aspect: area.width / area.height) { isFirst, parent, _ in
                resizedY && !resizedX
                    ? ((isFirst ? relative.maxY : relative.minY) - parent.minY) / parent.height
                    : ((isFirst ? relative.maxX : relative.minX) - parent.minX) / parent.width
            } ?? desk.root
        } else if (movedX || movedY) && desk.layout == .dwindle,
                  let target = placed.first(where: { $0.key != id && $0.key != desk.zoomed && desk.tiled.contains($0.key)
                      && $0.value.contains(CGPoint(x: frame.midX, y: frame.midY)) })?.key {
            desk.root = desk.root?.swapping(id, target)
        }
        desktops[space.uuid] = desk
        update(displays, force: true)
    }
}

extension Display {
    var currentSpace: Space? { spaces.first { $0.id == current } }
}

extension NSScreen {
    var uuid: String? {
        guard let id = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
