import Foundation

struct QuitXConfig: Codable, Equatable, Sendable {
    var exclude: [String]
    var force: ForceMode
    var includeFinder: Bool
    var includeTrash: Bool
    var includeBackground: Bool
    var groupBackground: Bool
    var defaultSelectAll: Bool
    var neverQuitMusic: Bool
    var musicApps: [String]
    var autoUpdate: Bool
    var autoInstallUpdates: Bool = false
    var confirmQuitAll: Bool = true
    var confirmIndividualAction: Bool = false
    var playSounds: Bool = true
    var quitInactiveAfterMinutes: Int = 0
    var disableQuitTips: Bool = false
    var sortBy: SortBy = .name
    var perAppQuitRules: [String: Int] = [:]
    var quitOnSleep: Bool = false
    var quitWhenLastWindowClosed: Bool = false
    var sleepLockStartMinutes: Int = 0
    var sleepLockEndMinutes: Int = 360
    var sleepLockUse24Hour: Bool = true
    var sleepKillPorts: Bool = false
    var showMenuBarStats: Bool = false
    var menuBarShowCpu: Bool = false
    var menuBarShowMemory: Bool = false
    var menuBarShowGpu: Bool = false
    var batteryMenuBarEnabled: Bool = false
    var menuBarShowCleanup: Bool = false
    var menuBarShowDisk: Bool = false
    var menuBarShowSensors: Bool = false
    var keepAwakeDisplay: Bool = false
    var quickCleanOpenRefreshSeconds: Int = 60
    var quickCleanBackgroundRefreshMinutes: Int = 10
    var quickCleanAutoEnabled: Bool = false
    var quickCleanAutoThresholdMB: Int = 5_000
    var quickCleanAutoThresholdUnit: QuickCleanSizeUnit = .gb
    var quickCleanChoices: [String: Bool] = [:]
    var menuBarStatStyle: MenuBarStatStyle = .icon
    var menuBarMemoryUnit: MenuBarMemoryUnit = .gb
    var menuBarStatOrder: [MenuBarStat] = MenuBarStat.defaultOrder
    var hogAlertEnabled: Bool = false
    var hogCpuThreshold: Double = 80
    var memoryPressureQuitEnabled: Bool = false
    var memoryPressureThresholdMB: Int = 1024
    var menuBarRefreshSeconds: Int = 1
    var quitTimers: [String: Double] = [:]
    var liquidGlassEnabled: Bool = true
    var portsEnabled: Bool = false
    var portsExcluded: [Int] = []
    var portsForceKill: Bool = false
    var portsConfirmKill: Bool = true
    var portsSelectAllByDefault: Bool = false
    var portsSortBy: PortSortBy = .portAsc
    var portsIncludeUDP: Bool = false
    var portsGrouping: ListenerGrouping = .none
    var portsShowMenuBarCount: Bool = false
    var portsRefreshSeconds: Int = 3
    var leakAlertEnabled: Bool = false
    var leakAlertThresholdMB: Int = 2048
    var cleanupMoveToTrash: Bool = false
    var temperatureUnit: TemperatureUnit = .celsius
    var sensorSort: SensorSort = .name
    var heatAlertEnabled: Bool = false
    var heatAlertThresholdC: Int = 95
    var projectBuildFolders: [String] = []

    static let portRefreshChoices: [Int] = [1, 2, 3, 5, 10]
    static let menuBarRefreshChoices: [Int] = [1, 2, 3, 5, 10]
    static let quickCleanOpenRefreshChoices: [Int] = [0, 60, 300, 900]
    static let quickCleanBackgroundRefreshChoices: [Int] = [5, 10, 30, 60]

    private enum LegacyCodingKeys: String, CodingKey {
        case quickCleanAutoThresholdGB
    }

