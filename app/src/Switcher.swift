import AppKit
import Carbon.HIToolbox

final class SwitcherKeys {
    var onStart: (_ backwards: Bool) -> Void = { _ in }
    var onMove: (_ delta: Int) -> Void = { _ in }
    var onCommit: () -> Void = {}
    var onCancel: () -> Void = {}

    private var tap: CFMachPort?
    private var active = false

    func start() -> Bool {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: true)
            return true
        }
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, refcon in
                let hotkey = Unmanaged<SwitcherKeys>.fromOpaque(refcon!).takeUnretainedValue()
                return hotkey.swallows(type, event) ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        active = false
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
    }

    func endSessionWithoutCommit() { active = false }

    private func emitAfterTap(_ action: @escaping () -> Void) { DispatchQueue.main.async(execute: action) }

    private func swallows(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        case .flagsChanged:
            if active && !event.flags.contains(.maskCommand) {
                active = false
                emitAfterTap(onCommit)
            }
            return false
        case .keyDown:
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
            let shift = event.flags.contains(.maskShift)
            if code == kVK_Tab && event.flags.contains(.maskCommand) {
                if active {
                    emitAfterTap { [onMove] in onMove(shift ? -1 : 1) }
                } else {
                    active = true
                    emitAfterTap { [onStart] in onStart(shift) }
                }
                return true
            }
            guard active else { return false }
            switch code {
            case kVK_Escape: active = false; emitAfterTap(onCancel); return true
            case kVK_Return, kVK_ANSI_KeypadEnter: active = false; emitAfterTap(onCommit); return true
            case kVK_UpArrow, kVK_LeftArrow: emitAfterTap { [onMove] in onMove(-1) }; return true
            case kVK_DownArrow, kVK_RightArrow: emitAfterTap { [onMove] in onMove(1) }; return true
            default: return false
            }
        default:
            return false
        }
    }
}

/// The ⌘⇥ window switcher: owns the system ⌘⇥ while it runs.
final class Switcher {
    private let keys = SwitcherKeys()
    private let panel = SwitcherPanel()
    private var windows: [WindowInfo] = []
    private var selected = 0
    private var waiting: Timer?

    init() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil,
                                                          queue: .main) { _ in SwitcherWindows.noteFrontmostWindow() }
        keys.onStart = { [unowned self] backwards in
            windows = SwitcherWindows.list()
            guard !windows.isEmpty else { return }
            selected = backwards ? windows.count - 1 : SwitcherWindows.previousWindowIndex(in: windows) ?? 0
            panel.scheduleShow(windows, selected: selected)
        }
        keys.onMove = { [unowned self] delta in
            guard !windows.isEmpty else { return }
            selected = (selected + delta + windows.count) % windows.count
            panel.select(selected)
        }
        keys.onCommit = { [unowned self] in focusSelected() }
        keys.onCancel = { [unowned self] in panel.hide() }
        panel.onPick = { [unowned self] index in
            keys.endSessionWithoutCommit()
            selected = index
            focusSelected()
        }
    }

    // The event tap needs Accessibility, which the user may grant after launch.
    func start() {
        guard AXIsProcessTrusted() else {
            guard waiting == nil else { return }
            waiting = Timer.scheduledTimer(withTimeInterval: Config.Switcher.permissionPollInterval, repeats: true) { [unowned self] _ in
                guard AXIsProcessTrusted() else { return }
                waiting?.invalidate()
                waiting = nil
                start()
            }
            return
        }
        guard keys.start() else { return log("⌘⇥ event tap could not be created, the system ⌘⇥ stays on") }
        setSystemCommandTab(enabled: false)
        SwitcherWindows.warmUp()
        log("⌘⇥ switcher ready")
    }

    func stop() {
        waiting?.invalidate()
        waiting = nil
        keys.stop()
        panel.hide()
        setSystemCommandTab(enabled: true)
    }

    private func focusSelected() {
        panel.hide()
        guard windows.indices.contains(selected) else { return }
        SwitcherWindows.focus(windows[selected])
    }
}
