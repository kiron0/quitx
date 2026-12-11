import AppKit
import Foundation

@MainActor
final class QuickCleanMonitor: ObservableObject {
    enum Phase: Equatable {
        case idle
        case scanning
        case cleaning
    }

    struct Outcome: Equatable {
        let freedBytes: Int64
        let removed: Int
        let skipped: Int

        var message: String {
            let freed = QuickCleanService.format(freedBytes)
            guard skipped > 0 else { return "Freed \(freed)" }
            return "Freed \(freed), \(skipped) couldn't be removed"
        }
    }

    typealias Scanner = @Sendable () async -> [QuickCleanGroup]
    typealias Remover = @Sendable ([URL]) async -> AppUninstaller.RemovalResult
    typealias RunningNames = @MainActor () -> Set<String>

    struct ChoiceStorage {
        let load: @MainActor () -> [String: Bool]
        let save: @MainActor ([String: Bool]) -> Void

        static func inMemory(_ initial: [String: Bool] = [:]) -> ChoiceStorage {
            final class Box { var value: [String: Bool] = [:] }
            let box = Box()
            box.value = initial
            return ChoiceStorage(load: { box.value }, save: { box.value = $0 })
        }

        static var config: ChoiceStorage {
            ChoiceStorage(
                load: { ConfigStore.shared.config.quickCleanChoices },
                save: { choices in
                    guard ConfigStore.shared.config.quickCleanChoices != choices else { return }
                    ConfigStore.shared.config.quickCleanChoices = choices
                    ConfigStore.shared.save()
                }
            )
        }
    }

    static let shared: QuickCleanMonitor = {
        let monitor = QuickCleanMonitor(choices: .config)
        monitor.observeRunningApps()
        return monitor
    }()

    @Published private(set) var groups: [QuickCleanGroup] = []
    @Published private(set) var selection: Set<QuickCleanGroup.Kind> = []
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var lastScan: Date?
    @Published var confirmationShown = false

    private let scanner: Scanner
    private let remover: Remover
    private let choices: ChoiceStorage
    private let runningNames: RunningNames
    private var scannedGroups: [QuickCleanGroup] = []
    private var runningObservers: [NSObjectProtocol] = []
    private var task: Task<Void, Never>?
    private var cleanInFlight = false
    private var unremovableBytes: [String: Int64] = [:]
    var onChange: (() -> Void)?

    init(
        scanner: @escaping Scanner = { await QuickCleanService.scan() },
        remover: @escaping Remover = { await AppUninstaller.removePermanently($0, allowAdministrator: false) },
        choices: ChoiceStorage = .inMemory(),
        runningNames: @escaping RunningNames = { QuickCleanService.runningAppNames() }
    ) {
        self.scanner = scanner
        self.remover = remover
        self.choices = choices
        self.runningNames = runningNames
    }

    var reclaimableBytes: Int64? {
        guard lastScan != nil else { return nil }
        return selectedBytes
    }

    var selectedBytes: Int64 {
        QuickCleanService.bytes(of: groups, selected: selection)
    }

    var selectedItemCount: Int {
        groups.filter { selection.contains($0.kind) }.reduce(0) { $0 + $1.items.count }
    }

    var selectedTitles: [String] {
        groups.filter { selection.contains($0.kind) }.map(\.title)
    }

    func isStale(maxAge: TimeInterval, now: Date = Date()) -> Bool {
        guard let lastScan else { return true }
        return now.timeIntervalSince(lastScan) >= maxAge
    }

    func refreshIfStale(maxAge: TimeInterval) {
        guard phase == .idle, isStale(maxAge: maxAge) else { return }
        rescan()
    }

    func rescan() {
        guard !cleanInFlight else { return }
        task?.cancel()
        phase = .scanning
        let scanner = scanner
        task = Task { [weak self] in
            let found = await scanner()
            guard !Task.isCancelled, let self else { return }
            self.apply(found)
        }
    }

    func waitForWork() async {
        await task?.value
    }

    func apply(_ found: [QuickCleanGroup]) {
        scannedGroups = found
        let foundIDs = Set(found.flatMap(\.items).map(\.id))
        unremovableBytes = unremovableBytes.filter { foundIDs.contains($0.key) }
        publishCleanableGroups()
        lastScan = Date()
        phase = .idle
        onChange?()
    }

