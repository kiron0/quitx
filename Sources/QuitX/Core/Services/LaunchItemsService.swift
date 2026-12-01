import AppKit
import Foundation

struct LaunchItem: Identifiable, Equatable, Sendable {
    enum Domain: String, CaseIterable, Sendable {
        case userAgent
        case systemAgent
        case systemDaemon

        var title: String {
            switch self {
            case .userAgent: return "Your Launch Agents"
            case .systemAgent: return "Launch Agents for All Users"
            case .systemDaemon: return "Launch Daemons"
            }
        }

        var detail: String {
            switch self {
            case .userAgent: return "Start when you log in. No password needed."
            case .systemAgent: return "Start when anyone logs in. Removing needs an administrator."
            case .systemDaemon: return "Run as root in the background. Changes need an administrator."
            }
        }

        var needsAdministrator: Bool { self != .userAgent }
    }

    enum State: Equatable, Sendable {
        case running
        case loaded
        case notLoaded
    }

    let plistURL: URL
    let label: String
    let domain: Domain
    let program: String?
    let runAtLoad: Bool
    let keepAlive: Bool
    let isDisabled: Bool
    let state: State
    let ownerName: String?
    let ownerURL: URL?
    let isOrphan: Bool

    var id: String { plistURL.path }

    var displayName: String { ownerName ?? label }

    var canChange: Bool { LaunchItemsService.isValidLabel(label) }
}

enum LaunchItemsService {
    static func directories(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [(URL, LaunchItem.Domain)] {
        [
            (home.appendingPathComponent("Library/LaunchAgents", isDirectory: true), .userAgent),
            (URL(fileURLWithPath: "/Library/LaunchAgents", isDirectory: true), .systemAgent),
            (URL(fileURLWithPath: "/Library/LaunchDaemons", isDirectory: true), .systemDaemon)
        ]
    }

    /// Labels go into launchctl service targets, so only the characters launchd labels use are allowed.
    static func isValidLabel(_ label: String) -> Bool {
        guard !label.isEmpty, label.count <= 255, label.first != "-" else { return false }
        return label.unicodeScalars.allSatisfy { scalar in
            CharacterSet.alphanumerics.contains(scalar) || "._-@".unicodeScalars.contains(scalar)
        }
    }

    struct ParsedPlist: Equatable {
        var label: String?
        var program: String?
        var runAtLoad = false
        var keepAlive = false
        var disabledKey = false
    }

    static func parse(_ data: Data) -> ParsedPlist {
        guard let plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] else {
            return ParsedPlist()
        }
        var parsed = ParsedPlist()
        parsed.label = plist["Label"] as? String
        parsed.program = (plist["Program"] as? String) ?? (plist["ProgramArguments"] as? [String])?.first
        parsed.runAtLoad = plist["RunAtLoad"] as? Bool ?? false
        if let keepAlive = plist["KeepAlive"] as? Bool {
            parsed.keepAlive = keepAlive
        } else {
            parsed.keepAlive = plist["KeepAlive"] is [String: Any]
        }
        parsed.disabledKey = plist["Disabled"] as? Bool ?? false
        return parsed
    }

    /// Parses `launchctl print-disabled` output into label to disabled.
    static func parseDisabled(_ output: String) -> [String: Bool] {
        var result: [String: Bool] = [:]
        for line in output.split(whereSeparator: \.isNewline) {
            let parts = line.components(separatedBy: "=>")
            guard parts.count == 2 else { continue }
            let label = parts[0].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            let value = parts[1].trimmingCharacters(in: .whitespaces)
            guard !label.isEmpty else { continue }
            result[label] = value.hasPrefix("disabled") || value.hasPrefix("true")
        }
        return result
    }

