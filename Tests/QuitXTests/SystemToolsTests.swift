import Foundation
import Testing
@testable import QuitX

@Suite("App updates")
struct InstalledAppUpdateTests {
    @Test("Versions compare like Sparkle")
    func versionCompare() {
        #expect(AppUpdateScanner.isNewer("1.10", than: "1.9"))
        #expect(AppUpdateScanner.isNewer("2.0", than: "1.99.9"))
        #expect(AppUpdateScanner.isNewer("1.0.1", than: "1.0"))
        #expect(AppUpdateScanner.isNewer("1.0", than: "1.0b3"))
        #expect(AppUpdateScanner.isNewer("1.0b4", than: "1.0b3"))
        #expect(!AppUpdateScanner.isNewer("1.0", than: "1.0"))
        #expect(!AppUpdateScanner.isNewer("1.0", than: "1.0.0.1"))
        #expect(AppUpdateScanner.compareVersions("3.2 (452)", "3.2 (451)") == .orderedDescending)
    }

    private static let appcast = Data("""
    <?xml version="1.0" encoding="utf-8"?>
    <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
      <channel>
        <item>
          <title>2.1</title>
          <sparkle:version>210</sparkle:version>
          <sparkle:shortVersionString>2.1</sparkle:shortVersionString>
          <sparkle:releaseNotesLink>https://example.com/notes/2.1</sparkle:releaseNotesLink>
          <enclosure url="https://example.com/App-2.1.dmg" length="1"/>
        </item>
        <item>
          <title>2.2 beta</title>
          <sparkle:channel>beta</sparkle:channel>
          <enclosure url="https://example.com/App-2.2b.dmg" sparkle:version="220" sparkle:shortVersionString="2.2b1"/>
        </item>
        <item>
          <title>3.0</title>
          <sparkle:minimumSystemVersion>99.0</sparkle:minimumSystemVersion>
          <enclosure url="https://example.com/App-3.0.dmg" sparkle:version="300" sparkle:shortVersionString="3.0"/>
        </item>
        <item>
          <title>2.0</title>
          <enclosure url="https://example.com/App-2.0.dmg" sparkle:version="200" sparkle:shortVersionString="2.0"/>
        </item>
      </channel>
    </rss>
    """.utf8)

    @Test("Appcast picks the newest stable item this macOS can run")
    func appcastLatest() throws {
        let items = AppUpdateScanner.parseAppcast(Self.appcast)
        #expect(items.count == 4)
        let latest = try #require(AppUpdateScanner.latest(items, systemVersion: OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0)))
        #expect(latest.version == "210")
        #expect(latest.shortVersion == "2.1")
        #expect(latest.downloadURL?.absoluteString == "https://example.com/App-2.1.dmg")
        #expect(latest.releaseNotesURL?.absoluteString == "https://example.com/notes/2.1")
    }

    private static func app(short: String?, build: String?) -> InstalledApp {
        InstalledApp(
            url: URL(fileURLWithPath: "/Applications/Example.app"),
            name: "Example",
            bundleIdentifier: "com.example.app",
            shortVersion: short,
            buildVersion: build,
            feedURL: URL(string: "https://example.com/appcast.xml"),
            isAppStore: false
        )
    }

    @Test("Sparkle updates compare build numbers when both sides have them")
    func sparkleCompare() {
        let item = AppcastItem(version: "210", shortVersion: "2.1", downloadURL: URL(string: "https://example.com/a.dmg"))
        let update = AppUpdateScanner.sparkleUpdate(for: Self.app(short: "2.0", build: "200"), item: item)
        #expect(update?.installedVersion == "2.0")
        #expect(update?.latestVersion == "2.1")
        #expect(AppUpdateScanner.sparkleUpdate(for: Self.app(short: "2.1", build: "210"), item: item) == nil)
        #expect(AppUpdateScanner.sparkleUpdate(for: Self.app(short: "2.1", build: "211"), item: item) == nil)
        let shortOnly = AppcastItem(shortVersion: "2.1")
        #expect(AppUpdateScanner.sparkleUpdate(for: Self.app(short: "2.0", build: nil), item: shortOnly) != nil)
    }

