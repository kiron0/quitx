import Foundation

/// Runs every in-process AppleScript on one serial queue. NSAppleScript is not thread-safe,
/// and concurrent scripts (an administrator prompt while Finder empties the Trash, for example)
/// can crash the OSA component.
enum AppleScriptRunner {
    static let queue = DispatchQueue(label: "quitx.applescript", qos: .userInitiated)

    static let userCanceledErrorNumber = -128

    enum AdministratorResult: Equatable, Sendable {
        case succeeded
        case cancelled
        case failed(String)
    }

    static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func stringLiteral(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"" + escaped + "\""
    }

    /// The command must be complete and self-contained: never point root at a file the
    /// user can write, or another process running as the user can change it before root runs it.
    static func administratorSource(for shellCommand: String) -> String {
        "do shell script \(stringLiteral(shellCommand)) with administrator privileges"
    }

    /// Runs `source` on the shared queue and returns NSAppleScript's error dictionary, if any.
    static func execute(_ source: String) async -> NSDictionary? {
        await withCheckedContinuation { continuation in
            queue.async {
                var errorInfo: NSDictionary?
                if let script = NSAppleScript(source: source) {
                    script.executeAndReturnError(&errorInfo)
                } else {
                    errorInfo = [NSAppleScript.errorMessage: "Could not compile AppleScript"]
                }
                continuation.resume(returning: errorInfo)
            }
        }
    }

    static func runAsAdministrator(_ shellCommand: String, fallbackError: String) async -> AdministratorResult {
        guard let errorInfo = await execute(administratorSource(for: shellCommand)) else {
            return .succeeded
        }
        if (errorInfo[NSAppleScript.errorNumber] as? Int) == userCanceledErrorNumber {
            return .cancelled
        }
        return .failed((errorInfo[NSAppleScript.errorMessage] as? String) ?? fallbackError)
    }
}
