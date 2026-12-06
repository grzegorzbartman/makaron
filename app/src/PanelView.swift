import SwiftUI

struct PanelView: View {
    let model: PanelModel
    let controller: PanelController

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                list
                if model.screen == .windows {
                    Divider()
                    Sidebar(model: model, controller: controller).frame(width: Config.Panel.sidebarWidth)
                }
            }
            Divider()
            footer
        }
        .font(.system(size: 13))
        .frame(width: Config.Panel.width, height: Config.Panel.height)
    }

    private var header: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                if let mark = Bundle.main.image(forResource: "makaron-m") {
                    Image(nsImage: mark).renderingMode(.template).resizable().aspectRatio(contentMode: .fit).frame(height: 16)
                }
                Text("Makaron").font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.primary)
            Divider().frame(height: 20)
            Image(systemName: model.renaming == nil ? "magnifyingglass" : "pencil").foregroundStyle(.secondary)
            HStack(spacing: 1) {
                if model.query.isEmpty {
                    Rectangle().fill(Color.accentColor).frame(width: 2, height: 18)
                    Text(placeholder).foregroundStyle(.tertiary)
                } else {
                    Text(model.query)
                    Rectangle().fill(Color.accentColor).frame(width: 2, height: 18)
                }
            }
            .font(.system(size: 17))
            Spacer()
            HStack(spacing: 2) {
                ForEach(PanelScreen.allCases, id: \.self) { screen in
                    Text(screen.title)
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 6).fill(screen == model.screen ? Color.primary.opacity(0.1) : .clear))
                        .foregroundStyle(screen == model.screen ? .primary : .secondary)
                        .contentShape(Rectangle())
                        .onTapGesture { controller.show(screen) }
                }
                KeyChips(keys: ["⇥"]).padding(.leading, 4)
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
    }

    private var placeholder: String {
        if let desktop = model.renaming { return "Name for Desktop \(desktop.number), empty for its number" }
        return switch model.screen {
        case .windows: "Search windows, desktops, and actions"
        case .settings: "Search settings"
        case .keys: "Search shortcuts"
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(model.rows) { row in
                        RowView(row: row, isSelected: row.id == model.selectedID)
                            .id(row.id)
                            .contentShape(Rectangle())
                            .onTapGesture { controller.click(row) }
                    }
                    if model.rows.isEmpty {
                        Text("No results for “\(model.query)”").foregroundStyle(.secondary).padding(20)
                    }
                }
                .padding(8)
            }
            .scrollIndicators(.never)
            .onChange(of: model.selectedID) { _, id in
                guard let id else { return }
                proxy.scrollTo(id)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 14) {
            if let toast = model.toast {
                Label(toast, systemImage: "checkmark.circle.fill").foregroundStyle(.secondary).lineLimit(1)
            } else {
                ForEach(hints, id: \.1) { keys, title in Hint(keys: keys, title: title) }
            }
            Spacer()
            Hint(keys: ["⌘", ","], title: "Settings")
            Hint(keys: ["esc"], title: model.screen == .windows && model.query.isEmpty ? "Close" : "Back")
        }
        .font(.system(size: 11))
        .padding(.horizontal, 14)
        .frame(height: 34)
    }

    private var hints: [([String], String)] {
        if model.renaming != nil { return [(["↩"], "Save"), (["esc"], "Cancel")] }
        switch model.selectedRow?.kind {
        case .window(let window):
            let focus = window.kind == .minimized ? "Restore" : "Focus"
            return [(["↩"], focus), (["⌘", "↩"], "Bring Here"), (["⌘", "⇧", "1–9"], "Move"), (["⌘", "W"], "Close"),
                    (["⌘", "M"], window.kind == .minimized ? "Restore" : "Minimize")]
        case .action: return [(["↩"], "Run"), (["⌘", "1–9"], "Desktop")]
        case .toggle: return [(["↩"], "Toggle")]
        default: return [(["↑", "↓"], "Select")]
        }
    }
}

private struct RowView: View {
    let row: PanelRow
    let isSelected: Bool

    var body: some View {
        if row.isHeader {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(row.title.uppercased()).font(.system(size: 10.5, weight: .semibold)).tracking(0.6)
                Text(row.subtitle).font(.system(size: 11))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 3)
        } else {
            HStack(spacing: 10) {
                icon.frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text(row.title).lineLimit(1)
                    if !row.subtitle.isEmpty { Text(row.subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }
                }
                .opacity(row.dimmed ? 0.55 : 1)
                Spacer(minLength: 8)
                if let badge = row.badge {
                    Text(badge).font(.system(size: 10.5, weight: .medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                }
                if case .toggle(let isOn, _) = row.kind {
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isOn ? Color.accentColor : Color.secondary).font(.system(size: 15))
                }
                if !row.keys.isEmpty { KeyChips(keys: row.keys) }
            }
            .padding(.horizontal, 10)
            .frame(height: row.subtitle.isEmpty ? 32 : 40)
            .background(RoundedRectangle(cornerRadius: 8).fill(isSelected ? Color.accentColor.opacity(0.22) : .clear))
        }
    }

