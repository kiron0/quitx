import Foundation

enum InstallerScanner {
    enum Kind: String, Sendable {
        case diskImage
        case macPackage
    }

    static let minimumAge: TimeInterval = 7 * 24 * 60 * 60
    static let diskImageTrailerLength = 512

    static func roots(home: URL) -> [URL] {
        var folders = [home.appendingPathComponent("Downloads")]
        if !SyncedFolders.isICloudDesktopAndDocumentsOn(home: home) {
            folders.append(home.appendingPathComponent("Desktop"))
        }
        return folders.filter { folder in
            let values = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            return values?.isDirectory == true && values?.isSymbolicLink != true
        }
    }

    static func kind(of url: URL) -> Kind? {
        switch url.pathExtension.lowercased() {
        case "dmg":
            return hasDiskImageTrailer(url) ? .diskImage : nil
        case "pkg", "mpkg":
            return hasPackageHeader(url) ? .macPackage : nil
        default:
            return nil
        }
    }

    static func hasDiskImageTrailer(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), size >= UInt64(diskImageTrailerLength),
              (try? handle.seek(toOffset: size - UInt64(diskImageTrailerLength))) != nil,
              let magic = try? handle.read(upToCount: 4) else { return false }
        return magic == Data("koly".utf8)
    }

    static func hasPackageHeader(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 4)) == Data("xar!".utf8)
    }

    static func arrivalDate(created: Date?, modified: Date?) -> Date? {
        switch (created, modified) {
        case let (created?, modified?): return max(created, modified)
        case let (created?, nil): return created
        case let (nil, modified?): return modified
        case (nil, nil): return nil
        }
    }

    static func isSettled(arrived: Date?, now: Date) -> Bool {
        guard let arrived else { return true }
        return now.timeIntervalSince(arrived) >= minimumAge
    }

    static func scan(home: URL, now: Date) -> [CleanupItem] {
        let keys: [URLResourceKey] = [
            .isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
            .creationDateKey, .contentModificationDateKey
        ]
        var items: [CleanupItem] = []
        for root in roots(home: home) {
            if Task.isCancelled { break }
            guard let children = try? FileManager.default.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: keys,
                options: [.skipsHiddenFiles]
            ) else { continue }
            for child in children {
                if Task.isCancelled { break }
                guard let values = try? child.resourceValues(forKeys: Set(keys)),
                      values.isRegularFile == true,
                      values.isSymbolicLink != true,
                      kind(of: child) != nil else { continue }
                let arrived = arrivalDate(created: values.creationDate, modified: values.contentModificationDate)
                items.append(CleanupItem(
                    url: child.standardizedFileURL,
                    category: .installers,
                    bytes: Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0),
                    fileCount: 1,
                    isDirectory: false,
                    lastModified: arrived,
                    isSelectedByDefault: isSettled(arrived: arrived, now: now)
                ))
            }
        }
        return items
    }
}

enum SyncedFolders {
    static func isICloudDesktopAndDocumentsOn(home: URL) -> Bool {
        let cloudDesktop = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/Desktop")
        return FileManager.default.fileExists(atPath: cloudDesktop.path)
    }

    static func isSynced(_ url: URL, home: URL) -> Bool {
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        let homePath = home.standardizedFileURL.resolvingSymlinksInPath().path
        let inside: (String) -> Bool = { folder in
            let full = homePath + "/" + folder
            return path == full || path.hasPrefix(full + "/")
        }
        if inside("Library/Mobile Documents") || inside("Library/CloudStorage") { return true }
        if ["Google Drive", "iCloudDrive", "Nextcloud", "ownCloud"].contains(where: inside) { return true }
        if isICloudDesktopAndDocumentsOn(home: home), inside("Desktop") || inside("Documents") { return true }
        guard path.hasPrefix(homePath + "/") else { return false }
        let firstComponent = path.dropFirst(homePath.count + 1).split(separator: "/").first.map(String.init) ?? ""
        return firstComponent == "Dropbox" || firstComponent.hasPrefix("Dropbox (")
            || firstComponent == "OneDrive" || firstComponent.hasPrefix("OneDrive - ")
    }
}
