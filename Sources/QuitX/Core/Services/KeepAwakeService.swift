import Foundation
import IOKit.pwr_mgt

@MainActor
final class KeepAwakeService: ObservableObject {
    static let shared = KeepAwakeService()

    struct Duration: Hashable, Identifiable, Sendable {
        let minutes: Int?

        var id: Int { minutes ?? 0 }

        var title: String {
            guard let minutes else { return "Until Turned Off" }
            if minutes < 60 { return "\(minutes) Minutes" }
            let hours = minutes / 60
            return hours == 1 ? "1 Hour" : "\(hours) Hours"
        }

        static let indefinitely = Duration(minutes: nil)
        static let choices: [Duration] = [.indefinitely, Duration(minutes: 15), Duration(minutes: 60), Duration(minutes: 120), Duration(minutes: 300)]
    }

    @Published private(set) var isActive = false
    @Published private(set) var endsAt: Date?
    @Published private(set) var keepsDisplayOn = false
    @Published private(set) var errorMessage: String?

    private var assertionIDs: [IOPMAssertionID] = []
    private var timer: Task<Void, Never>?
    private let reason = "QuitX Keep Awake" as CFString

    private init() {}

    static func assertionTypes(keepDisplayOn: Bool) -> [String] {
        keepDisplayOn
            ? [kIOPMAssertionTypePreventUserIdleDisplaySleep as String, kIOPMAssertionTypePreventUserIdleSystemSleep as String]
            : [kIOPMAssertionTypePreventUserIdleSystemSleep as String]
    }

    static func endDate(for duration: Duration, now: Date = Date()) -> Date? {
        duration.minutes.map { now.addingTimeInterval(TimeInterval($0 * 60)) }
    }

    func start(_ duration: Duration, keepDisplayOn: Bool? = nil) {
        let keepDisplayOn = keepDisplayOn ?? ConfigStore.shared.config.keepAwakeDisplay
        releaseAssertions()
        errorMessage = nil
        var created: [IOPMAssertionID] = []
        for type in Self.assertionTypes(keepDisplayOn: keepDisplayOn) {
            var id = IOPMAssertionID(0)
            if IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), reason, &id) == kIOReturnSuccess {
                created.append(id)
            }
        }
        guard !created.isEmpty else {
            errorMessage = "macOS refused to keep the Mac awake."
            stop()
            return
        }
        assertionIDs = created
        isActive = true
        keepsDisplayOn = keepDisplayOn
        endsAt = Self.endDate(for: duration)
        scheduleEnd()
        StatusItemController.shared?.keepAwakeChanged()
    }

    func toggle() {
        if isActive {
            stop()
        } else {
            start(.indefinitely)
        }
    }

    func stop() {
        releaseAssertions()
        timer?.cancel()
        timer = nil
        isActive = false
        endsAt = nil
        keepsDisplayOn = false
        StatusItemController.shared?.keepAwakeChanged()
    }

    func setKeepDisplayOn(_ value: Bool) {
        ConfigStore.shared.config.keepAwakeDisplay = value
        ConfigStore.shared.save()
        guard isActive else { return }
        let remaining = endsAt.map { max(1, Int(($0.timeIntervalSinceNow / 60).rounded(.up))) }
        start(Duration(minutes: remaining), keepDisplayOn: value)
    }

    var statusText: String {
        guard isActive else { return "Off" }
        guard let endsAt else { return "On until turned off" }
        return "On until \(endsAt.formatted(date: .omitted, time: .shortened))"
    }

    private func scheduleEnd() {
        timer?.cancel()
        guard let endsAt else { return }
        timer = Task { [weak self] in
            let delay = max(0, endsAt.timeIntervalSinceNow)
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    private func releaseAssertions() {
        for id in assertionIDs {
            IOPMAssertionRelease(id)
        }
        assertionIDs = []
    }
}
