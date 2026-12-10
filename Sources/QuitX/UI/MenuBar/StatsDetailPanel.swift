import AppKit
import Combine
import SwiftUI

@MainActor
final class StatsDetailModel: ObservableObject {
    enum Mode: String, CaseIterable {
        case cpu = "CPU"
        case memory = "Memory"
        case gpu = "GPU"
        case battery = "Battery"
        case cleanup = "Cleanup"
        case disk = "Disk"
        case sensors = "Sensors"
    }

    @Published var mode: Mode = .cpu
    @Published var arrowX: CGFloat? = nil
    @Published var contentHeight: CGFloat = 380
    @Published var maxContentHeight: CGFloat = 640

    @Published var cpu: Double = 0
    @Published var systemPct: Double = 0
    @Published var userPct: Double = 0
    @Published var idlePct: Double = 100
    @Published var perCore: [Double] = []
    @Published var cpuLevels: [SystemUsage.CpuLevel] = []
    @Published var load1: Double = 0
    @Published var uptime: String = ""

    @Published var cpuHistory: [Double] = []
    @Published var memHistory: [Double] = []
    @Published var gpuHistory: [Double] = []
    @Published var gpu: GpuUsageService.Snapshot = GpuUsageService.Snapshot()
    @Published var disk = DiskMonitor.Snapshot()
    @Published var sensors = SensorMonitor.Snapshot()
    @Published var temperatureHistory: [Double] = []
    @Published var thermalLevel = SensorMonitor.ThermalLevel(ProcessInfo.processInfo.thermalState)
    @Published var diskReadHistory: [Double] = []
    @Published var diskWriteHistory: [Double] = []

    @Published var memTotal: UInt64 = ProcessInfo.processInfo.physicalMemory
    @Published var memApp: UInt64 = 0
    @Published var memWired: UInt64 = 0
    @Published var memCompressed: UInt64 = 0
    @Published var memCached: UInt64 = 0
    @Published var memFree: UInt64 = 0
    @Published var swapUsed: UInt64 = 0
    @Published var swapTotal: UInt64 = 0
    @Published var battery: BatterySnapshot?
    @Published private(set) var isBatteryLoading = false
    @Published var isLowPowerMode: Bool = BatterySaver.isLowPowerMode
    @Published private(set) var isUpdatingLowPowerMode = false

    @Published var showToast: Bool = false
    @Published private(set) var toastMessage: String = ""
    @Published private(set) var toastIsError: Bool = false

    var memUsed: UInt64 { memApp + memWired + memCompressed }

    private var loopTask: Task<Void, Never>?
    private var sampleGeneration = 0
    private var gpuTask: Task<Void, Never>?
    private var monitorTask: Task<Void, Never>?
    private var batteryTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var powerStateObserver: NSObjectProtocol?
    private var lastBatterySample: Date = .distantPast
    private static let historyLimit = 180

    func toast(_ message: String, isError: Bool = false) {
        toastTask?.cancel()
        toastMessage = message
        toastIsError = isError
        showToast = true
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            self?.showToast = false
        }
    }

    func start() {
        stop()
        cpuLevels = SystemUsage.cpuTopology().levels
        isLowPowerMode = BatterySaver.isLowPowerMode
        powerStateObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.update(\.isLowPowerMode, BatterySaver.isLowPowerMode)
                self.restartLoop()
            }
        }
        if mode == .cleanup {
            QuickCleanMonitor.shared.refreshIfStale(maxAge: ConfigStore.shared.config.quickCleanOpenMaxAge)
        }
        if mode == .battery {
            PermissionCenter.shared.refresh()
        }
        tick()
        startLoop()
    }

    static func refreshInterval(config: QuitXConfig? = nil, lowPowerMode: Bool? = nil) -> UInt64 {
        let resolved = config ?? ConfigStore.shared.config
        return BatterySaver.menuBarInterval(refreshSeconds: resolved.menuBarRefreshSeconds, lowPowerMode: lowPowerMode ?? BatterySaver.isLowPowerMode)
    }

    var isRunning: Bool { loopTask != nil }

    func restartLoop() {
        guard loopTask != nil else { return }
        startLoop()
    }

    private func startLoop() {
        loopTask?.cancel()
        loopTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: StatsDetailModel.refreshInterval())
                guard !Task.isCancelled, let self else { return }
                self.tick()
            }
        }
    }

    func stop() {
        loopTask?.cancel()
        loopTask = nil
        sampleGeneration += 1
        gpuTask?.cancel()
        gpuTask = nil
        monitorTask?.cancel()
        monitorTask = nil
        batteryTask?.cancel()
        batteryTask = nil
        isBatteryLoading = false
        if let obs = powerStateObserver {
            NotificationCenter.default.removeObserver(obs)
            powerStateObserver = nil
        }
        toastTask?.cancel()
        toastTask = nil
        showToast = false
        QuickCleanMonitor.shared.cancelClean()
    }

    func toggleLowPowerMode() {
        guard !isUpdatingLowPowerMode else { return }
        let target = !isLowPowerMode
        let isACPower = battery?.isACPower ?? !BatterySaver.isOnBattery(descriptions: BatterySaver.currentDescriptions())
        isUpdatingLowPowerMode = true
        Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                BatterySaver.setLowPowerMode(target, isACPower: isACPower)
            }.value
            guard let self else { return }
            self.isUpdatingLowPowerMode = false
            switch result {
            case .applied(let enabled):
                self.isLowPowerMode = enabled
                self.restartLoop()
                self.toast(enabled ? "Low Power Mode on" : "Low Power Mode off")
            case .cancelled:
                self.isLowPowerMode = BatterySaver.isLowPowerMode
            case .failed(let message):
                self.isLowPowerMode = BatterySaver.isLowPowerMode
                PermissionCenter.shared.refresh()
                self.toast(message, isError: true)
            }
        }
    }

    private func tick() {
        let generation = sampleGeneration

        let detail = SystemUsage.cpuDetail(consumer: "statsPanel")
        update(\.cpu, detail.total)
        update(\.systemPct, detail.system)
        update(\.userPct, detail.user)
        update(\.idlePct, detail.idle)
        update(\.perCore, detail.perCore)

        update(\.load1, SystemUsage.loadAverages().0)
        update(\.uptime, SystemUsage.uptimeDescription())
        update(\.isLowPowerMode, BatterySaver.isLowPowerMode)

        if let breakdown = SystemUsage.memoryBreakdown() {
            update(\.memTotal, breakdown.total)
            update(\.memApp, breakdown.app)
            update(\.memWired, breakdown.wired)
            update(\.memCompressed, breakdown.compressed)
            update(\.memCached, breakdown.cached)
            update(\.memFree, breakdown.free)
        }
        let swap = SystemUsage.swapUsage()
        update(\.swapUsed, swap.used)
        update(\.swapTotal, swap.total)

        if ConfigStore.shared.config.batteryMenuBarEnabled, mode == .battery {
            let now = Date()
            if batteryTask == nil, now.timeIntervalSince(lastBatterySample) >= 10 {
                lastBatterySample = now
                isBatteryLoading = battery == nil
                batteryTask = Task { [weak self] in
                    let snapshot = await Task.detached(priority: .utility) {
                        BatteryDetailSampler.snapshot()
                    }.value
                    guard let self else { return }
                    defer {
                        if self.sampleGeneration == generation {
                            self.batteryTask = nil
                            self.isBatteryLoading = false
                        }
                    }
                    guard !Task.isCancelled, self.sampleGeneration == generation else { return }
                    self.battery = snapshot
                }
            }
        } else {
            batteryTask?.cancel()
            batteryTask = nil
            isBatteryLoading = false
            if !ConfigStore.shared.config.batteryMenuBarEnabled {
                battery = nil
            }
        }

        if mode == .gpu, gpuTask == nil {
            gpuTask = Task { [weak self] in
                let snapshot = await Task.detached(priority: .utility) {
                    GpuUsageService.snapshot()
                }.value
                guard let self else { return }
                defer {
                    if self.sampleGeneration == generation {
                        self.gpuTask = nil
                    }
                }
                guard !Task.isCancelled, self.sampleGeneration == generation else { return }
                self.gpu = snapshot
                self.appendHistory(&self.gpuHistory, value: snapshot.deviceUtilization)
            }
        }

        if [.disk, .sensors].contains(mode), monitorTask == nil {
            let currentMode = mode
            monitorTask = Task { [weak self] in
                let result = await Task.detached(priority: .utility) { () -> (DiskMonitor.Snapshot?, SensorMonitor.Snapshot?) in
                    currentMode == .disk
                        ? (DiskMonitor.snapshot(consumer: "statsPanel", includeVolumes: true), nil)
                        : (nil, SensorMonitor.snapshot())
                }.value
                guard let self else { return }
                defer {
                    if self.sampleGeneration == generation {
                        self.monitorTask = nil
                    }
                }
                guard !Task.isCancelled, self.sampleGeneration == generation else { return }
                if let disk = result.0 {
                    self.disk = disk
                    if let io = disk.io {
                        self.appendHistory(&self.diskReadHistory, value: io.read)
                        self.appendHistory(&self.diskWriteHistory, value: io.write)
                    }
                }
                if let sensors = result.1 {
                    let isFresh = sensors.takenAt != self.sensors.takenAt
                    self.sensors = sensors
                    if isFresh, let celsius = sensors.primaryCelsius {
                        self.appendHistory(&self.temperatureHistory, value: celsius)
                    }
                    self.update(\.thermalLevel, SensorMonitor.ThermalLevel(ProcessInfo.processInfo.thermalState))
                }
            }
        }

        StatusItemController.shared?.applyDetailSample(cpu: cpu, memoryUsed: memUsed)
        appendHistory(&cpuHistory, value: cpu)
        if memTotal > 0 {
            appendHistory(&memHistory, value: Double(memUsed) / Double(memTotal) * 100)
        }
    }

    private func update<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<StatsDetailModel, Value>, _ value: Value) {
        if self[keyPath: keyPath] != value {
            self[keyPath: keyPath] = value
        }
    }

    private func appendHistory(_ history: inout [Double], value: Double) {
        history.append(value)
        if history.count > Self.historyLimit {
            history.removeFirst(history.count - Self.historyLimit)
        }
    }
}

