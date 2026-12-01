import AppKit
import Combine
import Foundation
@preconcurrency import UserNotifications

struct LeakFinding: Equatable, Sendable {
    let growthBytes: UInt64
    let currentBytes: UInt64
    let duration: TimeInterval
}

/// Spots memory that keeps climbing. A single spike or a value that rises and falls back is
/// normal; a leak grows step after step and doesn't come back down.
enum LeakDetector {
    struct Point: Equatable, Sendable {
        let date: Date
        let bytes: UInt64
    }

    static let window: TimeInterval = 2 * 60 * 60
    static let minimumSpan: TimeInterval = 60 * 60
    static let minimumPoints = 6
    static let risingShare = 0.7
    /// Dips smaller than this share of the value still count as holding steady.
    static let noiseShare = 0.02
    /// The latest value must stay within this share of the peak, or memory was released.
    static let peakTolerance = 0.1

    static func evaluate(_ history: [Point], thresholdBytes: UInt64, now: Date) -> LeakFinding? {
        let points = history.filter { now.timeIntervalSince($0.date) <= window }
        guard points.count >= minimumPoints,
              let first = points.first, let last = points.last,
              last.date.timeIntervalSince(first.date) >= minimumSpan,
              last.bytes > first.bytes
        else { return nil }
        let growth = last.bytes - first.bytes
        guard thresholdBytes > 0, growth >= thresholdBytes else { return nil }

        var rising = 0
        for (before, after) in zip(points, points.dropFirst()) {
            let noise = Double(before.bytes) * noiseShare
            if Double(after.bytes) >= Double(before.bytes) - noise { rising += 1 }
        }
        guard Double(rising) / Double(points.count - 1) >= risingShare else { return nil }

        let peak = points.map(\.bytes).max() ?? last.bytes
        guard Double(last.bytes) >= Double(peak) * (1 - peakTolerance) else { return nil }

        return LeakFinding(growthBytes: growth, currentBytes: last.bytes, duration: last.date.timeIntervalSince(first.date))
    }

    /// Alert again only after another full threshold of growth, or after the cooldown.
    static func shouldNotify(
        finding: LeakFinding,
        lastNotifiedBytes: UInt64?,
        lastNotifiedAt: Date?,
        thresholdBytes: UInt64,
        now: Date,
        cooldown: TimeInterval = 6 * 60 * 60
    ) -> Bool {
        guard let lastNotifiedBytes, let lastNotifiedAt else { return true }
        if now.timeIntervalSince(lastNotifiedAt) >= cooldown { return true }
        return finding.currentBytes >= lastNotifiedBytes &+ thresholdBytes
    }

    static func message(name: String, finding: LeakFinding) -> String {
        let growth = MemoryFormatter.format(bytes: finding.growthBytes)
        let current = MemoryFormatter.format(bytes: finding.currentBytes)
        let minutes = Int((finding.duration / 60).rounded())
        let span = minutes >= 90 ? String(format: "%.1f h", Double(minutes) / 60) : "\(minutes) min"
        return "\(name) grew by \(growth) in \(span) and now uses \(current). Restarting it usually gets the memory back."
    }
}

@MainActor
final class LeakMonitor {
    static let shared = LeakMonitor()

    static let sampleInterval: TimeInterval = 5 * 60
    nonisolated static let categoryIdentifier = "quitx.leak"
    nonisolated static let identifierPrefix = "quitx-leak-"
    nonisolated static let restartAction = "quitx.leak.restart"
    nonisolated static let quitAction = "quitx.leak.quit"
    nonisolated static let bundleKey = "bundleId"

    private var history: [String: [LeakDetector.Point]] = [:]
    private var names: [String: String] = [:]
    private var notified: [String: (bytes: UInt64, date: Date)] = [:]
    private var loopTask: Task<Void, Never>?
    private var configObserver: AnyCancellable?

    private init() {}

    func start() {
        registerCategory()
        configObserver = ConfigStore.shared.$config
            .map(\.leakAlertEnabled)
            .removeDuplicates()
            .sink { [weak self] enabled in
                Task { @MainActor [weak self] in
                    if enabled { self?.startLoop() } else { self?.stopLoop() }
                }
            }
    }