    static func parseState(printOutput output: String, status: Int32) -> LaunchItem.State {
        guard status == 0 else { return .notLoaded }
        for line in output.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("state = ") {
                return trimmed == "state = running" ? .running : .loaded
            }
        }
        return .loaded
    }

    static func serviceTarget(domain: LaunchItem.Domain, label: String, uid: uid_t = getuid()) -> String {
        domain == .systemDaemon ? "system/\(label)" : "gui/\(uid)/\(label)"
    }

    static func domainTarget(_ domain: LaunchItem.Domain, uid: uid_t = getuid()) -> String {
        domain == .systemDaemon ? "system" : "gui/\(uid)"
    }

    /// Finds the app an agent belongs to: the bundle its program runs from, else an installed
    /// app whose bundle ID matches the label or one of its prefixes. Prefixes stop at three
    /// parts, so a vendor prefix such as "com.google" alone never matches.
    static func owner(program: String?, label: String, appURL: (String) -> URL?) -> (name: String, url: URL)? {
        if let program, let range = program.range(of: ".app/", options: .caseInsensitive) {
            let path = String(program[..<range.lowerBound]) + ".app"
            let url = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: path) {
                return (appName(at: url), url)
            }
        }
        var parts = label.split(separator: ".").map(String.init)
        while parts.count >= 2 {
            let candidate = parts.joined(separator: ".")
            if let url = appURL(candidate) { return (appName(at: url), url) }
            parts.removeLast()
            if parts.count < 3 { break }
        }
        return nil
    }

    static func appName(at url: URL) -> String {
        let bundle = Bundle(url: url)
        return (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
    }

    /// A program path that no longer exists means the app that installed this item is gone.
    static func isOrphan(program: String?) -> Bool {
        guard let program, program.hasPrefix("/") else { return false }
        return !FileManager.default.fileExists(atPath: program)
    }

    static func scan(home: URL = FileManager.default.homeDirectoryForCurrentUser) async -> [LaunchItem] {
        let appURLs: [String: URL] = await MainActor.run {
            var map: [String: URL] = [:]
            for app in NSWorkspace.shared.runningApplications {
                if let id = app.bundleIdentifier, let url = app.bundleURL { map[id] = url }
            }
            return map
        }
        return await Task.detached(priority: .userInitiated) {
            let uid = getuid()
            let userDisabled = ProcessRunner.runSync(executable: "/bin/launchctl", arguments: ["print-disabled", "gui/\(uid)"], timeout: 5)
                .map { parseDisabled($0.text) } ?? [:]
            let systemDisabled = ProcessRunner.runSync(executable: "/bin/launchctl", arguments: ["print-disabled", "system"], timeout: 5)
                .map { parseDisabled($0.text) } ?? [:]
            var items: [LaunchItem] = []
            for (directory, domain) in directories(home: home) {
                guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { continue }
                for name in names.sorted() where name.hasSuffix(".plist") {
                    let url = directory.appendingPathComponent(name)
                    let parsed = (try? Data(contentsOf: url)).map(parse) ?? ParsedPlist()
                    let label = parsed.label ?? String(name.dropLast(".plist".count))
                    if label.hasPrefix("com.apple.") { continue }
                    let disabledMap = domain == .systemDaemon ? systemDisabled : userDisabled
                    let isDisabled = disabledMap[label] ?? parsed.disabledKey
                    var state = LaunchItem.State.notLoaded
                    if isValidLabel(label),
                       let output = ProcessRunner.runSync(
                        executable: "/bin/launchctl",
                        arguments: ["print", serviceTarget(domain: domain, label: label, uid: uid)],
                        timeout: 5
                       ) {
                        state = parseState(printOutput: output.text, status: output.status)
                    }
                    let owner = Self.owner(program: parsed.program, label: label) { bundleId in
                        appURLs[bundleId] ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)
                    }
                    items.append(LaunchItem(
                        plistURL: url,
                        label: label,
                        domain: domain,
                        program: parsed.program,
                        runAtLoad: parsed.runAtLoad,
                        keepAlive: parsed.keepAlive,
                        isDisabled: isDisabled,
                        state: state,
                        ownerName: owner?.name,
                        ownerURL: owner?.url,
                        isOrphan: isOrphan(program: parsed.program)
                    ))
                }
            }
            return items
        }.value
    }

    enum ChangeResult: Equatable {
        case done
        case cancelled
        case failed(String)
    }

    static func disableCommands(for item: LaunchItem, uid: uid_t = getuid()) -> [[String]] {
        [
            ["disable", serviceTarget(domain: item.domain, label: item.label, uid: uid)],
            ["bootout", serviceTarget(domain: item.domain, label: item.label, uid: uid)]
        ]
    }

    static func enableCommands(for item: LaunchItem, uid: uid_t = getuid()) -> [[String]] {
        [
            ["enable", serviceTarget(domain: item.domain, label: item.label, uid: uid)],
            ["bootstrap", domainTarget(item.domain, uid: uid), item.plistURL.path]
        ]
    }

    /// One root shell command: launchctl steps, each allowed to fail (an unloaded service can't
    /// be booted out), then an optional removal of the plist.
    static func administratorCommand(launchctl steps: [[String]], removing plist: URL? = nil) -> String {
        var parts = steps.map { step in
            (["/bin/launchctl"] + step).map(AppleScriptRunner.shellQuoted).joined(separator: " ") + " 2>/dev/null"
        }
        parts.append("true")
        if let plist {
            parts.append("/bin/rm -f -- \(AppleScriptRunner.shellQuoted(plist.path))")
        }
        return parts.joined(separator: "; ")
    }

    /// Only plists directly inside the three launchd folders may be removed.
    static func isRemovable(_ url: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let parent = url.standardizedFileURL.deletingLastPathComponent().path
        let allowed = directories(home: home).map { $0.0.standardizedFileURL.path }
        return url.pathExtension == "plist" && allowed.contains(parent)
    }

    static func setEnabled(_ enabled: Bool, item: LaunchItem) async -> ChangeResult {
        guard item.canChange else { return .failed("This item's label can't be changed safely.") }
        let steps = enabled ? enableCommands(for: item) : disableCommands(for: item)
        if item.domain == .systemDaemon {
            return map(await AppleScriptRunner.runAsAdministrator(
                administratorCommand(launchctl: steps),
                fallbackError: "launchctl failed"
            ))
        }
        return await Task.detached(priority: .userInitiated) {
            var lastError: String?
            for (index, step) in steps.enumerated() {
                let output = ProcessRunner.runSync(executable: "/bin/launchctl", arguments: step, timeout: 10, mergeStandardError: true)
                // Only the first step (enable/disable) must succeed; loading or unloading may
                // legitimately fail when the service is already in that state.
                if index == 0, output?.status != 0 {
                    lastError = output?.text.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            if let lastError { return .failed(lastError.isEmpty ? "launchctl failed" : lastError) }
            return .done
        }.value
    }

    static func remove(_ item: LaunchItem) async -> ChangeResult {
        guard item.canChange, isRemovable(item.plistURL) else { return .failed("Only items in the launch folders can be removed.") }
        let unload = disableCommands(for: item).filter { $0.first == "bootout" }
        if item.domain.needsAdministrator {
            return map(await AppleScriptRunner.runAsAdministrator(
                administratorCommand(launchctl: unload, removing: item.plistURL),
                fallbackError: "Couldn't remove \(item.plistURL.lastPathComponent)"
            ))
        }
        return await Task.detached(priority: .userInitiated) {
            for step in unload {
                _ = ProcessRunner.runSync(executable: "/bin/launchctl", arguments: step, timeout: 10)
            }
            do {
                try FileManager.default.trashItem(at: item.plistURL, resultingItemURL: nil)
                return .done
            } catch {
                return .failed(error.localizedDescription)
            }
        }.value
    }

    private static func map(_ result: AppleScriptRunner.AdministratorResult) -> ChangeResult {
        switch result {
        case .succeeded: return .done
        case .cancelled: return .cancelled
        case .failed(let message): return .failed(message)
        }
    }
}

@MainActor
final class LaunchItemsModel: ObservableObject {
    static let shared = LaunchItemsModel()

    enum Phase: Equatable {
        case idle
        case scanning
        case ready
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var items: [LaunchItem] = []
    @Published private(set) var busy: Set<String> = []
    @Published var showOrphansOnly = false
    @Published var message: (text: String, isError: Bool)?
    @Published var pendingRemoval: LaunchItem?
    private var task: Task<Void, Never>?

    var visibleItems: [LaunchItem] {
        showOrphansOnly ? items.filter(\.isOrphan) : items
    }

    var orphanCount: Int { items.filter(\.isOrphan).count }

    func grouped() -> [(domain: LaunchItem.Domain, items: [LaunchItem])] {
        LaunchItem.Domain.allCases.compactMap { domain in
            let members = visibleItems.filter { $0.domain == domain }
            return members.isEmpty ? nil : (domain, members)
        }
    }

    func scan() {
        task?.cancel()
        phase = .scanning
        task = Task { [weak self] in
            let found = await LaunchItemsService.scan()
            guard !Task.isCancelled, let self else { return }
            self.items = found
            self.phase = .ready
        }
    }

    func refreshIfNeeded() {
        if phase == .idle { scan() }
    }

    func setEnabled(_ enabled: Bool, _ item: LaunchItem) {
        run(item, success: enabled ? "\(item.displayName) will start again." : "\(item.displayName) won't start automatically.") {
            await LaunchItemsService.setEnabled(enabled, item: item)
        }
    }

    func confirmRemoval(_ item: LaunchItem) {
        pendingRemoval = item
    }

    func removeConfirmed() {
        guard let item = pendingRemoval else { return }
        pendingRemoval = nil
        let where_ = item.domain.needsAdministrator ? "deleted" : "moved to the Trash"
        run(item, success: "\(item.plistURL.lastPathComponent) \(where_).") {
            await LaunchItemsService.remove(item)
        }
    }

    private func run(_ item: LaunchItem, success: String, _ work: @escaping () async -> LaunchItemsService.ChangeResult) {
        guard busy.insert(item.id).inserted else { return }
        Task { [weak self] in
            let result = await work()
            guard let self else { return }
            self.busy.remove(item.id)
            switch result {
            case .done: self.message = (success, false)
            case .cancelled: self.message = nil
            case .failed(let text): self.message = (text, true)
            }
            self.scan()
        }
    }
}
