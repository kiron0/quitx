import Darwin
import Foundation

enum CleanupCategory: String, CaseIterable, Identifiable, Sendable {
    case systemJunk = "System Junk"
    case userCache = "User Cache"
    case mailFiles = "Mail Files"
    case trashBins = "Trash Bins"
    case largeOldFiles = "Large & Old Files"
    case installers = "Installers"
    case aiApps = "AI Apps"
    case xcodeJunk = "Xcode Junk"
    case brewCache = "Brew Cache"
    case nodeCache = "Node Cache"
    case dockerCache = "Docker Cache"
    case packageCaches = "Package Caches"
    case projectBuilds = "Project Builds"

    var id: String { rawValue }
}

struct CleanupItem: Identifiable, Hashable, Sendable {
    let url: URL
    let category: CleanupCategory
    let bytes: Int64
    let fileCount: Int
    let isDirectory: Bool
    let lastModified: Date?
    let isSelectedByDefault: Bool

    var id: String { url.standardizedFileURL.path }
    var name: String {
        guard category == .projectBuilds else { return url.lastPathComponent }
        return url.deletingLastPathComponent().lastPathComponent + "/" + url.lastPathComponent
    }
}

enum CleanupService {
    private struct Target: Sendable {
        let path: String
        let selected: Bool
        let minimumBytes: Int64

        init(_ path: String, selected: Bool = true, minimumBytes: Int64 = 1) {
            self.path = path
            self.selected = selected
            self.minimumBytes = minimumBytes
        }
    }

    static func scan(
        _ category: CleanupCategory,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        now: Date = Date(),
        projectRoots: [URL]? = nil
    ) async -> [CleanupItem] {
        await detachedCancellable(priority: .userInitiated) {
            scanSynchronously(category, home: home.standardizedFileURL, now: now, projectRoots: projectRoots)
        }
    }

    static let electronCacheNames = [
        "Cache", "Code Cache", "GPUCache", "GPUPersistentCache", "DawnCache", "DawnWebGPUCache",
        "DawnGraphiteCache", "GraphiteDawnCache", "ShaderCache", "component_crx_cache",
        "extensions_crx_cache", "CachedData", "CachedExtensionVSIXs", "CachedProfilesData"
    ]
    static let inUseWindow: TimeInterval = 15 * 60
    static let appLogMinimumAge: TimeInterval = 7 * 24 * 60 * 60

