import AppKit
import Darwin
import Foundation

enum LeftoverCategory: String, CaseIterable, Sendable {
    case application
    case applicationSupport
    case caches
    case preferences
    case containers
    case savedState
    case logs
    case launchItems
    case other

    var title: String {
        switch self {
        case .application: return "Application"
        case .applicationSupport: return "Application Support"
        case .caches: return "Caches"
        case .preferences: return "Preferences"
        case .containers: return "Containers"
        case .savedState: return "Saved State"
        case .logs: return "Logs"
        case .launchItems: return "Launch Items"
        case .other: return "Other Files"
        }
    }

    var symbolName: String {
        switch self {
        case .application: return "app.fill"
        case .applicationSupport: return "folder.fill"
        case .caches: return "internaldrive.fill"
        case .preferences: return "gearshape.fill"
        case .containers: return "shippingbox.fill"
        case .savedState: return "clock.arrow.circlepath"
        case .logs: return "doc.text.fill"
        case .launchItems: return "power"
        case .other: return "doc.fill"
        }
    }

    var tint: NSColor {
        switch self {
        case .application: return .systemBlue
        case .applicationSupport: return .systemTeal
        case .caches: return .systemOrange
        case .preferences: return .systemGray
        case .containers: return .systemIndigo
        case .savedState: return .systemPurple
        case .logs: return .systemBrown
        case .launchItems: return .systemRed
        case .other: return .systemGreen
        }
    }
}

struct LeftoverItem: Identifiable, Hashable, Sendable {
    let url: URL
    let category: LeftoverCategory
    let bytes: Int64
    let fileCount: Int
    var isDirectory: Bool = false
    var targetID: String = ""
    var lastModified: Date? = nil
    var selectedByDefault = true

    var id: String { url.path }
    var name: String { url.lastPathComponent }
}

struct LeftoverGroup: Identifiable {
    enum Kind {
        case category(LeftoverCategory)
        case app(UninstallTarget)
    }

    let id: String
    let kind: Kind
    let items: [LeftoverItem]

    var bytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
    var files: Int { items.reduce(0) { $0 + $1.fileCount } }

    var title: String {
        switch kind {
        case let .category(category): return category.title
        case let .app(target): return target.name
        }
    }

    static func grouped(_ items: [LeftoverItem], targets: [UninstallTarget]) -> [LeftoverGroup] {
        if targets.count > 1 {
            return targets.compactMap { target -> LeftoverGroup? in
                let members = items.filter { $0.targetID == target.id }
                return members.isEmpty ? nil : LeftoverGroup(id: "app." + target.id, kind: .app(target), items: members)
            }
        }
        return LeftoverCategory.allCases.compactMap { category -> LeftoverGroup? in
            let members = items.filter { $0.category == category }
            return members.isEmpty ? nil : LeftoverGroup(id: "category." + category.rawValue, kind: .category(category), items: members)
        }
    }
}

struct UninstallTarget: Sendable, Hashable, Identifiable {
    let name: String
    let bundleIdentifier: String
    let bundleURL: URL
    let executableName: String?

    var id: String { bundleIdentifier.lowercased() }
}

struct LeftoverSearchRoot: Sendable, Equatable {
    enum Rule: Sendable, Equatable {
        case bundleOrName
        case bundleOnly
        case groupContainer
        case diagnosticReport
    }

    let url: URL
    let category: LeftoverCategory
    let rule: Rule
}

enum AppUninstaller {
    static let minimumNameLength = 4

    static let genericNames: Set<String> = [
        "app", "apps", "application", "applications", "cache", "caches", "data", "default", "helper", "helpers",
        "library", "logs", "preferences", "shared", "support", "temp", "tmp", "user", "users", "update", "updater",
        "apple", "google", "microsoft", "adobe", "mozilla", "documents", "desktop", "downloads", "music", "photos",
        "notes", "books", "maps", "mail", "messages", "calendar", "reminders", "safari", "terminal", "finder", "system"
    ]

