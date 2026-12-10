import Foundation

struct HealthCheck: Identifiable, Equatable, Sendable {
    enum ID: String, Sendable, CaseIterable {
        case diskSpace
        case diskHealth
        case startupItems
        case settingsFiles
        case localSnapshots
        case logs
    }

    enum State: String, Sendable {
        case ok
        case note
        case unknown
    }

    struct Item: Identifiable, Equatable, Sendable {
        let name: String
        let path: String
        let detail: String

        var id: String { path }
    }

    let id: ID
    let title: String
    let state: State
    let summary: String
    var items: [Item] = []
    var advice: String?
}

enum SystemHealthService {
    static let lowSpaceFraction = 0.10
    static let lowSpaceBytes: Int64 = 10_000_000_000
    static let logsLimitBytes: Int64 = 500_000_000
    static let launchers: Set<String> = [
        "/bin/sh", "/bin/bash", "/bin/zsh", "/bin/dash", "/usr/bin/env", "/usr/bin/open", "/usr/bin/osascript",
        "/usr/bin/python3", "/usr/bin/python", "/usr/bin/perl", "/usr/bin/ruby", "/bin/launchctl", "/usr/bin/arch"
    ]

    static func run(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [HealthCheck] {
        let checks = [
            diskSpace(home: home),
            diskHealth(),
            startupItems(home: home),
            settingsFiles(home: home),
            localSnapshots(),
            logs(home: home)
        ]
        return checks
            .filter { $0.state != .unknown }
            .sorted { ($0.state == .note ? 0 : 1) < ($1.state == .note ? 0 : 1) }
    }

    static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    static func diskSpace(home: URL) -> HealthCheck {
        guard let volume = DiskMonitor.volume(at: home) else {
            return HealthCheck(id: .diskSpace, title: "Disk space", state: .unknown, summary: "Free space couldn't be read.")
        }
        let low = Double(volume.availableBytes) < Double(volume.totalBytes) * lowSpaceFraction || volume.availableBytes < lowSpaceBytes
        let summary = "\(bytes(volume.availableBytes)) free of \(bytes(volume.totalBytes)) on \(volume.name)."
        return HealthCheck(
            id: .diskSpace,
            title: "Disk space",
            state: low ? .note : .ok,
            summary: low ? "Your disk is nearly full. " + summary : summary,
            advice: low ? "Quick Clean, Package Caches, Project Builds and Large & Old Files can free space." : nil
        )
    }

    static func smartState(_ status: String?) -> HealthCheck.State {
        guard let status else { return .unknown }
        return ["verified", "not supported"].contains(status.lowercased()) ? .ok : .note
    }

    static func diskHealth() -> HealthCheck {
        let output = ProcessRunner.runSync(executable: "/usr/sbin/diskutil", arguments: ["info", "-plist", "/"], timeout: 5)
        let plist = output.flatMap { try? PropertyListSerialization.propertyList(from: $0.data, format: nil) as? [String: Any] }
        let status = plist?["SMARTStatus"] as? String
        let state = smartState(status)
        let summary: String
        switch state {
        case .ok: summary = "The startup disk reports \(status ?? "")."
        case .note: summary = "The startup disk reports \"\(status ?? "")\"."
        case .unknown: summary = "The startup disk's status couldn't be read."
        }
        return HealthCheck(
            id: .diskHealth,
            title: "Disk health",
            state: state,
            summary: summary,
            advice: state == .note ? "Back up now. A disk can fail without warning, so this is no substitute for a backup." : nil
        )
    }

    static func launchProgram(_ plist: [String: Any]) -> String? {
        if let program = plist["Program"] as? String { return program }
        return (plist["ProgramArguments"] as? [String])?.first
    }

    enum ProgramCheck: Equatable {
        case present
        case missing
        case uncheckable
    }

    static func checkProgram(_ program: String?, fileManager: FileManager = .default) -> ProgramCheck {
        guard let program, !program.isEmpty else { return .present }
        guard program.hasPrefix("/") else { return .uncheckable }
        if launchers.contains(program) || program.hasPrefix("/Volumes/") || program.contains(".app/") { return .uncheckable }
        return fileManager.fileExists(atPath: program) ? .present : .missing
    }

    static func startupItems(home: URL) -> HealthCheck {
        let folder = home.appendingPathComponent("Library/LaunchAgents")
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? [])
            .filter { $0.pathExtension == "plist" }
        var missing: [HealthCheck.Item] = []
        var uncheckable = 0
        for file in files {
            guard let data = try? Data(contentsOf: file),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
                uncheckable += 1
                continue
            }
            let program = launchProgram(plist)
            switch checkProgram(program) {
            case .present: continue
            case .uncheckable: uncheckable += 1
            case .missing:
                missing.append(HealthCheck.Item(
                    name: file.deletingPathExtension().lastPathComponent,
                    path: file.path,
                    detail: program ?? ""
                ))
            }
        }
        guard !missing.isEmpty else {
            let extra = uncheckable > 0 ? " \(uncheckable) couldn't be checked." : ""
            return HealthCheck(id: .startupItems, title: "Startup items", state: .ok, summary: "\(files.count) startup item\(files.count == 1 ? "" : "s") checked.\(extra)")
        }
        return HealthCheck(
            id: .startupItems,
            title: "Startup items",
            state: .note,
            summary: "\(missing.count) startup item\(missing.count == 1 ? " points" : "s point") to a program that's no longer there.",
            items: missing,
            advice: "Remove it in Login Items, or install the app again."
        )
    }

    static func isSkippablePreference(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        return url.pathExtension != "plist" || name.hasPrefix(".") || name.hasSuffix(".lockfile")
    }

    static func settingsFiles(home: URL) -> HealthCheck {
        let folder = home.appendingPathComponent("Library/Preferences")
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey], options: [.skipsHiddenFiles])) ?? [])
            .filter { !isSkippablePreference($0) }
        var damaged: [HealthCheck.Item] = []
        for file in files {
            guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true, (values.fileSize ?? 0) > 0,
                  let data = try? Data(contentsOf: file) else { continue }
            if (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] == nil {
                damaged.append(HealthCheck.Item(name: file.lastPathComponent, path: file.path, detail: "Can't be read as a property list"))
            }
        }
        guard !damaged.isEmpty else {
            return HealthCheck(id: .settingsFiles, title: "Settings files", state: .ok, summary: "\(files.count) settings files read fine.")
        }
        return HealthCheck(
            id: .settingsFiles,
            title: "Settings files",
            state: .note,
            summary: "\(damaged.count) settings file\(damaged.count == 1 ? " is" : "s are") damaged.",
            items: damaged,
            advice: "Quit the app and move the file to the Trash. Most apps make a fresh one from their defaults."
        )
    }

    static func snapshotDates(_ output: String) -> [Date] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return output.split(whereSeparator: \.isNewline).compactMap { line in
            let text = String(line)
            guard text.hasPrefix("com.apple.TimeMachine.") else { return nil }
            let stamp = text.replacingOccurrences(of: "com.apple.TimeMachine.", with: "").replacingOccurrences(of: ".local", with: "")
            return formatter.date(from: stamp)
        }
    }

    static func localSnapshots() -> HealthCheck {
        guard let output = ProcessRunner.runSync(executable: "/usr/bin/tmutil", arguments: ["listlocalsnapshots", "/"], timeout: 5),
              output.status == 0, !output.timedOut else {
            return HealthCheck(id: .localSnapshots, title: "Time Machine snapshots", state: .unknown, summary: "Local snapshots couldn't be listed.")
        }
        let dates = snapshotDates(output.text)
        guard let oldest = dates.min() else {
            return HealthCheck(id: .localSnapshots, title: "Time Machine snapshots", state: .ok, summary: "No local snapshots.")
        }
        return HealthCheck(
            id: .localSnapshots,
            title: "Time Machine snapshots",
            state: .ok,
            summary: "\(dates.count) local snapshot\(dates.count == 1 ? "" : "s"), oldest from \(oldest.formatted(date: .abbreviated, time: .omitted)). macOS removes them when it needs the space."
        )
    }

    static func logs(home: URL) -> HealthCheck {
        let folder = home.appendingPathComponent("Library/Logs")
        let size = AppUninstaller.measure(folder).bytes
        let large = size > logsLimitBytes
        return HealthCheck(
            id: .logs,
            title: "Logs",
            state: large ? .note : .ok,
            summary: "~/Library/Logs holds \(bytes(size)).",
            advice: large ? "System Junk lists the logs you can remove." : nil
        )
    }
}