    func refreshRunningApps() {
        guard lastScan != nil, phase == .idle else { return }
        let before = groups
        publishCleanableGroups()
        if groups != before { onChange?() }
    }

    func observeRunningApps() {
        guard runningObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        runningObservers = [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification].map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshRunningApps() }
            }
        }
    }

    private func publishCleanableGroups() {
        let cleanable = QuickCleanService.withoutRunningAppCaches(scannedGroups, runningNames: runningNames())
        selection = Self.selection(found: cleanable, choices: choices.load())
        if groups != cleanable { groups = cleanable }
    }

    nonisolated static func selection(
        found: [QuickCleanGroup],
        choices: [String: Bool]
    ) -> Set<QuickCleanGroup.Kind> {
        Set(found.filter { choices[$0.kind.rawValue] ?? $0.isSelectedByDefault }.map(\.kind))
    }

    func toggle(_ kind: QuickCleanGroup.Kind) {
        guard phase == .idle, groups.contains(where: { $0.kind == kind }) else { return }
        if selection.contains(kind) {
            selection.remove(kind)
        } else {
            selection.insert(kind)
        }
        var saved = choices.load()
        saved[kind.rawValue] = selection.contains(kind)
        choices.save(saved)
    }

    func requestClean() {
        guard phase == .idle, selectedBytes > 0 else { return }
        confirmationShown = true
    }

    func cancelClean() {
        confirmationShown = false
    }

    var autoCleanKinds: Set<QuickCleanGroup.Kind> {
        selection.intersection(QuickCleanService.autoCleanKinds(for: groups))
    }

    var autoCleanBytes: Int64 {
        let kinds = autoCleanKinds
        return groups.filter { kinds.contains($0.kind) }.flatMap(\.items).reduce(Int64(0)) { total, item in
            total + max(0, item.bytes - (unremovableBytes[item.id] ?? 0))
        }
    }

    func shouldAutoClean(thresholdBytes: Int64) -> Bool {
        phase == .idle && !confirmationShown && lastScan != nil && thresholdBytes > 0 && autoCleanBytes >= thresholdBytes
    }

    @discardableResult
    func autoCleanIfNeeded(thresholdBytes: Int64, completion: @escaping (Outcome) -> Void) -> Bool {
        refreshRunningApps()
        guard shouldAutoClean(thresholdBytes: thresholdBytes) else { return false }
        clean(kinds: autoCleanKinds, completion: completion)
        return true
    }

    func clean(completion: @escaping (Outcome) -> Void) {
        confirmationShown = false
        clean(kinds: selection, completion: completion)
    }

    private func clean(
        kinds: Set<QuickCleanGroup.Kind>,
        completion: @escaping (Outcome) -> Void
    ) {
        guard phase == .idle else { return }
        let running = runningNames()
        let chosen = groups.filter { kinds.contains($0.kind) }.flatMap(\.items)
            .filter { QuickCleanService.isSafeToCleanNow($0, runningNames: running) }
        guard !chosen.isEmpty else { return }
        task?.cancel()
        phase = .cleaning
        cleanInFlight = true
        let remover = remover
        let scanner = scanner
        task = Task { [weak self] in
            let result = await remover(chosen.map(\.url))
            guard let self else { return }
            self.phase = .scanning
            let found = await scanner()
            let removedPaths = Set(result.trashed.map { $0.standardizedFileURL.path })
            let failedPaths = Set(result.failed.map { $0.url.standardizedFileURL.path })
            let afterById = Dictionary(
                found.flatMap(\.items).map { ($0.id, $0.bytes) },
                uniquingKeysWith: { first, _ in first }
            )
            let freed = chosen.reduce(Int64(0)) { total, item in
                if removedPaths.contains(item.id) {
                    return total + item.bytes
                }
                if failedPaths.contains(item.id) {
                    let remaining = afterById[item.id] ?? item.bytes
                    return total + max(0, item.bytes - remaining)
                }
                return total
            }
            for item in chosen {
                let remaining = failedPaths.contains(item.id) ? afterById[item.id] ?? 0 : 0
                self.unremovableBytes[item.id] = remaining > 0 ? remaining : nil
            }
            let outcome = Outcome(freedBytes: freed, removed: removedPaths.count, skipped: result.failed.count)
            self.cleanInFlight = false
            self.apply(found)
            completion(outcome)
        }
    }
}
