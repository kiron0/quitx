import Testing
import AppKit
import Foundation
@testable import QuitX

@Suite("App process grouping")
struct AppProcessGroupingTests {
    private let chrome = RunningAppDescriptor(pid: 100, name: "Chrome", bundleId: "com.google.Chrome", bundleURL: URL(fileURLWithPath: "/Applications/Google Chrome.app"), isRegular: true)

    @Test("Children, in-bundle services and extra instances join their app")
    func groupsHelpers() {
        let second = RunningAppDescriptor(pid: 300, name: "Chrome", bundleId: "com.google.Chrome", bundleURL: chrome.bundleURL, isRegular: true)
        let parents: [pid_t: pid_t] = [101: 100, 102: 101, 200: 1, 201: 1, 301: 300]
        let paths: [pid_t: String] = [
            200: "/Applications/Google Chrome.app/Contents/Frameworks/Helper.app/Contents/MacOS/Helper",
            201: "/usr/libexec/unrelated"
        ]
        let groups = AppProcessGrouping.groups(apps: [chrome, second], parents: parents, paths: paths, ownPid: 999)
        #expect(groups.count == 1)
        #expect(groups[0].id == "com.google.chrome")
        #expect(groups[0].mainPids == [100, 300])
        #expect(groups[0].pids == [100, 101, 102, 200, 300, 301])
    }

    @Test("A nested app joins the app it lives in and QuitX is never grouped")
    func nestedBundles() {
        let agent = RunningAppDescriptor(pid: 500, name: "Agent", bundleId: "com.google.Chrome.agent", bundleURL: URL(fileURLWithPath: "/Applications/Google Chrome.app/Contents/Library/Agent.app"), isRegular: false)
        let paths: [pid_t: String] = [
            501: "/Applications/Google Chrome.app/Contents/Library/Agent.app/Contents/XPCServices/x.xpc/Contents/MacOS/x",
            502: "/Applications/Google Chrome.app/Contents/MacOS/other"
        ]
        let parents: [pid_t: pid_t] = [999: 100]
        let groups = AppProcessGrouping.groups(apps: [chrome, agent], parents: parents, paths: paths, ownPid: 999)
        #expect(groups.count == 1)
        #expect(groups[0].id == "com.google.chrome")
        #expect(groups[0].mainPids == [100])
        #expect(groups[0].pids == [100, 500, 501, 502])
        #expect(groups.allSatisfy { !$0.pids.contains(999) })
    }

    @Test("Group rows quit through the same IDs as the app list")
    func appInfoBridge() {
        let group = AppProcessGrouping.groups(apps: [chrome], parents: [:], paths: [:], ownPid: 999)[0]
        #expect(group.appInfo.id == "app:com.google.Chrome")
        #expect(group.appInfo.pids == [100])
        #expect(!group.appInfo.isBackground)
    }

    @Test("Real counters are readable for this process")
    func realSample() throws {
        let sample = try #require(ProcessResources.sample(pid: getpid()))
        #expect(sample.footprint > 1_000_000)
        #expect(sample.cpuTime > 0)
        #expect(sample.startTicks > 0)
        #expect(ProcessResources.sample(pid: 0) == nil)
        #expect(ProcessResources.sample(pid: -1) == nil)
    }
}

@Suite("Battery drain ledger")
struct BatteryDrainLedgerTests {
    private func group(_ id: String, _ pids: Set<pid_t>, regular: Bool = true) -> AppProcessGroup {
        AppProcessGroup(id: id, name: id.capitalized, bundleId: id, bundleURL: nil, mainPids: [pids.min()!], pids: pids, isRegular: regular)
    }

    private func sample(_ energy: UInt64, cpu: UInt64 = 0, start: UInt64 = 1) -> ProcessResourceSample {
        ProcessResourceSample(footprint: 0, billedEnergy: energy, cpuTime: cpu, startTicks: start)
    }