    private enum CodingKeys: String, CodingKey {
        case exclude, force, includeFinder, includeTrash, includeBackground, groupBackground
        case defaultSelectAll, neverQuitMusic, musicApps, autoUpdate, autoInstallUpdates, confirmQuitAll, confirmIndividualAction, playSounds
        case quitInactiveAfterMinutes, disableQuitTips, sortBy, perAppQuitRules
        case quitOnSleep, showMenuBarStats, menuBarShowCpu, menuBarShowMemory, menuBarShowGpu, batteryMenuBarEnabled, menuBarShowCleanup, quickCleanOpenRefreshSeconds, quickCleanBackgroundRefreshMinutes, quickCleanAutoEnabled, quickCleanAutoThresholdMB, quickCleanAutoThresholdUnit, quickCleanChoices, menuBarStatStyle, menuBarMemoryUnit, menuBarStatOrder
        case quitWhenLastWindowClosed
        case sleepLockStartMinutes, sleepLockEndMinutes, sleepLockUse24Hour, sleepKillPorts
        case hogAlertEnabled, hogCpuThreshold
        case memoryPressureQuitEnabled, memoryPressureThresholdMB, menuBarRefreshSeconds
        case quitTimers, liquidGlassEnabled
        case portsEnabled, portsExcluded, portsForceKill, portsConfirmKill, portsSelectAllByDefault, portsSortBy
        case portsIncludeUDP, portsGrouping
        case portsShowMenuBarCount, portsRefreshSeconds
        case leakAlertEnabled, leakAlertThresholdMB, cleanupMoveToTrash
        case temperatureUnit, sensorSort, heatAlertEnabled, heatAlertThresholdC
        case projectBuildFolders
        case menuBarShowDisk, menuBarShowSensors, keepAwakeDisplay
    }

