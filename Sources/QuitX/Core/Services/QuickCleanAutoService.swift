import Foundation
@preconcurrency import UserNotifications

@MainActor
final class QuickCleanAutoService {
    static let shared = QuickCleanAutoService()
    static let minimumNotificationBytes: Int64 = 1_000_000

    private let monitor: QuickCleanMonitor
    private var loopTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var debounceTask: Task<Void, Never>?
    private var lastAutoCleanAt: Date?

    private convenience init() {
        self.init(monitor: QuickCleanMonitor.shared)
    }

    init(monitor: QuickCleanMonitor) {
        self.monitor = monitor
    }

    static func shouldNotify(outcome: QuickCleanMonitor.Outcome) -> Bool {
        outcome.freedBytes >= minimumNotificationBytes
    }

    static func canAutoClean(lastRun: Date?, cooldown: TimeInterval, now: Date = Date()) -> Bool {
        guard let lastRun else { return true }
        return now.timeIntervalSince(lastRun) >= cooldown
    }

    func start() {
        guard loopTask == nil else { return }
        loopTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.evaluateNow()
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
    }

    func stop() {
        loopTask?.cancel()
        loopTask = nil
        tickTask?.cancel()
        tickTask = nil
        debounceTask?.cancel()
        debounceTask = nil
    }

    func scheduleEvaluate(delayNanoseconds: UInt64 = 1_500_000_000) {
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delayNanoseconds)
            guard !Task.isCancelled else { return }
            self?.evaluateNow(ignoreCooldown: true)
        }
    }

    func evaluateNow(ignoreCooldown: Bool = false) {
        let config = ConfigStore.shared.config
        guard config.quickCleanAutoEnabled, tickTask == nil else { return }
        tickTask = Task { [weak self] in
            await self?.tick(config: config, ignoreCooldown: ignoreCooldown)
            self?.tickTask = nil
        }
    }

    private func tick(config: QuitXConfig, ignoreCooldown: Bool) async {
        let maxAge = BatterySaver.isLowPowerMode
            ? max(config.quickCleanBackgroundMaxAge, 3600)
            : config.quickCleanBackgroundMaxAge
        guard ignoreCooldown || Self.canAutoClean(lastRun: lastAutoCleanAt, cooldown: maxAge) else { return }
        monitor.refreshIfStale(maxAge: maxAge)
        await monitor.waitForWork()
        guard !Task.isCancelled, ConfigStore.shared.config.quickCleanAutoEnabled else { return }
        let threshold = ConfigStore.shared.config.quickCleanAutoThresholdBytes
        let started = monitor.autoCleanIfNeeded(thresholdBytes: threshold) { outcome in
            if Self.shouldNotify(outcome: outcome) {
                Self.postNotification(outcome)
            }
        }
        if started {
            lastAutoCleanAt = Date()
            await monitor.waitForWork()
            lastAutoCleanAt = Date()
        }
    }

    private static func postNotification(_ outcome: QuickCleanMonitor.Outcome) {
        guard !QuitXConstants.isRunningTests, shouldNotify(outcome: outcome) else { return }
        let message = outcome.message
        Task {
            let center = UNUserNotificationCenter.current()
            var status = (await center.notificationSettings()).authorizationStatus
            if status == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
                status = (await center.notificationSettings()).authorizationStatus
            }
            guard status == .authorized else { return }
            let content = UNMutableNotificationContent()
            content.title = "Quick Clean ran automatically"
            content.body = message
            let request = UNNotificationRequest(
                identifier: "quitx-quickclean-\(UUID().uuidString)",
                content: content,
                trigger: nil
            )
            try? await center.add(request)
        }
    }
}