    @ViewBuilder private var icon: some View {
        if let image = row.icon {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
        } else if let symbol = row.symbol {
            Image(systemName: symbol).font(.system(size: 14)).foregroundStyle(.secondary)
        } else {
            Color.clear
        }
    }
}

private struct Sidebar: View {
    let model: PanelModel
    let controller: PanelController

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Section(title: "Desktops") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(model.desktops) { desktop in
                        VStack(spacing: 3) {
                            HStack(spacing: 4) {
                                Text("\(desktop.number)").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                                Image(systemName: StatusItem.layoutSymbol(desktop.layout)).font(.system(size: 10))
                            }
                            Text(desktop.name ?? (desktop.windowCount == 1 ? "1 window" : "\(desktop.windowCount) windows")).lineLimit(1)
                                .font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: 8).fill(desktop.isCurrent ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.06)))
                        .contentShape(Rectangle())
                        .onTapGesture { controller.switchToDesktop(desktop.number) }
                    }
                }
            }
            Section(title: "System") {
                if model.stats.count == Stats.slots.count {
                    VStack(alignment: .leading, spacing: 10) {
                        StatLine(symbol: Stats.slots[0].0, title: "CPU", stat: model.stats[0]) {
                            Sparkline(values: model.cpuHistory, isHigh: model.stats[0].isHigh).frame(height: 22)
                        }
                        ForEach(1..<Stats.slots.count, id: \.self) { index in
                            StatLine(symbol: Stats.slots[index].0, title: Stats.slots[index].1, stat: model.stats[index]) {
                                Meter(fraction: model.stats[index].fraction, isHigh: model.stats[index].isHigh)
                            }
                        }
                    }
                }
                Label("Up \(model.uptime)", systemImage: "clock").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .leading, spacing: 2) {
                Text("Makaron \(model.version)").font(.system(size: 11, weight: .medium))
                Text(model.updateSummary).font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
        }
        .padding(14)
    }
}

private struct Section<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundStyle(.secondary)
            content
        }
    }
}

private struct StatLine<Graph: View>: View {
    let symbol: String
    let title: String
    let stat: Stat
    @ViewBuilder let graph: Graph

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(title, systemImage: symbol).font(.system(size: 12))
                Spacer()
                Text(stat.text).font(.system(size: 12, weight: .medium)).monospacedDigit()
                    .foregroundStyle(stat.isHigh ? Color.red : Color.primary)
            }
            graph
        }
    }
}

private struct Meter: View {
    let fraction: Double
    let isHigh: Bool

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(isHigh ? Color.red : Color.accentColor).frame(width: geometry.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 5)
    }
}

private struct Sparkline: View {
    let values: [Double]
    let isHigh: Bool

    var body: some View {
        GeometryReader { geometry in
            let points = values.enumerated().map { index, value in
                CGPoint(x: geometry.size.width * CGFloat(index) / CGFloat(max(Config.Panel.cpuHistory - 1, 1)),
                        y: geometry.size.height * (1 - CGFloat(min(max(value, 0), 1))))
            }
            ZStack {
                RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.05))
                if points.count > 1 {
                    Path { path in
                        path.move(to: CGPoint(x: points[0].x, y: geometry.size.height))
                        points.forEach { path.addLine(to: $0) }
                        path.addLine(to: CGPoint(x: points[points.count - 1].x, y: geometry.size.height))
                    }
                    .fill((isHigh ? Color.red : Color.accentColor).opacity(0.18))
                    Path { path in path.addLines(points) }
                        .stroke(isHigh ? Color.red : Color.accentColor, lineWidth: 1.5)
                }
            }
        }
    }
}

private struct KeyChips: View {
    let keys: [String]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 4)
                    .frame(minWidth: 18, minHeight: 18)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.09)))
            }
        }
        .foregroundStyle(.secondary)
    }
}

private struct Hint: View {
    let keys: [String]
    let title: String

    var body: some View {
        HStack(spacing: 5) {
            KeyChips(keys: keys)
            Text(title).foregroundStyle(.secondary)
        }
    }
}