    func stop() {
        configObserver = nil
        stopLoop()
    }

    private func startLoop() {
        guard loopTask == nil else { return }
        loopTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(nanoseconds: UInt64(Self.sampleInterval * 1_000_000_000))
            }
        }
    }

    private func stopLoop() {
        loopTask?.cancel()
        loopTask = nil
        history.removeAll()
        notified.removeAll()
    }

    private func tick() async {
        let config = ConfigStore.shared.config
        guard config.leakAlertEnabled else { return }
        let capture = await AppProcessGrouping.captureWithResources()
        guard !Task.isCancelled else { return }
        let now = capture.date
        let footprints = capture.footprints
        let excluded = Set(config.exclude.map { $0.lowercased() })
        let threshold = UInt64(max(256, config.leakAlertThresholdMB)) * 1_048_576

        var live = Set<String>()
        for group in capture.groups where group.isRegular && !group.isSystem {
            if let bid = group.bundleId?.lowercased(), excluded.contains(bid) { continue }
            if excluded.contains(group.name.lowercased()) { continue }
            live.insert(group.id)
            names[group.id] = group.name
            var points = history[group.id] ?? []
            points.append(.init(date: now, bytes: footprints[group.id] ?? 0))
            points.removeAll { now.timeIntervalSince($0.date) > LeakDetector.window }
            history[group.id] = points

            guard let finding = LeakDetector.evaluate(points, thresholdBytes: threshold, now: now) else { continue }
            let last = notified[group.id]
            guard LeakDetector.shouldNotify(
                finding: finding,
                lastNotifiedBytes: last?.bytes,
                lastNotifiedAt: last?.date,
                thresholdBytes: threshold,
                now: now
            ) else { continue }
            notified[group.id] = (finding.currentBytes, now)
            post(group: group, finding: finding)
        }
        history = history.filter { live.contains($0.key) }
        notified = notified.filter { live.contains($0.key) }
    }

    private func registerCategory() {
        let restart = UNNotificationAction(identifier: Self.restartAction, title: "Restart", options: [])
        let quit = UNNotificationAction(identifier: Self.quitAction, title: "Quit", options: [.destructive])
        let category = UNNotificationCategory(identifier: Self.categoryIdentifier, actions: [restart, quit], intentIdentifiers: [])
        let center = UNUserNotificationCenter.current()
        center.getNotificationCategories { existing in
            var categories = existing.filter { $0.identifier != Self.categoryIdentifier }
            categories.insert(category)
            center.setNotificationCategories(categories)
        }
    }

    private func post(group: AppProcessGroup, finding: LeakFinding) {
        guard let bundleId = group.bundleId else { return }
        let body = LeakDetector.message(name: group.name, finding: finding)
        let title = "\(group.name) keeps using more memory"
        Task {
            let center = UNUserNotificationCenter.current()
            var status = (await center.notificationSettings()).authorizationStatus
            if status == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
                status = (await center.notificationSettings()).authorizationStatus
            }
            guard status == .authorized else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.categoryIdentifier = Self.categoryIdentifier
            content.userInfo = [Self.bundleKey: bundleId]
            let request = UNNotificationRequest(
                identifier: Self.identifierPrefix + bundleId,
                content: content,
                trigger: nil
            )
            try? await center.add(request)
        }
    }

    /// Restart or quit every instance of the app named in a leak notification.
    func handle(action: String, bundleId: String) async {
        let group = AppProcessGrouping.groups(
            apps: AppProcessGrouping.runningApps().filter { $0.bundleId?.lowercased() == bundleId.lowercased() },
            parents: [:],
            paths: [:]
        ).first(where: \.isRegular)
        guard let app = group?.appInfo else { return }
        switch action {
        case Self.restartAction:
            _ = await RestartService.shared.restart(app: app)
        case Self.quitAction:
            let results = await QuitService.shared.quit(apps: [app], force: false)
            if results.first?.success == true {
                RecentlyQuitService.shared.record(app: app)
            }
        default:
            StatusItemController.shared?.showPopover()
            return
        }
        history.removeValue(forKey: group?.id ?? "")
        notified.removeValue(forKey: group?.id ?? "")
    }
}
