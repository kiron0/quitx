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

    static let lowPowerSudoersPath = "/private/etc/sudoers.d/quitx-lowpowermode"

    static func pmsetFlag(isACPower: Bool) -> String {
        isACPower ? "-c" : "-b"
    }

    static func pmsetArguments(enabled: Bool, isACPower: Bool) -> [String] {
        [pmsetFlag(isACPower: isACPower), "lowpowermode", enabled ? "1" : "0"]
    }

    static func pmsetCommand(enabled: Bool, isACPower: Bool) -> String {
        "/usr/bin/pmset \(pmsetArguments(enabled: enabled, isACPower: isACPower).joined(separator: " "))"
    }

    static func isValidSudoUser(_ username: String) -> Bool {
        guard !username.isEmpty, let first = username.first, first != "-" else { return false }
        return username.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 48 && scalar.value <= 57)
                || (scalar.value >= 65 && scalar.value <= 90)
                || (scalar.value >= 97 && scalar.value <= 122)
                || scalar == "."
                || scalar == "_"
                || scalar == "-"
        }
    }

    static func sudoersEntry(username: String = NSUserName()) -> String? {
        guard isValidSudoUser(username) else { return nil }
        let commands = [
            pmsetCommand(enabled: false, isACPower: false),
            pmsetCommand(enabled: true, isACPower: false),
            pmsetCommand(enabled: false, isACPower: true),
            pmsetCommand(enabled: true, isACPower: true)
        ].joined(separator: ", ")
        return "\(username) ALL=(root) NOPASSWD: \(commands)\n"
    }

    static func hasLowPowerPermission() async -> Bool {
        guard FileManager.default.fileExists(atPath: lowPowerSudoersPath) else { return false }
        let args = ["-n", "-l", "/usr/bin/pmset"] + pmsetArguments(enabled: true, isACPower: false)
        let output = await ProcessRunner.run(executable: "/usr/bin/sudo", arguments: args, timeout: 3)
        return output?.status == 0 && output?.timedOut == false
    }

    static func grantLowPowerPermission() -> LowPowerToggleResult {
        guard let entry = sudoersEntry() else {
            return .failed("Invalid username for sudoers entry")
        }
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("quitx-sudoers-\(UUID().uuidString)")
        do {
            try entry.write(to: tempFile, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tempFile.path)
        } catch {
            return .failed("Failed to prepare permission file")
        }
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let quotedTemp = shellQuoted(tempFile.path)
        let quotedDest = shellQuoted(lowPowerSudoersPath)
        let shellCommand = "/usr/sbin/visudo -cf \(quotedTemp) && /usr/bin/install -o root -g wheel -m 0440 \(quotedTemp) \(quotedDest)"
        return runWithAdministratorPrivileges(shellCommand, fallbackError: "Failed to grant Low Power Mode permission")
    }

    static func revokeLowPowerPermission() -> LowPowerToggleResult {
        guard FileManager.default.fileExists(atPath: lowPowerSudoersPath) else {
            return .applied(false)
        }
        let quotedDest = shellQuoted(lowPowerSudoersPath)
        return runWithAdministratorPrivileges("/bin/rm -f \(quotedDest)", fallbackError: "Failed to remove Low Power Mode permission")
    }

    static func setLowPowerMode(_ enabled: Bool, isACPower: Bool) -> LowPowerToggleResult {
        let args = ["-n", "/usr/bin/pmset"] + pmsetArguments(enabled: enabled, isACPower: isACPower)
        guard let output = ProcessRunner.runSync(
            executable: "/usr/bin/sudo",
            arguments: args,
            timeout: 5,
            mergeStandardError: true
        ) else {
            return .failed("Could not run pmset")
        }
        if output.status == 0 && !output.timedOut {
            return .applied(enabled)
        }
        let detail = output.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return .failed(detail.isEmpty ? "Low Power Mode permission required" : detail)
    }

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func runWithAdministratorPrivileges(_ shellCommand: String, fallbackError: String) -> LowPowerToggleResult {
        let escaped = shellCommand
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(escaped)\" with administrator privileges"
        var errorInfo: NSDictionary?
        guard let appleScript = NSAppleScript(source: script) else {
            return .failed("Could not initialize administrator prompt")
        }
        appleScript.executeAndReturnError(&errorInfo)
        if let errorInfo {
            if (errorInfo[NSAppleScript.errorNumber] as? Int) == -128 {
                return .cancelled
            }
            let message = (errorInfo[NSAppleScript.errorMessage] as? String) ?? fallbackError
            return .failed(message)
        }
        return .applied(true)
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
