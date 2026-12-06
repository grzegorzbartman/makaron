import AppKit
import Carbon.HIToolbox

enum Apps {
    static func name(_ pid: pid_t) -> String {
        NSRunningApplication(processIdentifier: pid)?.localizedName ?? "pid \(pid)"
    }

    // Activating Ghostty first would switch to a desktop that has a Ghostty window. ⌘N goes to Ghostty in the
    // background instead, and Ghostty activates once its new window is on this desktop.
    static func newTerminal() {
        guard let ghostty = NSRunningApplication.runningApplications(withBundleIdentifier: Config.ghosttyBundleID).first else {
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: Config.ghosttyBundleID).map(openApp)
            return
        }
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_N), keyDown: down)
            event?.flags = .maskCommand
            event?.postToPid(ghostty.processIdentifier)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Config.newTerminalActivateDelay) { ghostty.activate() }
    }
}

func openApp(_ url: URL) {
    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
}