    init(
        exclude: [String],
        force: ForceMode,
        includeFinder: Bool,
        includeTrash: Bool,
        includeBackground: Bool,
        groupBackground: Bool,
        defaultSelectAll: Bool,
        neverQuitMusic: Bool,
        musicApps: [String],
        autoUpdate: Bool,
        autoInstallUpdates: Bool = false,
        confirmQuitAll: Bool = true,
        confirmIndividualAction: Bool = false,
        playSounds: Bool = true,
        quitInactiveAfterMinutes: Int = 0,
        disableQuitTips: Bool = false,
        sortBy: SortBy = .name,
        perAppQuitRules: [String: Int] = [:],
        quitOnSleep: Bool = false,
        quitWhenLastWindowClosed: Bool = false,
        sleepLockStartMinutes: Int = 0,
        sleepLockEndMinutes: Int = 360,
        sleepLockUse24Hour: Bool = true,
        showMenuBarStats: Bool = false,
        menuBarShowCpu: Bool = false,
        menuBarShowMemory: Bool = false,
        menuBarShowGpu: Bool = false,
        batteryMenuBarEnabled: Bool = false,
        menuBarStatStyle: MenuBarStatStyle = .icon,
        menuBarMemoryUnit: MenuBarMemoryUnit = .gb,
        hogAlertEnabled: Bool = false,
        hogCpuThreshold: Double = 80,
        memoryPressureQuitEnabled: Bool = false,
        memoryPressureThresholdMB: Int = 1024,
        quitTimers: [String: Double] = [:],
        liquidGlassEnabled: Bool = true
    ) {
        self.exclude = exclude
        self.force = force
        self.includeFinder = includeFinder
        self.includeTrash = includeTrash
        self.includeBackground = includeBackground
        self.groupBackground = groupBackground
        self.defaultSelectAll = defaultSelectAll
        self.neverQuitMusic = neverQuitMusic
        self.musicApps = musicApps
        self.autoUpdate = autoUpdate
        self.autoInstallUpdates = autoInstallUpdates
        self.confirmQuitAll = confirmQuitAll
        self.confirmIndividualAction = confirmIndividualAction
        self.playSounds = playSounds
        self.quitInactiveAfterMinutes = quitInactiveAfterMinutes
        self.disableQuitTips = disableQuitTips
        self.sortBy = sortBy
        self.perAppQuitRules = perAppQuitRules
        self.quitOnSleep = quitOnSleep
        self.quitWhenLastWindowClosed = quitWhenLastWindowClosed
        self.sleepLockStartMinutes = min(1439, max(0, sleepLockStartMinutes))
        self.sleepLockEndMinutes = min(1439, max(0, sleepLockEndMinutes))
        self.sleepLockUse24Hour = sleepLockUse24Hour
        self.showMenuBarStats = showMenuBarStats
        self.menuBarShowCpu = menuBarShowCpu
        self.menuBarShowMemory = menuBarShowMemory
        self.menuBarShowGpu = menuBarShowGpu
        self.batteryMenuBarEnabled = batteryMenuBarEnabled
        self.menuBarStatStyle = menuBarStatStyle
        self.menuBarMemoryUnit = menuBarMemoryUnit
        self.hogAlertEnabled = hogAlertEnabled
        self.hogCpuThreshold = hogCpuThreshold
        self.memoryPressureQuitEnabled = memoryPressureQuitEnabled
        self.memoryPressureThresholdMB = memoryPressureThresholdMB
        self.quitTimers = quitTimers
        self.liquidGlassEnabled = liquidGlassEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.default
        exclude = Self.dec(container, .exclude, defaults.exclude)
        force = Self.dec(container, .force, defaults.force)
        includeFinder = Self.dec(container, .includeFinder, defaults.includeFinder)
        includeTrash = Self.dec(container, .includeTrash, defaults.includeTrash)
        includeBackground = Self.dec(container, .includeBackground, defaults.includeBackground)
        groupBackground = Self.dec(container, .groupBackground, defaults.groupBackground)
        defaultSelectAll = Self.dec(container, .defaultSelectAll, defaults.defaultSelectAll)
        neverQuitMusic = Self.dec(container, .neverQuitMusic, defaults.neverQuitMusic)
        musicApps = Self.dec(container, .musicApps, defaults.musicApps)
        autoUpdate = Self.dec(container, .autoUpdate, defaults.autoUpdate)
        autoInstallUpdates = Self.dec(container, .autoInstallUpdates, defaults.autoInstallUpdates)
        confirmQuitAll = Self.dec(container, .confirmQuitAll, defaults.confirmQuitAll)
        confirmIndividualAction = Self.dec(container, .confirmIndividualAction, defaults.confirmIndividualAction)
        playSounds = Self.dec(container, .playSounds, defaults.playSounds)
        quitInactiveAfterMinutes = Self.dec(container, .quitInactiveAfterMinutes, defaults.quitInactiveAfterMinutes)
        disableQuitTips = Self.dec(container, .disableQuitTips, defaults.disableQuitTips)
        sortBy = Self.dec(container, .sortBy, defaults.sortBy)
        perAppQuitRules = Self.decIntMap(container, .perAppQuitRules, defaults.perAppQuitRules)
        quitOnSleep = Self.dec(container, .quitOnSleep, defaults.quitOnSleep)
        quitWhenLastWindowClosed = Self.dec(container, .quitWhenLastWindowClosed, defaults.quitWhenLastWindowClosed)
        sleepLockStartMinutes = min(1439, max(0, Self.dec(container, .sleepLockStartMinutes, defaults.sleepLockStartMinutes)))
        sleepLockEndMinutes = min(1439, max(0, Self.dec(container, .sleepLockEndMinutes, defaults.sleepLockEndMinutes)))
        sleepLockUse24Hour = Self.dec(container, .sleepLockUse24Hour, defaults.sleepLockUse24Hour)
        sleepKillPorts = Self.dec(container, .sleepKillPorts, defaults.sleepKillPorts)
        showMenuBarStats = Self.dec(container, .showMenuBarStats, defaults.showMenuBarStats)
        menuBarShowCpu = Self.dec(container, .menuBarShowCpu, defaults.menuBarShowCpu)
        menuBarShowMemory = Self.dec(container, .menuBarShowMemory, defaults.menuBarShowMemory)
        menuBarShowGpu = Self.dec(container, .menuBarShowGpu, defaults.menuBarShowGpu)
        batteryMenuBarEnabled = Self.dec(container, .batteryMenuBarEnabled, defaults.batteryMenuBarEnabled)
        menuBarShowCleanup = Self.dec(container, .menuBarShowCleanup, defaults.menuBarShowCleanup)
        menuBarShowDisk = Self.dec(container, .menuBarShowDisk, defaults.menuBarShowDisk)
        menuBarShowSensors = Self.dec(container, .menuBarShowSensors, defaults.menuBarShowSensors)
        keepAwakeDisplay = Self.dec(container, .keepAwakeDisplay, defaults.keepAwakeDisplay)
        quickCleanOpenRefreshSeconds = min(max(Self.dec(container, .quickCleanOpenRefreshSeconds, defaults.quickCleanOpenRefreshSeconds), 0), 3600)
        quickCleanBackgroundRefreshMinutes = min(max(Self.dec(container, .quickCleanBackgroundRefreshMinutes, defaults.quickCleanBackgroundRefreshMinutes), 1), 1440)
        quickCleanAutoEnabled = Self.dec(container, .quickCleanAutoEnabled, defaults.quickCleanAutoEnabled)
        let legacy = try? decoder.container(keyedBy: LegacyCodingKeys.self)
        let legacyThresholdMB = ((try? legacy?.decodeIfPresent(Int.self, forKey: .quickCleanAutoThresholdGB)) ?? nil).map { $0 * 1_000 }
        quickCleanAutoThresholdMB = QuickCleanThreshold.clamped(Self.dec(container, .quickCleanAutoThresholdMB, legacyThresholdMB ?? defaults.quickCleanAutoThresholdMB))
        quickCleanAutoThresholdUnit = Self.dec(container, .quickCleanAutoThresholdUnit, defaults.quickCleanAutoThresholdUnit)
        quickCleanChoices = Self.dec(container, .quickCleanChoices, defaults.quickCleanChoices).filter { QuickCleanGroup.Kind(rawValue: $0.key) != nil }
        menuBarStatStyle = Self.dec(container, .menuBarStatStyle, defaults.menuBarStatStyle)
        menuBarMemoryUnit = Self.dec(container, .menuBarMemoryUnit, defaults.menuBarMemoryUnit)
        let storedOrder = ((try? container.decodeIfPresent([String].self, forKey: .menuBarStatOrder)) ?? nil) ?? []
        menuBarStatOrder = MenuBarStat.normalized(storedOrder.compactMap(MenuBarStat.init(rawValue:)))
        hogAlertEnabled = Self.dec(container, .hogAlertEnabled, defaults.hogAlertEnabled)
        hogCpuThreshold = Self.dec(container, .hogCpuThreshold, defaults.hogCpuThreshold)
        memoryPressureQuitEnabled = Self.dec(container, .memoryPressureQuitEnabled, defaults.memoryPressureQuitEnabled)
        memoryPressureThresholdMB = Self.dec(container, .memoryPressureThresholdMB, defaults.memoryPressureThresholdMB)
        menuBarRefreshSeconds = min(max(Self.dec(container, .menuBarRefreshSeconds, defaults.menuBarRefreshSeconds), 1), 60)
        quitTimers = Self.decDoubleMap(container, .quitTimers, defaults.quitTimers)
        liquidGlassEnabled = Self.dec(container, .liquidGlassEnabled, defaults.liquidGlassEnabled)
        portsEnabled = Self.dec(container, .portsEnabled, defaults.portsEnabled)
        portsExcluded = Self.validPorts(Self.dec(container, .portsExcluded, defaults.portsExcluded))
        portsForceKill = Self.dec(container, .portsForceKill, defaults.portsForceKill)
        portsConfirmKill = Self.dec(container, .portsConfirmKill, defaults.portsConfirmKill)
        portsSelectAllByDefault = Self.dec(container, .portsSelectAllByDefault, defaults.portsSelectAllByDefault)
        portsSortBy = Self.dec(container, .portsSortBy, defaults.portsSortBy)
        portsIncludeUDP = Self.dec(container, .portsIncludeUDP, defaults.portsIncludeUDP)
        portsGrouping = Self.dec(container, .portsGrouping, defaults.portsGrouping)
        portsShowMenuBarCount = Self.dec(container, .portsShowMenuBarCount, defaults.portsShowMenuBarCount)
        portsRefreshSeconds = min(max(Self.dec(container, .portsRefreshSeconds, defaults.portsRefreshSeconds), 1), 60)
        leakAlertEnabled = Self.dec(container, .leakAlertEnabled, defaults.leakAlertEnabled)
        leakAlertThresholdMB = Self.clampedLeakThresholdMB(Self.dec(container, .leakAlertThresholdMB, defaults.leakAlertThresholdMB))
        cleanupMoveToTrash = Self.dec(container, .cleanupMoveToTrash, defaults.cleanupMoveToTrash)
        temperatureUnit = Self.dec(container, .temperatureUnit, defaults.temperatureUnit)
        sensorSort = Self.dec(container, .sensorSort, defaults.sensorSort)
        heatAlertEnabled = Self.dec(container, .heatAlertEnabled, defaults.heatAlertEnabled)
        heatAlertThresholdC = Self.clampedHeatThresholdC(Self.dec(container, .heatAlertThresholdC, defaults.heatAlertThresholdC))
        projectBuildFolders = Self.dec(container, .projectBuildFolders, defaults.projectBuildFolders)
    }