    @Test("Ranks apps by energy used between captures")
    func ranking() {
        var ledger = BatteryDrainLedger()
        let t0 = Date(timeIntervalSince1970: 1000)
        ledger.record(ResourceCapture(date: t0, ticks: 100, groups: [group("a", [10]), group("b", [20])], samples: [10: sample(1_000), 20: sample(5_000)]))
        #expect(ledger.ranking().isEmpty)
        ledger.record(ResourceCapture(
            date: t0.addingTimeInterval(60),
            ticks: 200,
            groups: [group("a", [10]), group("b", [20])],
            samples: [10: sample(60_000_001_000), 20: sample(30_000_005_000)]
        ))
        let ranked = ledger.ranking()
        #expect(ranked.map(\.id) == ["a", "b"])
        #expect(abs(ranked[0].averageWatts! - 1.0) < 0.001)
        #expect(abs(ranked.map(\.share).reduce(0, +) - 1) < 0.0001)
        #expect(ledger.coveredSeconds == 60)
    }

    @Test("New processes count in full, reused PIDs don't")
    func processIdentity() {
        let before = sample(1_000, start: 50)
        #expect(BatteryDrainLedger.delta(now: sample(1_500, start: 50), before: before, previousTicks: 100).energy == 500)
        #expect(BatteryDrainLedger.delta(now: sample(800, start: 150), before: nil, previousTicks: 100).energy == 800)
        #expect(BatteryDrainLedger.delta(now: sample(800, start: 60), before: nil, previousTicks: 100).energy == 0)
        #expect(BatteryDrainLedger.delta(now: sample(900, start: 160), before: before, previousTicks: 100).energy == 900)
        #expect(BatteryDrainLedger.delta(now: sample(10, start: 50), before: before, previousTicks: 100).energy == 0)
    }

    @Test("Falls back to CPU time when the Mac reports no energy")
    func cpuFallback() {
        var ledger = BatteryDrainLedger()
        let t0 = Date(timeIntervalSince1970: 0)
        let groups = [group("a", [10]), group("b", [20])]
        ledger.record(ResourceCapture(date: t0, ticks: 1, groups: groups, samples: [10: sample(0, cpu: 0), 20: sample(0, cpu: 0)]))
        ledger.record(ResourceCapture(date: t0.addingTimeInterval(30), ticks: 2, groups: groups, samples: [10: sample(0, cpu: 1_000_000_000), 20: sample(0, cpu: 3_000_000_000)]))
        let ranked = ledger.ranking()
        #expect(ranked.map(\.id) == ["b", "a"])
        #expect(ranked.allSatisfy { $0.averageWatts == nil })
        #expect(abs(ranked[0].share - 0.75) < 0.0001)
    }

    @Test("macOS parts and near-zero use stay off the list")
    func filtering() {
        var ledger = BatteryDrainLedger()
        let windowManager = AppProcessGroup(id: "wm", name: "WindowManager", bundleId: "com.apple.WindowManager", bundleURL: URL(fileURLWithPath: "/System/Library/CoreServices/WindowManager.app"), mainPids: [30], pids: [30], isRegular: false)
        let music = AppProcessGroup(id: "music", name: "Music", bundleId: "com.apple.Music", bundleURL: URL(fileURLWithPath: "/System/Applications/Music.app"), mainPids: [40], pids: [40], isRegular: true)
        let groups = [group("busy", [10]), group("idle", [20]), windowManager, music]
        let t0 = Date(timeIntervalSince1970: 0)
        ledger.record(ResourceCapture(date: t0, ticks: 1, groups: groups, samples: [10: sample(0), 20: sample(0), 30: sample(0), 40: sample(0)]))
        ledger.record(ResourceCapture(date: t0.addingTimeInterval(10), ticks: 2, groups: groups, samples: [10: sample(20_000_000_000), 20: sample(50_000_000), 30: sample(90_000_000_000), 40: sample(3_000_000_000)]))
        #expect(ledger.ranking().map(\.id) == ["busy", "music"])
        #expect(windowManager.isSystem)
        #expect(!music.isSystem)
    }

