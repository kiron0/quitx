import Foundation
import IOKit.ps

enum BatterySaver {

    static func isOnBattery(descriptions: [[String: Any]]) -> Bool {
        let batteryValue = kIOPSBatteryPowerValue as String
        let stateKey = kIOPSPowerSourceStateKey as String
        return descriptions.contains { ($0[stateKey] as? String) == batteryValue }
    }

    static func currentDescriptions() -> [[String: Any]] {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return [] }
        return list.compactMap {
            IOPSGetPowerSourceDescription(blob, $0)?.takeUnretainedValue() as? [String: Any]
        }
    }

    static var isLowPowerMode: Bool {
        ProcessInfo.processInfo.isLowPowerModeEnabled
    }

    enum LowPowerToggleResult: Equatable, Sendable {
        case applied(Bool)
        case cancelled
        case failed(String)
    }

    static func pmsetFlag(isACPower: Bool) -> String {
        isACPower ? "-c" : "-b"
    }

    static func pmsetArguments(enabled: Bool, isACPower: Bool) -> [String] {
        [pmsetFlag(isACPower: isACPower), "lowpowermode", enabled ? "1" : "0"]
    }

    static func pmsetCommand(enabled: Bool, isACPower: Bool) -> String {
        "/usr/bin/pmset \(pmsetArguments(enabled: enabled, isACPower: isACPower).joined(separator: " "))"
    }

    static func setLowPowerMode(_ enabled: Bool, isACPower: Bool) -> LowPowerToggleResult {
        let command = pmsetCommand(enabled: enabled, isACPower: isACPower)
        let script = "do shell script \"\(command)\" with administrator privileges"
        var errorInfo: NSDictionary?
        guard let appleScript = NSAppleScript(source: script) else {
            return .failed("Could not initialize administrator prompt")
        }
        appleScript.executeAndReturnError(&errorInfo)
        if let errorInfo {
            let code = errorInfo[NSAppleScript.errorNumber] as? Int
            if code == -128 {
                return .cancelled
            }
            let message = (errorInfo[NSAppleScript.errorMessage] as? String) ?? "Failed to update Low Power Mode"
            return .failed(message)
        }
        return .applied(enabled)
    }

    static func menuBarInterval(refreshSeconds: Int, lowPowerMode: Bool) -> UInt64 {
        let seconds = max(1, min(60, refreshSeconds))
        return UInt64(lowPowerMode ? max(5, seconds) : seconds) * 1_000_000_000
    }

    static func percentText(_ value: Double) -> String {
        String(format: "%.0f%%", value)
    }

    static func memoryPercentText(bytes: UInt64, totalBytes: UInt64 = ProcessInfo.processInfo.physicalMemory) -> String {
        guard totalBytes > 0 else { return "0%" }
        let pct = (Double(bytes) / Double(totalBytes)) * 100.0
        return percentText(pct)
    }

    static func compactMemoryText(bytes: UInt64, unit: QuitXConfig.MenuBarMemoryUnit = .gb, totalBytes: UInt64 = ProcessInfo.processInfo.physicalMemory) -> String {
        switch unit {
        case .gb:
            let gb = Double(bytes) / 1_073_741_824
            if gb >= 1 {
                return String(format: "%.1fG", gb)
            }
            return String(format: "%.0fM", Double(bytes) / 1_048_576)
        case .percentage:
            return memoryPercentText(bytes: bytes, totalBytes: totalBytes)
        }
    }

    static func menuBarText(
        cpu: Double,
        memoryUsedBytes: UInt64,
        enabled: Bool,
        unit: QuitXConfig.MenuBarMemoryUnit = .gb,
        totalBytes: UInt64 = ProcessInfo.processInfo.physicalMemory
    ) -> String? {
        guard enabled else { return nil }
        let memStr: String
        switch unit {
        case .gb:
            memStr = MemoryFormatter.format(bytes: memoryUsedBytes)
        case .percentage:
            memStr = memoryPercentText(bytes: memoryUsedBytes, totalBytes: totalBytes)
        }
        return "CPU \(percentText(cpu)) · Memory \(memStr)"
    }
}