    static let leakThresholdRangeMB = 512...16_384
    static let heatThresholdRangeC = 70...105

    static func clampedHeatThresholdC(_ value: Int) -> Int {
        min(heatThresholdRangeC.upperBound, max(heatThresholdRangeC.lowerBound, value))
    }

    static func clampedLeakThresholdMB(_ value: Int) -> Int {
        min(max(value, leakThresholdRangeMB.lowerBound), leakThresholdRangeMB.upperBound)
    }

    static func validPorts(_ ports: [Int]) -> [Int] {
        Array(Set(ports.filter { (1...65535).contains($0) })).sorted()
    }

    private static func dec<T: Decodable>(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys, _ fallback: T) -> T {
        ((try? container.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
    }

    private static func decIntMap(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys, _ fallback: [String: Int]) -> [String: Int] {
        guard let raw = try? container.decodeIfPresent([String: LossyInt].self, forKey: key) else { return fallback }
        var result: [String: Int] = [:]
        for (identifier, value) in raw {
            if let resolved = value.value {
                result[identifier] = resolved
            } else {
                NSLog("QuitX: dropping malformed config entry %@.%@", key.stringValue, identifier)
            }
        }
        return result
    }

    private static func decDoubleMap(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys, _ fallback: [String: Double]) -> [String: Double] {
        guard let raw = try? container.decodeIfPresent([String: LossyDouble].self, forKey: key) else { return fallback }
        var result: [String: Double] = [:]
        for (identifier, value) in raw {
            if let resolved = value.value {
                result[identifier] = resolved
            } else {
                NSLog("QuitX: dropping malformed config entry %@.%@", key.stringValue, identifier)
            }
        }
        return result
    }

    private struct LossyInt: Decodable {
        let value: Int?

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let int = try? container.decode(Int.self) {
                value = int
            } else if let double = try? container.decode(Double.self) {
                if double.isFinite, double >= -9.223_372_036_854_775e18, double <= 9.223_372_036_854_775e18 {
                    value = Int(double)
                } else {
                    value = nil
                }
            } else {
                value = nil
            }
        }
    }

    private struct LossyDouble: Decodable {
        let value: Double?

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let double = try? container.decode(Double.self) {
                value = double.isFinite ? double : nil
            } else if let int = try? container.decode(Int.self) {
                value = Double(int)
            } else {
                value = nil
            }
        }
    }

