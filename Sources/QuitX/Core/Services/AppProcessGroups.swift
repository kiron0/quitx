import AppKit
import Darwin

/// Per-process counters read from `proc_pid_rusage`.
struct ProcessResourceSample: Sendable, Equatable {
    /// Physical footprint in bytes, the figure Activity Monitor shows as Memory.
    var footprint: UInt64
    /// Energy the kernel attributes to the process, in nanojoules. Zero where the hardware doesn't report it.
    var billedEnergy: UInt64
    /// User plus system CPU time, in nanoseconds.
    var cpuTime: UInt64
    /// When the process started, in `mach_absolute_time` ticks. Tells a new process from a reused PID.
    var startTicks: UInt64 = 0
}

enum ProcessResources {
    private static let timebase: (numer: UInt64, denom: UInt64) = {
        var info = mach_timebase_info_data_t()
        guard mach_timebase_info(&info) == KERN_SUCCESS, info.denom > 0 else { return (1, 1) }
        return (UInt64(info.numer), UInt64(info.denom))
    }()

    static func sample(pid: pid_t) -> ProcessResourceSample? {
        guard pid > 0 else { return nil }
        var info = rusage_info_v6()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V6, $0)
            }
        }
        guard status == 0 else { return nil }
        let ticks = info.ri_user_time &+ info.ri_system_time
        return ProcessResourceSample(
            footprint: info.ri_phys_footprint,
            // ri_billed_energy only counts work billed on another process's behalf and stays
            // at zero for ordinary work; ri_energy_nj is the process's own energy estimate.
            billedEnergy: info.ri_energy_nj,
            cpuTime: UInt64(Double(ticks) * Double(timebase.numer) / Double(timebase.denom)),
            startTicks: info.ri_proc_start_abstime
        )
    }

    static func samples(pids: some Sequence<pid_t>) -> [pid_t: ProcessResourceSample] {
        var result: [pid_t: ProcessResourceSample] = [:]
        for pid in pids {
            if let value = sample(pid: pid) { result[pid] = value }
        }
        return result
    }
}

/// One running app and every process that belongs to it: each instance, its child processes,
/// and anything running from inside its bundle (XPC services, login helpers).
struct AppProcessGroup: Sendable, Equatable, Identifiable {
    let id: String
    let name: String
    let bundleId: String?
    let bundleURL: URL?
    let mainPids: [pid_t]
    let pids: Set<pid_t>
    let isRegular: Bool

    /// Parts of macOS (Window Manager, Wi-Fi, Control Center). Never offered for quitting.
    var isSystem: Bool {
        guard let path = bundleURL?.standardizedFileURL.path else { return false }
        if path.hasPrefix("/System/Applications/") { return false }
        return ["/System/", "/Library/Apple/", "/usr/"].contains { path.hasPrefix($0) }
    }

    /// The row QuitService expects for this app, covering every instance.
    var appInfo: AppInfo {
        let prefix = isRegular ? "app:" : "background:"
        return AppInfo(
            id: bundleId.map { prefix + $0 },
            name: name,
            bundleId: bundleId,
            pid: mainPids.first,
            pids: mainPids,
            isBackground: !isRegular
        )
    }
}

struct RunningAppDescriptor: Sendable, Equatable {
    let pid: pid_t
    let name: String
    let bundleId: String?
    let bundleURL: URL?
    let isRegular: Bool
}

enum AppProcessGrouping {
    static func groupID(bundleId: String?, bundleURL: URL?, name: String) -> String {
        if let bundleId, !bundleId.isEmpty { return bundleId.lowercased() }
        if let bundleURL { return bundleURL.standardizedFileURL.path }
        return name
    }