private enum StatsContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private enum StatsTheme {
    static let red = Color(red: 0.94, green: 0.27, blue: 0.30)
    static let blue = Color(red: 0.13, green: 0.55, blue: 0.95)
    static let chartBlue = Color(red: 0.15, green: 0.55, blue: 0.98)
    static let orange = Color(red: 1.00, green: 0.62, blue: 0.15)
    static let pink = Color(red: 0.98, green: 0.30, blue: 0.45)
    static let gray = Color.primary.opacity(0.25)
    static let yellow = Color(red: 0.98, green: 0.80, blue: 0.20)
    static let green = Color(red: 0.20, green: 0.72, blue: 0.35)

    static func cpuLevelColor(index: Int) -> Color {
        let goldenRatio = 0.618_033_988_75
        let hue = (0.56 + Double(index) * goldenRatio).truncatingRemainder(dividingBy: 1)
        return Color(hue: hue, saturation: 0.72, brightness: 0.92)
    }
}

private struct SegmentedRing: View {
    let segments: [(fraction: Double, color: Color)]
    let centerText: String
    let size: CGFloat
    let lineWidth: CGFloat

    var body: some View {
        var accumulated: Double = 0
        let arcs: [(from: Double, to: Double, color: Color)] = segments.map { segment in
            let start = accumulated
            accumulated += segment.fraction
            return (start, accumulated, segment.color)
        }
        return ZStack {
            Circle()
                .stroke(StatsTheme.gray, lineWidth: lineWidth)
            ForEach(arcs.indices, id: \.self) { index in
                let arc = arcs[index]
                Circle()
                    .trim(from: CGFloat(arc.from), to: CGFloat(arc.to))
                    .stroke(
                        arc.color,
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .butt)
                    )
                    .rotationEffect(.degrees(-90))
            }
            Text(centerText)
                .font(.system(size: size * 0.22, weight: .semibold).monospacedDigit())
        }
        .frame(width: size, height: size)
    }
}

private struct MemoryUsageGauge: View {
    let fraction: Double

    private func point(angleDegrees: Double, radius: Double, center: CGPoint) -> CGPoint {
        let radians = angleDegrees * .pi / 180
        return CGPoint(x: center.x + radius * cos(radians), y: center.y + radius * sin(radians))
    }

    private func zonePath(from: Double, to: Double, center: CGPoint, radius: Double) -> Path {
        Path { path in
            path.addArc(
                center: center,
                radius: radius,
                startAngle: .degrees(180 + 180 * from),
                endAngle: .degrees(180 + 180 * to),
                clockwise: false
            )
        }
    }

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { geometry in
                let width = geometry.size.width
                let center = CGPoint(x: width / 2, y: geometry.size.height - 6)
                let radius = width / 2 - 6
                let clamped = min(1, max(0, fraction))

                ZStack {
                    zonePath(from: 0, to: 1, center: center, radius: radius)
                        .stroke(StatsTheme.gray, style: StrokeStyle(lineWidth: 7, lineCap: .butt))
                    zonePath(from: 0, to: clamped, center: center, radius: radius)
                        .stroke(StatsTheme.blue, style: StrokeStyle(lineWidth: 7, lineCap: .butt))

                    Path { path in
                        path.move(to: center)
                        path.addLine(to: point(angleDegrees: 180 + 180 * clamped, radius: radius - 8, center: center))
                    }
                    .stroke(QuitXTheme.accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

                    Circle()
                        .fill(QuitXTheme.accent)
                        .frame(width: 6, height: 6)
                        .position(center)
                }
            }
            Text("Memory used")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
        }
    }
}

