import AppKit
import Combine
import SwiftUI

@MainActor
final class StatusItemController: NSObject {
    static weak var shared: StatusItemController?
    static let popoverWidth: CGFloat = 330

    private struct StatStatusEntry {
        let stat: QuitXConfig.MenuBarStat
        let item: NSStatusItem
        var lastTitleKey: String?
        var visibilityObservation: NSKeyValueObservation?
    }

    static let mainAutosaveName = "\(QuitXConstants.primaryBundleId).main"

    private var statusItem: NSStatusItem
    private var keepAwakeItem: NSStatusItem?
    private var statStatusItems: [QuitXConfig.MenuBarStat: StatStatusEntry] = [:]
    private var isUpdatingStatVisibility = false
    private var window: ArrowPopoverWindow?
    private var hostingController: NSHostingController<AnyView>?
    private var globalEventMonitor: Any?
    private var resignAppObserver: NSObjectProtocol?
    private var localEventMonitor: Any?
    private var refreshTask: Task<Void, Never>?
    private var liveMonitoringTask: Task<Void, Never>?
    private var lastCloseTimestamp: Date = .distantPast
    private var lastClosedPortsOnly: Bool = false
    private var openTimestamp: Date = .distantPast
    private var workspaceObservers: [NSObjectProtocol] = []
    private var backgroundRefreshTask: Task<Void, Never>?
    private var liveTickCount = 0
    private var lastThrottled = false
    private var menuStatsTask: Task<Void, Never>?
    private var resignKeyObserver: NSObjectProtocol?
    private var updateObservers: Set<AnyCancellable> = []
    private var portConfigObserver: AnyCancellable?

    var isShown: Bool {
        window?.isVisible ?? false
    }

    override init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = Self.mainAutosaveName
        super.init()
        Self.shared = self