    /// Pure grouping, so it can be tested without real processes.
    static func groups(
        apps: [RunningAppDescriptor],
        parents: [pid_t: pid_t],
        paths: [pid_t: String],
        ownPid: pid_t = getpid()
    ) -> [AppProcessGroup] {
        struct Draft {
            var name: String
            var bundleId: String?
            var bundleURL: URL?
            var mainPids: [pid_t]
            var isRegular: Bool
        }
        var drafts: [String: Draft] = [:]
        var order: [String] = []
        // Apps running from inside another running app (Chrome's helper apps, a bundled menu
        // bar agent) are part of that app, so their PIDs join it instead of forming a group.
        let bundlePaths = apps.compactMap { $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path }
        func isNested(_ app: RunningAppDescriptor) -> Bool {
            guard let path = app.bundleURL?.resolvingSymlinksInPath().standardizedFileURL.path else { return false }
            return bundlePaths.contains { path.hasPrefix($0 + "/Contents/") }
        }
        for app in apps where app.pid > 1 && app.pid != ownPid && !isNested(app) {
            let id = groupID(bundleId: app.bundleId, bundleURL: app.bundleURL, name: app.name)
            if var existing = drafts[id] {
                existing.mainPids.append(app.pid)
                existing.isRegular = existing.isRegular || app.isRegular
                drafts[id] = existing
            } else {
                drafts[id] = Draft(name: app.name, bundleId: app.bundleId, bundleURL: app.bundleURL, mainPids: [app.pid], isRegular: app.isRegular)
                order.append(id)
            }
        }

        var owner: [pid_t: String] = [:]
        for id in order {
            for pid in drafts[id]!.mainPids { owner[pid] = id }
        }

        // Processes running from inside a bundle belong to the deepest bundle that contains them.
        let contents: [(prefix: String, id: String)] = order.compactMap { id in
            guard let url = drafts[id]?.bundleURL else { return nil }
            return (url.resolvingSymlinksInPath().standardizedFileURL.path + "/Contents/", id)
        }.sorted { $0.prefix.count > $1.prefix.count }
        if !contents.isEmpty {
            for app in apps where app.pid > 1 && app.pid != ownPid && owner[app.pid] == nil && isNested(app) {
                let path = app.bundleURL!.resolvingSymlinksInPath().standardizedFileURL.path + "/"
                if let match = contents.first(where: { path.hasPrefix($0.prefix) }) {
                    owner[app.pid] = match.id
                }
            }
            for (pid, path) in paths where pid > 1 && pid != ownPid && owner[pid] == nil {
                if let match = contents.first(where: { path.hasPrefix($0.prefix) }) {
                    owner[pid] = match.id
                }
            }
        }

        // Remaining child processes inherit their nearest owned ancestor.
        var children: [pid_t: [pid_t]] = [:]
        for (pid, parent) in parents where pid > 1 && parent != pid {
            children[parent, default: []].append(pid)
        }
        var queue = Array(owner.keys)
        while let next = queue.popLast() {
            guard let id = owner[next] else { continue }
            for child in children[next] ?? [] where child != ownPid && owner[child] == nil {
                owner[child] = id
                queue.append(child)
            }
        }

        var pidsByGroup: [String: Set<pid_t>] = [:]
        for (pid, id) in owner { pidsByGroup[id, default: []].insert(pid) }

        return order.map { id in
            let draft = drafts[id]!
            return AppProcessGroup(
                id: id,
                name: draft.name,
                bundleId: draft.bundleId,
                bundleURL: draft.bundleURL,
                mainPids: draft.mainPids,
                pids: pidsByGroup[id] ?? Set(draft.mainPids),
                isRegular: draft.isRegular
            )
        }
    }

    /// Regular and menu bar apps that are running now. Background-only processes are not apps.
    @MainActor
    static func runningApps() -> [RunningAppDescriptor] {
        let ownBundle = Bundle.main.bundleIdentifier
        return NSWorkspace.shared.runningApplications.compactMap { app in
            guard !app.isTerminated,
                  app.processIdentifier > 1,
                  app.activationPolicy != .prohibited,
                  app.bundleIdentifier != ownBundle,
                  !QuitXConstants.supportedBundleIdentifiers.contains(app.bundleIdentifier ?? "")
            else { return nil }
            let name = app.localizedName
                ?? app.bundleURL?.deletingPathExtension().lastPathComponent
                ?? "PID \(app.processIdentifier)"
            return RunningAppDescriptor(
                pid: app.processIdentifier,
                name: name,
                bundleId: app.bundleIdentifier,
                bundleURL: app.bundleURL?.standardizedFileURL,
                isRegular: app.activationPolicy == .regular
            )
        }
    }

    /// Captures groups plus resource counters for every grouped process, off the main thread.
    @MainActor
    static func captureWithResources() async -> ResourceCapture {
        let apps = runningApps()
        return await Task.detached(priority: .utility) {
            let snapshot = ProcessSnapshot.capture()
            let groups = Self.groups(apps: apps, parents: snapshot.parents, paths: snapshot.paths)
            let samples = ProcessResources.samples(pids: groups.flatMap(\.pids))
            return ResourceCapture(date: Date(), ticks: mach_absolute_time(), groups: groups, samples: samples)
        }.value
    }
}

struct ResourceCapture: Sendable {
    let date: Date
    let ticks: UInt64
    let groups: [AppProcessGroup]
    let samples: [pid_t: ProcessResourceSample]

    /// Footprint of every process in each group, keyed by group ID.
    var footprints: [String: UInt64] {
        var result: [String: UInt64] = [:]
        for group in groups {
            result[group.id] = group.pids.reduce(UInt64(0)) { $0 &+ (samples[$1]?.footprint ?? 0) }
        }
        return result
    }
}