private struct StatsHistoryChart: View {
    let values: [Double]
    let maxValue: Double
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard values.count > 1, maxValue > 0 else {
                let placeholder = CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)
                context.fill(Path(placeholder), with: .color(color.opacity(0.35)))
                return
            }
            let stepX = size.width / CGFloat(values.count - 1)
            func yPosition(_ value: Double) -> CGFloat {
                let ratio = min(1, max(0, value / maxValue))
                return size.height - CGFloat(ratio) * (size.height - 2) - 1
            }
            var line = Path()
            line.move(to: CGPoint(x: 0, y: yPosition(values[0])))
            for index in values.indices.dropFirst() {
                line.addLine(to: CGPoint(x: CGFloat(index) * stepX, y: yPosition(values[index])))
            }
            var fill = line
            fill.addLine(to: CGPoint(x: size.width, y: size.height))
            fill.addLine(to: CGPoint(x: 0, y: size.height))
            fill.closeSubpath()
            context.fill(
                fill,
                with: .linearGradient(
                    Gradient(colors: [color.opacity(0.95), color.opacity(0.45)]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            context.stroke(line, with: .color(.white.opacity(0.35)), lineWidth: 1)
        }
        .frame(height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}

private struct CoreBars: View {
    let perCore: [Double]
    let height: CGFloat = 34

    var body: some View {
        HStack(spacing: 4) {
            ForEach(perCore.indices, id: \.self) { index in
                let value = perCore[index]
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(StatsTheme.blue)
                        .frame(height: max(3, height * CGFloat(min(100, max(0, value))) / 100))
                }
                .frame(height: height)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.primary.opacity(0.07))
                )
            }
        }
    }
}

private struct SectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(Color.secondary)
            .tracking(0.6)
            .textCase(.uppercase)
            .padding(.horizontal, 2)
    }
}

private struct DetailRow: View {
    let title: String
    let value: String
    var dotColor: Color? = nil

    var body: some View {
        HStack(spacing: 7) {
            if let dotColor {
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(dotColor)
                    .frame(width: 10, height: 10)
            }
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(Color.primary.opacity(0.85))
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.primary)
        }
        .frame(height: 18)
    }
}


struct StatsDetailView: View {
    @ObservedObject var model: StatsDetailModel
    @ObservedObject private var configStore: ConfigStore = ConfigStore.shared
    @ObservedObject private var quickClean: QuickCleanMonitor = QuickCleanMonitor.shared
    @ObservedObject private var permissionCenter: PermissionCenter = PermissionCenter.shared
    @ObservedObject private var drain: BatteryDrainTracker = BatteryDrainTracker.shared

    private var canToggleLowPowerMode: Bool {
        permissionCenter.status(of: .lowPowerMode) == .granted
    }

    static func panelWidth(for mode: StatsDetailModel.Mode) -> CGFloat {
        mode == .cleanup ? StatusItemController.popoverWidth : 270
    }

    private var panelWidth: CGFloat {
        Self.panelWidth(for: model.mode)
    }
    private let headerHeight: CGFloat = 12
    private var maxHeight: CGFloat {
        model.maxContentHeight
    }

