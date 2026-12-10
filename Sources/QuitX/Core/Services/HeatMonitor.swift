import Combine
import Foundation
@preconcurrency import UserNotifications

struct HeatAlertGate: Equatable, Sendable {
    static let sustain: TimeInterval = 120
    static let hysteresis: Double = 5

    private(set) var breachStart: Date?
    private(set) var armed = true

    mutating func evaluate(celsius: Double?, thresholdC: Double, now: Date) -> Bool {
        guard let celsius else {
            breachStart = nil
            return false
        }
        if celsius < thresholdC - Self.hysteresis {
            armed = true
        }
        if celsius >= thresholdC {
            breachStart = breachStart ?? now
        } else {
            breachStart = nil
        }
        guard armed, let breachStart, now.timeIntervalSince(breachStart) >= Self.sustain else { return false }
        armed = false
        return true
    }

    static func message(celsius: Double, unit: QuitXConfig.TemperatureUnit, level: SensorMonitor.ThermalLevel) -> String {
        let minutes = Int(sustain / 60)
        var text = "The processor has been at \(unit.format(celsius)) or more for \(minutes) minutes."
        if level.isThrottling {
            text += " macOS is slowing the Mac down to cool it."
        }
        return text + " Quitting busy apps can help."
    }
}

@MainActor
final class HeatMonitor {
    static let shared = HeatMonitor()
    static let sampleInterval: TimeInterval = 15

    private var gate = HeatAlertGate()
    private var loopTask: Task<Void, Never>?
    private var configObserver: AnyCancellable?

    private init() {}

    func start() {
        configObserver = ConfigStore.shared.$config
            .map(\.heatAlertEnabled)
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
        gate = HeatAlertGate()
    }

    private func tick() async {
        guard ConfigStore.shared.config.heatAlertEnabled else { return }
        let snapshot = await Task.detached(priority: .utility) { SensorMonitor.snapshot() }.value
        guard !Task.isCancelled else { return }
        let config = ConfigStore.shared.config
        guard config.heatAlertEnabled else { return }
        let celsius = snapshot.primaryCelsius
        guard gate.evaluate(celsius: celsius, thresholdC: Double(config.heatAlertThresholdC), now: Date()), let celsius else { return }
        let level = SensorMonitor.ThermalLevel(ProcessInfo.processInfo.thermalState)
        post(body: HeatAlertGate.message(celsius: celsius, unit: config.temperatureUnit, level: level))
    }

    private func post(body: String) {
        guard !QuitXConstants.isRunningTests else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            var status = (await center.notificationSettings()).authorizationStatus
            if status == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
                status = (await center.notificationSettings()).authorizationStatus
            }
            guard status == .authorized else { return }
            let content = UNMutableNotificationContent()
            content.title = "Your Mac is running hot"
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(identifier: "quitx-heat", content: content, trigger: nil)
            try? await center.add(request)
        }
    }
}