    var effectiveHogCpuThreshold: Double {
        max(80, min(100, hogCpuThreshold))
    }

    var menuBarStatsEnabled: Bool {
        showMenuBarStats && (menuBarShowCpu || menuBarShowMemory || menuBarShowGpu || batteryMenuBarEnabled || menuBarShowCleanup
            || menuBarShowDisk || menuBarShowSensors)
    }

    func menuBarStatsEnabled(hasBattery: Bool, hasGpu: Bool) -> Bool {
        showMenuBarStats && (menuBarShowCpu || menuBarShowMemory || (menuBarShowGpu && hasGpu) || (batteryMenuBarEnabled && hasBattery) || menuBarShowCleanup
            || menuBarShowDisk || menuBarShowSensors)
    }

    func adjustedForHardware(hasBattery: Bool, hasGpu: Bool) -> QuitXConfig {
        var copy = self
        if !hasBattery {
            copy.batteryMenuBarEnabled = false
        }
        if !hasGpu {
            copy.menuBarShowGpu = false
        }
        return copy
    }

    var hardwareAdjusted: QuitXConfig {
        adjustedForHardware(hasBattery: HardwareCapabilities.hasBattery, hasGpu: HardwareCapabilities.hasGpuStatistics)
    }

    var availableMenuBarStatsEnabled: Bool {
        menuBarStatsEnabled(hasBattery: HardwareCapabilities.hasBattery, hasGpu: HardwareCapabilities.hasGpuStatistics)
    }

