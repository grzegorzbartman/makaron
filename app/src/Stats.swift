import AppKit

struct Stat {
    let text: String
    let isHigh: Bool
}

// The same numbers as Activity Monitor and Finder.
enum Stats {
    static let slots = [("cpu", "CPU"), ("memorychip", "Memory used"), ("internaldrive", "Storage used")]
    private static var lastTicks: [UInt32] = [0, 0, 0, 0]

    static func read() -> [Stat] {
        [cpu(), memory(), storage() ?? Stat(text: "–", isHigh: false)]
    }

    // Busy (user, system, nice) ticks over all ticks since the previous read.
    private static func cpu() -> Stat {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        precondition(status == KERN_SUCCESS)
        let ticks = [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3]
        let delta = zip(ticks, lastTicks).map { UInt64($0 &- $1) }
        lastTicks = ticks
        let total = delta.reduce(0, +)
        let busy = delta[0] + delta[1] + delta[3]
        let percent = total == 0 ? 0 : min(100, Int((Double(busy) * 100 / Double(total)).rounded()))
        return Stat(text: "\(percent)%", isHigh: percent >= Config.cpuAlertPercent)
    }

    // Activity Monitor's Memory Used: app memory (internal minus purgeable pages), wired, and compressed.
    private static func memory() -> Stat {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        precondition(status == KERN_SUCCESS)
        let pages = UInt64(stats.internal_page_count) - UInt64(stats.purgeable_count)
            + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        let used = pages * UInt64(vm_kernel_page_size)
        let total = ProcessInfo.processInfo.physicalMemory
        let gib = Double(1 << 30)
        return Stat(text: "\(Int(Double(used) / gib))/\(Int(Double(total) / gib)) GB", isHigh: used * 100 / total >= Config.memoryAlertPercent)
    }

    // Finder's numbers: purgeable space such as Time Machine local snapshots counts as free, and sizes use
    // decimal units.
    private static func storage() -> Stat? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let values = try? URL(fileURLWithPath: "/System/Volumes/Data").resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity, total > 0,
              let available = values.volumeAvailableCapacityForImportantUsage else { return nil }
        let used = Double(total) - Double(available)
        let text = Double(total) >= 1e12
            ? "\(short(used / 1e12))/\(short(Double(total) / 1e12)) TB"
            : "\(Int((used / 1e9).rounded()))/\(Int((Double(total) / 1e9).rounded())) GB"
        return Stat(text: text, isHigh: Int(used * 100 / Double(total)) >= Config.storageAlertPercent)
    }

    private static func short(_ value: Double) -> String {
        let text = String(format: "%.1f", value)
        return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
    }
}

final class StatsView: NSStackView {
    private var labels: [NSTextField] = []
    private var icons: [NSImageView] = []

    init() {
        super.init(frame: .zero)
        spacing = Config.statsSpacing
        setHuggingPriority(.required, for: .horizontal)
        for (symbol, name) in Stats.slots {
            let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: name)!
                .withSymbolConfiguration(.init(pointSize: Config.statsFontSize, weight: .medium))!)
            let label = NSTextField(labelWithString: "")
            label.font = .monospacedDigitSystemFont(ofSize: Config.statsFontSize, weight: .medium)
            addArrangedSubview(icon)
            addArrangedSubview(label)
            setCustomSpacing(Config.statsIconSpacing, after: icon)
            icons.append(icon)
            labels.append(label)
        }
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { openApp(Config.activityMonitorApp) }

    func show(_ stats: [Stat]) {
        for (index, stat) in stats.enumerated() {
            let color: NSColor = stat.isHigh ? .systemRed : .secondaryLabelColor
            labels[index].stringValue = stat.text
            labels[index].textColor = color
            icons[index].contentTintColor = color
        }
    }
}