    private func statsTabFooterButton(title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5))
                    .foregroundStyle(QuitXTheme.accent)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.primary)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.secondary)
            }
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(QuitXTheme.cardBackground, in: RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
    }

    private func openActivityMonitor() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") {
            NSWorkspace.shared.open(url)
            return
        }
        NSWorkspace.shared.open(
            URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")
        )
    }

    private func openBatterySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.Battery-Settings.extension"
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    private func pct(_ value: Double) -> String {
        String(format: "%.0f%%", value)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(QuitXTheme.cardBackground, in: RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
    }

    private func windowTitleHeader(title: String, symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(QuitXTheme.accent)
                .padding(.horizontal, 4.5)
                .frame(height: 20)
                .frame(minWidth: 20)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(QuitXTheme.accent.opacity(0.14))
                )

            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.primary)

            Spacer()
        }
        .padding(.horizontal, 2)
        .padding(.top, 1)
        .padding(.bottom, 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(height: 12)

            ScrollView(.vertical, showsIndicators: false) {
                Group {
                    switch model.mode {
                    case .cpu:
                        cpuContent
                    case .memory:
                        memoryContent
                    case .gpu:
                        gpuContent
                    case .battery:
                        batteryContent
                    case .cleanup:
                        cleanupContent
                    case .disk:
                        diskContent
                    case .sensors:
                        sensorsContent
                    }
                }
                .padding(10)
                .background(
                    GeometryReader { geometry in
                        Color.clear.preference(
                            key: StatsContentHeightKey.self,
                            value: geometry.size.height
                        )
                    }
                )
            }
            .onPreferenceChange(StatsContentHeightKey.self) { height in
                Task { @MainActor in
                    let clamped = min(height, self.maxHeight)
                    if abs(self.model.contentHeight - clamped) > 0.5 {
                        self.model.contentHeight = clamped
                    }
                }
            }
        }
        .frame(width: panelWidth, height: headerHeight + model.contentHeight, alignment: .top)
        .overlay {
            if model.mode == .cleanup && quickClean.confirmationShown {
                QuitConfirmationOverlay(
                    title: "Clean \(QuickCleanService.format(quickClean.selectedBytes))?",
                    subtitle: "\(quickClean.selectedItemCount) \(quickClean.selectedItemCount == 1 ? "item" : "items") from \(quickClean.selectedTitles.joined(separator: ", ")) will be deleted permanently. This can't be undone.",
                    confirmTitle: "Clean",
                    systemImage: "trash.fill",
                    isForced: true,
                    cardWidth: panelWidth - 34,
                    onConfirm: { runQuickClean() },
                    onCancel: { quickClean.cancelClean() }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
            }
        }
        .arrowPopoverChrome(arrowX: model.arrowX, classicBackground: AnyView(QuitXTheme.popoverBackground))
        .overlay(alignment: .bottom) {
            if model.showToast {
                ToastView(message: model.toastMessage, isError: model.toastIsError)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .padding(.bottom, 10)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.showToast)
        .animation(.easeInOut(duration: 0.16), value: quickClean.confirmationShown)
    }

    private func runQuickClean() {
        let model = model
        quickClean.clean { outcome in
            model.toast(outcome.message, isError: outcome.removed == 0 && outcome.skipped > 0)
        }
    }

    private var cleanupHeadline: String {
        if quickClean.phase == .cleaning { return "Cleaning…" }
        if quickClean.lastScan == nil { return "Scanning…" }
        return QuickCleanService.format(quickClean.selectedBytes)
    }

    private var cleanupSubline: String {
        if quickClean.phase == .cleaning { return "Removing selected caches" }
        if quickClean.phase == .scanning { return "Measuring caches…" }
        if quickClean.groups.isEmpty { return "Nothing to clean right now" }
        let count = quickClean.groups.count
        return "of \(QuickCleanService.format(quickClean.groups.reduce(0) { $0 + $1.bytes })) across \(count) \(count == 1 ? "category" : "categories")"
    }

    private var cleanupContent: some View {
        let busy = quickClean.phase != .idle
        let canClean = !busy && quickClean.selectedBytes > 0
        return VStack(alignment: .leading, spacing: 10) {
            windowTitleHeader(title: "Quick Clean", symbol: QuickCleanService.symbolName)

            card {
                HStack(spacing: 11) {
                    ZStack {
                        Circle()
                            .fill(QuitXTheme.accent.opacity(0.14))
                            .frame(width: 44, height: 44)
                        if busy {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: QuickCleanService.filledSymbolName)
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(QuitXTheme.accent)
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(cleanupHeadline)
                            .font(.system(size: 20, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color.primary)
                        Text(cleanupSubline)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.secondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    Button {
                        quickClean.rescan()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.secondary)
                            .frame(width: 22, height: 22)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .disabled(busy)
                    .opacity(busy ? 0.4 : 1)
                    .help("Scan again")
                }
                .padding(.vertical, 2)
            }

            VStack(alignment: .leading, spacing: 5) {
                SectionHeader(title: "Categories")
                card {
                    if quickClean.groups.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: quickClean.lastScan == nil ? "magnifyingglass" : "checkmark.seal.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(quickClean.lastScan == nil ? Color.secondary : StatsTheme.green)
                            Text(quickClean.lastScan == nil ? "Looking for caches…" : "Caches are already clean.")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.secondary)
                            Spacer()
                        }
                        .frame(minHeight: 36)
                    } else {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(Array(quickClean.groups.enumerated()), id: \.element.id) { index, group in
                                if index > 0 {
                                    Divider().opacity(0.5)
                                }
                                quickCleanRow(group, busy: busy)
                            }
                        }
                    }
                }
            }

            Button {
                quickClean.requestClean()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(quickClean.selectedBytes > 0 ? "Clean \(QuickCleanService.format(quickClean.selectedBytes))" : "Select caches to clean")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(canClean ? Color.black.opacity(0.88) : Color.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(
                            canClean
                                ? AnyShapeStyle(LinearGradient(colors: [QuitXTheme.accent, Color(red: 232/255, green: 155/255, blue: 0/255)], startPoint: .top, endPoint: .bottom))
                                : AnyShapeStyle(Color.primary.opacity(0.07))
                        )
                )
            }
            .buttonStyle(.plain)
            .disabled(!canClean)

            statsTabFooterButton(
                title: "Open Cleanup Settings",
                symbol: "slider.horizontal.3"
            ) {
                StatsDetailController.shared.close()
                SettingsWindowController.shared.show(tab: .userCache)
            }
        }
    }

    private func quickCleanRow(_ group: QuickCleanGroup, busy: Bool) -> some View {
        let selected = quickClean.selection.contains(group.kind)
        let badgeColor = group.safety == .safe ? StatsTheme.green : StatsTheme.orange
        return Button {
            quickClean.toggle(group.kind)
        } label: {
            HStack(alignment: .top, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(selected ? QuitXTheme.accent : Color.primary.opacity(0.1))
                        .frame(width: 14, height: 14)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8.5, weight: .heavy))
                            .foregroundStyle(Color.black.opacity(0.88))
                    }
                }
                .padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(group.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.primary)
                        Text(group.safety.rawValue.uppercased())
                            .font(.system(size: 8, weight: .bold))
                            .tracking(0.4)
                            .foregroundStyle(badgeColor)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1.5)
                            .background(badgeColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 3))
                    }
                    Text(group.detail)
                        .font(.system(size: 10))
                        .foregroundStyle(Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                Text(QuickCleanService.format(group.bytes))
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color.primary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityLabel("\(group.title), \(QuickCleanService.format(group.bytes))")
        .accessibilityValue(selected ? "Selected" : "Not selected")
    }

    private var cpuContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            windowTitleHeader(title: "CPU Usage", symbol: "cpu")

            card {
                HStack(spacing: 16) {
                    SegmentedRing(
                        segments: [
                            (model.systemPct / 100, StatsTheme.red),
                            (model.userPct / 100, StatsTheme.blue),
                            (model.idlePct / 100, StatsTheme.gray)
                        ],
                        centerText: pct(model.cpu),
                        size: 78,
                        lineWidth: 8.5
                    )
                    VStack(spacing: 3) {
                        SegmentedRing(
                            segments: [
                                (model.load1 / Double(max(1, model.cpuLevels.reduce(0) { $0 + $1.logicalCores })), StatsTheme.blue)
                            ],
                            centerText: String(format: "%.2f", model.load1),
                            size: 50,
                            lineWidth: 5.5
                        )
                        Text("load")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(Color.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3)
            }

            VStack(alignment: .leading, spacing: 5) {
                SectionHeader(title: "Usage History")
                card {
                    VStack(alignment: .leading, spacing: 8) {
                        ZStack {
                            StatsHistoryChart(values: model.cpuHistory, maxValue: 100, color: StatsTheme.chartBlue)
                            if model.cpuHistory.count < 2 {
                                Text("Collecting samples…")
                                    .font(.system(size: 10))
                                    .foregroundStyle(Color.secondary)
                            }
                        }
                        if !model.perCore.isEmpty {
                            CoreBars(perCore: model.perCore)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                SectionHeader(title: "Details")
                card {
                    VStack(alignment: .leading, spacing: 4.5) {
                        DetailRow(title: "System:", value: pct(model.systemPct), dotColor: StatsTheme.red)
                        DetailRow(title: "User:", value: pct(model.userPct), dotColor: StatsTheme.blue)
                        DetailRow(title: "Idle:", value: pct(model.idlePct), dotColor: StatsTheme.gray)
                        ForEach(model.cpuLevels) { level in
                            DetailRow(
                                title: "\(level.name) cores:",
                                value: "\(level.logicalCores)",
                                dotColor: StatsTheme.cpuLevelColor(index: level.index)
                            )
                        }
                        DetailRow(title: "Uptime:", value: model.uptime)
                    }
                }
            }

            statsTabFooterButton(
                title: "Open Activity Monitor",
                symbol: "gauge.with.dots.needle.67percent"
            ) {
                openActivityMonitor()
            }
        }
    }

    private var memoryContent: some View {
        let usedFraction = model.memTotal > 0 ? Double(model.memUsed) / Double(model.memTotal) : 0
        return VStack(alignment: .leading, spacing: 10) {
            windowTitleHeader(
                title: "Memory Usage",
                symbol: "memorychip"
            )

            card {
                HStack(alignment: .center, spacing: 16) {
                    MemoryUsageGauge(fraction: usedFraction)
                        .frame(width: 90, height: 72)
                    SegmentedRing(
                        segments: [
                            (Double(model.memApp) / Double(model.memTotal), StatsTheme.blue),
                            (Double(model.memWired) / Double(model.memTotal), StatsTheme.orange),
                            (Double(model.memCompressed) / Double(model.memTotal), StatsTheme.pink)
                        ],
                        centerText: pct(usedFraction * 100),
                        size: 72,
                        lineWidth: 8
                    )
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
            }

            VStack(alignment: .leading, spacing: 5) {
                SectionHeader(title: "Usage History")
                card {
                    ZStack {
                        StatsHistoryChart(values: model.memHistory, maxValue: 100, color: StatsTheme.chartBlue)
                        if model.memHistory.count < 2 {
                            Text("Collecting samples…")
                                .font(.system(size: 10))
                                .foregroundStyle(Color.secondary)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                SectionHeader(title: "Details")
                card {
                    VStack(alignment: .leading, spacing: 4.5) {
                        DetailRow(title: "Used:", value: MemoryFormatter.format(bytes: model.memUsed))
                        stackedMemoryBar(total: Double(model.memTotal))
                            .padding(.vertical, 2)
                        DetailRow(title: "App:", value: MemoryFormatter.format(bytes: model.memApp), dotColor: StatsTheme.blue)
                        DetailRow(title: "Wired:", value: MemoryFormatter.format(bytes: model.memWired), dotColor: StatsTheme.orange)
                        DetailRow(
                            title: "Compressed:",
                            value: MemoryFormatter.format(bytes: model.memCompressed),
                            dotColor: StatsTheme.pink
                        )
                        DetailRow(title: "Cached:", value: MemoryFormatter.format(bytes: model.memCached))
                        DetailRow(title: "Free:", value: MemoryFormatter.format(bytes: model.memFree), dotColor: StatsTheme.gray)
                        DetailRow(
                            title: "Swap:",
                            value: model.swapUsed > 0 ? MemoryFormatter.format(bytes: model.swapUsed) : "None",
                            dotColor: StatsTheme.yellow
                        )
                    }
                }
            }


            statsTabFooterButton(
                title: "Open Activity Monitor",
                symbol: "waveform.path.ecg"
            ) {
                openActivityMonitor()
            }
        }
    }

    private var gpuContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            windowTitleHeader(title: "GPU Usage", symbol: "cube.transparent")

            card {
                HStack(spacing: 16) {
                    SegmentedRing(
                        segments: [
                            (model.gpu.deviceUtilization / 100, StatsTheme.pink)
                        ],
                        centerText: pct(model.gpu.deviceUtilization),
                        size: 78,
                        lineWidth: 8.5
                    )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.gpu.deviceName.isEmpty ? "GPU" : model.gpu.deviceName)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if model.gpu.coreCount > 0 {
                            Text("\(model.gpu.coreCount) cores")
                                .font(.system(size: 10))
                                .foregroundStyle(Color.secondary)
                        }
                        Text("In use: \(model.gpu.memoryUsedFormatted)")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 3)
            }

            VStack(alignment: .leading, spacing: 5) {
                SectionHeader(title: "Usage History")
                card {
                    VStack(alignment: .leading, spacing: 8) {
                        ZStack {
                            StatsHistoryChart(values: model.gpuHistory, maxValue: 100, color: StatsTheme.pink)
                            if model.gpuHistory.count < 2 {
                                Text("Collecting samples…")
                                    .font(.system(size: 10))
                                    .foregroundStyle(Color.secondary)
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                SectionHeader(title: "Details")
                card {
                    VStack(alignment: .leading, spacing: 4.5) {
                        DetailRow(
                            title: "Utilization:",
                            value: pct(model.gpu.deviceUtilization),
                            dotColor: StatsTheme.pink
                        )
                        DetailRow(
                            title: "Renderer:",
                            value: pct(model.gpu.rendererUtilization),
                            dotColor: StatsTheme.pink
                        )
                        DetailRow(
                            title: "Tiler:",
                            value: pct(model.gpu.tilerUtilization),
                            dotColor: StatsTheme.pink
                        )
                        DetailRow(
                            title: "Memory in use:",
                            value: model.gpu.memoryUsedFormatted,
                            dotColor: StatsTheme.blue
                        )
                        if model.gpu.allocatedBytes > 0 {
                            DetailRow(
                                title: "Allocated:",
                                value: model.gpu.allocatedFormatted,
                                dotColor: StatsTheme.blue
                            )
                        }
                        if model.gpu.coreCount > 0 {
                            DetailRow(title: "Cores:", value: "\(model.gpu.coreCount)")
                        }
                        if !model.gpu.deviceName.isEmpty {
                            DetailRow(title: "Device:", value: model.gpu.deviceName)
                        }
                    }
                }
            }

            if !model.gpu.isAvailable {
                Text("GPU telemetry unavailable on this Mac")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.secondary)
            }

            statsTabFooterButton(
                title: "Open Activity Monitor",
                symbol: "gauge.with.dots.needle.67percent"
            ) {
                openActivityMonitor()
            }
        }
    }

    private static let batteryDetailRowCount = 7
    private static let batteryDetailsHeight: CGFloat = detailsHeight(rows: batteryDetailRowCount)

    static func detailsHeight(rows: Int) -> CGFloat {
        CGFloat(rows) * 18 + CGFloat(max(0, rows - 1)) * 4.5
    }

    static func batteryRowCount(_ battery: BatterySnapshot) -> Int {
        batteryDetailRowCount + (battery.maxCapacityMAh == nil ? 0 : 1) + (battery.designCapacityMAh == nil ? 0 : 1)
    }

    private var batteryContent: some View {
        Group {
            if let battery = model.battery {
                batteryLayout(battery)
            } else if model.isBatteryLoading || HardwareCapabilities.hasBattery {
                batteryLoadingLayout
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    windowTitleHeader(title: "Battery Status", symbol: "batteryblock.slash")
                    card {
                        HStack(spacing: 9) {
                            Image(systemName: "batteryblock.slash")
                                .font(.system(size: 20))
                                .foregroundStyle(Color.secondary)
                            Text("No battery detected")
                                .font(.system(size: 12))
                                .foregroundStyle(Color.secondary)
                            Spacer()
                        }
                        .frame(minHeight: 56)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func batteryLayout(_ battery: BatterySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            windowTitleHeader(
                title: "Battery Status",
                symbol: battery.isCharging ? "bolt.fill" : "battery.100"
            )

            card {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center, spacing: 10) {
                        Image(systemName: BatteryDetailSampler.menuBarSymbolName(
                            percent: battery.percent,
                            charging: battery.isCharging
                        ))
                            .font(.system(size: 28))
                            .foregroundStyle(Color.primary)
                        Text("\(battery.percent)%")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(Color.primary)
                        Spacer()
                    }
                    Text("Power Source: \(battery.isACPower ? "Power Adapter" : "Battery")")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.secondary)
                    Text(batterySecondaryLine(battery) ?? " ")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.secondary)
                }
                .padding(.vertical, 2)
            }

            if canToggleLowPowerMode {
                lowPowerModeCard
            }

            VStack(alignment: .leading, spacing: 5) {
                SectionHeader(title: "Details")
                card {
                    VStack(alignment: .leading, spacing: 4.5) {
                        let showFlow = battery.isCharging || !battery.isACPower
                        DetailRow(title: "Power:", value: showFlow ? battery.powerW.map { String(format: "%.1f W", $0) } ?? "—" : "—")
                        DetailRow(
                            title: "Amperage:",
                            value: showFlow ? battery.amperageMA.map { String(format: "%+.0f mA", Double($0)) } ?? "—" : "—",
                            dotColor: StatsTheme.orange
                        )
                        DetailRow(title: "Voltage:", value: battery.voltageMV.map { String(format: "%.2f V", Double($0) / 1000.0) } ?? "—")
                        DetailRow(
                            title: "Temperature:",
                            value: battery.tempC.map { String(format: "%.1f °C", $0) } ?? "—",
                            dotColor: (battery.tempC ?? 0) > 35 ? StatsTheme.orange : StatsTheme.green
                        )
                        DetailRow(
                            title: "Charge:",
                            value: batteryChargeText(battery),
                            dotColor: StatsTheme.blue
                        )
                        DetailRow(title: "Cycle Count:", value: battery.cycleCount.map { "\($0)" } ?? "—")
                        DetailRow(title: "Max Capacity:", value: battery.healthPercent.map { "\($0)%" } ?? "—")
                        if let full = battery.maxCapacityMAh {
                            DetailRow(title: "Full Charge:", value: "\(full) mAh")
                        }
                        if let design = battery.designCapacityMAh {
                            DetailRow(title: "Design Capacity:", value: "\(design) mAh")
                        }
                    }
                    .frame(height: Self.detailsHeight(rows: Self.batteryRowCount(battery)), alignment: .top)
                }
            }

            energyUseSection

            statsTabFooterButton(
                title: "Open Battery Settings",
                symbol: "batteryblock"
            ) {
                openBatterySettings()
            }
        }
    }

    private var energyUseSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            SectionHeader(title: drain.hasReading
                ? "Energy Use · \(BatteryDrainLedger.coverageText(drain.coveredSeconds))"
                : "Energy Use")
            card {
                if drain.entries.isEmpty {
                    HStack(spacing: 8) {
                        if drain.hasReading {
                            Image(systemName: "leaf")
                                .font(.system(size: 11))
                                .foregroundStyle(StatsTheme.green)
                            Text("No app is using much energy.")
                        } else {
                            ProgressView().controlSize(.mini)
                            Text("Measuring app energy use…")
                        }
                        Spacer()
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(Color.secondary)
                    .frame(height: 20)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(drain.entries.prefix(5)) { entry in
                            energyRow(entry)
                        }
                    }
                }
            }
        }
        .task {
            while !Task.isCancelled {
                drain.refreshIfStale()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
    }

    private func energyRow(_ entry: BatteryDrainEntry) -> some View {
        HStack(spacing: 7) {
            AppIconView(bundleId: entry.bundleId, pid: entry.mainPids.first, url: entry.bundleURL, size: 16)
            Text(entry.name)
                .font(.system(size: 11))
                .foregroundStyle(Color.primary.opacity(0.85))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 6)
            Text(entry.averageWatts.map(BatteryDrainLedger.wattsText) ?? pct(entry.share * 100))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(entry.share >= 0.4 ? StatsTheme.orange : Color.primary)
                .help(entry.averageWatts == nil
                    ? "Share of CPU time used by apps"
                    : "Average power, \(pct(entry.share * 100)) of app energy use")
            Button {
                quitDrainEntry(entry)
            } label: {
                Group {
                    if drain.quittingIDs.contains(entry.id) {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.secondary)
                    }
                }
                .frame(width: 16, height: 16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(drain.quittingIDs.contains(entry.id))
            .help("Quit \(entry.name)")
            .accessibilityLabel("Quit \(entry.name)")
        }
        .frame(height: 20)
    }

    private func quitDrainEntry(_ entry: BatteryDrainEntry) {
        guard !drain.quittingIDs.contains(entry.id) else { return }
        Task { @MainActor in
            let succeeded = await drain.quit(entry)
            model.toast(succeeded ? "Quit \(entry.name)" : "\(entry.name) didn't quit", isError: !succeeded)
        }
    }

    private var batteryLoadingLayout: some View {
        VStack(alignment: .leading, spacing: 10) {
            windowTitleHeader(title: "Battery Status", symbol: "battery.100")

            card {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .center, spacing: 10) {
                        TimelineView(.periodic(from: .now, by: 0.4)) { context in
                            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                            let level = Int(phase * 4)
                            Image(systemName: ["battery.0", "battery.25", "battery.50", "battery.75", "battery.100"][min(level, 4)])
                                .font(.system(size: 28))
                                .foregroundStyle(Color.secondary)
                        }
                        Text("Reading battery…")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Color.secondary)
                        Spacer()
                    }
                    Text("Power Source: Battery")
                        .font(.system(size: 11))
                        .redacted(reason: .placeholder)
                    Text("Time remaining")
                        .font(.system(size: 11))
                        .redacted(reason: .placeholder)
                }
                .padding(.vertical, 2)
            }

            if canToggleLowPowerMode {
                lowPowerModeCard
            }

            VStack(alignment: .leading, spacing: 5) {
                SectionHeader(title: "Details")
                card {
                    VStack(alignment: .leading, spacing: 4.5) {
                        ForEach(["Power:", "Amperage:", "Voltage:", "Temperature:", "Charge:", "Cycle Count:", "Max Capacity:"], id: \.self) { title in
                            DetailRow(title: title, value: "00.0 W")
                                .redacted(reason: .placeholder)
                        }
                    }
                    .frame(height: Self.batteryDetailsHeight, alignment: .top)
                }
            }

            statsTabFooterButton(
                title: "Open Battery Settings",
                symbol: "batteryblock"
            ) {
                openBatterySettings()
            }
        }
    }

    private var lowPowerModeCard: some View {
        card {
            Button {
                model.toggleLowPowerMode()
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: model.isLowPowerMode ? "leaf.fill" : "leaf")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(model.isLowPowerMode ? StatsTheme.yellow : Color.secondary)
                        .frame(width: 18)

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Low Power Mode")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.primary)
                        Text(model.isLowPowerMode ? "Reduces energy usage" : "Standard power")
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color.secondary)
                    }

                    Spacer(minLength: 6)

                    if model.isUpdatingLowPowerMode {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        SettingsSwitchIndicator(isOn: model.isLowPowerMode)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.isUpdatingLowPowerMode)
            .accessibilityLabel("Low Power Mode")
            .accessibilityValue(model.isLowPowerMode ? "On" : "Off")
        }
    }

    private func batterySecondaryLine(_ battery: BatterySnapshot) -> String? {
        if battery.isACPower, let limit = battery.chargingLimitPercent {
            return "\(battery.percent >= limit ? "Charged to" : "Charging to") \(limit)% Limit"
        }
        return batteryNativeTimeText(battery)
    }

    private func batteryChargeText(_ battery: BatterySnapshot) -> String {
        guard let charge = battery.chargeMAh, let design = battery.designCapacityMAh, design > 0 else { return "—" }
        return "\(charge) / \(design) mAh"
    }

    private func batteryNativeTimeText(_ battery: BatterySnapshot) -> String? {
        if battery.isCharging {
            return BatteryDetailSampler.formatDuration(minutes: battery.timeToFullMin ?? 0)
                .map { "Time to Full: \($0)" }
        }
        if !battery.isACPower {
            return BatteryDetailSampler.formatDuration(minutes: battery.timeToEmptyMin ?? 0)
                .map { "Remaining: \($0)" }
        }
        return nil
    }

    private func stackedMemoryBar(total: Double) -> some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            HStack(spacing: 1.5) {
                segment(width: total > 0 ? width * Double(model.memApp) / total : 0, color: StatsTheme.blue)
                segment(width: total > 0 ? width * Double(model.memWired) / total : 0, color: StatsTheme.orange)
                segment(width: total > 0 ? width * Double(model.memCompressed) / total : 0, color: StatsTheme.pink)
            }
        }
        .frame(height: 7)
    }

    private func segment(width: CGFloat, color: Color) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(color)
            .frame(width: max(0, width))
    }
}

