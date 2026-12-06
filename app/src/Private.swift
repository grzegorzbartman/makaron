import AppKit

// Window server calls that AltTab, yabai, and AeroSpace also make. None of them needs SIP disabled or a
// permission beyond Accessibility.

typealias CGSConnectionID = UInt32
typealias CGSSpaceID = UInt64

@_silgen_name("CGSMainConnectionID")
func CGSMainConnectionID() -> CGSConnectionID

@_silgen_name("CGSCopyManagedDisplaySpaces")
func CGSCopyManagedDisplaySpaces(_ cid: CGSConnectionID) -> CFArray

@_silgen_name("CGSCopyWindowsWithOptionsAndTags")
func CGSCopyWindowsWithOptionsAndTags(_ cid: CGSConnectionID, _ owner: Int, _ spaces: CFArray, _ options: Int,
                                      _ setTags: UnsafeMutablePointer<Int>, _ clearTags: UnsafeMutablePointer<Int>) -> CFArray

@_silgen_name("_AXUIElementGetWindow") @discardableResult
func _AXUIElementGetWindow(_ element: AXUIElement, _ wid: UnsafeMutablePointer<CGWindowID>) -> AXError

@_silgen_name("GetProcessForPID") @discardableResult
func GetProcessForPID(_ pid: pid_t, _ psn: UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus

@_silgen_name("_SLPSSetFrontProcessWithOptions") @discardableResult
func _SLPSSetFrontProcessWithOptions(_ psn: UnsafeMutablePointer<ProcessSerialNumber>, _ wid: CGWindowID, _ mode: UInt32) -> CGError

@_silgen_name("SLPSPostEventRecordTo") @discardableResult
func SLPSPostEventRecordTo(_ psn: UnsafeMutablePointer<ProcessSerialNumber>, _ bytes: UnsafeMutablePointer<UInt8>) -> CGError

let cgsConnection = CGSMainConnectionID()

// Option 0x2 lists only windows that can be on screen, front to back. It leaves out minimized windows and
// the invisible windows that apps such as Safari keep around (AltTab's windowsInSpaces).
func visibleWindowIDs(in space: CGSSpaceID) -> [CGWindowID] {
    var setTags = 0
    var clearTags = 0
    return CGSCopyWindowsWithOptionsAndTags(cgsConnection, 0, [space] as CFArray, 0x2, &setTags, &clearTags) as? [CGWindowID] ?? []
}

// Fronts the process as a user action (0x200) and makes the window key. macOS then switches to the window's
// Space. The key-window record is AltTab's WindowFocusEvent: a mouse down and up aimed off content, declared
// 0xf8 bytes long in a zeroed 0x100-byte buffer because WindowServer reads past the declared length.
func frontWindow(_ wid: CGWindowID, of pid: pid_t) {
    var psn = ProcessSerialNumber()
    GetProcessForPID(pid, &psn)
    _SLPSSetFrontProcessWithOptions(&psn, wid, 0x200)
    var bytes = [UInt8](repeating: 0, count: 0x100)
    var point = CGPoint(x: 300_000, y: 300_000)
    var windowID = wid
    bytes[0x04] = 0xF8
    bytes[0x3A] = 0x10
    memcpy(&bytes[0x10], &point, MemoryLayout<CGPoint>.size)
    memcpy(&bytes[0x20], &point, MemoryLayout<CGPoint>.size)
    memcpy(&bytes[0x3C], &windowID, MemoryLayout<CGWindowID>.size)
    bytes.withUnsafeMutableBufferPointer { buffer in
        let record = buffer.baseAddress!
        record[0x08] = 0x01
        SLPSPostEventRecordTo(&psn, record)
        record[0x08] = 0x02
        SLPSPostEventRecordTo(&psn, record)
    }
}

@_silgen_name("SLSSpaceCreate")
func SLSSpaceCreate(_ cid: CGSConnectionID, _ one: Int32, _ zero: Int32) -> Int32

@_silgen_name("SLSSpaceSetAbsoluteLevel") @discardableResult
func SLSSpaceSetAbsoluteLevel(_ cid: CGSConnectionID, _ sid: Int32, _ level: Int32) -> CGError

@_silgen_name("SLSShowSpaces") @discardableResult
func SLSShowSpaces(_ cid: CGSConnectionID, _ spaces: CFArray) -> CGError

@_silgen_name("SLSSpaceAddWindowsAndRemoveFromSpaces") @discardableResult
func SLSSpaceAddWindowsAndRemoveFromSpaces(_ cid: CGSConnectionID, _ sid: Int32, _ windows: CFArray, _ mask: Int32) -> CGError

private var stickySpace: Int32 = 0

// A window in a Space of its own at absolute level 0 stays still while macOS animates a Space switch, like the
// Dock (SketchyBar's sticky bar). A window that only joins all Spaces slides along.
func makeSticky(_ windowNumber: Int) {
    if stickySpace == 0 {
        stickySpace = SLSSpaceCreate(cgsConnection, 1, 0)
        SLSSpaceSetAbsoluteLevel(cgsConnection, stickySpace, 0)
        SLSShowSpaces(cgsConnection, [stickySpace] as CFArray)
    }
    SLSSpaceAddWindowsAndRemoveFromSpaces(cgsConnection, stickySpace, [windowNumber] as CFArray, 0x7)
}

// Mac Mouse Fix sets the Mission Control shortcuts the same way. The change applies at once and lasts until
// logout, so the preferences are written too.
@_silgen_name("CGSSetSymbolicHotKeyValue") @discardableResult
func CGSSetSymbolicHotKeyValue(_ hotKey: Int, _ character: UInt16, _ keyCode: UInt16, _ modifiers: UInt32) -> CGError

// AltTab turns the system ⌘⇥ off and on with the same call.
@_silgen_name("CGSSetSymbolicHotKeyEnabled") @discardableResult
func CGSSetSymbolicHotKeyEnabled(_ hotKey: Int, _ isEnabled: Bool) -> CGError

// The Dock opens Mission Control on this notification, the way the Mission Control key does. Hammerspoon and
// yabai send the same one.
@_silgen_name("CoreDockSendNotification")
func CoreDockSendNotification(_ notification: CFString, _ flags: Int32)
