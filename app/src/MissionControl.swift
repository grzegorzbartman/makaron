import AppKit

// macOS has no API that adds a Space. Mission Control's Add Desktop button does, and on macOS 27 it belongs to
// the WindowManager process, which shows its elements only while Mission Control is open.
enum MissionControl {
    /// Leaves Mission Control open when the user had it open already.
    static func addDesktop(on screen: NSScreen, _ completion: @escaping (Bool) -> Void) {
        let wasOpen = addButton(on: screen) != nil
        if !wasOpen { toggle() }
        press(on: screen, attemptsLeft: Config.missionControlAttempts) { pressed in
            guard !wasOpen else { return completion(pressed) }
            DispatchQueue.main.asyncAfter(deadline: .now() + Config.missionControlCloseDelay) {
                toggle()
                completion(pressed)
            }
        }
    }

    private static func toggle() {
        CoreDockSendNotification("com.apple.expose.awake" as CFString, 0)
    }

    private static func press(on screen: NSScreen, attemptsLeft: Int, _ completion: @escaping (Bool) -> Void) {
        if let button = addButton(on: screen) {
            return completion(AXUIElementPerformAction(button, kAXPressAction as CFString) == .success)
        }
        guard attemptsLeft > 1 else { return completion(false) }
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.missionControlPollInterval) {
            press(on: screen, attemptsLeft: attemptsLeft - 1, completion)
        }
    }

    /// With separate Spaces per display, each display has its own Add Desktop button.
    private static func addButton(on screen: NSScreen) -> AXUIElement? {
        guard let manager = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first
        else { return nil }
        var level = [AXUIElementCreateApplication(manager.processIdentifier)]
        var buttons: [AXUIElement] = []
        for _ in 0..<Config.missionControlSearchDepth {
            buttons += level.filter { axString($0, kAXIdentifierAttribute) == "mc.spaces.add" }
            level = level.flatMap { axChildren($0) }
        }
        let area = WindowFrame.windowServerFrame(of: screen)
        return buttons.first { axFrame($0).map { area.intersects($0) } ?? false } ?? buttons.first
    }
}