@MainActor
final class StatsDetailController {
    static let shared = StatsDetailController()

    private var window: ArrowPopoverWindow?
    private var model: StatsDetailModel?
    private var hostView: NSHostingView<StatsDetailView>?
    private var heightObserver: AnyCancellable?
    private var localMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var lastCloseTimestamp: Date = .distantPast
    private var lastClosedMode: StatsDetailModel.Mode?
    private var frontmostAtShow: NSRunningApplication?
    private weak var currentAnchorButton: NSStatusBarButton?
    private var anchorScreen: NSScreen?
    private var isSwitchingWindow = false

    private init() {}

    var isVisible: Bool { window?.isVisible ?? false }

    func isAnchored(to button: NSStatusBarButton) -> Bool {
        isVisible && currentAnchorButton === button
    }

    func refreshIntervalChanged() {
        guard isVisible else { return }
        model?.restartLoop()
    }

    func toggle(from button: NSStatusBarButton, mode: StatsDetailModel.Mode, anchorScreenX: CGFloat? = nil) {
        if isVisible {
            if model?.mode == mode && currentAnchorButton == button {

                closeAndReset()
            } else {

                switchTo(button: button, mode: mode, anchorScreenX: anchorScreenX)
            }
        } else {

            if lastClosedMode == mode && Date().timeIntervalSince(lastCloseTimestamp) < 0.25 {
                lastClosedMode = nil
                return
            }
            show(from: button, mode: mode, anchorScreenX: anchorScreenX)
        }
    }

