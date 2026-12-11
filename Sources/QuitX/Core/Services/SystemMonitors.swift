import Darwin
import Foundation
import IOKit

struct ByteRates: Equatable, Sendable {
    var read: Double
    var write: Double

    static let zero = ByteRates(read: 0, write: 0)
}

final class CounterRateTracker: @unchecked Sendable {
    private struct Reading {
        let time: TimeInterval
        let first: UInt64
        let second: UInt64
    }

    private let lock = NSLock()
    private var readings: [String: Reading] = [:]

    func rates(consumer: String, first: UInt64, second: UInt64, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> ByteRates? {
        lock.lock()
        defer { lock.unlock() }
        let previous = readings[consumer]
        readings[consumer] = Reading(time: now, first: first, second: second)
        guard let previous, now > previous.time else { return nil }
        let elapsed = now - previous.time
        let firstDelta = first >= previous.first ? Double(first - previous.first) : 0
        let secondDelta = second >= previous.second ? Double(second - previous.second) : 0
        return ByteRates(read: firstDelta / elapsed, write: secondDelta / elapsed)
    }
}

enum RateFormatter {
    static func full(_ bytesPerSecond: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(max(0, bytesPerSecond)), countStyle: .file) + "/s"
    }
}

enum DiskMonitor {
    struct Volume: Identifiable, Equatable, Sendable {
        let path: String
        let name: String
        let totalBytes: Int64
        let availableBytes: Int64
        let isInternal: Bool

        var id: String { path }
        var usedBytes: Int64 { max(0, totalBytes - availableBytes) }
        var usedFraction: Double { totalBytes > 0 ? Double(usedBytes) / Double(totalBytes) : 0 }
    }

    struct Snapshot: Equatable, Sendable {
        var startup: Volume?
        var volumes: [Volume] = []
        var io: ByteRates?
    }

    private static let tracker = CounterRateTracker()