    static func newestModification(of url: URL) -> Date? {
        let key: URLResourceKey = .contentModificationDateKey
        var dates: [Date] = []
        if let date = (try? url.resourceValues(forKeys: [key]))?.contentModificationDate { dates.append(date) }
        let children = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [key], options: [])) ?? []
        dates += children.compactMap { (try? $0.resourceValues(forKeys: [key]))?.contentModificationDate }
        return dates.max()
    }

    static func isInUse(_ url: URL, now: Date) -> Bool {
        guard let newest = newestModification(of: url) else { return false }
        return now.timeIntervalSince(newest) < inUseWindow
    }

    static func appSupportCacheItems(home: URL, now: Date, category: CleanupCategory) -> [CleanupItem] {
        let support = home.appendingPathComponent("Library/Application Support")
        let ownBundle = (Bundle.main.bundleIdentifier ?? "com.quitx.app").lowercased()
        let apps = (try? FileManager.default.contentsOfDirectory(
            at: support,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        var items: [CleanupItem] = []
        for app in apps {
            if Task.isCancelled { break }
            let name = app.lastPathComponent.lowercased()
            guard name != ownBundle, !name.hasPrefix("com.apple."),
                  let values = try? app.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  values.isDirectory == true, values.isSymbolicLink != true else { continue }
            for cacheName in electronCacheNames {
                let candidate = app.appendingPathComponent(cacheName)
                guard isPlainDirectory(candidate), !isInUse(candidate, now: now) else { continue }
                if let item = makeItem(candidate, category: category, selected: true, minimumBytes: 1) {
                    items.append(item)
                }
            }
            let logs = app.appendingPathComponent("logs")
            if isPlainDirectory(logs), let newest = newestModification(of: logs),
               now.timeIntervalSince(newest) >= appLogMinimumAge,
               let item = makeItem(logs, category: category, selected: true, minimumBytes: 1) {
                items.append(item)
            }
        }
        return items
    }

    static func rescanInterval(for category: CleanupCategory) -> TimeInterval {
        switch category {
        case .trashBins: 0
        case .projectBuilds, .packageCaches, .largeOldFiles: 600
        default: 60
        }
    }

    static func isStillEligible(_ item: CleanupItem) -> Bool {
        let url = item.url
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey])
        guard values?.isSymbolicLink != true else { return false }
        switch item.category {
        case .installers:
            return values?.isRegularFile == true && InstallerScanner.kind(of: url) != nil
        case .projectBuilds:
            let project = url.deletingLastPathComponent()
            return values?.isDirectory == true
                && ProjectBuildScanner.kind(for: url, project: project) != nil
                && !SyncedFolders.isSynced(url, home: FileManager.default.homeDirectoryForCurrentUser)
        default:
            return true
        }
    }

    static func isPlainDirectory(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return values?.isDirectory == true && values?.isSymbolicLink != true
    }

    static func scanSynchronously(_ category: CleanupCategory, home: URL, now: Date, projectRoots: [URL]? = nil) -> [CleanupItem] {
        let items: [CleanupItem]
        switch category {
        case .systemJunk:
            items = topLevelItems(
                roots: [home.appendingPathComponent("Library/Logs")],
                category: category
            ) + topLevelItems(
                roots: [
                    URL(fileURLWithPath: "/Library/Caches"),
                    URL(fileURLWithPath: "/Library/Logs")
                ],
                category: category,
                ownedByCurrentUserOnly: true
            )
        case .userCache:
            let excluded = [
                "Homebrew", "npm", "Yarn", "ollama", "com.electron.ollama", "com.docker.docker",
                "com.apple.dt.Xcode", "org.swift.swiftpm",
                "pnpm", "JetBrains", "ms-playwright", "ms-playwright-mcp", "Cypress", "CocoaPods", "pip", "go-build",
                "com.apple.bird", "CloudKit", "com.apple.cloudd", "com.apple.homed", "FamilyCircle",
                Bundle.main.bundleIdentifier ?? "com.quitx.app"
            ]
            items = topLevelItems(
                roots: [home.appendingPathComponent("Library/Caches")],
                category: category,
                excludingNames: Set(excluded.map { $0.lowercased() })
            ) + appSupportCacheItems(home: home, now: now, category: category)
        case .mailFiles:
            items = topLevelItems(
                roots: [
                    home.appendingPathComponent("Library/Mail Downloads"),
                    home.appendingPathComponent("Library/Containers/com.apple.mail/Data/Library/Mail Downloads")
                ],
                category: category
            )
        case .trashBins:
            let isCurrentUserHome = home.path == FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
            let volumes = isCurrentUserHome ? volumeTrashRoots() : []
            let roots = trashRoots(home: home, volumeTrashes: volumes)
            items = topLevelItems(
                roots: roots,
                category: category,
                excludingNames: trashIgnoredNames,
                includeHidden: true,
                minimumBytes: 0
            ) + (isCurrentUserHome && !canListDirectory(home.appendingPathComponent(".Trash"))
                ? finderTrashItems(roots: roots, category: category)
                : [])
        case .largeOldFiles:
            items = largeAndOldFiles(home: home, now: now)
        case .installers:
            items = InstallerScanner.scan(home: home, now: now)
        case .projectBuilds:
            let roots = (projectRoots?.isEmpty == false ? projectRoots : nil) ?? ProjectBuildScanner.defaultRoots(home: home)
            items = ProjectBuildScanner.scan(roots: roots, home: home, now: now)
        case .packageCaches:
            items = targetedItems([
                Target(home.appendingPathComponent("Library/Caches/pip").path),
                Target(home.appendingPathComponent(".cache/uv").path),
                Target(home.appendingPathComponent(".bun/install/cache").path),
                Target(home.appendingPathComponent("Library/Caches/pnpm").path),
                Target(home.appendingPathComponent(".npm/_npx").path),
                Target(home.appendingPathComponent("Library/Caches/go-build").path),
                Target(home.appendingPathComponent("go/pkg/mod").path, selected: false),
                Target(home.appendingPathComponent(".cargo/registry/cache").path),
                Target(home.appendingPathComponent(".cargo/registry/src").path),
                Target(home.appendingPathComponent(".cargo/git").path, selected: false),
                Target(home.appendingPathComponent(".gradle/caches").path, selected: false),
                Target(home.appendingPathComponent(".m2/repository").path, selected: false),
                Target(home.appendingPathComponent("Library/Caches/CocoaPods").path),
                Target(home.appendingPathComponent("Library/Caches/JetBrains").path),
                Target(home.appendingPathComponent("Library/Caches/ms-playwright").path, selected: false),
                Target(home.appendingPathComponent("Library/Caches/Cypress").path, selected: false),
                Target(home.appendingPathComponent(".cache/huggingface").path, selected: false)
            ], category: category)
        case .aiApps:
            items = targetedItems([
                Target(home.appendingPathComponent(".ollama/logs").path),
                Target(home.appendingPathComponent("Library/Caches/ollama").path),
                Target(home.appendingPathComponent("Library/Caches/com.electron.ollama").path),
                Target(home.appendingPathComponent("Library/WebKit/com.electron.ollama").path),
                Target(home.appendingPathComponent("Library/Saved Application State/com.electron.ollama.savedState").path),
                Target(home.appendingPathComponent(".ollama/history").path, selected: false),
                Target(home.appendingPathComponent(".lmstudio/server-logs").path),
                Target(home.appendingPathComponent(".lmstudio/conversations").path, selected: false)
            ], category: category)
        case .xcodeJunk:
            items = targetedItems([
                Target(home.appendingPathComponent("Library/Developer/Xcode/DerivedData").path),
                Target(home.appendingPathComponent("Library/Developer/Xcode/Archives").path, selected: false),
                Target(home.appendingPathComponent("Library/Developer/CoreSimulator/Caches").path),
                Target(home.appendingPathComponent("Library/Caches/com.apple.dt.Xcode").path),
                Target(home.appendingPathComponent("Library/Developer/Xcode/iOS DeviceSupport").path),
                Target(home.appendingPathComponent("Library/Developer/Xcode/watchOS DeviceSupport").path),
                Target(home.appendingPathComponent("Library/Developer/Xcode/tvOS DeviceSupport").path),
                Target(home.appendingPathComponent("Library/Developer/XCTestDevices").path),
                Target(home.appendingPathComponent("Library/Developer/Xcode/UserData/Previews").path),
                Target(home.appendingPathComponent("Library/Caches/org.swift.swiftpm").path)
            ], category: category)
        case .brewCache:
            items = targetedItems([
                Target(home.appendingPathComponent("Library/Caches/Homebrew").path),
                Target(home.appendingPathComponent("Library/Logs/Homebrew").path)
            ], category: category)
        case .nodeCache:
            items = targetedItems([
                Target(home.appendingPathComponent(".npm/_cacache").path),
                Target(home.appendingPathComponent("Library/Caches/npm").path),
                Target(home.appendingPathComponent("Library/Caches/Yarn").path),
                Target(home.appendingPathComponent("Library/pnpm/store").path),
                Target(home.appendingPathComponent(".pnpm-store").path),
                Target(home.appendingPathComponent(".cache/yarn").path)
            ], category: category)
        case .dockerCache:
            items = targetedItems([
                Target(home.appendingPathComponent("Library/Caches/com.docker.docker").path),
                Target(home.appendingPathComponent("Library/Containers/com.docker.docker/Data/log").path),
                Target(home.appendingPathComponent(".docker/buildx/activity").path)
            ], category: category)
        }
        var seen = Set<String>()
        return items
            .filter { seen.insert($0.id).inserted }
            .sorted { lhs, rhs in
                if lhs.bytes != rhs.bytes { return lhs.bytes > rhs.bytes }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
    }

    static func remeasure(_ items: [CleanupItem]) async -> [CleanupItem] {
        guard !items.isEmpty else { return [] }
        return await detachedCancellable(priority: .userInitiated) {
            remeasureSynchronously(items)
        }
    }

    static func remeasureSynchronously(_ items: [CleanupItem]) -> [CleanupItem] {
        items.compactMap { item in
            guard AppUninstaller.itemExists(atPath: item.url.path) else { return nil }
            let measured = AppUninstaller.measure(item.url)
            return CleanupItem(
                url: item.url,
                category: item.category,
                bytes: measured.bytes,
                fileCount: measured.files,
                isDirectory: item.isDirectory,
                lastModified: item.lastModified,
                isSelectedByDefault: item.isSelectedByDefault
            )
        }
    }

    static let trashIgnoredNames: Set<String> = [".ds_store", ".localized"]

    static func trashRoots(home: URL, volumeTrashes: [URL]) -> [URL] {
        let roots = [
            home.appendingPathComponent(".Trash"),
            home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/.Trash")
        ] + volumeTrashes
        var seen = Set<String>()
        return roots.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    static func canListDirectory(_ url: URL) -> Bool {
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: url.path)
            return true
        } catch {
            return !FileManager.default.fileExists(atPath: url.path)
        }
    }

    static func finderTrashItems(roots: [URL], category: CleanupCategory) -> [CleanupItem] {
        guard !Task.isCancelled, let paths = finderTrashPaths() else { return [] }
        return trashURLs(fromFinderPaths: paths, roots: roots)
            .compactMap { makeItem($0, category: category, selected: true, minimumBytes: 0) }
    }

    static func trashURLs(fromFinderPaths paths: [String], roots: [URL]) -> [URL] {
        let rootPaths = Set(roots.map { $0.standardizedFileURL.path })
        return paths.compactMap { path in
            let url = URL(fileURLWithPath: path).standardizedFileURL
            guard rootPaths.contains(url.deletingLastPathComponent().path),
                  !trashIgnoredNames.contains(url.lastPathComponent.lowercased()) else { return nil }
            return url
        }
    }

    private static let finderTrashScript = """
    tell application "Finder" to set urls to URL of every item of trash
    set AppleScript's text item delimiters to linefeed
    return urls as text
    """

    static func finderTrashPaths() -> [String]? {
        guard let output = ProcessRunner.runSync(
            executable: "/usr/bin/osascript",
            arguments: ["-e", finderTrashScript],
            timeout: 30
        ), output.status == 0, !output.timedOut else { return nil }
        return output.text
            .split(whereSeparator: \.isNewline)
            .compactMap { URL(string: String($0))?.path }
            .filter { !$0.isEmpty }
    }

    static func currentUserTrashRoots() -> [URL] {
        trashRoots(home: FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL, volumeTrashes: volumeTrashRoots())
    }

    static func isTopLevelTrashItem(_ url: URL, roots: [URL]) -> Bool {
        let rootPaths = Set(roots.map { $0.standardizedFileURL.path })
        return rootPaths.contains(url.standardizedFileURL.deletingLastPathComponent().path)
    }

    static func emptyTrashWithFinder(removing urls: [URL]) -> (removed: [URL], remaining: [URL]) {
        let roots = currentUserTrashRoots()
        let requested = Set(urls.map { $0.standardizedFileURL.path })
        guard let before = finderTrashPaths().map({ trashURLs(fromFinderPaths: $0, roots: roots) }),
              !before.isEmpty,
              before.allSatisfy({ requested.contains($0.path) }) else { return ([], urls) }
        guard let output = ProcessRunner.runSync(
            executable: "/usr/bin/osascript",
            arguments: ["-e", finderEmptyTrashScript],
            timeout: 120
        ), output.status == 0, !output.timedOut,
              let after = finderTrashPaths().map({ trashURLs(fromFinderPaths: $0, roots: roots) }) else { return ([], urls) }
        let left = Set(after.map(\.path))
        return (
            urls.filter { !left.contains($0.standardizedFileURL.path) },
            urls.filter { left.contains($0.standardizedFileURL.path) }
        )
    }

    static let finderEmptyTrashScript = """
    tell application "Finder"
        set previousWarn to warns before emptying of trash
        try
            set warns before emptying of trash to false
            empty the trash
        end try
        set warns before emptying of trash to previousWarn
    end tell
    """

    static func volumeTrashRoots(fileManager: FileManager = .default) -> [URL] {
        let volumes = fileManager.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
        return volumes
            .map(\.standardizedFileURL)
            .filter { $0.path.hasPrefix("/Volumes/") }
            .map { $0.appendingPathComponent(".Trashes/\(getuid())", isDirectory: true) }
    }

    static func topLevelItems(
        roots: [URL],
        category: CleanupCategory,
        excludingNames: Set<String> = [],
        ownedByCurrentUserOnly: Bool = false,
        includeHidden: Bool = false,
        minimumBytes: Int64 = 1
    ) -> [CleanupItem] {
        let fileManager = FileManager.default
        var items: [CleanupItem] = []
        for root in roots {
            if Task.isCancelled { break }
            guard let children = try? fileManager.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey],
                options: includeHidden ? [] : [.skipsHiddenFiles]
            ) else { continue }
            for child in children where !excludingNames.contains(child.lastPathComponent.lowercased()) {
                if Task.isCancelled { break }
                if ownedByCurrentUserOnly && !isOwnedByCurrentUser(child) { continue }
                if let item = makeItem(child, category: category, selected: true, minimumBytes: minimumBytes) {
                    items.append(item)
                }
            }
        }
        return items
    }

    static func isOwnedByCurrentUser(_ url: URL) -> Bool {
        guard FileManager.default.isDeletableFile(atPath: url.path),
              let owner = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.ownerAccountID] as? NSNumber else { return false }
        return owner.uint32Value == getuid()
    }

    private static func targetedItems(_ targets: [Target], category: CleanupCategory) -> [CleanupItem] {
        targets.compactMap {
            makeItem(URL(fileURLWithPath: $0.path), category: category, selected: $0.selected, minimumBytes: $0.minimumBytes)
        }
    }

    private static func makeItem(
        _ url: URL,
        category: CleanupCategory,
        selected: Bool,
        minimumBytes: Int64
    ) -> CleanupItem? {
        let standardized = url.standardizedFileURL
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: standardized.path) else { return nil }
        let values = try? standardized.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey])
        let resolved = standardized.resolvingSymlinksInPath().standardizedFileURL
        if values?.isSymbolicLink != true, resolved.path != standardized.path { return nil }
        let measured = AppUninstaller.measure(standardized)
        guard measured.bytes >= minimumBytes else { return nil }
        return CleanupItem(
            url: standardized,
            category: category,
            bytes: measured.bytes,
            fileCount: measured.files,
            isDirectory: values?.isDirectory ?? false,
            lastModified: values?.contentModificationDate,
            isSelectedByDefault: selected
        )
    }

    private static func largeAndOldFiles(home: URL, now: Date) -> [CleanupItem] {
        let fileManager = FileManager.default
        let minimumLargeBytes: Int64 = 100 * 1024 * 1024
        let minimumOldBytes: Int64 = 10 * 1024 * 1024
        let oldDate = Calendar.current.date(byAdding: .year, value: -1, to: now) ?? Date.distantPast
        let roots = ["Desktop", "Documents", "Downloads"].map(home.appendingPathComponent)
        var items: [CleanupItem] = []
        for root in roots {
            guard let enumerator = fileManager.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileAllocatedSizeKey, .totalFileAllocatedSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            var finished = false
            while !finished {
                if Task.isCancelled { return items }
                finished = autoreleasepool {
                    guard let url = enumerator.nextObject() as? URL else { return true }
                    guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileAllocatedSizeKey, .totalFileAllocatedSizeKey, .contentModificationDateKey]),
                          values.isRegularFile == true,
                          values.isSymbolicLink != true else { return false }
                    let bytes = Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
                    let date = values.contentModificationDate
                    guard bytes >= minimumLargeBytes || (bytes >= minimumOldBytes && (date ?? now) < oldDate) else { return false }
                    items.append(CleanupItem(
                        url: url.standardizedFileURL,
                        category: .largeOldFiles,
                        bytes: bytes,
                        fileCount: 1,
                        isDirectory: false,
                        lastModified: date,
                        isSelectedByDefault: false
                    ))
                    return false
                }
            }
        }
        return items
    }
}