    private func switchTo(button: NSStatusBarButton, mode: StatsDetailModel.Mode, anchorScreenX: CGFloat?) {
        isSwitchingWindow = true

        if let obs = resignObserver {
            NotificationCenter.default.removeObserver(obs)
            resignObserver = nil
        }
        removeMonitors()
        heightObserver = nil
        window?.orderOut(nil)
        model?.stop()
        currentAnchorButton = nil
        lastClosedMode = nil
        isSwitchingWindow = false

        show(from: button, mode: mode, anchorScreenX: anchorScreenX)
    }

    private func closeAndReset() {
        isSwitchingWindow = false
        lastCloseTimestamp = Date()
        lastClosedMode = model?.mode
        window?.orderOut(nil)
        model?.stop()
        heightObserver = nil
        currentAnchorButton = nil
        removeMonitors()
        if let obs = resignObserver {
            NotificationCenter.default.removeObserver(obs)
            resignObserver = nil
        }
        restoreFrontmost()
    }

    func show(from button: NSStatusBarButton, mode: StatsDetailModel.Mode, anchorScreenX: CGFloat? = nil) {
        guard let buttonWindow = button.window else { return }
        StatusItemController.shared?.closePopover()
        lastClosedMode = nil
        currentAnchorButton = button
        anchorScreen = button.window?.screen ?? NSScreen.main

        let model = self.model ?? StatsDetailModel()
        model.mode = mode
        self.model = model
        model.maxContentHeight = max(240, (anchorScreen?.visibleFrame.height ?? 800) - 140)
        model.start()

        let hostView = NSHostingView(rootView: StatsDetailView(model: model))
        self.hostView = hostView

        let win: ArrowPopoverWindow
        if let existing = window {
            win = existing
        } else {
            win = ArrowPopoverWindow()
            window = win
        }
        win.contentView = hostView

        let size = hostView.fittingSize
        win.setContentSize(size)

        let buttonScreenRect = buttonWindow.convertToScreen(button.bounds)
        let targetMidX = anchorScreenX ?? buttonScreenRect.midX
        var originX = targetMidX - size.width / 2
        if let screen = buttonWindow.screen ?? NSScreen.main {
            originX = max(screen.visibleFrame.minX + 4,
                          min(originX, screen.visibleFrame.maxX - size.width - 4))
        }

        let originY = buttonScreenRect.minY - size.height - 2
        model.arrowX = targetMidX - originX
        win.setFrame(NSRect(x: originX, y: originY, width: size.width, height: size.height), display: true)
        win.prepareForDisplay()

        if let obs = resignObserver {
            NotificationCenter.default.removeObserver(obs)
            resignObserver = nil
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: win,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isSwitchingWindow, self.isVisible else { return }

                let mouseLoc = NSEvent.mouseLocation
                if StatusItemController.shared?.isOnStatusButton(mouseLoc) == true {
                    return
                }
                self.close()
            }
        }

