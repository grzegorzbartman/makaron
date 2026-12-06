import AppKit

enum WindowFrame {
    /// The screen without the menu bar, the notch strip, and makaron's bar, in window server coordinates (origin at
    /// the top left of the main screen).
    static func workArea(of screen: NSScreen) -> CGRect {
        workArea(visible: screen.visibleFrame, screen: screen.frame, bar: Bar.height(on: screen), mainHeight: NSScreen.screens[0].frame.height)
    }

    /// `visible` and `screen` in Cocoa coordinates (origin at the bottom left of the main screen).
    static func workArea(visible: CGRect, screen: CGRect, bar: CGFloat, mainHeight: CGFloat) -> CGRect {
        var area = visible
        let barBottom = screen.maxY - bar
        if area.maxY > barBottom { area.size.height -= area.maxY - barBottom }
        return CGRect(x: area.minX, y: mainHeight - area.maxY, width: area.width, height: area.height)
    }

    /// Moom's grid spacing: `gap` from the edges of the area and between neighbors, half from each side.
    static func frame(_ relative: CGRect, in area: CGRect, gap: CGFloat) -> CGRect {
        let inner = area.insetBy(dx: gap, dy: gap)
        let epsilon = 0.001
        var minX = inner.minX + relative.minX * inner.width
        var maxX = inner.minX + relative.maxX * inner.width
        var minY = inner.minY + relative.minY * inner.height
        var maxY = inner.minY + relative.maxY * inner.height
        if relative.minX > epsilon { minX += gap / 2 }
        if relative.maxX < 1 - epsilon { maxX -= gap / 2 }
        if relative.minY > epsilon { minY += gap / 2 }
        if relative.maxY < 1 - epsilon { maxY -= gap / 2 }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).integral
    }

    /// The inverse of `frame(_:in:gap:)`.
    static func relative(_ frame: CGRect, in area: CGRect, gap: CGFloat) -> CGRect {
        let inner = area.insetBy(dx: gap, dy: gap)
        let minX = frame.minX > inner.minX + 1 ? frame.minX - gap / 2 : inner.minX
        let maxX = frame.maxX < inner.maxX - 1 ? frame.maxX + gap / 2 : inner.maxX
        let minY = frame.minY > inner.minY + 1 ? frame.minY - gap / 2 : inner.minY
        let maxY = frame.maxY < inner.maxY - 1 ? frame.maxY + gap / 2 : inner.maxY
        return CGRect(x: (minX - inner.minX) / inner.width, y: (minY - inner.minY) / inner.height,
                      width: (maxX - minX) / inner.width, height: (maxY - minY) / inner.height)
    }

    static func windowServerFrame(of screen: NSScreen) -> CGRect {
        let frame = screen.frame
        return CGRect(x: frame.minX, y: NSScreen.screens[0].frame.height - frame.maxY, width: frame.width, height: frame.height)
    }

    static func screen(containing frame: CGRect) -> NSScreen {
        let mainHeight = NSScreen.screens[0].frame.height
        let cocoa = CGRect(x: frame.minX, y: mainHeight - frame.maxY, width: frame.width, height: frame.height)
        return NSScreen.screens.max { $0.frame.intersection(cocoa).area < $1.frame.intersection(cocoa).area }!
    }

    static func focusedWindow() -> (element: AXUIElement, window: SpaceWindow)? {
        var id: CGWindowID = 0
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              let element = axElement(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute),
              _AXUIElementGetWindow(element, &id) == .success else { return nil }
        return (element, SpaceWindow(id: id, pid: pid))
    }

    // Chromium and Electron apps animate or ignore frame changes while AXEnhancedUserInterface is on.
    static func withEnhancedUserInterfaceOff(_ pids: Set<pid_t>, _ body: () -> Void) {
        let attribute = "AXEnhancedUserInterface" as CFString
        let enhanced = pids.map(AXUIElementCreateApplication).filter { app in
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(app, attribute, &value)
            return value as? Bool == true
        }
        enhanced.forEach { AXUIElementSetAttributeValue($0, attribute, kCFBooleanFalse) }
        body()
        enhanced.forEach { AXUIElementSetAttributeValue($0, attribute, kCFBooleanTrue) }
    }

    // A window can refuse a size that does not fit at its old position, so Rectangle sets size, position, and
    // size again. Returns the frame the window took, which a terminal rounds to its character grid.
    @discardableResult
    static func set(_ window: AXUIElement, to frame: CGRect) -> CGRect {
        var size = frame.size
        var origin = frame.origin
        let sizeValue = AXValueCreate(.cgSize, &size)!
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &origin)!)
        AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        return axFrame(window) ?? frame
    }
}

extension CGRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