    static func uninstallBlockReason(bundleIdentifier: String?, bundleURL: URL?) -> String? {
        guard let bundleURL, bundleURL.pathExtension.lowercased() == "app" else {
            return "Only apps with an app bundle can be uninstalled."
        }
        let path = bundleURL.standardizedFileURL.path
        let bid = (bundleIdentifier ?? "").lowercased()
        if bid.isEmpty { return "This app has no bundle identifier." }
        if bid.hasPrefix("com.apple.") { return "Apple apps are part of macOS." }
        if QuitXConstants.supportedBundleIdentifiers.contains(where: { $0.lowercased() == bid }) {
            return "QuitX can't uninstall itself."
        }
        if isTranslocated(bundleURL) { return "Move this app to Applications first." }
        let systemPrefixes = ["/System/", "/Library/Apple/", "/usr/", "/bin/", "/sbin/", "/private/var/", "/Library/Developer/CommandLineTools/"]
        if systemPrefixes.contains(where: { path.hasPrefix($0) }) { return "This app is part of macOS." }
        let components = bundleURL.standardizedFileURL.pathComponents.dropLast()
        if components.contains(where: { $0.lowercased().hasSuffix(".app") }) {
            return "This is a helper inside another app."
        }
        return nil
    }

    static func isTranslocated(_ url: URL) -> Bool {
        url.path.contains("/AppTranslocation/")
    }

    @MainActor
    static func resolvedBundleURL(pid: pid_t?, bundleIdentifier: String?) -> URL? {
        let running = pid.flatMap { NSRunningApplication(processIdentifier: $0)?.bundleURL }
        let installed = bundleIdentifier.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
        if let running, !isTranslocated(running) { return running.standardizedFileURL }
        return (installed ?? running)?.standardizedFileURL
    }

    @MainActor
    static func target(name: String, pid: pid_t?, bundleIdentifier: String?) -> UninstallTarget? {
        guard let bundleIdentifier,
              let url = resolvedBundleURL(pid: pid, bundleIdentifier: bundleIdentifier) else { return nil }
        return target(name: name, bundleIdentifier: bundleIdentifier, bundleURL: url)
    }

    static func target(name: String, bundleIdentifier: String, bundleURL: URL) -> UninstallTarget? {
        let url = bundleURL.standardizedFileURL
        guard canUninstall(bundleIdentifier: bundleIdentifier, bundleURL: url) else { return nil }
        let executable = Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleExecutable") as? String
        return UninstallTarget(name: name, bundleIdentifier: bundleIdentifier, bundleURL: url, executableName: executable)
    }

    static func canUninstall(bundleIdentifier: String?, bundleURL: URL?) -> Bool {
        uninstallBlockReason(bundleIdentifier: bundleIdentifier, bundleURL: bundleURL) == nil
    }

    static func normalized(_ value: String) -> String {
        value.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }

    static func matchNames(for target: UninstallTarget) -> Set<String> {
        var names: Set<String> = []
        let candidates = [target.name, target.bundleURL.deletingPathExtension().lastPathComponent, target.executableName ?? ""]
        for candidate in candidates {
            let n = normalized(candidate)
            if n.count >= minimumNameLength, !genericNames.contains(n) {
                names.insert(n)
            }
        }
        return names
    }

    static func stem(of fileName: String) -> String {
        var name = fileName
        let knownExtensions = ["plist", "savedstate", "binarycookies", "log", "ips", "crash", "diag", "lockfile", "db", "sqlite"]
        while let dot = name.lastIndex(of: "."), knownExtensions.contains(String(name[name.index(after: dot)...]).lowercased()) {
            name = String(name[..<dot])
        }
        return name
    }