        heightObserver = model.$contentHeight
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.resizeToFit()
                }
            }

        frontmostAtShow = NSWorkspace.shared.frontmostApplication
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        installMonitors()
    }

    private func resizeToFit() {
        guard isVisible, let win = window, let hostView else { return }
        let size = hostView.fittingSize
        guard size.height > 1 else { return }
        var frame = win.frame
        guard abs(frame.height - size.height) > 0.5 || abs(frame.width - size.width) > 0.5 else {
            return
        }
        frame.origin.y -= (size.height - frame.height)
        frame.size = size
        let screen = anchorScreen ?? win.screen ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            frame.size.height = min(frame.size.height, visible.height)
            frame.origin.y = min(frame.origin.y, visible.maxY - frame.size.height)
            frame.origin.y = max(frame.origin.y, visible.minY)
        }
        win.setFrame(frame, display: win.isVisible, animate: false)
        win.invalidateShadow()
    }

    func close() {
        guard isVisible else { return }
        lastCloseTimestamp = Date()
        lastClosedMode = model?.mode
        window?.orderOut(nil)
        model?.stop()
        heightObserver = nil
        currentAnchorButton = nil
        removeMonitors()
        if let obs = resignObserver {
            NotificationCenter.default.removeObserver(obs)
            resignObserver = nil
        }
        restoreFrontmost()
    }

    private func restoreFrontmost() {
        guard NSApp.isActive,
              let prev = frontmostAtShow,
              prev != NSRunningApplication.current,
              !prev.isTerminated else {
            frontmostAtShow = nil
            return
        }
        frontmostAtShow = nil
        prev.activate(options: [])
    }

    private func installMonitors() {
        guard localMonitor == nil else { return }
        localMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown]
        ) { [weak self] event in
            guard let self, self.isVisible, event.keyCode == 53 else { return event }
            if QuickCleanMonitor.shared.confirmationShown {
                QuickCleanMonitor.shared.cancelClean()
                return nil
            }
            self.close()
            return nil
        }
    }

    private func removeMonitors() {
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
    }
}

extension StatsDetailView {
    private func rateChartMax(_ values: [Double]) -> Double {
        max(values.max() ?? 0, 1_000)
    }