    @Test("Only the last hour counts")
    func window() {
        var ledger = BatteryDrainLedger()
        let groups = [group("a", [10])]
        var energy: UInt64 = 0
        for minute in 0...70 {
            energy += 1_000
            ledger.record(ResourceCapture(date: Date(timeIntervalSince1970: Double(minute) * 60), ticks: UInt64(minute), groups: groups, samples: [10: sample(energy)]))
        }
        #expect(ledger.coveredSeconds <= 3600)
        #expect(ledger.intervals.count == 60)
        #expect(BatteryDrainLedger.coverageText(3600) == "last hour")
        #expect(BatteryDrainLedger.coverageText(600) == "last 10 min")
        #expect(BatteryDrainLedger.wattsText(2.345) == "2.3 W")
        #expect(BatteryDrainLedger.wattsText(0.05) == "50 mW")
    }
}

@Suite("Memory leak detection")
struct LeakDetectorTests {
    private let gb: UInt64 = 1_073_741_824
    private let start = Date(timeIntervalSince1970: 0)

    private func series(_ values: [Double], every minutes: Double = 10) -> [LeakDetector.Point] {
        values.enumerated().map { index, value in
            LeakDetector.Point(date: start.addingTimeInterval(Double(index) * minutes * 60), bytes: UInt64(value * Double(gb)))
        }
    }

    @Test("Steady growth past the limit is a leak")
    func steadyGrowth() throws {
        let points = series([1, 1.4, 1.8, 2.1, 2.6, 3.0, 3.4, 3.9])
        let finding = try #require(LeakDetector.evaluate(points, thresholdBytes: 2 * gb, now: points.last!.date))
        #expect(finding.growthBytes >= 2 * gb)
        #expect(finding.duration == 70 * 60)
        #expect(LeakDetector.message(name: "Chrome", finding: finding).contains("Chrome grew by"))
    }

    @Test("Small dips still count as growth")
    func noisyGrowth() {
        let points = series([1, 1.5, 1.49, 2.0, 2.5, 2.48, 3.0, 3.5])
        #expect(LeakDetector.evaluate(points, thresholdBytes: 2 * gb, now: points.last!.date) != nil)
    }

    @Test("Spikes, released memory, short spans and small growth are not leaks")
    func notLeaks() {
        let released = series([1, 2, 3, 4, 5, 3.5])
        #expect(LeakDetector.evaluate(released, thresholdBytes: 2 * gb, now: released.last!.date) == nil)
        let sawtooth = series([1, 3, 1.2, 3.2, 1.4, 3.4, 1.6, 3.6])
        #expect(LeakDetector.evaluate(sawtooth, thresholdBytes: 2 * gb, now: sawtooth.last!.date) == nil)
        let short = series([1, 2, 3, 4, 5, 6], every: 5)
        #expect(LeakDetector.evaluate(short, thresholdBytes: 2 * gb, now: short.last!.date) == nil)
        let small = series([1, 1.2, 1.4, 1.6, 1.8, 2.0, 2.2])
        #expect(LeakDetector.evaluate(small, thresholdBytes: 2 * gb, now: small.last!.date) == nil)
        #expect(LeakDetector.evaluate([], thresholdBytes: 2 * gb, now: start) == nil)
    }

    @Test("Old points fall out of the two hour window")
    func windowing() {
        let points = series([1, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4, 4], every: 10)
        #expect(LeakDetector.evaluate(points, thresholdBytes: 2 * gb, now: points.last!.date) == nil)
    }

    @Test("Alerts repeat only after more growth or the cooldown")
    func notifyGate() {
        let finding = LeakFinding(growthBytes: 2 * gb, currentBytes: 4 * gb, duration: 3600)
        #expect(LeakDetector.shouldNotify(finding: finding, lastNotifiedBytes: nil, lastNotifiedAt: nil, thresholdBytes: 2 * gb, now: start))
        #expect(!LeakDetector.shouldNotify(finding: finding, lastNotifiedBytes: 3 * gb, lastNotifiedAt: start, thresholdBytes: 2 * gb, now: start.addingTimeInterval(600)))
        let bigger = LeakFinding(growthBytes: 4 * gb, currentBytes: 5 * gb, duration: 3600)
        #expect(LeakDetector.shouldNotify(finding: bigger, lastNotifiedBytes: 3 * gb, lastNotifiedAt: start, thresholdBytes: 2 * gb, now: start.addingTimeInterval(600)))
        #expect(LeakDetector.shouldNotify(finding: finding, lastNotifiedBytes: 3 * gb, lastNotifiedAt: start, thresholdBytes: 2 * gb, now: start.addingTimeInterval(7 * 3600)))
    }
}

