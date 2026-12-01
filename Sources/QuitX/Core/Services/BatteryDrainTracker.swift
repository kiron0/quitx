import AppKit
import Foundation

struct BatteryDrainEntry: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let bundleId: String?
    let bundleURL: URL?
    let isRegular: Bool
    let mainPids: [pid_t]
    /// Share of all energy (or CPU time) used by the listed apps in the window, 0...1.
    let share: Double
    /// Average power in watts. Nil when the Mac doesn't report per-process energy.
    let averageWatts: Double?
    let cpuSeconds: Double
}

/// Rolling per-app energy use, built from the kernel's cumulative per-process counters.
struct BatteryDrainLedger {
    struct Interval {
        let end: Date
        let duration: TimeInterval
        let energy: [String: UInt64]
        let cpu: [String: UInt64]
    }

    struct GroupInfo: Equatable {
        let name: String
        let bundleId: String?
        let bundleURL: URL?
        let isRegular: Bool
        let mainPids: [pid_t]
    }

    var window: TimeInterval = 3600
    private(set) var intervals: [Interval] = []
    private(set) var info: [String: GroupInfo] = [:]
    private var previous: ResourceCapture?

    var lastCaptureDate: Date? { previous?.date }

    var coveredSeconds: TimeInterval {
        intervals.reduce(0) { $0 + $1.duration }
    }

    /// Rows below this are noise on an idle Mac.
    static let minimumWatts = 0.01
    static let minimumCPUShare = 0.002

    mutating func record(_ capture: ResourceCapture) {
        defer { previous = capture }
        for group in capture.groups where !group.isSystem {
            info[group.id] = GroupInfo(
                name: group.name,
                bundleId: group.bundleId,
                bundleURL: group.bundleURL,
                isRegular: group.isRegular,
                mainPids: group.mainPids
            )
        }
        guard let previous, capture.date > previous.date else { return }

        var energy: [String: UInt64] = [:]
        var cpu: [String: UInt64] = [:]
        for group in capture.groups where !group.isSystem {
            var groupEnergy: UInt64 = 0
            var groupCPU: UInt64 = 0
            for pid in group.pids {
                guard let now = capture.samples[pid] else { continue }
                let delta = Self.delta(now: now, before: previous.samples[pid], previousTicks: previous.ticks)
                groupEnergy &+= delta.energy
                groupCPU &+= delta.cpu
            }
            if groupEnergy > 0 { energy[group.id] = groupEnergy }
            if groupCPU > 0 { cpu[group.id] = groupCPU }
        }
        intervals.append(Interval(
            end: capture.date,
            duration: capture.date.timeIntervalSince(previous.date),
            energy: energy,
            cpu: cpu
        ))
        prune(now: capture.date)
    }

    /// Counters only grow for one process. A process that started after the previous capture
    /// counts in full; a missing or shrinking counter means a reused PID, so nothing is counted.
    static func delta(
        now: ProcessResourceSample,
        before: ProcessResourceSample?,
        previousTicks: UInt64
    ) -> (energy: UInt64, cpu: UInt64) {
        if let before, before.startTicks == now.startTicks {
            return (
                now.billedEnergy >= before.billedEnergy ? now.billedEnergy - before.billedEnergy : 0,
                now.cpuTime >= before.cpuTime ? now.cpuTime - before.cpuTime : 0
            )
        }
        guard now.startTicks >= previousTicks else { return (0, 0) }
        return (now.billedEnergy, now.cpuTime)
    }

    mutating func prune(now: Date) {
        intervals.removeAll { now.timeIntervalSince($0.end) >= window }
        let live = Set(intervals.flatMap { Array($0.energy.keys) + Array($0.cpu.keys) })
        let current = Set(previous?.groups.map(\.id) ?? [])
        info = info.filter { live.contains($0.key) || current.contains($0.key) }
    }