        configureButton()
        configureWindow()
        startEventMonitor()
        startWorkspaceObservers()
        observeUpdates()
        observePortSettings()
        QuickCleanMonitor.shared.onChange = { [weak self] in
            self?.updateMenuBarStats()
        }
    }

    private func observePortSettings() {
        portConfigObserver = ConfigStore.shared.$config
            .map { [$0.portsEnabled ? 1 : 0, $0.portsShowMenuBarCount ? 1 : 0, $0.portsRefreshSeconds, $0.portsIncludeUDP ? 1 : 0]}
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let ports = PortListViewModel.shared
                if ConfigStore.shared.config.portsEnabled {
                    ports.stopAutoRefresh()
                } else {
                    ports.clearWhenDisabled()
                }
                self.syncPortMonitoring()
                self.updateMenuBarPortCount(ConfigStore.shared.config.portsEnabled && ports.hasLoadedOnce ? ports.listenerCount : nil)
                self.updatePopoverSize()
            }
    }

    var isPortsTabActive: Bool {
        ConfigStore.shared.config.portsEnabled && AppListViewModel.shared.activeTab == .ports
    }

    func syncPortMonitoring() {
        let config = ConfigStore.shared.config
        let ports = PortListViewModel.shared
        guard config.portsEnabled else {
            ports.stopAutoRefresh()
            updateMenuBarPortCount(nil)
            return
        }
        if isShown && isPortsTabActive {
            ports.startAutoRefresh()
        } else if config.portsShowMenuBarCount {
            ports.startAutoRefresh(interval: config.portsRefreshSeconds)
        } else {
            ports.stopAutoRefresh()
        }
    }

    private var menuBarPortCount: Int?
    private var detailSampleTask: Task<Void, Never>?
    private var lastMenuBarSample: MenuBarSample?
    private var backgroundSampleTask: Task<Void, Never>?

    nonisolated static func needsFreshSample(_ sample: MenuBarSample?, config cfg: QuitXConfig) -> Bool {
        guard let sample else { return true }
        return (cfg.menuBarShowGpu && sample.gpu == nil)
            || (cfg.batteryMenuBarEnabled && sample.battery == nil)
            || (cfg.menuBarShowDisk && sample.disk == nil)
            || (cfg.menuBarShowSensors && sample.sensors == nil)
    }

    private func requestBackgroundSample(config cfg: QuitXConfig) {
        guard backgroundSampleTask == nil else { return }
        backgroundSampleTask = Task { @MainActor [weak self] in
            let sample = await Task.detached(priority: .userInitiated) {
                StatusItemController.sampleMenuBar(config: cfg)
            }.value
            guard let self else { return }
            self.backgroundSampleTask = nil
            guard !Task.isCancelled else { return }
            self.updateMenuBarStats(sample: sample)
        }
    }
    private var popoverResizeScheduled = false

    func updateMenuBarPortCount(_ count: Int?) {
        let config = ConfigStore.shared.config
        let visible = (config.portsEnabled && config.portsShowMenuBarCount) ? count : nil
        guard visible != menuBarPortCount || (visible != nil && statStatusItems[.ports] == nil) else { return }
        menuBarPortCount = visible
        updateMenuBarStats(sample: lastMenuBarSample)
    }

    static func showsPortCount(_ config: QuitXConfig, count: Int?) -> Bool {
        config.portsEnabled && config.portsShowMenuBarCount && count != nil
    }

    func scheduleUpdatePopoverSize() {
        guard !popoverResizeScheduled else { return }
        popoverResizeScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.popoverResizeScheduled = false
            self.updatePopoverSize()
        }
    }

    private func observeUpdates() {
        UpdateChecker.shared.$availableUpdate
            .map { $0 != nil }
            .combineLatest(UpdateDownloadService.shared.$state.map { state -> Bool in
                if case .ready = state { return true }
                return false
            })
            .map { $0 || $1 }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] show in
                self?.updateBadge(show: show)
            }
            .store(in: &updateObservers)
    }

    private func updateBadge(show: Bool) {
        guard let button = statusItem.button else { return }
        button.wantsLayer = true
        let name = "quitxUpdateDot"
        let existing = button.layer?.sublayers?.first { $0.name == name }
        guard show else {
            existing?.removeFromSuperlayer()
            button.setAccessibilityLabel(QuitXConstants.appName)
            button.toolTip = QuitXConstants.appName
            return
        }
        let dot = existing ?? CALayer()
        dot.name = name
        dot.backgroundColor = NSColor.systemRed.cgColor
        dot.borderColor = NSColor.windowBackgroundColor.cgColor
        dot.borderWidth = 1
        let size: CGFloat = 7
        dot.frame = CGRect(x: button.bounds.maxX - size - 2, y: button.bounds.maxY - size - 3, width: size, height: size)
        dot.cornerRadius = size / 2
        if existing == nil { button.layer?.addSublayer(dot) }
        button.setAccessibilityLabel("\(QuitXConstants.appName), update available")
        button.toolTip = "\(QuitXConstants.appName) — update available"
    }

    static func updateMenuTitle(availableVersion: String?, state: UpdateState) -> String? {
        switch state {
        case .ready(_, let version):
            return "Restart to Update to v\(version)"
        case .downloading, .extracting:
            return availableVersion.map { "Downloading v\($0)…" }
        default:
            return availableVersion.map { "Update to v\($0)…" }
        }
    }

    static var redDot: NSImage {
        let image = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            NSColor.systemRed.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        image.isTemplate = false
        return image
    }

    deinit {
        refreshTask?.cancel()
        liveMonitoringTask?.cancel()
        backgroundRefreshTask?.cancel()
        menuStatsTask?.cancel()
        NSStatusBar.system.removeStatusItem(statusItem)
        for entry in statStatusItems.values {
            entry.visibilityObservation?.invalidate()
            NSStatusBar.system.removeStatusItem(entry.item)
        }
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.forEach { center.removeObserver($0) }
        if let resignKeyObserver {
            NotificationCenter.default.removeObserver(resignKeyObserver)
        }
        if let resignAppObserver {
            NotificationCenter.default.removeObserver(resignAppObserver)
        }
        if let g = globalEventMonitor { NSEvent.removeMonitor(g) }
        if let l = localEventMonitor { NSEvent.removeMonitor(l) }
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }

        button.image = makeMenuBarIcon()
        button.imagePosition = .imageOnly
        button.toolTip = QuitXConstants.appName
        button.setAccessibilityLabel(QuitXConstants.appName)

        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        button.action = #selector(handleStatusItemClick(_:))
        button.target = self
    }

    private var cachedMenuBarIcon: NSImage?

    private func makeMenuBarIcon() -> NSImage {
        if let cached = cachedMenuBarIcon {
            return cached
        }
        let targetSize = NSSize(width: 18, height: 18)
        let icon = NSImage(size: targetSize)
        let path1x = Bundle.main.path(forResource: "status-icon", ofType: "png") ?? "Support/Icons/status-icon.png"
        let path2x = Bundle.main.path(forResource: "status-icon@2x", ofType: "png") ?? "Support/Icons/status-icon@2x.png"

        var reps: [NSImageRep] = []
        if FileManager.default.fileExists(atPath: path1x),
           let rep1 = NSImageRep(contentsOfFile: path1x) {
            rep1.size = targetSize
            reps.append(rep1)
        }
        if FileManager.default.fileExists(atPath: path2x),
           let rep2 = NSImageRep(contentsOfFile: path2x) {
            rep2.size = targetSize
            reps.append(rep2)
        }

        if !reps.isEmpty {
            reps.forEach { icon.addRepresentation($0) }
            icon.isTemplate = true
            cachedMenuBarIcon = icon
            return icon
        }

        let image = NSImage(size: targetSize)
        image.lockFocus()
        NSColor.black.setFill()
        let rounded = NSBezierPath(roundedRect: NSRect(x: 1, y: 1, width: 17, height: 17), xRadius: 4, yRadius: 4)
        rounded.fill()
        image.unlockFocus()
        image.isTemplate = true
        cachedMenuBarIcon = image
        return image
    }

    @MainActor
    private func configureWindow() {
        let rootView = AnyView(
            MainPopoverView()
                .environmentObject(ConfigStore.shared)
        )
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = []
        hosting.view.wantsLayer = true
        self.hostingController = hosting

        let win = ArrowPopoverWindow(level: .popUpMenu)
        win.contentViewController = hosting
        self.window = win

        resignKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: win,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isShown else { return }
                if Date().timeIntervalSince(self.openTimestamp) < 0.25 {
                    if !NSApp.isActive {
                        NSApp.activate(ignoringOtherApps: true)
                    }
                    self.window?.makeKeyAndOrderFront(nil)
                    return
                }
                self.closePopover()
            }
        }

        updatePopoverSize()

        Task { @MainActor [weak self] in
            await AppListViewModel.shared.refresh()
            self?.updatePopoverSize()
        }
    }

    @MainActor
    func updatePopoverSize() {
        let vm = AppListViewModel.shared
        let config = ConfigStore.shared.config
        let showsTabBar = config.portsEnabled && !config.portsShowMenuBarCount && !vm.isPortsOnly
        let tabBarHeight: CGFloat = showsTabBar ? 29 : 0
        let count: Int
        let groupHeaders: Int
        if isPortsTabActive {
            let ports = PortListViewModel.shared
            count = ports.hasLoadedOnce ? ports.visibleCount : 0
            groupHeaders = ports.hasLoadedOnce ? ports.visibleGroupCount : 0
        } else {
            count = vm.filteredApps.count
            groupHeaders = 0
        }
        let calculated: CGFloat
        if count == 0 {
            calculated = 175 + tabBarHeight
        } else {
            let baseHeight: CGFloat = 94 + tabBarHeight
            let rowHeight: CGFloat = 27
            calculated = baseHeight + (CGFloat(count) * rowHeight) + CGFloat(groupHeaders) * 17
        }

        let minPopoverHeight: CGFloat = 220
        let effectiveCalculated = max(calculated, minPopoverHeight)
        let arrowHeight: CGFloat = 12
        let anchorButton = (AppListViewModel.shared.isPortsOnly ? statStatusItems[.ports]?.item.button : nil) ?? statusItem.button
        let screen = anchorButton?.window?.screen ?? NSScreen.main
        let screenHeight = screen?.visibleFrame.height ?? 800
        let maximumHeight = max(100, screenHeight - 48)
        let targetHeight = min(maximumHeight, effectiveCalculated)
        let needsScrolling = calculated > maximumHeight
        if AppListViewModel.shared.listNeedsScrolling != needsScrolling {
            AppListViewModel.shared.listNeedsScrolling = needsScrolling
        }

        let totalHeight = targetHeight + arrowHeight
        let newSize = NSSize(width: Self.popoverWidth, height: totalHeight)
        guard let win = window else { return }

        var frame = win.frame
        frame.size = newSize

        var originX = frame.origin.x
        var originY = frame.origin.y
        var arrowX: CGFloat? = nil

        if let button = anchorButton, let btnWindow = button.window {
            let buttonScreenRect = btnWindow.convertToScreen(button.bounds)
            let anchorX = buttonScreenRect.midX
            originX = anchorX - (newSize.width / 2)
            originY = buttonScreenRect.minY - totalHeight - 2

            if let scr = screen {
                let screenMinX = scr.visibleFrame.minX
                let screenMaxX = scr.visibleFrame.maxX
                originX = max(screenMinX + 4, min(originX, screenMaxX - newSize.width - 4))
            }
            arrowX = anchorX - originX
        } else if let scr = screen ?? NSScreen.main {
            originX = scr.visibleFrame.midX - (newSize.width / 2)
            originY = scr.visibleFrame.maxY - totalHeight - 2
        }

        frame.origin = NSPoint(x: originX, y: originY)
        frame = frame.integral
        if AppListViewModel.shared.popoverArrowX != arrowX {
            AppListViewModel.shared.popoverArrowX = arrowX
        }
        guard frame != win.frame else { return }
        win.setFrame(frame, display: win.isVisible, animate: false)
        win.invalidateShadow()
    }

    private func startWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification
        ]
        workspaceObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.scheduleBackgroundRefresh() }
            }
        }
    }

    private func scheduleBackgroundRefresh() {
        guard isShown else { return }
        backgroundRefreshTask?.cancel()
        backgroundRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled, let self else { return }
            await AppListViewModel.shared.refresh()
            guard !Task.isCancelled else { return }
            self.updatePopoverSize()
        }
    }

    @objc private func handleStatusItemClick(_ sender: Any?) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }

        if event.type == .rightMouseDown || event.type == .rightMouseUp {
            showContextMenu()
            return
        }

        let wasShowingPorts = (isShown && AppListViewModel.shared.isPortsOnly)
            || (lastClosedPortsOnly && Date().timeIntervalSince(lastCloseTimestamp) < 0.25)

        if wasShowingPorts {
            lastClosedPortsOnly = false
            showPopover(tab: .apps)
        } else {
            togglePopover(tab: .apps)
        }
    }

    func closePopover() {
        AppListViewModel.shared.cancelConfirmQuitAll()
        AppListViewModel.shared.cancelIndividualAction()
        PortListViewModel.shared.pendingKillConfirmation = nil
        if isShown {
            lastCloseTimestamp = Date()
            lastClosedPortsOnly = AppListViewModel.shared.isPortsOnly
        }
        stopLiveMonitoring()
        removeOutsideClickMonitor()
        window?.orderOut(nil)
        syncPortMonitoring()
    }

    @MainActor
    func showPopover(tab: PopoverTab = .apps) {
        lastCloseTimestamp = .distantPast
        lastClosedPortsOnly = false
        if !isShown {
            togglePopover(tab: tab)
        } else {
            AppListViewModel.shared.open(tab)
            openTimestamp = Date()
            if !NSApp.isActive {
                NSApp.activate(ignoringOtherApps: true)
            }
            window?.makeKeyAndOrderFront(nil)
        }
    }

    @MainActor
    func togglePopover(tab: PopoverTab = .apps) {
        if isShown {
            closePopover()
        } else {
            if Date().timeIntervalSince(lastCloseTimestamp) < 0.25 {
                return
            }
            StatsDetailController.shared.close()
            AppListViewModel.shared.open(tab)
            guard let win = window else { return }
            openTimestamp = Date()
            updatePopoverSize()
            win.prepareForDisplay()
            if !NSApp.isActive {
                NSApp.activate(ignoringOtherApps: true)
            }
            win.makeKeyAndOrderFront(nil)
            win.makeFirstResponder(nil)
            AppListViewModel.shared.syncOptionKey()
            refreshVisibleApps()
            installOutsideClickMonitor()
            startLiveMonitoring()
            if isPortsTabActive { PortListViewModel.shared.randomizeQuote() }
            syncPortMonitoring()
        }
    }

    private func refreshVisibleApps() {
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            await AppListViewModel.shared.refresh()
            guard !Task.isCancelled, let self else { return }
            self.updateMenuBarStats()
            self.updatePopoverSize()
        }
    }

    private func startLiveMonitoring() {
        liveMonitoringTask?.cancel()
        liveMonitoringTask = Task { @MainActor [weak self] in
            while let self = self, self.isShown {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard !Task.isCancelled, self.isShown else { break }
                let throttled = BatterySaver.isLowPowerMode
                if throttled != self.lastThrottled {
                    self.liveTickCount = 0
                    self.lastThrottled = throttled
                }
                self.liveTickCount += 1
                let skip = throttled && self.liveTickCount % 5 != 0
                if !skip {
                    if !self.isPortsTabActive {
                        await AppListViewModel.shared.updateLiveStats()
                    }
                    self.updatePopoverSize()
                }
            }
        }
    }

    private static var attachmentCache: [String: NSTextAttachment] = [:]

    private static func menuBarAttachment(symbolNames: [String]) -> NSTextAttachment? {
        for name in symbolNames {
            if let cached = attachmentCache[name] {
                return cached
            }
            guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { continue }
            let configuration = NSImage.SymbolConfiguration(pointSize: 11, weight: .regular)
            let sized = image.withSymbolConfiguration(configuration) ?? image
            sized.isTemplate = true
            let attachment = NSTextAttachment()
            attachment.image = sized
            let size = sized.size
            attachment.bounds = NSRect(x: 0, y: -2, width: size.width, height: size.height)
            attachmentCache[name] = attachment
            return attachment
        }
        return nil
    }

    private static func statSegmentTitle(
        symbolNames: [String],
        fallback: String,
        text: String,
        style: QuitXConfig.MenuBarStatStyle
    ) -> NSAttributedString {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.menuBarFont(ofSize: 0),
            .foregroundColor: NSColor.labelColor
        ]
        let result = NSMutableAttributedString()
        if style == .icon, let attachment = menuBarAttachment(symbolNames: symbolNames) {
            result.append(NSAttributedString(attachment: attachment))
            result.append(NSAttributedString(string: " \(text)", attributes: attributes))
        } else {
            result.append(NSAttributedString(string: "\(fallback) \(text)", attributes: attributes))
        }
        return result
    }

    var statsButtons: [NSStatusBarButton] {
        statStatusItems.values.compactMap(\.item.button)
    }

    var statusBarButton: NSStatusBarButton? {
        statusItem.button
    }

    static func autosaveName(for stat: QuitXConfig.MenuBarStat) -> String {
        "\(QuitXConstants.primaryBundleId).stat.\(stat.rawValue)"
    }

    struct MenuBarSample: Sendable {
        let cpu: Double
        let memoryUsed: UInt64
        let battery: BatteryMenuBarSnapshot?
        let gpu: GpuUsageService.Snapshot?
        var disk: DiskMonitor.Snapshot? = nil
        var sensors: SensorMonitor.Snapshot? = nil
    }

    nonisolated static func sampleMenuBar(config cfg: QuitXConfig, cpu: Double? = nil, memoryUsed: UInt64? = nil) -> MenuBarSample {
        let powerSources = cfg.batteryMenuBarEnabled ? BatterySaver.currentDescriptions() : nil
        return MenuBarSample(
            cpu: cpu ?? SystemUsage.cpuPercent(consumer: "menuBar"),
            memoryUsed: memoryUsed ?? SystemUsage.memoryUsedBytes(),
            battery: cfg.batteryMenuBarEnabled
                ? BatteryDetailSampler.menuBarSnapshot(descriptions: powerSources)
                : nil,
            gpu: cfg.menuBarShowGpu ? GpuUsageService.snapshot() : nil,
            disk: cfg.menuBarShowDisk ? DiskMonitor.snapshot(consumer: "menuBar", includeVolumes: false) : nil,
            sensors: cfg.menuBarShowSensors ? SensorMonitor.snapshot() : nil
        )
    }

    static func statTitle(
        for stat: QuitXConfig.MenuBarStat,
        config cfg: QuitXConfig,
        sample: MenuBarSample?,
        portCount: Int?,
        cleanupBytes: Int64?
    ) -> (title: NSAttributedString, key: String)? {
        let statsOn = cfg.menuBarStatsEnabled
        let style = cfg.menuBarStatStyle

        switch stat {
        case .cpu:
            guard statsOn, cfg.menuBarShowCpu else { return nil }
            let text = BatterySaver.percentText(sample?.cpu ?? 0)
            let title = statSegmentTitle(symbolNames: ["cpu"], fallback: "CPU", text: text, style: style)
            return (title, "\(style.rawValue)|\(text)")

        case .memory:
            guard statsOn, cfg.menuBarShowMemory else { return nil }
            let text = BatterySaver.compactMemoryText(bytes: sample?.memoryUsed ?? 0, unit: cfg.menuBarMemoryUnit)
            let title = statSegmentTitle(symbolNames: ["memorychip", "internaldrive"], fallback: "MEM", text: text, style: style)
            return (title, "\(style.rawValue)|\(cfg.menuBarMemoryUnit.rawValue)|\(text)")

        case .gpu:
            guard statsOn, cfg.menuBarShowGpu, let gpu = sample?.gpu else { return nil }
            let text = BatterySaver.percentText(gpu.deviceUtilization)
            let title = statSegmentTitle(symbolNames: ["cube.transparent", "square.grid.2x2"], fallback: "GPU", text: text, style: style)
            return (title, "\(style.rawValue)|\(text)")

        case .battery:
            guard statsOn, cfg.batteryMenuBarEnabled, let battery = sample?.battery else { return nil }
            let batterySymbols: [String]
            if battery.isCharging {
                batterySymbols = [
                    BatteryDetailSampler.menuBarSymbolName(percent: battery.percent, charging: true),
                    "bolt.fill"
                ]
            } else if battery.isACPower {
                batterySymbols = ["powercord", "power.plug"]
            } else {
                batterySymbols = [
                    BatteryDetailSampler.menuBarSymbolName(percent: battery.percent, charging: false)
                ]
            }
            let title = statSegmentTitle(
                symbolNames: batterySymbols,
                fallback: battery.isACPower && !battery.isCharging ? "AC" : "BAT",
                text: "\(battery.percent)%",
                style: style
            )
            return (title, "\(style.rawValue)|\(battery.percent)|\(battery.isCharging)|\(battery.isACPower)")

        case .ports:
            guard showsPortCount(cfg, count: portCount), let portCount else { return nil }
            let title = statSegmentTitle(symbolNames: ["network"], fallback: "PORTS", text: "\(portCount)", style: style)
            return (title, "\(style.rawValue)|\(portCount)")

        case .disk:
            guard statsOn, cfg.menuBarShowDisk, let volume = sample?.disk?.startup else { return nil }
            let text = diskFreeText(volume.availableBytes)
            let title = statSegmentTitle(symbolNames: ["internaldrive", "externaldrive"], fallback: "DISK", text: text, style: style)
            return (title, "\(style.rawValue)|\(text)")

        case .sensors:
            guard statsOn, cfg.menuBarShowSensors, let celsius = sample?.sensors?.primaryCelsius else { return nil }
            let text = cfg.temperatureUnit.compact(celsius)
            let title = statSegmentTitle(symbolNames: ["thermometer.medium", "thermometer"], fallback: "TEMP", text: text, style: style)
            return (title, "\(style.rawValue)|\(text)")

        case .cleanup:
            guard statsOn, cfg.menuBarShowCleanup else { return nil }
            let text = cleanupText(cleanupBytes)
            let title = statSegmentTitle(symbolNames: [QuickCleanService.symbolName, "trash"], fallback: "CLEAN", text: text, style: style)
            return (title, "\(style.rawValue)|\(text)")
        }
    }

    func updateMenuBarStats(sample providedSample: MenuBarSample? = nil) {
        let cfg = ConfigStore.shared.config.hardwareAdjusted
        let statsOn = cfg.menuBarStatsEnabled
        let portCount = Self.showsPortCount(cfg, count: menuBarPortCount) ? menuBarPortCount : nil
        guard statsOn || portCount != nil else {
            removeAllStatItems()
            return
        }

        let sample: MenuBarSample? = statsOn ? (providedSample ?? lastMenuBarSample) : nil
        if let sample { lastMenuBarSample = sample }
        if statsOn, providedSample == nil, Self.needsFreshSample(lastMenuBarSample, config: cfg) {
            requestBackgroundSample(config: cfg)
        }

        let showCleanup = statsOn && cfg.menuBarShowCleanup
        if showCleanup {
            QuickCleanMonitor.shared.refreshIfStale(maxAge: cfg.quickCleanBackgroundMaxAge)
        }
        let cleanupBytes = showCleanup ? QuickCleanMonitor.shared.reclaimableBytes : nil

        var resolved: [QuitXConfig.MenuBarStat: (title: NSAttributedString, key: String)] = [:]
        for stat in cfg.orderedMenuBarStats {
            if let rendered = Self.statTitle(
                for: stat,
                config: cfg,
                sample: sample,
                portCount: portCount,
                cleanupBytes: cleanupBytes
            ) {
                resolved[stat] = rendered
            }
        }

        for stat in Array(statStatusItems.keys) where resolved[stat] == nil {
            removeStatItem(stat)
        }

        guard !resolved.isEmpty else {
            StatsDetailController.shared.close()
            return
        }

        for stat in cfg.orderedMenuBarStats.reversed() {
            guard let rendered = resolved[stat] else { continue }
            let entry = ensureStatItem(for: stat)
            if entry.lastTitleKey != rendered.key {
                entry.item.button?.attributedTitle = rendered.title
                statStatusItems[stat]?.lastTitleKey = rendered.key
            }
        }
    }

    private func ensureStatItem(for stat: QuitXConfig.MenuBarStat) -> StatStatusEntry {
        if let existing = statStatusItems[stat] {
            return existing
        }
        isUpdatingStatVisibility = true
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = Self.autosaveName(for: stat)
        item.behavior = .removalAllowed
        item.isVisible = true
        isUpdatingStatVisibility = false

        if let button = item.button {
            button.target = self
            button.action = #selector(handleStatItemClick(_:))
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
            button.toolTip = "QuitX \(stat.title) — click for details, ⌘-drag to move or detach"
            button.setAccessibilityLabel("QuitX \(stat.title)")
            button.imagePosition = .imageLeading
        }

        let observation = item.observe(\.isVisible, options: [.new]) { [weak self] _, change in
            guard change.newValue == false else { return }
            Task { @MainActor [weak self] in
                self?.handleSystemRemovedStat(stat)
            }
        }

        let entry = StatStatusEntry(stat: stat, item: item, lastTitleKey: nil, visibilityObservation: observation)
        statStatusItems[stat] = entry
        return entry
    }

    private func removeStatItem(_ stat: QuitXConfig.MenuBarStat) {
        guard let entry = statStatusItems.removeValue(forKey: stat) else { return }
        if let button = entry.item.button, StatsDetailController.shared.isAnchored(to: button) {
            StatsDetailController.shared.close()
        }
        if stat == .ports, isShown, AppListViewModel.shared.isPortsOnly {
            closePopover()
        }
        isUpdatingStatVisibility = true
        entry.visibilityObservation?.invalidate()
        NSStatusBar.system.removeStatusItem(entry.item)
        isUpdatingStatVisibility = false
    }

    private func removeAllStatItems() {
        StatsDetailController.shared.close()
        if isShown, AppListViewModel.shared.isPortsOnly {
            closePopover()
        }
        let entries = Array(statStatusItems.values)
        statStatusItems.removeAll()
        isUpdatingStatVisibility = true
        for entry in entries {
            entry.visibilityObservation?.invalidate()
            NSStatusBar.system.removeStatusItem(entry.item)
        }
        isUpdatingStatVisibility = false
    }

    private func handleSystemRemovedStat(_ stat: QuitXConfig.MenuBarStat) {
        guard !isUpdatingStatVisibility,
              let entry = statStatusItems[stat],
              !entry.item.isVisible else { return }
        detachStat(stat)
    }

    func detachStat(_ stat: QuitXConfig.MenuBarStat) {
        ConfigStore.shared.config.setMenuBarStat(stat, enabled: false)
        ConfigStore.shared.save()
        updateMenuBarStats(sample: lastMenuBarSample)
    }

    private var isRightClick: Bool {
        if let event = NSApp.currentEvent, event.type == .rightMouseDown || event.type == .rightMouseUp {
            return true
        }
        return false
    }

    @objc private func handleStatItemClick(_ sender: Any?) {
        guard let button = sender as? NSStatusBarButton,
              let stat = statStatusItems.first(where: { $0.value.item.button === button })?.key else { return }

        if isRightClick {
            showContextMenu(anchor: button, stat: stat)
            return
        }

        if stat == .ports {
            StatsDetailController.shared.close()
            let wasShowingPorts = (isShown && AppListViewModel.shared.isPortsOnly)
                || (lastClosedPortsOnly && Date().timeIntervalSince(lastCloseTimestamp) < 0.25)

            if wasShowingPorts {
                lastClosedPortsOnly = false
                closePopover()
            } else {
                showPopover(tab: .ports)
            }
            return
        }

        let mode = Self.detailMode(for: stat)
        StatsDetailController.shared.toggle(from: button, mode: mode)
    }

    static func detailMode(for stat: QuitXConfig.MenuBarStat) -> StatsDetailModel.Mode {
        switch stat {
        case .cpu, .ports: .cpu
        case .gpu: .gpu
        case .memory: .memory
        case .battery: .battery
        case .cleanup: .cleanup
        case .disk: .disk
        case .sensors: .sensors
        }
    }

    static func diskFreeText(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = bytes >= 1_000_000_000_000 ? [.useTB] : [.useGB]
        formatter.includesActualByteCount = false
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: bytes)
    }

    static func cleanupText(_ bytes: Int64?) -> String {
        guard let bytes else { return "…" }
        return QuickCleanService.format(bytes)
    }

    func startMenuBarStats() {
        menuStatsTask?.cancel()
        SystemUsage.prime()
        let initialConfig = ConfigStore.shared.config.hardwareAdjusted
        updateMenuBarStats()
        StatsDetailController.shared.refreshIntervalChanged()
        menuStatsTask = Task { @MainActor [weak self] in
            var interval = BatterySaver.menuBarInterval(refreshSeconds: initialConfig.menuBarRefreshSeconds, lowPowerMode: BatterySaver.isLowPowerMode)
            var elapsed: UInt64 = 0
            while true {
                try? await Task.sleep(nanoseconds: interval > elapsed ? interval - elapsed : 0)
                guard !Task.isCancelled, let self else { break }
                let started = DispatchTime.now().uptimeNanoseconds
                let cfg = ConfigStore.shared.config.hardwareAdjusted
                guard cfg.menuBarStatsEnabled else {
                    self.updateMenuBarStats(sample: nil)
                    interval = 5_000_000_000
                    elapsed = 0
                    continue
                }
                interval = BatterySaver.menuBarInterval(refreshSeconds: cfg.menuBarRefreshSeconds, lowPowerMode: BatterySaver.isLowPowerMode)
                if StatsDetailController.shared.isVisible {
                    elapsed = 0
                    continue
                }
                let sample = await Task.detached(priority: .utility) {
                    StatusItemController.sampleMenuBar(config: cfg)
                }.value
                guard !Task.isCancelled else { break }
                self.updateMenuBarStats(sample: sample)
                elapsed = DispatchTime.now().uptimeNanoseconds &- started
            }
        }
    }

    func applyDetailSample(cpu: Double, memoryUsed: UInt64) {
        let cfg = ConfigStore.shared.config.hardwareAdjusted
        guard cfg.menuBarStatsEnabled else { return }
        detailSampleTask?.cancel()
        detailSampleTask = Task { @MainActor [weak self] in
            let sample = await Task.detached(priority: .utility) {
                StatusItemController.sampleMenuBar(config: cfg, cpu: cpu, memoryUsed: memoryUsed)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.updateMenuBarStats(sample: sample)
        }
    }

    private func stopLiveMonitoring() {
        liveMonitoringTask?.cancel()
        liveMonitoringTask = nil
    }

    private func showContextMenu(anchor: NSStatusBarButton? = nil, stat: QuitXConfig.MenuBarStat? = nil) {
        closePopover()
        StatsDetailController.shared.close()
        let menu = NSMenu()
        menu.autoenablesItems = false

        if let stat {
            let hideItem = MenuHelper.makeItem(
                title: "Hide \(stat.title) from Menu Bar",
                action: #selector(detachStatFromMenu(_:)),
                target: self,
                systemSymbolName: "eye.slash"
            )
            hideItem.representedObject = stat.rawValue
            menu.addItem(hideItem)
            menu.addItem(.separator())
        }

        let updateState = UpdateDownloadService.shared.state
        if let title = Self.updateMenuTitle(
            availableVersion: UpdateChecker.shared.availableUpdate?.version,
            state: updateState
        ) {
            let isReady: Bool
            if case .ready = updateState { isReady = true } else { isReady = false }
            let updateItem = NSMenuItem(
                title: title,
                action: isReady ? #selector(restartToUpdate) : #selector(showAvailableUpdate),
                keyEquivalent: ""
            )
            updateItem.target = self
            updateItem.image = Self.redDot
            menu.addItem(updateItem)
            menu.addItem(.separator())
        }

        menu.addItem(keepAwakeMenuItem())

        menu.addItem(MenuHelper.makeItem(
            title: "Minimize All Windows",
            action: #selector(minimizeAllWindows),
            target: self,
            systemSymbolName: "rectangle.stack.badge.minus"
        ))

        menu.addItem(MenuHelper.makeItem(
            title: "Uninstall Apps",
            action: #selector(openUninstaller),
            target: self,
            systemSymbolName: "trash"
        ))

        menu.addItem(.separator())

        menu.addItem(MenuHelper.makeItem(
            title: "Settings",
            action: #selector(openSettings),
            target: self,
            keyEquivalent: ",",
            assetName: "settings-preferences",
            systemSymbolName: "gearshape"
        ))

        menu.addItem(MenuHelper.makeItem(
            title: "Help",
            action: #selector(openHelp),
            target: self,
            keyEquivalent: "?",
            assetName: "settings-help",
            systemSymbolName: "questionmark.circle"
        ))

        menu.addItem(MenuHelper.makeItem(
            title: "What's New",
            action: #selector(openChangelog),
            target: self,
            keyEquivalent: "n",
            systemSymbolName: "sparkles"
        ))

        menu.addItem(MenuHelper.makeItem(
            title: "Check for Updates",
            action: #selector(checkForUpdates),
            target: self,
            keyEquivalent: "u",
            systemSymbolName: "arrow.triangle.2.circlepath"
        ))

        menu.addItem(MenuHelper.makeItem(
            title: "About QuitX",
            action: #selector(openAbout),
            target: self,
            keyEquivalent: "i",
            assetName: "preferences-about",
            systemSymbolName: "info.circle"
        ))

        menu.addItem(MenuHelper.makeItem(
            title: "Buy me a coffee",
            action: #selector(openBuyMeACoffee),
            target: self,
            systemSymbolName: "cup.and.saucer.fill"
        ))

        menu.addItem(.separator())

        menu.addItem(MenuHelper.makeItem(
            title: "Quit QuitX",
            action: #selector(quitApp),
            target: self,
            keyEquivalent: "q",
            assetName: "settings-quit",
            systemSymbolName: "power"
        ))

        if let button = anchor ?? statusItem.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height), in: button)
        }
    }

    @objc private func detachStatFromMenu(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let stat = QuitXConfig.MenuBarStat(rawValue: raw) else { return }
        detachStat(stat)
    }

    private func keepAwakeMenuItem() -> NSMenuItem {
        let service = KeepAwakeService.shared
        let item = MenuHelper.makeItem(
            title: service.isActive ? "Keep Awake: \(service.statusText.replacingOccurrences(of: "On ", with: ""))" : "Keep Awake",
            action: nil,
            target: nil,
            systemSymbolName: service.isActive ? "cup.and.saucer.fill" : "cup.and.saucer"
        )
        item.submenu = keepAwakeSubmenu()
        return item
    }

    private func keepAwakeSubmenu() -> NSMenu {
        let service = KeepAwakeService.shared
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        for duration in KeepAwakeService.Duration.choices {
            let item = NSMenuItem(title: duration.title, action: #selector(startKeepAwake(_:)), keyEquivalent: "")
            item.target = self
            item.tag = duration.minutes ?? 0
            submenu.addItem(item)
        }
        submenu.addItem(.separator())
        let display = NSMenuItem(title: "Keep Display On", action: #selector(toggleKeepAwakeDisplay), keyEquivalent: "")
        display.target = self
        display.state = ConfigStore.shared.config.keepAwakeDisplay ? .on : .off
        submenu.addItem(display)
        if service.isActive {
            submenu.addItem(.separator())
            let off = NSMenuItem(title: "Turn Off", action: #selector(stopKeepAwake), keyEquivalent: "")
            off.target = self
            submenu.addItem(off)
        }
        return submenu
    }

    @objc private func startKeepAwake(_ sender: NSMenuItem) {
        KeepAwakeService.shared.start(KeepAwakeService.Duration(minutes: sender.tag == 0 ? nil : sender.tag))
    }

    @objc private func stopKeepAwake() {
        KeepAwakeService.shared.stop()
    }

    @objc private func toggleKeepAwakeDisplay() {
        KeepAwakeService.shared.setKeepDisplayOn(!ConfigStore.shared.config.keepAwakeDisplay)
    }

    @objc private func showKeepAwakeMenu(_ sender: NSStatusBarButton) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let status = NSMenuItem(title: "Keep Awake \(KeepAwakeService.shared.statusText)", action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())
        for item in keepAwakeSubmenu().items {
            item.menu?.removeItem(item)
            menu.addItem(item)
        }
        keepAwakeItem?.menu = menu
        sender.performClick(nil)
        keepAwakeItem?.menu = nil
    }

    func keepAwakeChanged() {
        let service = KeepAwakeService.shared
        guard service.isActive else {
            if let keepAwakeItem {
                NSStatusBar.system.removeStatusItem(keepAwakeItem)
            }
            keepAwakeItem = nil
            return
        }
        let item = keepAwakeItem ?? NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: "Keep Awake is on")
        item.button?.image?.isTemplate = true
        item.button?.toolTip = "Keep Awake \(service.statusText)"
        item.button?.target = self
        item.button?.action = #selector(showKeepAwakeMenu(_:))
        keepAwakeItem = item
    }

    @objc private func minimizeAllWindows() {
        AppWindowControl.minimizeAllApps()
    }

    @objc private func openUninstaller() {
        UninstallWindowController.shared.showPicker()
    }

    @objc private func openSettings() {
        SettingsWindowController.shared.show()
    }

    @objc private func openAbout() {
        SettingsWindowController.shared.show(tab: .about)
    }

    @objc private func openBuyMeACoffee() {
        NSWorkspace.shared.open(QuitXConstants.buyMeACoffeeURL)
    }

    @objc private func showAvailableUpdate() {
        UpdateChecker.shared.presentAvailableUpdate()
    }

    @objc private func restartToUpdate() {
        UpdateChecker.shared.restartToUpdate()
    }

    @objc private func checkForUpdates() {
        Task {
            await UpdateChecker.shared.checkForUpdates(isUserInitiated: true)
        }
    }

    @objc private func openHelp() {
        HelpWindowController.shared.show()
    }

    @objc private func openChangelog() {
        ChangelogWindowController.shared.show()
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }

    private func startEventMonitor() {
        localEventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .keyDown]
        ) { [weak self] event in
            guard let self, self.isShown else { return event }

            if event.type == .keyDown {
                if event.keyCode == 53 {
                    if AppListViewModel.shared.pendingIndividualAction != nil {
                        AppListViewModel.shared.cancelIndividualAction()
                        return nil
                    }
                    if AppListViewModel.shared.showConfirmQuitAll {
                        AppListViewModel.shared.cancelConfirmQuitAll()
                        return nil
                    }
                    self.closePopover()
                    return nil
                }
                if event.keyCode == 36 {
                    if AppListViewModel.shared.pendingIndividualAction != nil {
                        AppListViewModel.shared.confirmIndividualAction()
                        return nil
                    }
                    if AppListViewModel.shared.showConfirmQuitAll {
                        AppListViewModel.shared.confirmQuitAllAction()
                        return nil
                    }
                }

                if event.modifierFlags.contains(.command) {
                    let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
                    if chars == "a" {
                        let isEditingText = self.window?.firstResponder is NSText
                        if !isEditingText {
                            AppListViewModel.shared.toggleSelectAll()
                            return nil
                        }
                    } else if chars == "," {
                        self.closePopover()
                        SettingsWindowController.shared.show()
                        return nil
                    } else if chars == "?" || (chars == "/" && event.modifierFlags.contains(.shift)) {
                        self.closePopover()
                        HelpWindowController.shared.show()
                        return nil
                    } else if chars == "n" {
                        self.closePopover()
                        ChangelogWindowController.shared.show()
                        return nil
                    } else if chars == "i" {
                        self.closePopover()
                        SettingsWindowController.shared.show(tab: .about)
                        return nil
                    }
                }
            }

            let popupWindow = self.window
            if event.window !== popupWindow, !self.isOnStatusButton(NSEvent.mouseLocation) {
                if Date().timeIntervalSince(self.openTimestamp) >= 0.25 {
                    self.closePopover()
                }
            }
            return event
        }
    }

    func isOnStatusButton(_ point: NSPoint) -> Bool {
        ([statusItem.button].compactMap { $0 } + statsButtons).contains { button in
            guard let buttonWindow = button.window else { return false }
            return buttonWindow.convertToScreen(button.bounds).contains(point)
        }
    }

    private func installOutsideClickMonitor() {
        if resignAppObserver == nil {
            resignAppObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if Date().timeIntervalSince(self.openTimestamp) < 0.25 {
                        if !NSApp.isActive {
                            NSApp.activate(ignoringOtherApps: true)
                        }
                        return
                    }
                    self.closePopover()
                }
            }
        }
        guard globalEventMonitor == nil else { return }
        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            guard let self, self.isShown else { return }
            if Date().timeIntervalSince(self.openTimestamp) < 0.25 {
                return
            }

            if self.isOnStatusButton(NSEvent.mouseLocation) {
                return
            }

            Task { @MainActor in
                self.closePopover()
            }
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = globalEventMonitor {
            NSEvent.removeMonitor(monitor)
            globalEventMonitor = nil
        }
        if let observer = resignAppObserver {
            NotificationCenter.default.removeObserver(observer)
            resignAppObserver = nil
        }
    }
}