    static func matches(fileName: String, rule: LeftoverSearchRoot.Rule, bundleIdentifier: String, names: Set<String>) -> Bool {
        let bid = bundleIdentifier.lowercased()
        guard bid.count >= 5, bid.contains(".") else { return false }
        let lower = fileName.lowercased()
        let base = stem(of: lower)

        switch rule {
        case .groupContainer:
            return base == bid || base.hasSuffix("." + bid) || base.hasPrefix("group." + bid)
        case .diagnosticReport:
            guard !names.isEmpty else { return false }
            let prefix = normalized(String(lower.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? ""))
            return names.contains(prefix) && (lower.hasSuffix(".ips") || lower.hasSuffix(".crash") || lower.hasSuffix(".diag") || lower.hasSuffix(".hang"))
        case .bundleOnly, .bundleOrName:
            if base == bid || base.hasPrefix(bid + ".") { return true }
            if rule == .bundleOrName, names.contains(normalized(base)) { return true }
            return false
        }
    }

    static func searchRoots(home: URL, temporaryDirectory: URL) -> [LeftoverSearchRoot] {
        let lib = home.appendingPathComponent("Library")
        func user(_ path: String, _ category: LeftoverCategory, _ rule: LeftoverSearchRoot.Rule) -> LeftoverSearchRoot {
            LeftoverSearchRoot(url: lib.appendingPathComponent(path), category: category, rule: rule)
        }
        func system(_ path: String, _ category: LeftoverCategory, _ rule: LeftoverSearchRoot.Rule) -> LeftoverSearchRoot {
            LeftoverSearchRoot(url: URL(fileURLWithPath: path), category: category, rule: rule)
        }
        return [
            user("Application Support", .applicationSupport, .bundleOrName),
            user("Application Scripts", .containers, .bundleOnly),
            user("Containers", .containers, .bundleOnly),
            user("Group Containers", .containers, .groupContainer),
            user("Caches", .caches, .bundleOrName),
            user("HTTPStorages", .caches, .bundleOnly),
            user("WebKit", .caches, .bundleOnly),
            user("Cookies", .caches, .bundleOnly),
            user("Preferences", .preferences, .bundleOnly),
            user("Preferences/ByHost", .preferences, .bundleOnly),
            user("Saved Application State", .savedState, .bundleOnly),
            user("Logs", .logs, .bundleOrName),
            user("Logs/DiagnosticReports", .logs, .diagnosticReport),
            user("LaunchAgents", .launchItems, .bundleOnly),
            system("/Library/Application Support", .applicationSupport, .bundleOrName),
            system("/Library/Caches", .caches, .bundleOnly),
            system("/Library/Preferences", .preferences, .bundleOnly),
            system("/Library/Logs", .logs, .bundleOnly),
            system("/Library/LaunchAgents", .launchItems, .bundleOnly),
            system("/Library/LaunchDaemons", .launchItems, .bundleOnly),
            system("/Library/PrivilegedHelperTools", .launchItems, .bundleOnly),
            LeftoverSearchRoot(url: temporaryDirectory, category: .other, rule: .bundleOnly),
            system("/private/tmp", .other, .bundleOnly),
        ]
    }

    static func appCopies(for target: UninstallTarget) -> [URL] {
        var urls: [URL] = [target.bundleURL.standardizedFileURL]
        for url in NSWorkspace.shared.urlsForApplications(withBundleIdentifier: target.bundleIdentifier) {
            let standardized = url.standardizedFileURL
            guard canUninstall(bundleIdentifier: target.bundleIdentifier, bundleURL: standardized) else { continue }
            guard !standardized.path.contains("/.Trash/") else { continue }
            guard !standardized.path.hasPrefix("/Volumes/") else { continue }
            if !urls.contains(standardized) { urls.append(standardized) }
        }
        return urls
    }