    @Test("App Store lookup and Homebrew output parse")
    func parsers() {
        let store = Data(#"{"resultCount":1,"results":[{"bundleId":"com.example.Store","version":"4.2","trackId":123}]}"#.utf8)
        let listing = AppUpdateScanner.parseStoreLookup(store)["com.example.store"]
        #expect(listing?.version == "4.2")
        #expect(listing?.url?.absoluteString == "macappstore://apps.apple.com/app/id123")

        let brew = Data(#"{"formulae":[],"casks":[{"name":"visual-studio-code","installed_versions":["1.90.0"],"current_version":"1.95.1"}]}"#.utf8)
        let updates = AppUpdateScanner.parseBrewOutdated(brew)
        #expect(updates.count == 1)
        #expect(updates.first?.caskToken == "visual-studio-code")
        #expect(updates.first?.installedVersion == "1.90.0")
        #expect(updates.first?.latestVersion == "1.95.1")
        #expect(AppUpdateScanner.parseBrewOutdated(Data("not json".utf8)).isEmpty)
    }

    @Test("A Homebrew cask hides the same app's direct-download entry")
    func mergeDedupes() {
        let brew = AppUpdate(source: .homebrew, name: "visual-studio-code", installedVersion: "1", latestVersion: "2", caskToken: "visual-studio-code")
        let direct = AppUpdate(source: .sparkle, name: "Visual Studio Code", installedVersion: "1", latestVersion: "2", appURL: URL(fileURLWithPath: "/Applications/Visual Studio Code.app"))
        let other = AppUpdate(source: .sparkle, name: "Other", installedVersion: "1", latestVersion: "2", appURL: URL(fileURLWithPath: "/Applications/Other.app"))
        let merged = AppUpdateScanner.merge(homebrew: [brew], sparkle: [direct, other], appStore: [])
        #expect(merged.map(\.name) == ["visual-studio-code", "Other"])
    }
}

@Suite("System monitors")
struct SystemMonitorTests {
    @Test("Rates come from the change between two readings")
    func rates() {
        let tracker = CounterRateTracker()
        #expect(tracker.rates(consumer: "a", first: 1_000, second: 500, now: 10) == nil)
        let rates = tracker.rates(consumer: "a", first: 3_000, second: 1_500, now: 12)
        #expect(rates == ByteRates(read: 1_000, write: 500))
        #expect(tracker.rates(consumer: "a", first: 10, second: 10, now: 13) == ByteRates.zero)
    }

    @Test("Sensor readings drop impossible values and report the processor")
    func sensors() {
        let readings = SensorMonitor.merged([("PMU tdie1", 50), ("PMU tdie2", 60), ("PMU tdie2", 58), ("bad", 400), ("NAND", 40)])
        #expect(readings.map(\.label) == ["NAND", "PMU tdie1", "PMU tdie2"])
        let snapshot = SensorMonitor.Snapshot(readings: readings)
        #expect(snapshot.cpuCelsius == 55)
        #expect(snapshot.hottest?.label == "PMU tdie2")
        let storageOnly = SensorMonitor.Snapshot(readings: [.init(label: "NAND", celsius: 41)])
        #expect(storageOnly.cpuCelsius == nil)
        #expect(storageOnly.primaryCelsius == 41)
    }

    @Test("The startup disk can be read")
    func startupDisk() throws {
        let volume = try #require(DiskMonitor.volume(at: URL(fileURLWithPath: "/")))
        #expect(volume.totalBytes > 0)
        #expect(volume.availableBytes <= volume.totalBytes)
    }

    @Test("Every mounted volume is listed, disk images included")
    func allVolumesListed() {
        let paths = Set(DiskMonitor.volumes().map(\.path))
        #expect(paths.contains("/"))
        let mounted = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? [])
            .map(\.path).filter { $0.hasPrefix("/Volumes/") }
        #expect(mounted.allSatisfy { paths.contains($0) })
    }

    @Test("Battery rows only count capacities the battery reports")
    @MainActor
    func batteryRows() {
        let base = BatterySnapshot(percent: 50, isCharging: false, isACPower: false, timeToEmptyMin: nil, timeToFullMin: nil, amperageMA: nil, voltageMV: nil, powerW: nil, tempC: nil, chargeMAh: nil, designCapacityMAh: nil, maxCapacityMAh: nil, cycleCount: nil, condition: nil, healthPercent: nil, chargingLimitPercent: nil)
        #expect(StatsDetailView.batteryRowCount(base) == 7)
        let full = BatterySnapshot(percent: 50, isCharging: false, isACPower: false, timeToEmptyMin: nil, timeToFullMin: nil, amperageMA: nil, voltageMV: nil, powerW: nil, tempC: nil, chargeMAh: nil, designCapacityMAh: 5000, maxCapacityMAh: 4500, cycleCount: nil, condition: nil, healthPercent: nil, chargingLimitPercent: nil)
        #expect(StatsDetailView.batteryRowCount(full) == 9)
    }

    @Test("New stats join the menu bar order and toggle on their own")
    @MainActor
    func menuBarStats() {
        let order = QuitXConfig.MenuBarStat.normalized([.cpu, .memory])
        #expect(order.contains(.disk) && order.contains(.sensors))
        var config = QuitXConfig.default
        config.showMenuBarStats = true
        config.setMenuBarStat(.disk, enabled: true, hasBattery: false, hasGpu: false)
        #expect(config.menuBarShowDisk)
        #expect(config.menuBarStatsEnabled)
        #expect(config.isMenuBarStatEnabled(.disk))
        #expect(!config.isMenuBarStatEnabled(.sensors))
        #expect(StatusItemController.detailMode(for: .sensors) == .sensors)
    }
}

@Suite("Keep awake and system health")
struct SystemHealthTests {
    @Test("Keep awake asks for the right assertions and end time")
    @MainActor
    func keepAwake() {
        #expect(KeepAwakeService.assertionTypes(keepDisplayOn: false) == ["PreventUserIdleSystemSleep"])
        #expect(KeepAwakeService.assertionTypes(keepDisplayOn: true).contains("PreventUserIdleDisplaySleep"))
        let now = Date(timeIntervalSince1970: 0)
        #expect(KeepAwakeService.endDate(for: .indefinitely, now: now) == nil)
        #expect(KeepAwakeService.endDate(for: .init(minutes: 15), now: now) == Date(timeIntervalSince1970: 900))
        #expect(KeepAwakeService.Duration(minutes: 60).title == "1 Hour")
        #expect(KeepAwakeService.Duration(minutes: 120).title == "2 Hours")
    }