    func isMenuBarStatEnabled(_ stat: MenuBarStat) -> Bool {
        switch stat {
        case .cpu: menuBarShowCpu
        case .gpu: menuBarShowGpu
        case .memory: menuBarShowMemory
        case .battery: batteryMenuBarEnabled
        case .ports: portsShowMenuBarCount
        case .cleanup: menuBarShowCleanup
        case .disk: menuBarShowDisk
        case .sensors: menuBarShowSensors
        }
    }

    mutating func setMenuBarStat(
        _ stat: MenuBarStat,
        enabled: Bool,
        hasBattery: Bool = HardwareCapabilities.hasBattery,
        hasGpu: Bool = HardwareCapabilities.hasGpuStatistics
    ) {
        switch stat {
        case .cpu: menuBarShowCpu = enabled
        case .gpu: menuBarShowGpu = enabled
        case .memory: menuBarShowMemory = enabled
        case .battery: batteryMenuBarEnabled = enabled
        case .ports: portsShowMenuBarCount = enabled
        case .cleanup: menuBarShowCleanup = enabled
        case .disk: menuBarShowDisk = enabled
        case .sensors: menuBarShowSensors = enabled
        }
        if stat != .ports {
            showMenuBarStats = menuBarStatsEnabled(hasBattery: hasBattery, hasGpu: hasGpu)
        }
    }