    static func scan(target: UninstallTarget, home: URL = FileManager.default.homeDirectoryForCurrentUser, temporaryDirectory: URL = URL(fileURLWithPath: NSTemporaryDirectory())) async -> [LeftoverItem] {
        let copies = await MainActor.run { appCopies(for: target) }
        return await detachedCancellable(priority: .userInitiated) {
            var found: [(URL, LeftoverCategory)] = copies.map { ($0, .application) }
            let names = matchNames(for: target)
            let fm = FileManager.default
            var seen = Set(copies.map(\.path))
            for root in searchRoots(home: home, temporaryDirectory: temporaryDirectory.standardizedFileURL) {
                guard let entries = try? fm.contentsOfDirectory(atPath: root.url.path) else { continue }
                for entry in entries where matches(fileName: entry, rule: root.rule, bundleIdentifier: target.bundleIdentifier, names: names) {
                    let url = root.url.appendingPathComponent(entry).standardizedFileURL
                    guard !seen.contains(url.path) else { continue }
                    seen.insert(url.path)
                    found.append((url, root.category))
                }
            }
            return found.map { entry -> LeftoverItem in
                let (url, category) = entry
                let measured = measure(url)
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
                let isDirectory = values?.isDirectory ?? false
                let date = values?.contentModificationDate
                return LeftoverItem(url: url, category: category, bytes: measured.bytes, fileCount: measured.files, isDirectory: isDirectory, targetID: target.id, lastModified: date)
            }
        }
    }

    static func scan(targets: [UninstallTarget]) async -> [LeftoverItem] {
        var collected: [LeftoverItem] = []
        var seen = Set<String>()
        for target in targets {
            if Task.isCancelled { break }
            for item in await scan(target: target) where !seen.contains(item.id) {
                seen.insert(item.id)
                collected.append(item)
            }
        }
        return collected
    }

    private struct FileInode: Hashable {
        let device: dev_t
        let inode: ino_t
    }