    static func volume(at url: URL) -> Volume? {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey, .volumeLocalizedNameKey, .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey, .volumeIsInternalKey
        ]
        guard let values = try? url.resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity, total > 0 else { return nil }
        let important = values.volumeAvailableCapacityForImportantUsage ?? 0
        let available = important > 0 ? important : Int64(values.volumeAvailableCapacity ?? 0)
        return Volume(
            path: url.path,
            name: values.volumeLocalizedName ?? values.volumeName ?? url.lastPathComponent,
            totalBytes: Int64(total),
            availableBytes: available,
            isInternal: values.volumeIsInternal ?? false
        )
    }

    static func volumes() -> [Volume] {
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
        var seen = Set<String>()
        return urls
            .filter { $0.path == "/" || $0.path.hasPrefix("/Volumes/") }
            .compactMap(volume(at:))
            .filter { seen.insert($0.path).inserted }
    }

    static func ioCounters() -> (read: UInt64, write: UInt64)? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var read: UInt64 = 0
        var write: UInt64 = 0
        var found = false
        var service = IOIteratorNext(iterator)
        while service != 0 {
            if let stats = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] {
                read &+= (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                write &+= (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
                found = true
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return found ? (read, write) : nil
    }

    static func snapshot(consumer: String, includeVolumes: Bool) -> Snapshot {
        let counters = ioCounters()
        let io = counters.flatMap { tracker.rates(consumer: consumer, first: $0.read, second: $0.write) }
        return Snapshot(
            startup: volume(at: URL(fileURLWithPath: "/")),
            volumes: includeVolumes ? volumes() : [],
            io: io
        )
    }
}

enum SensorKind: Int, CaseIterable, Comparable, Sendable {
    case processor
    case graphics
    case storage
    case battery
    case other

    var title: String {
        switch self {
        case .processor: "Processor"
        case .graphics: "Graphics"
        case .storage: "Storage"
        case .battery: "Battery"
        case .other: "Other"
        }
    }

    static func < (lhs: SensorKind, rhs: SensorKind) -> Bool { lhs.rawValue < rhs.rawValue }
}

enum SensorCatalog {
    struct Description: Equatable, Sendable {
        let kind: SensorKind
        let name: String
    }

    static func isIgnored(_ label: String) -> Bool {
        label.lowercased().contains("tcal")
    }

    static func trailingNumber(_ label: String) -> Int? {
        let digits = label.reversed().prefix { $0.isNumber }
        guard !digits.isEmpty else { return nil }
        return Int(String(digits.reversed()))
    }

    static func isSecondBank(_ label: String) -> Bool {
        label.lowercased().hasPrefix("pmu2")
    }

    static func describe(_ label: String, firstBankDies: Int = 0, firstBankDevices: Int = 0) -> Description {
        let lower = label.lowercased()
        let number = trailingNumber(label)
        func numbered(_ base: String, _ value: Int?) -> String {
            value.map { "\(base) \($0)" } ?? base
        }
        let secondBank = isSecondBank(label)
        if lower.contains("tdie") {
            let index = number.map { secondBank && firstBankDies > 0 ? $0 + firstBankDies : $0 }
            let suffix = secondBank && firstBankDies == 0 ? " (2)" : ""
            return Description(kind: .processor, name: numbered("Die", index) + suffix)
        }
        if lower.contains("pacc") {
            return Description(kind: .processor, name: numbered("Performance Core", number.map { $0 + 1 }))
        }
        if lower.contains("eacc") {
            return Description(kind: .processor, name: numbered("Efficiency Core", number.map { $0 + 1 }))
        }
        if lower.hasPrefix("gpu") {
            return Description(kind: .graphics, name: numbered("GPU", number.map { $0 + 1 }))
        }
        if lower.contains("nand") || lower.contains("ssd") {
            guard let number, number > 0 else { return Description(kind: .storage, name: "SSD") }
            return Description(kind: .storage, name: "SSD \(number + 1)")
        }
        if lower.contains("battery") || lower.contains("gas gauge") {
            return Description(kind: .battery, name: "Battery")
        }
        if lower.contains("tdev") {
            let index = number.map { secondBank && firstBankDevices > 0 ? $0 + firstBankDevices : $0 }
            let suffix = secondBank && firstBankDevices == 0 ? " (2)" : ""
            return Description(kind: .other, name: numbered("Board", index) + suffix)
        }
        if lower.hasPrefix("soc") {
            return Description(kind: .other, name: numbered("SoC", number.map { $0 + 1 }))
        }
        if lower.hasPrefix("ane") {
            return Description(kind: .other, name: numbered("Neural Engine", number.map { $0 + 1 }))
        }
        if lower.hasPrefix("isp") {
            return Description(kind: .other, name: numbered("Image Processor", number.map { $0 + 1 }))
        }
        return Description(kind: .other, name: label)
    }

    static func describeAll(_ labels: [String]) -> [String: Description] {
        func firstBankCount(_ marker: String) -> Int {
            labels.filter { $0.lowercased().contains(marker) && !isSecondBank($0) }.compactMap(trailingNumber).max() ?? 0
        }
        let dies = firstBankCount("tdie")
        let devices = firstBankCount("tdev")
        return Dictionary(uniqueKeysWithValues: labels.map { ($0, describe($0, firstBankDies: dies, firstBankDevices: devices)) })
    }
}

enum SensorMonitor {
    struct Reading: Identifiable, Equatable, Sendable {
        let label: String
        let celsius: Double
        let kind: SensorKind
        let name: String

        var id: String { label }

        init(label: String, celsius: Double, description: SensorCatalog.Description? = nil) {
            let resolved = description ?? SensorCatalog.describe(label)
            self.label = label
            self.celsius = celsius
            self.kind = resolved.kind
            self.name = resolved.name
        }
    }

    struct Group: Identifiable, Equatable, Sendable {
        let kind: SensorKind
        let readings: [Reading]

        var id: SensorKind { kind }
    }

    struct Snapshot: Equatable, Sendable {
        var readings: [Reading] = []
        var fans: [SMCReader.Fan]? = nil
        var takenAt: TimeInterval = 0

        var cpuCelsius: Double? {
            let processor = readings.filter { $0.kind == .processor }
            guard !processor.isEmpty else { return nil }
            return processor.map(\.celsius).reduce(0, +) / Double(processor.count)
        }

        var primaryCelsius: Double? { cpuCelsius ?? hottest?.celsius }

        var hottest: Reading? { readings.max { $0.celsius < $1.celsius } }

        func groups(sortedBy sort: QuitXConfig.SensorSort) -> [Group] {
            Dictionary(grouping: readings, by: \.kind)
                .sorted { $0.key < $1.key }
                .map { kind, readings in
                    Group(kind: kind, readings: readings.sorted { lhs, rhs in
                        switch sort {
                        case .hottest where lhs.celsius != rhs.celsius:
                            return lhs.celsius > rhs.celsius
                        default:
                            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                        }
                    })
                }
        }
    }

    enum ThermalLevel: Equatable, Sendable {
        case normal
        case fair
        case serious
        case critical

        init(_ state: ProcessInfo.ThermalState) {
            switch state {
            case .nominal: self = .normal
            case .fair: self = .fair
            case .serious: self = .serious
            case .critical: self = .critical
            @unknown default: self = .normal
            }
        }

        var title: String {
            switch self {
            case .normal: "Normal"
            case .fair: "Warm"
            case .serious: "Throttling"
            case .critical: "Critical"
            }
        }

        var detail: String {
            switch self {
            case .normal: "Running at full speed"
            case .fair: "Fans may speed up"
            case .serious: "macOS is slowing the Mac to cool it"
            case .critical: "macOS is slowing the Mac hard to cool it"
            }
        }

        var isThrottling: Bool { self == .serious || self == .critical }
    }

    private typealias ClientCreate = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias SetMatching = @convention(c) (CFTypeRef, CFDictionary) -> Int32
    private typealias CopyServices = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    private typealias CopyProperty = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private typealias CopyEvent = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
    private typealias GetFloat = @convention(c) (CFTypeRef, Int32) -> Double

    private struct Functions {
        let create: ClientCreate
        let setMatching: SetMatching
        let copyServices: CopyServices
        let copyProperty: CopyProperty
        let copyEvent: CopyEvent
        let getFloat: GetFloat
    }

    private static let temperatureEventType: Int64 = 15
    private static let temperatureField: Int32 = 15 << 16
    static let plausibleRange = 1.0...150.0
    static let minimumInterval: TimeInterval = 5

    private static let functions: Functions? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY) else { return nil }
        func load<T>(_ name: String, as type: T.Type) -> T? {
            guard let symbol = dlsym(handle, name) else { return nil }
            return unsafeBitCast(symbol, to: type)
        }
        guard let create = load("IOHIDEventSystemClientCreate", as: ClientCreate.self),
              let setMatching = load("IOHIDEventSystemClientSetMatching", as: SetMatching.self),
              let copyServices = load("IOHIDEventSystemClientCopyServices", as: CopyServices.self),
              let copyProperty = load("IOHIDServiceClientCopyProperty", as: CopyProperty.self),
              let copyEvent = load("IOHIDServiceClientCopyEvent", as: CopyEvent.self),
              let getFloat = load("IOHIDEventGetFloatValue", as: GetFloat.self) else { return nil }
        return Functions(create: create, setMatching: setMatching, copyServices: copyServices, copyProperty: copyProperty, copyEvent: copyEvent, getFloat: getFloat)
    }()

    private static let cache = SensorCache()

    private final class SensorCache: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: (time: TimeInterval, snapshot: Snapshot)?

        func value(maxAge: TimeInterval, read: () -> Snapshot) -> Snapshot {
            let now = ProcessInfo.processInfo.systemUptime
            lock.lock()
            if let stored, now - stored.time < maxAge {
                lock.unlock()
                return stored.snapshot
            }
            lock.unlock()
            let fresh = read()
            lock.lock()
            stored = (now, fresh)
            lock.unlock()
            return fresh
        }
    }

    static func merged(_ raw: [(String, Double)]) -> [Reading] {
        var byLabel: [String: Double] = [:]
        for (label, celsius) in raw where plausibleRange.contains(celsius) && !SensorCatalog.isIgnored(label) {
            byLabel[label] = max(byLabel[label] ?? celsius, celsius)
        }
        let descriptions = SensorCatalog.describeAll(Array(byLabel.keys))
        return byLabel.map { Reading(label: $0.key, celsius: $0.value, description: descriptions[$0.key]) }
            .sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
    }

    static func readNow() -> Snapshot {
        Snapshot(readings: readTemperatures(), fans: SMCReader.fans(), takenAt: ProcessInfo.processInfo.systemUptime)
    }

    static func readTemperatures() -> [Reading] {
        guard let fn = functions, let client = fn.create(kCFAllocatorDefault)?.takeRetainedValue() else { return [] }
        let matching = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary
        _ = fn.setMatching(client, matching)
        guard let services = fn.copyServices(client)?.takeRetainedValue() as? [CFTypeRef] else { return [] }
        var raw: [(String, Double)] = []
        for service in services {
            guard let event = fn.copyEvent(service, temperatureEventType, 0, 0)?.takeRetainedValue() else { continue }
            let label = (fn.copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String) ?? "Sensor"
            raw.append((label, fn.getFloat(event, temperatureField)))
        }
        return merged(raw)
    }

    static func snapshot() -> Snapshot {
        cache.value(maxAge: minimumInterval, read: readNow)
    }

    static let isAvailable: Bool = !readTemperatures().isEmpty
}