    enum MenuBarStatStyle: String, Codable, Equatable, CaseIterable, Sendable {
        case icon = "Icon"
        case text = "Text"

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            switch raw.lowercased() {
            case "text", "txt":
                self = .text
            default:
                self = .icon
            }
        }
    }

    enum MenuBarStat: String, Codable, Equatable, CaseIterable, Sendable {
        case cpu
        case gpu
        case memory
        case battery
        case ports
        case cleanup
        case disk
        case sensors

        static let defaultOrder: [MenuBarStat] = [.cpu, .gpu, .memory, .battery, .ports, .cleanup, .sensors, .disk]

        var title: String {
            switch self {
            case .cpu: "CPU"
            case .gpu: "GPU"
            case .memory: "Memory"
            case .battery: "Battery"
            case .ports: "Ports"
            case .cleanup: "Cleanup"
            case .disk: "Disk"
            case .sensors: "Sensors"
            }
        }

        static func normalized(_ order: [MenuBarStat]) -> [MenuBarStat] {
            var seen = Set<MenuBarStat>()
            var result = order.filter { seen.insert($0).inserted }
            for stat in defaultOrder where !seen.contains(stat) {
                let anchor = defaultOrder.prefix { $0 != stat }.last { result.contains($0) }
                let index = anchor.flatMap { result.firstIndex(of: $0).map { $0 + 1 } } ?? 0
                result.insert(stat, at: index)
                seen.insert(stat)
            }
            return result
        }

        static func moving(_ stat: MenuBarStat, onto target: MenuBarStat, in order: [MenuBarStat]) -> [MenuBarStat] {
            var result = normalized(order)
            guard stat != target,
                  let from = result.firstIndex(of: stat),
                  let to = result.firstIndex(of: target) else { return result }
            result.remove(at: from)
            result.insert(stat, at: to)
            return result
        }
    }

    var prefersForceQuit: Bool {
        force == .force
    }

    var killsPortsOnWake: Bool {
        quitOnSleep && sleepKillPorts && portsEnabled
    }

    var quickCleanOpenMaxAge: TimeInterval {
        TimeInterval(max(0, quickCleanOpenRefreshSeconds))
    }

    var quickCleanBackgroundMaxAge: TimeInterval {
        TimeInterval(max(1, quickCleanBackgroundRefreshMinutes) * 60)
    }

    var quickCleanAutoThresholdBytes: Int64 {
        Int64(QuickCleanThreshold.clamped(quickCleanAutoThresholdMB)) * QuickCleanThreshold.bytesPerMB
    }

    var orderedMenuBarStats: [MenuBarStat] {
        MenuBarStat.normalized(menuBarStatOrder)
    }

    enum MenuBarMemoryUnit: String, Codable, Equatable, CaseIterable, Sendable {
        case gb = "GB"
        case percentage = "Percentage"

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            switch raw.lowercased() {
            case "percentage", "percent", "%":
                self = .percentage
            default:
                self = .gb
            }
        }
    }

    enum TemperatureUnit: String, Codable, Equatable, CaseIterable, Sendable {
        case celsius = "Celsius"
        case fahrenheit = "Fahrenheit"

        var symbol: String { self == .celsius ? "°C" : "°F" }

        func value(_ celsius: Double) -> Double {
            self == .celsius ? celsius : celsius * 9 / 5 + 32
        }

        func format(_ celsius: Double, decimals: Int = 0) -> String {
            String(format: "%.\(decimals)f \(symbol)", value(celsius))
        }

        func compact(_ celsius: Double) -> String {
            "\(Int(value(celsius).rounded()))°"
        }
    }

    enum SensorSort: String, Codable, Equatable, CaseIterable, Sendable {
        case name = "Name"
        case hottest = "Hottest"
    }

    enum ForceMode: String, Codable, Equatable, Sendable { case normal, force }
    enum SortBy: String, Codable, Equatable, CaseIterable, Sendable {
        case cpuDesc = "High to Low CPU %"
        case cpuAsc = "Low to High CPU %"
        case memoryDesc = "High to Low Memory"
        case memoryAsc = "Low to High Memory"
        case name = "A-Z Alphabetical"
        case nameDesc = "Z-A Alphabetical"

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            switch raw {
            case "High to Low CPU %", "cpu", "cpuDesc": self = .cpuDesc
            case "Low to High CPU %", "cpuAsc": self = .cpuAsc
            case "High to Low Memory", "memory", "memoryDesc": self = .memoryDesc
            case "Low to High Memory", "memoryAsc": self = .memoryAsc
            case "A-Z Alphabetical", "name", "alphaAsc": self = .name
            case "Z-A Alphabetical", "nameDesc", "alphaDesc": self = .nameDesc
            default: self = .name
            }
        }
    }

    static var `default`: QuitXConfig {
        QuitXConfig(
            exclude: [],
            force: .normal,
            includeFinder: false,
            includeTrash: false,
            includeBackground: false,
            groupBackground: true,
            defaultSelectAll: true,
            neverQuitMusic: false,
            musicApps: ["Music", "Spotify", "Deezer", "Tidal", "Doppler"],
            autoUpdate: true,
            confirmQuitAll: true,
            confirmIndividualAction: false,
            playSounds: true,
            quitInactiveAfterMinutes: 0,
            disableQuitTips: false,
            sortBy: .name
        )
    }
}
