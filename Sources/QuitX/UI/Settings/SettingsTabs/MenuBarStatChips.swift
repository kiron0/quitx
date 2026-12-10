import SwiftUI

struct MenuBarStatChips: View {
    @EnvironmentObject private var configStore: ConfigStore

    static func visibleStats(
        in config: QuitXConfig,
        hasBattery: Bool = HardwareCapabilities.hasBattery,
        hasGpu: Bool = HardwareCapabilities.hasGpuStatistics,
        hasSensors: Bool = SensorMonitor.isAvailable
    ) -> [QuitXConfig.MenuBarStat] {
        config.orderedMenuBarStats.filter { stat in
            switch stat {
            case .cpu, .memory: true
            case .gpu: hasGpu
            case .battery: hasBattery
            case .ports: config.portsEnabled
            case .cleanup, .disk: true
            case .sensors: hasSensors
            }
        }
    }

    var body: some View {
        ChipFlowLayout(spacing: 5) {
            ForEach(Self.visibleStats(in: configStore.config), id: \.self) { stat in
                chip(stat)
            }
        }
    }

    private func isOn(_ stat: QuitXConfig.MenuBarStat) -> Bool {
        configStore.config.isMenuBarStatEnabled(stat)
    }

    private func isEnabled(_ stat: QuitXConfig.MenuBarStat) -> Bool {
        stat == .ports || configStore.config.showMenuBarStats
    }

    private func setOn(_ stat: QuitXConfig.MenuBarStat, _ value: Bool) {
        configStore.config.setMenuBarStat(stat, enabled: value)
        configStore.save()
        StatusItemController.shared?.updateMenuBarStats()
    }

    private func label(_ stat: QuitXConfig.MenuBarStat, isOn: Bool) -> some View {
        HStack(spacing: 6) {
            SettingsSwitchIndicator(isOn: isOn)
            Text(stat.title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.primary)
                .fixedSize()
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
    }

    private func chip(_ stat: QuitXConfig.MenuBarStat) -> some View {
        let on = isOn(stat)
        let enabled = isEnabled(stat)
        return label(stat, isOn: on)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .opacity(enabled ? 1 : 0.42)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .onTapGesture {
                guard enabled else { return }
                withAnimation(.easeInOut(duration: 0.16)) { setOn(stat, !on) }
            }
            .help("Click to show or hide \(stat.title). ⌘-drag in the menu bar to move or detach.")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(stat.title)
            .accessibilityValue(on ? "On" : "Off")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if enabled { setOn(stat, !on) } }
    }
}

struct ChipFlowLayout: Layout {
    var spacing: CGFloat = 5

    static func rows(widths: [CGFloat], maxWidth: CGFloat, spacing: CGFloat) -> [[Int]] {
        var rows: [[Int]] = []
        var current: [Int] = []
        var used: CGFloat = 0
        for (index, width) in widths.enumerated() {
            let needed = current.isEmpty ? width : used + spacing + width
            if !current.isEmpty && needed > maxWidth {
                rows.append(current)
                current = [index]
                used = width
            } else {
                current.append(index)
                used = needed
            }
        }
        if !current.isEmpty { rows.append(current) }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let maxWidth = proposal.width ?? .infinity
        let rows = Self.rows(widths: sizes.map(\.width), maxWidth: maxWidth, spacing: spacing)
        var width: CGFloat = 0
        var height: CGFloat = 0
        for (rowIndex, row) in rows.enumerated() {
            let rowWidth = row.reduce(CGFloat(0)) { $0 + sizes[$1].width } + spacing * CGFloat(max(0, row.count - 1))
            let rowHeight = row.map { sizes[$0].height }.max() ?? 0
            width = max(width, rowWidth)
            height += rowHeight + (rowIndex > 0 ? spacing : 0)
        }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let rows = Self.rows(widths: sizes.map(\.width), maxWidth: bounds.width, spacing: spacing)
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX
            let rowHeight = row.map { sizes[$0].height }.max() ?? 0
            for index in row {
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sizes[index]))
                x += sizes[index].width + spacing
            }
            y += rowHeight + spacing
        }
    }
}