    func ranking(limit: Int = 6) -> [BatteryDrainEntry] {
        guard !intervals.isEmpty else { return [] }
        var energy: [String: UInt64] = [:]
        var cpu: [String: UInt64] = [:]
        for interval in intervals {
            for (id, value) in interval.energy { energy[id, default: 0] &+= value }
            for (id, value) in interval.cpu { cpu[id, default: 0] &+= value }
        }
        let useEnergy = energy.values.contains { $0 > 0 }
        let metric = useEnergy ? energy : cpu
        let total = Double(metric.values.reduce(UInt64(0), &+))
        guard total > 0 else { return [] }
        let seconds = max(1, coveredSeconds)

        let minimum = useEnergy
            ? Self.minimumWatts * 1_000_000_000 * seconds
            : Self.minimumCPUShare * 1_000_000_000 * seconds
        return metric
            .filter { Double($0.value) >= minimum && info[$0.key] != nil }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .prefix(limit)
            .map { id, value in
                let group = info[id]!
                return BatteryDrainEntry(
                    id: id,
                    name: group.name,
                    bundleId: group.bundleId,
                    bundleURL: group.bundleURL,
                    isRegular: group.isRegular,
                    mainPids: group.mainPids,
                    share: Double(value) / total,
                    averageWatts: useEnergy ? Double(energy[id] ?? 0) / 1_000_000_000 / seconds : nil,
                    cpuSeconds: Double(cpu[id] ?? 0) / 1_000_000_000
                )
            }
    }

    static func wattsText(_ watts: Double) -> String {
        if watts >= 10 { return String(format: "%.0f W", watts) }
        if watts >= 0.1 { return String(format: "%.1f W", watts) }
        return String(format: "%.0f mW", watts * 1000)
    }

    static func coverageText(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes >= 55 { return "last hour" }
        if minutes < 1 { return "last minute" }
        return "last \(minutes) min"
    }
}

@MainActor
final class BatteryDrainTracker: ObservableObject {
    static let shared = BatteryDrainTracker()

    static let backgroundInterval: TimeInterval = 60
    static let visibleInterval: TimeInterval = 10

    @Published var entries: [BatteryDrainEntry] = []
    @Published var coveredSeconds: TimeInterval = 0
    @Published var hasReading = false
    @Published private(set) var quittingIDs: Set<String> = []

    private var ledger = BatteryDrainLedger()
    private var loopTask: Task<Void, Never>?
    private var captureTask: Task<Void, Never>?

    func start() {
        guard loopTask == nil else { return }
        loopTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.capture()
                try? await Task.sleep(nanoseconds: UInt64(Self.backgroundInterval * 1_000_000_000))
            }
        }
    }

    func stop() {
        loopTask?.cancel()
        loopTask = nil
        captureTask?.cancel()
        captureTask = nil
    }

    /// Called while the Battery window is open, so the list fills in quickly.
    func refreshIfStale(now: Date = Date()) {
        guard captureTask == nil else { return }
        if let last = ledger.lastCaptureDate, now.timeIntervalSince(last) < Self.visibleInterval { return }
        captureTask = Task { [weak self] in
            await self?.capture()
            self?.captureTask = nil
        }
    }

    private func capture() async {
        let capture = await AppProcessGrouping.captureWithResources()
        guard !Task.isCancelled else { return }
        ledger.record(capture)
        let ranked = ledger.ranking()
        if entries != ranked { entries = ranked }
        coveredSeconds = ledger.coveredSeconds
        hasReading = !ledger.intervals.isEmpty
    }

    func quit(_ entry: BatteryDrainEntry) async -> Bool {
        guard quittingIDs.insert(entry.id).inserted else { return false }
        defer { quittingIDs.remove(entry.id) }
        let app = AppProcessGroup(
            id: entry.id,
            name: entry.name,
            bundleId: entry.bundleId,
            bundleURL: entry.bundleURL,
            mainPids: entry.mainPids,
            pids: Set(entry.mainPids),
            isRegular: entry.isRegular
        ).appInfo
        let results = await QuitService.shared.quit(apps: [app], force: false)
        let succeeded = results.first?.success == true
        if succeeded {
            RecentlyQuitService.shared.record(app: app)
            entries.removeAll { $0.id == entry.id }
        }
        return succeeded
    }
}