    @Test("Checks that can't run are hidden from the report")
    func unknownHidden() {
        #expect(SystemHealthService.run().allSatisfy { $0.state != .unknown })
    }

    @Test("Startup items only claim a program is missing when they can prove it")
    func programChecks() {
        #expect(SystemHealthService.checkProgram("/bin/ls") == .present)
        #expect(SystemHealthService.checkProgram("/opt/nowhere/updater-\(UUID().uuidString)") == .missing)
        #expect(SystemHealthService.checkProgram("/bin/sh") == .uncheckable)
        #expect(SystemHealthService.checkProgram("/usr/bin/env") == .uncheckable)
        #expect(SystemHealthService.checkProgram("relative/tool") == .uncheckable)
        #expect(SystemHealthService.checkProgram("/Volumes/USB/tool") == .uncheckable)
        #expect(SystemHealthService.checkProgram("/Applications/Gone.app/Contents/MacOS/Gone") == .uncheckable)
        #expect(SystemHealthService.checkProgram(nil) == .present)
    }

    @Test("Disk health, snapshots and settings files read their inputs")
    func parsers() {
        #expect(SystemHealthService.smartState("Verified") == .ok)
        #expect(SystemHealthService.smartState("Not Supported") == .ok)
        #expect(SystemHealthService.smartState("Failing") == .note)
        #expect(SystemHealthService.smartState(nil) == .unknown)
        let dates = SystemHealthService.snapshotDates("""
        Snapshots for disk /:
        com.apple.TimeMachine.2026-12-01-101010.local
        com.apple.TimeMachine.2026-12-03-080000.local
        com.apple.os.update-ABC
        """)
        #expect(dates.count == 2)
        #expect(SystemHealthService.isSkippablePreference(URL(fileURLWithPath: "/p/com.x.plist.lockfile")))
        #expect(SystemHealthService.isSkippablePreference(URL(fileURLWithPath: "/p/.GlobalPreferences_m.plist")))
        #expect(!SystemHealthService.isSkippablePreference(URL(fileURLWithPath: "/p/com.x.plist")))
    }

    @Test("A fake home reports a broken startup item and a damaged settings file")
    func fakeHome() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent("quitx-health-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: home) }
        let agents = home.appendingPathComponent("Library/LaunchAgents")
        let prefs = home.appendingPathComponent("Library/Preferences")
        try fm.createDirectory(at: agents, withIntermediateDirectories: true)
        try fm.createDirectory(at: prefs, withIntermediateDirectories: true)
        let broken: [String: Any] = ["Label": "com.example.updater", "ProgramArguments": ["/opt/gone-\(UUID().uuidString)/updater"]]
        let fine: [String: Any] = ["Label": "com.example.ok", "Program": "/bin/ls"]
        try PropertyListSerialization.data(fromPropertyList: broken, format: .xml, options: 0).write(to: agents.appendingPathComponent("com.example.updater.plist"))
        try PropertyListSerialization.data(fromPropertyList: fine, format: .xml, options: 0).write(to: agents.appendingPathComponent("com.example.ok.plist"))
        try Data("garbage".utf8).write(to: prefs.appendingPathComponent("com.example.broken.plist"))
        try PropertyListSerialization.data(fromPropertyList: ["a": 1], format: .binary, options: 0).write(to: prefs.appendingPathComponent("com.example.good.plist"))
        try Data().write(to: prefs.appendingPathComponent("com.example.empty.plist"))

        let startup = SystemHealthService.startupItems(home: home)
        #expect(startup.state == .note)
        #expect(startup.items.map(\.name) == ["com.example.updater"])
        let settings = SystemHealthService.settingsFiles(home: home)
        #expect(settings.state == .note)
        #expect(settings.items.map(\.name) == ["com.example.broken.plist"])
        #expect(SystemHealthService.logs(home: home).state == .ok)
    }
}