    static func measure(_ url: URL) -> (bytes: Int64, files: Int) {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .linkCountKey]
        func size(_ values: URLResourceValues?) -> Int64 {
            Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
        }
        let rootValues = try? url.resourceValues(forKeys: keys.union([.isDirectoryKey, .isPackageKey]))
        guard rootValues?.isDirectory == true, rootValues?.isSymbolicLink != true else {
            return (size(rootValues), 1)
        }
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true }) else {
            return (0, 1)
        }
        var bytes: Int64 = 0
        var files = 0
        var seenInodes = Set<FileInode>()
        while !Task.isCancelled {
            let done: Bool = autoreleasepool {
                guard let child = enumerator.nextObject() as? URL else { return true }
                let values = try? child.resourceValues(forKeys: keys)
                if values?.isRegularFile == true || values?.isSymbolicLink == true {
                    files += 1
                    if values?.isRegularFile == true, (values?.linkCount ?? 1) > 1 {
                        var info = stat()
                        if lstat(child.path, &info) == 0 {
                            let id = FileInode(device: info.st_dev, inode: info.st_ino)
                            if !seenInodes.insert(id).inserted {
                                return false
                            }
                        }
                    }
                    bytes += size(values)
                }
                return false
            }
            if done { break }
        }
        return (bytes, max(files, 1))
    }

    struct RemovalFailure: Sendable, Equatable {
        let url: URL
        let message: String
    }

    struct RemovalResult: Sendable {
        var trashed: [URL] = []
        var failed: [RemovalFailure] = []
    }

    static func isInside(_ path: String?, bundles: [URL]) -> Bool {
        guard let path, !path.isEmpty else { return false }
        return bundles.contains { QuitService.isExecutablePath(path, insideContentsOf: $0) }
    }

    @MainActor
    static func runningApplications(for target: UninstallTarget, bundles: [URL]) -> [NSRunningApplication] {
        let own = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications.filter { app in
            guard !app.isTerminated, app.processIdentifier > 0, app.processIdentifier != own else { return false }
            if app.bundleIdentifier?.lowercased() == target.id { return true }
            return isInside(app.executableURL?.path, bundles: bundles)
        }
    }

    @MainActor
    static func isRunning(_ target: UninstallTarget, bundles: [URL]) -> Bool {
        !runningApplications(for: target, bundles: bundles).isEmpty
    }

    static func isSafePermanentRemoval(_ url: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        let rawPath = url.standardizedFileURL.path
        let homePath = home.standardizedFileURL.resolvingSymlinksInPath().path
        let rawHomePath = home.standardizedFileURL.path
        let temporaryPath = FileManager.default.temporaryDirectory.standardizedFileURL.resolvingSymlinksInPath().path
        let blocked = [
            "/", "/Applications", "/Library", "/System", "/Users",
            homePath, rawHomePath,
            homePath + "/Library", rawHomePath + "/Library",
            homePath + "/.Trash", rawHomePath + "/.Trash"
        ]
        guard !blocked.contains(path), !blocked.contains(rawPath), !path.isEmpty else { return false }

        if path.contains("/System/Applications") || path.hasPrefix("/System/Volumes/Preboot") || rawPath.hasPrefix("/System/") {
            return false
        }

        let blockedPrefixes = ["/System/", "/usr/", "/bin/", "/sbin/"]
        if blockedPrefixes.contains(where: path.hasPrefix) {
            let isSafeApp = rawPath.hasPrefix("/Applications/") || rawPath.hasPrefix(rawHomePath + "/Applications/")
            guard isSafeApp else { return false }
        }

        let allowedPrefixes = [
            "/Applications/",
            "/Library/Application Support/",
            "/Library/Caches/",
            "/Library/Preferences/",
            "/Library/Logs/",
            "/Library/LaunchAgents/",
            "/Library/LaunchDaemons/",
            "/Library/PrivilegedHelperTools/",
            "/tmp/",
            "/private/tmp/",
            "/var/tmp/",
            "/private/var/tmp/",
            "/var/folders/",
            "/private/var/folders/",
            "/var/log/",
            "/private/var/log/",
            "/var/db/receipts/",
            "/private/var/db/receipts/",
            temporaryPath + "/",
            homePath + "/",
            rawHomePath + "/"
        ]
        return allowedPrefixes.contains(where: path.hasPrefix)
            || allowedPrefixes.contains(where: rawPath.hasPrefix)
            || isInsideVolumeTrash(path)
    }

    static func isInsideVolumeTrash(_ path: String, uid: uid_t = getuid()) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count >= 5, parts[0] == "Volumes", parts[2] == ".Trashes", parts[3] == "\(uid)" else { return false }
        return !parts[4...].contains("..")
    }

    static func itemExists(atPath path: String) -> Bool {
        var info = stat()
        if lstat(path, &info) == 0 { return true }
        return errno != ENOENT && errno != ENOTDIR
    }

    static func removeResiliently(_ url: URL, passes: Int = 5) throws {
        guard url.pathExtension.lowercased() != "app" else {
            try FileManager.default.removeItem(at: url)
            return
        }
        var lastError: Error?
        for _ in 0..<max(1, passes) {
            do {
                try FileManager.default.removeItem(at: url)
                return
            } catch {
                lastError = error
                guard itemExists(atPath: url.path) else { return }
                removeContentsBestEffort(url)
            }
        }
        guard itemExists(atPath: url.path) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            if itemExists(atPath: url.path) { throw lastError ?? error }
        }
    }

    static func removeContentsBestEffort(_ url: URL) {
        let fileManager = FileManager.default
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              values.isDirectory == true, values.isSymbolicLink != true else { return }
        makeOwnerWritableDirectory(url)
        guard let children = try? fileManager.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: []) else { return }
        for child in children {
            if (try? fileManager.removeItem(at: child)) == nil, itemExists(atPath: child.path) {
                removeContentsBestEffort(child)
                try? fileManager.removeItem(at: child)
            }
        }
    }

    @discardableResult
    static func makeOwnerWritableDirectory(_ url: URL) -> Bool {
        var info = stat()
        guard lstat(url.path, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFDIR,
              info.st_uid == getuid() else { return false }
        let required = S_IRWXU
        guard (info.st_mode & required) != required else { return true }
        return chmod(url.path, (info.st_mode & 0o7777) | required) == 0
    }

    /// Moves items to the Trash when `moveToTrash` is on, so they can be put back. Items already
    /// in a Trash have nowhere else to go and are removed permanently.
    static func remove(_ urls: [URL], moveToTrash: Bool, allowAdministrator: Bool = true) async -> RemovalResult {
        guard moveToTrash else { return await removePermanently(urls, allowAdministrator: allowAdministrator) }
        let roots = CleanupService.currentUserTrashRoots()
        let inTrash = urls.filter { isInsideTrash($0, roots: roots) }
        var result = await moveItemsToTrash(urls.filter { !isInsideTrash($0, roots: roots) })
        if !inTrash.isEmpty {
            let permanent = await removePermanently(inTrash, allowAdministrator: allowAdministrator)
            result.trashed.append(contentsOf: permanent.trashed)
            result.failed.append(contentsOf: permanent.failed)
        }
        return result
    }

    static func isInsideTrash(_ url: URL, roots: [URL]) -> Bool {
        let path = url.standardizedFileURL.path
        return roots.contains { path.hasPrefix($0.standardizedFileURL.path + "/") }
    }

    static func moveItemsToTrash(_ urls: [URL]) async -> RemovalResult {
        await Task.detached(priority: .userInitiated) {
            var result = RemovalResult()
            for url in urls {
                guard isSafePermanentRemoval(url) else {
                    result.failed.append(RemovalFailure(url: url, message: "Blocked by removal safety checks"))
                    continue
                }
                do {
                    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                    result.trashed.append(url)
                } catch {
                    if itemExists(atPath: url.path) {
                        result.failed.append(RemovalFailure(url: url, message: "Couldn't move to Trash: \(error.localizedDescription)"))
                    } else {
                        result.trashed.append(url)
                    }
                }
            }
            return result
        }.value
    }

    static func removePermanently(_ urls: [URL], allowAdministrator: Bool = true) async -> RemovalResult {
        let safeURLs = urls.filter { isSafePermanentRemoval($0) }
        var result = RemovalResult()
        let rejected = urls.filter { !safeURLs.contains($0) }
        result.failed.append(contentsOf: rejected.map { RemovalFailure(url: $0, message: "Blocked by removal safety checks") })

        let local = await Task.detached(priority: .userInitiated) { () -> RemovalResult in
            var partial = RemovalResult()
            for url in safeURLs {
                guard itemExists(atPath: url.path) else { continue }
                do {
                    try removeResiliently(url)
                    partial.trashed.append(url)
                } catch {
                    if itemExists(atPath: url.path) {
                        partial.failed.append(RemovalFailure(url: url, message: error.localizedDescription))
                    } else {
                        partial.trashed.append(url)
                    }
                }
            }
            return partial
        }.value
        result.trashed.append(contentsOf: local.trashed)
        guard !local.failed.isEmpty else { return result }

        let trashRoots = CleanupService.currentUserTrashRoots()
        let blockedTrash = local.failed.filter { CleanupService.isTopLevelTrashItem($0.url, roots: trashRoots) }.map(\.url)
        var pending = local.failed
        if !blockedTrash.isEmpty {
            let finder = await Task.detached(priority: .userInitiated) {
                CleanupService.emptyTrashWithFinder(removing: blockedTrash)
            }.value
            result.trashed.append(contentsOf: finder.removed)
            let removed = Set(finder.removed)
            pending.removeAll { removed.contains($0.url) }
            let remaining = Set(finder.remaining)
            result.failed.append(contentsOf: pending.filter { remaining.contains($0.url) }.map {
                RemovalFailure(url: $0.url, message: "Full Disk Access required to remove single Trash items")
            })
            pending.removeAll { remaining.contains($0.url) }
        }
        guard !pending.isEmpty else { return result }
        guard allowAdministrator else {
            result.failed.append(contentsOf: pending)
            return result
        }

        let admin = await removePermanentlyWithAdministrator(pending.map(\.url))
        result.trashed.append(contentsOf: admin.trashed)
        result.failed.append(contentsOf: admin.failed)
        return result
    }

    static func shellQuoted(_ value: String) -> String {
        AppleScriptRunner.shellQuoted(value)
    }

    struct AdminRemovalTarget: Equatable, Sendable {
        let parent: String
        let name: String
    }

    static func physicalPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    static func adminRemovalTarget(for url: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> AdminRemovalTarget? {
        let standardized = url.standardizedFileURL
        let name = standardized.lastPathComponent
        guard !name.isEmpty, name != "/", name != ".", name != "..", !name.contains("/"),
              let parent = physicalPath(standardized.deletingLastPathComponent().path),
              isSafePermanentRemoval(URL(fileURLWithPath: parent).appendingPathComponent(name), home: home) else { return nil }
        return AdminRemovalTarget(parent: parent, name: name)
    }

    static let adminRemovalFunction = #"quitx_rm() { cd -P -- "$1" 2>/dev/null && [ "$(/bin/pwd -P)" = "$1" ] && /bin/rm -rf -- "./$2"; }"#

    static func adminRemovalStep(_ target: AdminRemovalTarget) -> String {
        "quitx_rm \(shellQuoted(target.parent)) \(shellQuoted(target.name))"
    }

    static func adminPermanentRemovalCommand(for targets: [AdminRemovalTarget]) -> String {
        ([adminRemovalFunction] + targets.map(adminRemovalStep)).joined(separator: "; ")
    }

    static let adminCommandByteLimit = 128 * 1024

    static func adminPermanentRemovalCommands(for targets: [AdminRemovalTarget], limit: Int = adminCommandByteLimit) -> [String] {
        let base = adminRemovalFunction.utf8.count
        var commands: [String] = []
        var batch: [AdminRemovalTarget] = []
        var length = base
        for target in targets {
            let cost = adminRemovalStep(target).utf8.count + 2
            if !batch.isEmpty, length + cost > limit {
                commands.append(adminPermanentRemovalCommand(for: batch))
                batch = []
                length = base
            }
            batch.append(target)
            length += cost
        }
        if !batch.isEmpty { commands.append(adminPermanentRemovalCommand(for: batch)) }
        return commands
    }

    private static func removePermanentlyWithAdministrator(_ urls: [URL]) async -> RemovalResult {
        var result = RemovalResult()
        let safeURLs = urls.filter { isSafePermanentRemoval($0) }
        guard !safeURLs.isEmpty else { return result }

        var preDeleteInodes: [String: UInt64] = [:]
        for url in safeURLs {
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
               let inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value {
                preDeleteInodes[url.path] = inode
            }
        }

        var failureMessage: String?
        let targets = safeURLs.compactMap { adminRemovalTarget(for: $0) }
        for command in adminPermanentRemovalCommands(for: targets) {
            switch await AppleScriptRunner.runAsAdministrator(command, fallbackError: "Permission denied") {
            case .succeeded:
                continue
            case .cancelled:
                for url in urls {
                    result.failed.append(RemovalFailure(url: url, message: "User canceled administrator authorization"))
                }
                return result
            case .failed(let message):
                failureMessage = failureMessage ?? message
            }
        }

        lazy var hasFullDiskAccess = FullDiskAccessManager.checkFullDiskAccess()
        for url in urls {
            let path = url.path
            if !itemExists(atPath: path) {
                result.trashed.append(url)
            } else if let preInode = preDeleteInodes[path],
                      let nowInode = ((try? FileManager.default.attributesOfItem(atPath: path))?[.systemFileNumber] as? NSNumber)?.uint64Value,
                      nowInode != preInode {
                result.trashed.append(url)
            } else {
                let isFDA = (path.contains("/Library/Containers/") || path.contains("/Library/Group Containers/") || path.contains("/Library/Mail") || path.contains("/Library/Safari")) && !hasFullDiskAccess
                let message = isFDA ? "Full Disk Access required" : (failureMessage ?? "Permission denied")
                result.failed.append(RemovalFailure(url: url, message: message))
            }
        }
        return result
    }
}