    private func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    private func openSystemApp(_ bundleId: String, fallback: String) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: fallback))
        }
    }

    private func rateHistory(title: String, values: [Double], color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.secondary)
                Spacer()
                Text(RateFormatter.full(values.last ?? 0))
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
            }
            ZStack {
                StatsHistoryChart(values: values, maxValue: rateChartMax(values), color: color)
                if values.count < 2 {
                    Text("Collecting samples…")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.secondary)
                }
            }
        }
    }

    private func volumeRow(_ volume: DiskMonitor.Volume) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: volume.isInternal ? "internaldrive" : "externaldrive")
                    .font(.system(size: 10.5))
                    .foregroundStyle(QuitXTheme.accent)
                Text(volume.name)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                Text("\(bytes(volume.availableBytes)) free")
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.secondary)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3).fill(Color.primary.opacity(0.08))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(volume.usedFraction > 0.9 ? StatsTheme.red : StatsTheme.blue)
                        .frame(width: geometry.size.width * CGFloat(min(1, volume.usedFraction)))
                }
            }
            .frame(height: 6)
            Text("\(bytes(volume.usedBytes)) of \(bytes(volume.totalBytes)) used")
                .font(.system(size: 9.5))
                .foregroundStyle(Color.secondary)
        }
    }

    var diskContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            windowTitleHeader(title: "Disk", symbol: "internaldrive")

            VStack(alignment: .leading, spacing: 5) {
                SectionHeader(title: "Volumes")
                card {
                    VStack(alignment: .leading, spacing: 10) {
                        let volumes = model.disk.volumes.isEmpty ? [model.disk.startup].compactMap { $0 } : model.disk.volumes
                        if volumes.isEmpty {
                            Text("Reading volumes…")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.secondary)
                        }
                        ForEach(volumes) { volume in
                            volumeRow(volume)
                        }
                    }
                }
            }

            if model.disk.io != nil || !model.diskReadHistory.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    SectionHeader(title: "Activity")
                    card {
                        VStack(alignment: .leading, spacing: 8) {
                            rateHistory(title: "Read", values: model.diskReadHistory, color: StatsTheme.blue)
                            rateHistory(title: "Write", values: model.diskWriteHistory, color: StatsTheme.orange)
                        }
                    }
                }
            }

            statsTabFooterButton(title: "Open Disk Utility", symbol: "internaldrive") {
                openSystemApp("com.apple.DiskUtility", fallback: "/System/Applications/Utilities/Disk Utility.app")
            }
        }
    }

    private func temperatureColor(_ celsius: Double) -> Color {
        switch celsius {
        case ..<60: StatsTheme.green
        case ..<80: StatsTheme.orange
        default: StatsTheme.red
        }
    }

    static let sensorListMaxHeight: CGFloat = 180
    static let sensorListScrollerGap: CGFloat = 8
    static let sensorRowHeight: CGFloat = 22.5
    static let sensorGroupHeaderHeight: CGFloat = 20.5
    static let temperatureChartFloorC: Double = 20
    static let temperatureChartCeilingC: Double = 110

    static func sensorListHeight(groups: [SensorMonitor.Group]) -> CGFloat {
        let rows = groups.reduce(0) { $0 + $1.readings.count }
        let content = CGFloat(rows) * sensorRowHeight + CGFloat(groups.count) * sensorGroupHeaderHeight
        return min(sensorListMaxHeight, content)
    }

    static func sensorsFootnote(fans: [SMCReader.Fan]?) -> String {
        guard let fans, fans.isEmpty else { return "Read every 5 seconds." }
        return "Read every 5 seconds. This Mac has no fans."
    }

    private var temperatureUnit: QuitXConfig.TemperatureUnit { configStore.config.temperatureUnit }

    private func thermalColor(_ level: SensorMonitor.ThermalLevel) -> Color {
        switch level {
        case .normal: StatsTheme.green
        case .fair: StatsTheme.yellow
        case .serious: StatsTheme.orange
        case .critical: StatsTheme.red
        }
    }

    private func temperatureStat(title: String, celsius: Double?, caption: String?, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.secondary)
            Text(celsius.map { temperatureUnit.format($0) } ?? "—")
                .font(.system(size: 17, weight: .semibold).monospacedDigit())
                .foregroundStyle(celsius.map(temperatureColor) ?? Color.primary)
            if let caption {
                Text(caption)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var sensorSortButton: some View {
        let sort = configStore.config.sensorSort
        return Button {
            configStore.config.sensorSort = sort == .name ? .hottest : .name
            configStore.save()
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 8.5, weight: .semibold))
                Text(sort == .name ? "Name" : "Hottest")
                    .font(.system(size: 9.5, weight: .medium))
            }
            .foregroundStyle(Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(sort == .name ? "Sorted by name. Click to show the hottest first." : "Hottest first. Click to sort by name.")
        .accessibilityLabel("Sort sensors, currently by \(sort == .name ? "name" : "hottest first")")
    }

    var sensorsContent: some View {
        let sensors = model.sensors
        let groups = sensors.groups(sortedBy: configStore.config.sensorSort)
        let processor = sensors.cpuCelsius
        return VStack(alignment: .leading, spacing: 10) {
            windowTitleHeader(title: "Sensors", symbol: "thermometer.medium")

            card {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 14) {
                        if processor != nil {
                            temperatureStat(title: "Processor", celsius: processor, caption: "Average of the dies", alignment: .leading)
                        }
                        Spacer()
                        temperatureStat(
                            title: "Warmest",
                            celsius: sensors.hottest?.celsius,
                            caption: sensors.hottest.map(\.name) ?? " ",
                            alignment: processor == nil ? .leading : .trailing
                        )
                        if processor == nil {
                            Spacer()
                        }
                    }
                    Divider().opacity(0.5)
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Circle()
                            .fill(thermalColor(model.thermalLevel))
                            .frame(width: 7, height: 7)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Thermal state: \(model.thermalLevel.title)")
                                .font(.system(size: 10.5, weight: .semibold))
                                .lineLimit(1)
                            Text(model.thermalLevel.detail)
                                .font(.system(size: 9.5))
                                .foregroundStyle(Color.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                }
                .padding(.vertical, 2)
            }

            if sensors.primaryCelsius != nil {
                VStack(alignment: .leading, spacing: 5) {
                    SectionHeader(title: processor == nil ? "Temperature History" : "Processor History")
                    card {
                        VStack(alignment: .leading, spacing: 5) {
                            ZStack {
                                StatsHistoryChart(
                                    values: model.temperatureHistory.map { $0 - Self.temperatureChartFloorC },
                                    maxValue: Self.temperatureChartCeilingC - Self.temperatureChartFloorC,
                                    color: StatsTheme.orange
                                )
                                if model.temperatureHistory.count < 2 {
                                    Text("Collecting samples…")
                                        .font(.system(size: 10))
                                        .foregroundStyle(Color.secondary)
                                }
                            }
                            .frame(height: 44)
                            if let peak = model.temperatureHistory.max() {
                                Text("Peak \(temperatureUnit.format(peak)) while this window was open")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(Color.secondary)
                            }
                        }
                    }
                }
            }

            if let fans = sensors.fans, !fans.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    SectionHeader(title: "Fans")
                    card {
                        VStack(alignment: .leading, spacing: 4.5) {
                            ForEach(fans, id: \.index) { fan in
                                DetailRow(title: "Fan \(fan.index + 1)", value: "\(fan.rpm.formatted(.number.precision(.fractionLength(0)))) rpm")
                                    .help(fan.maximumRPM.map { "Up to \($0.formatted(.number.precision(.fractionLength(0)))) rpm" } ?? "")
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    SectionHeader(title: "All Sensors")
                    Spacer()
                    if !groups.isEmpty {
                        sensorSortButton
                            .padding(.trailing, 2)
                    }
                }
                card {
                    if groups.isEmpty {
                        Text(SensorMonitor.isAvailable ? "Reading sensors…" : "This Mac doesn't report temperature sensors to apps.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.secondary)
                    } else {
                        ScrollView(.vertical, showsIndicators: true) {
                            VStack(alignment: .leading, spacing: 4.5) {
                                ForEach(groups) { group in
                                    Text(group.kind.title)
                                        .font(.system(size: 9.5, weight: .semibold))
                                        .foregroundStyle(Color.secondary)
                                        .frame(height: 16, alignment: .bottom)
                                    ForEach(group.readings) { reading in
                                        DetailRow(
                                            title: reading.name,
                                            value: temperatureUnit.format(reading.celsius, decimals: 1),
                                            dotColor: temperatureColor(reading.celsius)
                                        )
                                        .help(reading.label)
                                    }
                                }
                            }
                            .padding(.trailing, Self.sensorListScrollerGap)
                            .slimOverlayScroller()
                        }
                        .frame(height: Self.sensorListHeight(groups: groups))
                    }
                }
            }

            Text(Self.sensorsFootnote(fans: sensors.fans))
                .font(.system(size: 9.5))
                .foregroundStyle(Color.secondary)

            statsTabFooterButton(title: "Open Activity Monitor", symbol: "waveform.path.ecg") {
                openActivityMonitor()
            }
        }
    }
}
