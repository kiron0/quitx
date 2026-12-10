import Foundation

enum ProjectBuildScanner {
    struct Kind: Sendable {
        let folder: String
        let title: String
        let proof: @Sendable (_ buildFolder: URL, _ project: URL) -> Bool
    }

    static let idleInterval: TimeInterval = 30 * 24 * 60 * 60
    static let maxDepth = 8
    static let skippedFolderNames: Set<String> = ["library", "applications"]
    static let defaultFolderNames: Set<String> = ["developer", "projects", "code", "src", "dev", "github", "sites", "repos", "workspace"]

    private static func exists(_ url: URL, _ name: String) -> Bool {
        FileManager.default.fileExists(atPath: url.appendingPathComponent(name).path)
    }

    static let kinds: [Kind] = [
        Kind(folder: "node_modules", title: "Node packages") { _, project in exists(project, "package.json") },
        Kind(folder: "target", title: "Rust build") { folder, project in
            exists(project, "Cargo.toml") && exists(folder, "CACHEDIR.TAG")
        },
        Kind(folder: ".venv", title: "Python environment") { folder, _ in exists(folder, "pyvenv.cfg") },
        Kind(folder: "vendor", title: "Composer packages") { folder, project in
            exists(project, "composer.json") && exists(folder, "autoload.php") && exists(folder, "composer")
        },
        Kind(folder: ".next", title: "Next.js build") { _, project in exists(project, "package.json") },
        Kind(folder: ".turbo", title: "Turborepo cache") { _, project in exists(project, "package.json") },
        Kind(folder: "Pods", title: "CocoaPods") { folder, project in
            exists(project, "Podfile") && exists(folder, "Manifest.lock")
        },
        Kind(folder: ".pytest_cache", title: "pytest cache") { folder, _ in exists(folder, "CACHEDIR.TAG") },
        Kind(folder: ".ruff_cache", title: "Ruff cache") { folder, _ in exists(folder, "CACHEDIR.TAG") }
    ]

    static func kind(for buildFolder: URL, project: URL) -> Kind? {
        let name = buildFolder.lastPathComponent
        return kinds.first { $0.folder == name && $0.proof(buildFolder, project) }
    }

    static func defaultRoots(home: URL) -> [URL] {
        let fileManager = FileManager.default
        var roots: [URL] = []
        let children = (try? fileManager.contentsOfDirectory(at: home, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
        where defaultFolderNames.contains(child.lastPathComponent.lowercased()) {
            roots.append(child.standardizedFileURL)
        }
        let documentsGitHub = home.appendingPathComponent("Documents/GitHub")
        if fileManager.fileExists(atPath: documentsGitHub.path) { roots.append(documentsGitHub.standardizedFileURL) }
        return roots.filter { canSearch($0, home: home) }
    }

    static func canSearch(_ root: URL, home: URL) -> Bool {
        let path = root.standardizedFileURL.resolvingSymlinksInPath().path
        let homePath = home.standardizedFileURL.resolvingSymlinksInPath().path
        guard path.hasPrefix(homePath + "/") else { return false }
        guard !SyncedFolders.isSynced(root, home: home) else { return false }
        let values = try? root.resourceValues(forKeys: [.isDirectoryKey])
        return values?.isDirectory == true
    }

    static func activityDate(project: URL, buildFolder: URL) -> Date? {
        let fileManager = FileManager.default
        let key: URLResourceKey = .contentModificationDateKey
        var dates: [Date] = []
        for folder in [project, buildFolder] {
            if let date = (try? folder.resourceValues(forKeys: [key]))?.contentModificationDate { dates.append(date) }
            let children = (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [key], options: [])) ?? []
            dates += children.compactMap { (try? $0.resourceValues(forKeys: [key]))?.contentModificationDate }
        }
        for gitFile in [".git/HEAD", ".git/index", ".git/logs/HEAD"] {
            let url = project.appendingPathComponent(gitFile)
            if let date = (try? url.resourceValues(forKeys: [key]))?.contentModificationDate { dates.append(date) }
        }
        return dates.max()
    }

    static func isIdle(lastActivity: Date?, now: Date) -> Bool {
        guard let lastActivity else { return true }
        return now.timeIntervalSince(lastActivity) >= idleInterval
    }

    static func findBuildFolders(roots: [URL], home: URL) -> [(folder: URL, project: URL)] {
        var found: [(URL, URL)] = []
        var visited = Set<String>()
        func visit(_ directory: URL, depth: Int) {
            guard !Task.isCancelled, visited.insert(directory.path).inserted else { return }
            let children = (try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: []
            )) ?? []
            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                guard let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                      values.isDirectory == true, values.isSymbolicLink != true else { continue }
                let name = child.lastPathComponent
                if kind(for: child, project: directory) != nil {
                    found.append((child.standardizedFileURL, directory.standardizedFileURL))
                    continue
                }
                if name.hasPrefix(".") || name == "node_modules" || skippedFolderNames.contains(name.lowercased()) { continue }
                if SyncedFolders.isSynced(child, home: home) { continue }
                if depth < maxDepth { visit(child, depth: depth + 1) }
            }
        }
        for root in roots where canSearch(root, home: home) {
            visit(root.standardizedFileURL, depth: 1)
        }
        let homePath = home.standardizedFileURL.path
        return found.filter { $0.1.path != homePath }
    }

    static func scan(roots: [URL], home: URL, now: Date) -> [CleanupItem] {
        findBuildFolders(roots: roots, home: home).compactMap { entry in
            if Task.isCancelled { return nil }
            let measured = AppUninstaller.measure(entry.folder)
            guard measured.bytes > 0 else { return nil }
            let activity = activityDate(project: entry.project, buildFolder: entry.folder)
            return CleanupItem(
                url: entry.folder,
                category: .projectBuilds,
                bytes: measured.bytes,
                fileCount: measured.files,
                isDirectory: true,
                lastModified: activity,
                isSelectedByDefault: isIdle(lastActivity: activity, now: now)
            )
        }
    }
}