@Suite("New config fields")
struct NewConfigFieldTests {
    @Test("Leak alert and Move to Trash settings survive a round trip and clamp bad values")
    func persistence() throws {
        var config = QuitXConfig.default
        config.leakAlertEnabled = true
        config.leakAlertThresholdMB = 4096
        config.cleanupMoveToTrash = true
        let decoded = try JSONDecoder().decode(QuitXConfig.self, from: JSONEncoder().encode(config))
        #expect(decoded.leakAlertEnabled)
        #expect(decoded.leakAlertThresholdMB == 4096)
        #expect(decoded.cleanupMoveToTrash)

        let legacy = try JSONDecoder().decode(QuitXConfig.self, from: Data("{}".utf8))
        #expect(!legacy.leakAlertEnabled)
        #expect(!legacy.cleanupMoveToTrash)
        #expect(legacy.leakAlertThresholdMB == 2048)

        let low = try JSONDecoder().decode(QuitXConfig.self, from: Data(#"{"leakAlertThresholdMB": 1}"#.utf8))
        #expect(low.leakAlertThresholdMB == QuitXConfig.leakThresholdRangeMB.lowerBound)
        let high = try JSONDecoder().decode(QuitXConfig.self, from: Data(#"{"leakAlertThresholdMB": 999999, "appSets": [{"name": "old build"}]}"#.utf8))
        #expect(high.leakAlertThresholdMB == QuitXConfig.leakThresholdRangeMB.upperBound)
    }
}

@Suite("Launch items")
struct LaunchItemsTests {
    @Test("Reads Program, ProgramArguments, RunAtLoad and KeepAlive")
    func parsePlist() throws {
        let plist: [String: Any] = [
            "Label": "com.example.agent",
            "ProgramArguments": ["/Applications/Example.app/Contents/MacOS/agent", "--flag"],
            "RunAtLoad": true,
            "KeepAlive": ["SuccessfulExit": false]
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        let parsed = LaunchItemsService.parse(data)
        #expect(parsed.label == "com.example.agent")
        #expect(parsed.program == "/Applications/Example.app/Contents/MacOS/agent")
        #expect(parsed.runAtLoad)
        #expect(parsed.keepAlive)
        #expect(LaunchItemsService.parse(Data("junk".utf8)) == LaunchItemsService.ParsedPlist())
    }

    @Test("Parses launchctl disabled lists and service state")
    func launchctlOutput() {
        let disabled = LaunchItemsService.parseDisabled("""
            disabled services = {
                "com.docker.helper" => enabled
                "com.example.off" => disabled
                "com.example.legacy" => true
            }
            """)
        #expect(disabled == ["com.docker.helper": false, "com.example.off": true, "com.example.legacy": true])
        #expect(LaunchItemsService.parseState(printOutput: "x = {\n\tstate = running\n}", status: 0) == .running)
        #expect(LaunchItemsService.parseState(printOutput: "x = {\n\tstate = not running\n}", status: 0) == .loaded)
        #expect(LaunchItemsService.parseState(printOutput: "Could not find service", status: 113) == .notLoaded)
    }

    @Test("Only launchd-style labels can be changed")
    func labels() {
        #expect(LaunchItemsService.isValidLabel("com.google.keystone.agent"))
        #expect(LaunchItemsService.isValidLabel("application.com.foo.123-456@x"))
        #expect(!LaunchItemsService.isValidLabel(""))
        #expect(!LaunchItemsService.isValidLabel("-rf"))
        #expect(!LaunchItemsService.isValidLabel("a b"))
        #expect(!LaunchItemsService.isValidLabel("a;rm -rf /"))
        #expect(!LaunchItemsService.isValidLabel("a/../b"))
    }

    @Test("Commands target the right launchd domain")
    func commands() {
        let user = item(.userAgent)
        let daemon = item(.systemDaemon)
        #expect(LaunchItemsService.disableCommands(for: user, uid: 501) == [["disable", "gui/501/com.example.agent"], ["bootout", "gui/501/com.example.agent"]])
        #expect(LaunchItemsService.enableCommands(for: daemon, uid: 501) == [["enable", "system/com.example.agent"], ["bootstrap", "system", "/Library/LaunchDaemons/com.example.agent.plist"]])
        let command = LaunchItemsService.administratorCommand(
            launchctl: [["bootout", "system/com.example.agent"]],
            removing: URL(fileURLWithPath: "/Library/LaunchDaemons/it's.plist")
        )
        #expect(command == "'/bin/launchctl' 'bootout' 'system/com.example.agent' 2>/dev/null; true; /bin/rm -f -- '/Library/LaunchDaemons/it'\\''s.plist'")
    }

    @Test("Only plists directly in the launch folders are removable")
    func removable() {
        let home = URL(fileURLWithPath: "/Users/me")
        #expect(LaunchItemsService.isRemovable(URL(fileURLWithPath: "/Users/me/Library/LaunchAgents/a.plist"), home: home))
        #expect(LaunchItemsService.isRemovable(URL(fileURLWithPath: "/Library/LaunchDaemons/a.plist"), home: home))
        #expect(!LaunchItemsService.isRemovable(URL(fileURLWithPath: "/Library/LaunchDaemons/sub/a.plist"), home: home))
        #expect(!LaunchItemsService.isRemovable(URL(fileURLWithPath: "/Library/LaunchDaemons/../Preferences/a.plist"), home: home))
        #expect(!LaunchItemsService.isRemovable(URL(fileURLWithPath: "/System/Library/LaunchDaemons/a.plist"), home: home))
        #expect(!LaunchItemsService.isRemovable(URL(fileURLWithPath: "/Library/LaunchDaemons/a.txt"), home: home))
    }

    @Test("Owner comes from the program's bundle or the label, never a vendor prefix")
    func owner() {
        let finder = LaunchItemsService.owner(program: "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder", label: "x.y.z", appURL: { _ in nil })
        #expect(finder?.url.path == "/System/Library/CoreServices/Finder.app")
        let byLabel = LaunchItemsService.owner(program: nil, label: "com.example.app.helper") { id in
            id == "com.example.app" ? URL(fileURLWithPath: "/Applications/Example.app") : nil
        }
        #expect(byLabel?.url.path == "/Applications/Example.app")
        let vendorOnly = LaunchItemsService.owner(program: nil, label: "com.google.keystone.agent") { id in
            id == "com.google" ? URL(fileURLWithPath: "/Applications/Bad.app") : nil
        }
        #expect(vendorOnly == nil)
        #expect(LaunchItemsService.isOrphan(program: "/nonexistent/\(UUID().uuidString)"))
        #expect(!LaunchItemsService.isOrphan(program: "/bin/ls"))
        #expect(!LaunchItemsService.isOrphan(program: "relative"))
    }

    @Test("Scanning this Mac skips Apple items and reads real state")
    func realScan() async {
        let items = await LaunchItemsService.scan()
        #expect(items.allSatisfy { !$0.label.hasPrefix("com.apple.") })
        #expect(Set(items.map(\.id)).count == items.count)
    }

    private func item(_ domain: LaunchItem.Domain) -> LaunchItem {
        let folder = domain == .systemDaemon ? "/Library/LaunchDaemons" : "/Users/me/Library/LaunchAgents"
        return LaunchItem(
            plistURL: URL(fileURLWithPath: "\(folder)/com.example.agent.plist"),
            label: "com.example.agent",
            domain: domain,
            program: nil,
            runAtLoad: true,
            keepAlive: false,
            isDisabled: false,
            state: .loaded,
            ownerName: nil,
            ownerURL: nil,
            isOrphan: false
        )
    }
}

@Suite("Move to Trash removal")
struct MoveToTrashTests {
    @Test("Items already in a Trash are deleted, others go to the Trash")
    func routing() {
        let roots = [URL(fileURLWithPath: "/Users/me/.Trash")]
        #expect(AppUninstaller.isInsideTrash(URL(fileURLWithPath: "/Users/me/.Trash/file"), roots: roots))
        #expect(!AppUninstaller.isInsideTrash(URL(fileURLWithPath: "/Users/me/.Trash"), roots: roots))
        #expect(!AppUninstaller.isInsideTrash(URL(fileURLWithPath: "/Users/me/.TrashOther/file"), roots: roots))
        #expect(!AppUninstaller.isInsideTrash(URL(fileURLWithPath: "/Users/me/Library/Caches/x"), roots: roots))
    }

    @Test("Unsafe paths are refused before anything moves")
    func safety() async {
        let result = await AppUninstaller.moveItemsToTrash([URL(fileURLWithPath: "/System/Library"), URL(fileURLWithPath: "/")])
        #expect(result.trashed.isEmpty)
        #expect(result.failed.count == 2)
        #expect(result.failed.allSatisfy { $0.message == "Blocked by removal safety checks" })
    }

    @Test("Permanent mode still deletes for good")
    func permanentMode() async throws {
        let fileManager = FileManager.default
        let parent = fileManager.temporaryDirectory.appendingPathComponent("quitx-trash-\(UUID().uuidString)")
        let target = parent.appendingPathComponent("target")
        defer { try? fileManager.removeItem(at: parent) }
        try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
        let result = await AppUninstaller.remove([target], moveToTrash: false, allowAdministrator: false)
        #expect(result.trashed == [target])
        #expect(!fileManager.fileExists(atPath: target.path))
    }
}

@Suite("Launch items with real launchd", .serialized)
struct LaunchItemsLaunchdTests {
    /// Writes a throwaway agent to ~/Library/LaunchAgents, so it only runs when asked:
    /// QUITX_LAUNCHD_TEST=1 swift test --filter LaunchItemsLaunchdTests
    @Test("Turn off, turn on and remove a user agent", .enabled(if: ProcessInfo.processInfo.environment["QUITX_LAUNCHD_TEST"] == "1"))
    func roundTrip() async throws {
        let label = "io.coreify.quitx.test.\(UUID().uuidString.prefix(8).lowercased())"
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")
        let plist = folder.appendingPathComponent("\(label).plist")
        let uid = getuid()
        defer {
            _ = ProcessRunner.runSync(executable: "/bin/launchctl", arguments: ["bootout", "gui/\(uid)/\(label)"], timeout: 5)
            _ = ProcessRunner.runSync(executable: "/bin/launchctl", arguments: ["enable", "gui/\(uid)/\(label)"], timeout: 5)
            try? FileManager.default.removeItem(at: plist)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let body: [String: Any] = ["Label": label, "ProgramArguments": ["/bin/sleep", "600"], "RunAtLoad": true]
        try PropertyListSerialization.data(fromPropertyList: body, format: .xml, options: 0).write(to: plist)
        _ = ProcessRunner.runSync(executable: "/bin/launchctl", arguments: ["bootstrap", "gui/\(uid)", plist.path], timeout: 5)

        func find() async -> LaunchItem? { await LaunchItemsService.scan().first { $0.label == label } }
        let loaded = try #require(await find())
        #expect(loaded.domain == .userAgent)
        #expect(loaded.state == .running)
        #expect(!loaded.isDisabled)

        #expect(await LaunchItemsService.setEnabled(false, item: loaded) == .done)
        let off = try #require(await find())
        #expect(off.isDisabled)
        #expect(off.state == .notLoaded)

        #expect(await LaunchItemsService.setEnabled(true, item: off) == .done)
        let on = try #require(await find())
        #expect(!on.isDisabled)
        #expect(on.state != .notLoaded)

        #expect(await LaunchItemsService.remove(on) == .done)
        #expect(!FileManager.default.fileExists(atPath: plist.path))
        #expect(await find() == nil)
        let print = ProcessRunner.runSync(executable: "/bin/launchctl", arguments: ["print", "gui/\(uid)/\(label)"], timeout: 5)
        #expect(print?.status != 0)
    }
}
