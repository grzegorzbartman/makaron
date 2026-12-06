import AppKit
import AudioToolbox
import CoreAudio
import IOKit.ps
import SystemConfiguration

struct Battery: Equatable {
    let percent: Int
    let charging: Bool
}

struct VolumeOutput: Equatable {
    /// 0–100, nil when the device has no volume control, such as HDMI.
    let level: Int?
    let muted: Bool
    let bluetooth: Bool
}

/// The menu bar items that a hidden menu bar no longer shows: clock, battery, Wi-Fi, and volume.
enum SystemStatus {
    private static let clockFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate(Config.clockFormat)
        return formatter
    }()

    static func clock() -> String { clockFormatter.string(from: Date()) }

    static func battery() -> Battery? {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let max = description[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return Battery(percent: current * 100 / max, charging: description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return nil
    }

    private static let wifiInterface: String? = (SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? [])
        .first { SCNetworkInterfaceGetInterfaceType($0) == kSCNetworkInterfaceTypeIEEE80211 }
        .flatMap { SCNetworkInterfaceGetBSDName($0) as String? }

    // Link state and an IPv4 address, what `ifconfig` reports as "status: active". The network name would need
    // Location Services.
    static func wifiConnected() -> Bool {
        guard let name = wifiInterface else { return false }
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return false }
        defer { freeifaddrs(first) }
        var next = first
        while let entry = next {
            let flags = Int32(entry.pointee.ifa_flags)
            if String(cString: entry.pointee.ifa_name) == name, entry.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_INET),
               flags & IFF_UP != 0, flags & IFF_RUNNING != 0 { return true }
            next = entry.pointee.ifa_next
        }
        return false
    }

    static func volume() -> VolumeOutput {
        guard let device = audioProperty(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice,
                                         AudioDeviceID(0)), device != kAudioObjectUnknown else {
            return VolumeOutput(level: nil, muted: false, bluetooth: false)
        }
        let transport = audioProperty(device, kAudioDevicePropertyTransportType, UInt32(0)) ?? 0
        let level = audioProperty(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(0), output: true)
        let muted = audioProperty(device, kAudioDevicePropertyMute, UInt32(0), output: true) == 1
        return VolumeOutput(level: level.map { Int(($0 * 100).rounded()) }, muted: muted,
                            bluetooth: transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE)
    }

    /// Calls `onChange` on the main queue when the output device, its volume, or its mute changes.
    static func observeVolume(_ onChange: @escaping () -> Void) {
        var observed = AudioObjectID(kAudioObjectUnknown)
        let deviceListener: AudioObjectPropertyListenerBlock = { _, _ in onChange() }
        func observeDevice() {
            guard let device = audioProperty(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice,
                                             AudioDeviceID(0)), device != observed else { return }
            for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
                var address = audioAddress(selector, output: true)
                if observed != kAudioObjectUnknown {
                    AudioObjectRemovePropertyListenerBlock(observed, &address, .main, deviceListener)
                }
                AudioObjectAddPropertyListenerBlock(device, &address, .main, deviceListener)
            }
            observed = device
        }
        observeDevice()
        var defaultDevice = audioAddress(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultDevice, .main) { _, _ in
            observeDevice()
            onChange()
        }
    }

    private static func audioAddress(_ selector: AudioObjectPropertySelector, output: Bool = false) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: output ? kAudioDevicePropertyScopeOutput : kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func audioProperty<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T,
                                         output: Bool = false) -> T? {
        var address = audioAddress(selector, output: output)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutableBytes(of: &value) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0.baseAddress!) }
        return status == noErr ? value : nil
    }
}

/// An icon with an optional label that opens something on click, like a menu bar extra.
final class StatusItemView: NSStackView {
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let onClick: () -> Void

    init(fontSize: CGFloat = Config.statsFontSize, onClick: @escaping () -> Void) {
        self.onClick = onClick
        super.init(frame: .zero)
        spacing = Config.statsIconSpacing
        setHuggingPriority(.required, for: .horizontal)
        label.font = .monospacedDigitSystemFont(ofSize: fontSize, weight: .medium)
        addArrangedSubview(icon)
        addArrangedSubview(label)
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick() }

    func show(symbol: String?, text: String?, color: NSColor = .secondaryLabelColor) {
        isHidden = symbol == nil && text == nil
        icon.isHidden = symbol == nil
        icon.image = symbol.flatMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil) }?
            .withSymbolConfiguration(.init(pointSize: Config.statsFontSize, weight: .medium))
        icon.contentTintColor = color
        label.isHidden = text == nil
        label.stringValue = text ?? ""
        label.textColor = color
    }
}

final class StatusView: NSStackView {
    private let volume = StatusItemView { openSettings(Config.soundSettings) }
    private let wifi = StatusItemView { openSettings(Config.networkSettings) }
    private let battery = StatusItemView { openSettings(Config.batterySettings) }
    private let clock = StatusItemView(fontSize: Config.clockFontSize) { openApp(Config.calendarApp) }

    init() {
        super.init(frame: .zero)
        spacing = Config.statsSpacing
        setHuggingPriority(.required, for: .horizontal)
        setViews([volume, wifi, battery, clock], in: .leading)
    }

    required init?(coder: NSCoder) { nil }

    func show(clock text: String, battery state: Battery?, wifi connected: Bool) {
        clock.show(symbol: nil, text: text, color: .labelColor)
        wifi.show(symbol: connected ? "wifi" : "wifi.slash", text: nil)
        battery.show(symbol: state.map(batterySymbol), text: state.map { "\($0.percent)%" },
                     color: state.map { $0.percent <= Config.batteryLowPercent && !$0.charging } == true ? .systemRed : .secondaryLabelColor)
    }

    /// A change lights the volume in the accent color with its percent for a moment, like the SketchyBar item did.
    func show(volume output: VolumeOutput, highlighted: Bool) {
        let symbol = output.bluetooth ? "headphones"
            : output.muted || output.level == 0 ? "speaker.slash.fill"
            : (output.level ?? 100) < 34 ? "speaker.wave.1.fill" : (output.level ?? 100) < 67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        volume.show(symbol: symbol, text: highlighted ? output.level.map { "\($0)%" } : nil,
                    color: highlighted ? .controlAccentColor : .secondaryLabelColor)
    }

    private func batterySymbol(_ state: Battery) -> String {
        if state.charging { return "battery.100percent.bolt" }
        return switch state.percent {
        case 88...: "battery.100percent"
        case 63..<88: "battery.75percent"
        case 38..<63: "battery.50percent"
        case 13..<38: "battery.25percent"
        default: "battery.0percent"
        }
    }
}

private func openSettings(_ url: String) {
    URL(string: url).map { _ = NSWorkspace.shared.open($0) }
}
