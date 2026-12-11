import AppKit
import Foundation
import Testing
@testable import QuitX

@Suite("Quick clean")
struct QuickCleanTests {
    @Test("Quick Clean symbols exist and differ from What's New")
    func symbolsResolve() {
        #expect(NSImage(systemSymbolName: QuickCleanService.symbolName, accessibilityDescription: nil) != nil)
        #expect(NSImage(systemSymbolName: QuickCleanService.filledSymbolName, accessibilityDescription: nil) != nil)
        #expect(QuickCleanService.symbolName != "sparkles")
    }

    private static func makeHome() throws -> URL {
        let fileManager = FileManager.default
        let home = fileManager.temporaryDirectory.appendingPathComponent("quitx-quick-\(UUID().uuidString)")
        let files: [(String, Int)] = [
            ("Library/Caches/com.example.browser/blob", 8_192),
            ("Library/Caches/npm/blob", 4_096),
            ("Library/Logs/com.example.app/app.log", 2_048),
            (".npm/_cacache/index", 4_096),
            ("Library/Developer/Xcode/DerivedData/App-abc/build", 16_384),
            ("Library/Developer/Xcode/Archives/App.xcarchive/payload", 16_384),
            ("Library/Developer/Xcode/iOS DeviceSupport/17.0/symbols", 16_384),
            (".Trash/old.zip", 1_024)
        ]
        for (path, size) in files {
            let url = home.appendingPathComponent(path)
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(count: size).write(to: url)
        }
        return home
    }

    private static func item(_ path: String, bytes: Int64) -> CleanupItem {
        CleanupItem(
            url: URL(fileURLWithPath: path),
            category: .userCache,
            bytes: bytes,
            fileCount: 1,
            isDirectory: true,
            lastModified: nil,
            isSelectedByDefault: true
        )
    }

    private static let sampleGroups: [QuickCleanGroup] = [
        QuickCleanGroup(kind: .userCaches, items: [item("/tmp/qx-a", bytes: 3_000), item("/tmp/qx-b", bytes: 1_000)]),
        QuickCleanGroup(kind: .developerCaches, items: [item("/tmp/qx-c", bytes: 2_000)]),
        QuickCleanGroup(kind: .trash, items: [item("/tmp/qx-d", bytes: 500)])
    ]

    @Test("Scan groups safe caches and keeps risky developer data out")
    func scanGroups() throws {
        let home = try Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }

        let groups = QuickCleanService.scanSynchronously(home: home.standardizedFileURL, now: Date())
        let kinds = groups.map(\.kind)
        #expect(kinds == [.userCaches, .userLogs, .developerCaches, .trash])

        let paths = Set(groups.flatMap { $0.items.map(\.url.path) })
        #expect(paths.contains { $0.hasSuffix("Library/Caches/com.example.browser") })
        #expect(paths.contains { $0.hasSuffix("Xcode/DerivedData") })
        #expect(paths.contains { $0.hasSuffix(".npm/_cacache") })
        #expect(paths.contains { $0.hasSuffix("Library/Caches/npm") })
        #expect(!paths.contains { $0.contains("Archives") })
        #expect(!paths.contains { $0.contains("DeviceSupport") })
        #expect(paths.count == groups.reduce(0) { $0 + $1.items.count })

        let byKind = Dictionary(uniqueKeysWithValues: groups.map { ($0.kind, $0) })
        #expect(byKind[.userCaches]?.items.contains { $0.url.lastPathComponent == "npm" } == false)
        #expect(byKind[.trash]?.safety == .caution)
        #expect(byKind[.trash]?.isSelectedByDefault == false)
        #expect(byKind[.userCaches]?.safety == .safe)
        #expect(QuickCleanService.defaultSelection(for: groups) == [.userCaches, .userLogs, .developerCaches])
    }

    @Test("Totals and URLs follow the selection")
    func selectionMath() {
        let groups = Self.sampleGroups
        #expect(QuickCleanService.bytes(of: groups, selected: [.userCaches]) == 4_000)
        #expect(QuickCleanService.bytes(of: groups, selected: [.userCaches, .trash]) == 4_500)
        #expect(QuickCleanService.bytes(of: groups, selected: []) == 0)
        #expect(QuickCleanService.urls(of: groups, selected: [.developerCaches]).map(\.path) == ["/tmp/qx-c"])
        #expect(QuickCleanService.isRebuildableXcodeCache(URL(fileURLWithPath: "/Users/me/Library/Developer/Xcode/DerivedData")))
        #expect(!QuickCleanService.isRebuildableXcodeCache(URL(fileURLWithPath: "/Users/me/Library/Developer/Xcode/Archives")))
    }

    @Test("Monitor scans, selects safe groups and only cleans after confirmation")
    @MainActor
    func monitorFlow() async {
        let removed = RemovedURLs()
        let monitor = QuickCleanMonitor(
            scanner: { Self.sampleGroups },
            remover: { urls in
                await removed.add(urls)
                var result = AppUninstaller.RemovalResult()
                result.trashed = urls.filter { $0.path != "/tmp/qx-b" }
                result.failed = urls.filter { $0.path == "/tmp/qx-b" }.map { AppUninstaller.RemovalFailure(url: $0, message: "busy") }
                return result
            }
        )
        #expect(monitor.reclaimableBytes == nil)
        #expect(monitor.isStale(maxAge: 60))
        monitor.requestClean()
        #expect(!monitor.confirmationShown)

        monitor.refreshIfStale(maxAge: 60)
        #expect(monitor.phase == .scanning)
        await monitor.waitForWork()
        #expect(monitor.phase == .idle)
        #expect(monitor.selection == [.userCaches, .developerCaches])
        #expect(monitor.reclaimableBytes == 6_000)
        #expect(monitor.selectedBytes == 6_000)
        #expect(monitor.selectedItemCount == 3)
        #expect(!monitor.isStale(maxAge: 60))

        monitor.toggle(.developerCaches)
        #expect(monitor.selectedBytes == 4_000)
        monitor.toggle(.userLogs)
        #expect(monitor.selection == [.userCaches])

        monitor.requestClean()
        #expect(monitor.confirmationShown)
        monitor.cancelClean()
        #expect(!monitor.confirmationShown)
        #expect(await removed.all.isEmpty)

        monitor.requestClean()
        var outcome: QuickCleanMonitor.Outcome?
        monitor.clean { outcome = $0 }
        #expect(!monitor.confirmationShown)
        #expect(monitor.phase == .cleaning)
        await monitor.waitForWork()
        #expect(await removed.all.map(\.path).sorted() == ["/tmp/qx-a", "/tmp/qx-b"])
        #expect(outcome == QuickCleanMonitor.Outcome(freedBytes: 3_000, removed: 1, skipped: 1))
        #expect(outcome?.message.contains("1 couldn't be removed") == true)
        #expect(monitor.phase == .idle)
    }

    @Test("Auto clean waits for the threshold, cleans only selected safe groups and never empties Trash")
    @MainActor
    func autoCleanThreshold() async {
        let removed = RemovedURLs()
        let monitor = QuickCleanMonitor(
            scanner: { Self.sampleGroups },
            remover: { urls in
                await removed.add(urls)
                var result = AppUninstaller.RemovalResult()
                result.trashed = urls
                return result
            }
        )
        #expect(!monitor.autoCleanIfNeeded(thresholdBytes: 1) { _ in })

        monitor.rescan()
        await monitor.waitForWork()
        #expect(monitor.autoCleanBytes == 6_000)
        monitor.toggle(.userCaches)
        monitor.toggle(.trash)
        #expect(monitor.selection == [.developerCaches, .trash])
        #expect(monitor.autoCleanBytes == 2_000)
        #expect(monitor.reclaimableBytes == monitor.selectedBytes)
        #expect(!monitor.autoCleanIfNeeded(thresholdBytes: 2_001) { _ in })
        #expect(await removed.all.isEmpty)

        var outcome: QuickCleanMonitor.Outcome?
        #expect(monitor.autoCleanIfNeeded(thresholdBytes: 2_000) { outcome = $0 })
        await monitor.waitForWork()
        #expect(await removed.all.map(\.path).sorted() == ["/tmp/qx-c"])
        #expect(outcome == QuickCleanMonitor.Outcome(freedBytes: 2_000, removed: 1, skipped: 0))
    }

    @Test("Quick Clean choices survive a relaunch and keep auto clean in scope")
    @MainActor
    func choicesPersist() async throws {
        let storage = QuickCleanMonitor.ChoiceStorage.inMemory()
        let first = QuickCleanMonitor(scanner: { Self.sampleGroups }, remover: { _ in AppUninstaller.RemovalResult() }, choices: storage)
        first.rescan()
        await first.waitForWork()
        first.toggle(.userCaches)
        first.toggle(.trash)
        #expect(storage.load() == ["userCaches": false, "trash": true])

        let relaunched = QuickCleanMonitor(scanner: { Self.sampleGroups }, remover: { _ in AppUninstaller.RemovalResult() }, choices: storage)
        relaunched.rescan()
        await relaunched.waitForWork()
        #expect(relaunched.selection == [.developerCaches, .trash])
        #expect(relaunched.autoCleanBytes == 2_000)

        var config = QuitXConfig.default
        config.quickCleanChoices = ["userCaches": false, "trash": true]
        let decoded = try JSONDecoder().decode(QuitXConfig.self, from: JSONEncoder().encode(config))
        #expect(decoded.quickCleanChoices == ["userCaches": false, "trash": true])
        let stale = try JSONDecoder().decode(QuitXConfig.self, from: Data(#"{"quickCleanChoices": {"gone": true, "userLogs": false}}"#.utf8))
        #expect(stale.quickCleanChoices == ["userLogs": false])
        #expect(try JSONDecoder().decode(QuitXConfig.self, from: Data("{}".utf8)).quickCleanChoices.isEmpty)
    }

    @Test("Bytes that could not be removed do not count toward the auto clean threshold again")
    @MainActor
    func autoCleanIgnoresStuckBytes() async {
        let stuckBytes = StuckSize(3_000)
        let monitor = QuickCleanMonitor(
            scanner: {
                let stuck = await stuckBytes.value
                return [
                    QuickCleanGroup(kind: .userCaches, items: [Self.item("/tmp/qx-a", bytes: stuck), Self.item("/tmp/qx-b", bytes: 1_000)]),
                    QuickCleanGroup(kind: .developerCaches, items: [Self.item("/tmp/qx-c", bytes: 2_000)])
                ]
            },
            remover: { urls in
                var result = AppUninstaller.RemovalResult()
                result.trashed = urls.filter { $0.path != "/tmp/qx-a" }
                result.failed = urls.filter { $0.path == "/tmp/qx-a" }.map { AppUninstaller.RemovalFailure(url: $0, message: "busy") }
                return result
            }
        )
        monitor.rescan()
        await monitor.waitForWork()
        #expect(monitor.autoCleanBytes == 6_000)

        var outcome: QuickCleanMonitor.Outcome?
        #expect(monitor.autoCleanIfNeeded(thresholdBytes: 5_000) { outcome = $0 })
        await monitor.waitForWork()
        #expect(outcome == QuickCleanMonitor.Outcome(freedBytes: 3_000, removed: 2, skipped: 1))

        #expect(monitor.autoCleanBytes == 3_000)
        #expect(!monitor.autoCleanIfNeeded(thresholdBytes: 5_000) { _ in })
        #expect(monitor.reclaimableBytes == 6_000)

        await stuckBytes.set(3_500)
        monitor.rescan()
        await monitor.waitForWork()
        #expect(monitor.autoCleanBytes == 3_500)
    }

    @Test("Refresh during the scan after a clean cannot cut the clean short")
    @MainActor
    func rescanWaitsForClean() async {
        let scans = ScanCounter()
        let gate = ScanGate()
        let monitor = QuickCleanMonitor(
            scanner: {
                await scans.bump()
                if await scans.count == 2 { await gate.wait() }
                return Self.sampleGroups
            },
            remover: { urls in
                var result = AppUninstaller.RemovalResult()
                result.trashed = urls
                return result
            }
        )
        monitor.rescan()
        await monitor.waitForWork()

        var outcomes: [QuickCleanMonitor.Outcome] = []
        #expect(monitor.autoCleanIfNeeded(thresholdBytes: 1) { outcomes.append($0) })
        while await scans.count < 2 { await Task.yield() }
        monitor.rescan()
        await gate.open()
        await monitor.waitForWork()
        #expect(await scans.count == 2)
        #expect(outcomes == [QuickCleanMonitor.Outcome(freedBytes: 6_000, removed: 3, skipped: 0)])
        #expect(monitor.phase == .idle)
    }

    @Test("Caches of a running app leave every Quick Clean count and come back when it quits")
    @MainActor
    func autoCleanAppSupportOnlyWhenQuit() async {
        let removed = RemovedURLs()
        let support = "/Users/me/Library/Application Support/Antigravity IDE/Cache"
        var running: Set<String> = ["antigravity"]
        let monitor = QuickCleanMonitor(
            scanner: {
                [QuickCleanGroup(kind: .userCaches, items: [Self.item("/tmp/qx-a", bytes: 3_000), Self.item(support, bytes: 9_000)])]
            },
            remover: { urls in
                await removed.add(urls)
                var result = AppUninstaller.RemovalResult()
                result.trashed = urls
                return result
            },
            runningNames: { running }
        )
        monitor.rescan()
        await monitor.waitForWork()
        #expect(monitor.reclaimableBytes == 3_000)
        #expect(monitor.selectedBytes == 3_000)
        #expect(monitor.autoCleanBytes == 3_000)
        #expect(!monitor.autoCleanIfNeeded(thresholdBytes: 5_000) { _ in })

        running = []
        monitor.refreshRunningApps()
        #expect(monitor.reclaimableBytes == 12_000)
        #expect(monitor.autoCleanBytes == 12_000)
        #expect(monitor.autoCleanBytes == monitor.reclaimableBytes)
        var outcome: QuickCleanMonitor.Outcome?
        #expect(monitor.autoCleanIfNeeded(thresholdBytes: 5_000) { outcome = $0 })
        await monitor.waitForWork()
        #expect(await removed.all.map(\.path).sorted() == [support, "/tmp/qx-a"])
        #expect(outcome?.freedBytes == 12_000)
    }

    @Test("A manual clean leaves caches of an app that opened after the scan")
    @MainActor
    func manualCleanSkipsAppOpenedAfterScan() async {
        let removed = RemovedURLs()
        let support = "/Users/me/Library/Application Support/Discord/Cache"
        var running: Set<String> = []
        let monitor = QuickCleanMonitor(
            scanner: { [QuickCleanGroup(kind: .userCaches, items: [Self.item("/tmp/qx-a", bytes: 3_000), Self.item(support, bytes: 9_000)])] },
            remover: { urls in
                await removed.add(urls)
                var result = AppUninstaller.RemovalResult()
                result.trashed = urls
                return result
            },
            runningNames: { running }
        )
        monitor.rescan()
        await monitor.waitForWork()
        #expect(monitor.selectedBytes == 12_000)
        running = ["discord"]
        monitor.requestClean()
        monitor.clean { _ in }
        await monitor.waitForWork()
        #expect(await removed.all.map(\.path) == ["/tmp/qx-a"])
    }

    @Test("Application Support folders match running apps by name, bundle and bundle ID")
    func appSupportOwnerMatching() {
        let names: Set<String> = ["antigravity", "visualstudiocode", "code", "comtinyspeckslackmacgap"]
        #expect(QuickCleanService.ownerIsRunning("Antigravity IDE", runningNames: names))
        #expect(QuickCleanService.ownerIsRunning("Code", runningNames: names))
        #expect(!QuickCleanService.ownerIsRunning("Discord", runningNames: names))
        #expect(QuickCleanService.ownerIsRunning("", runningNames: []))
        #expect(QuickCleanService.ownerIsRunning("ab", runningNames: []))
        #expect(QuickCleanService.normalizedAppName("Antigravity IDE") == "antigravityide")
        let item = CleanupItem(url: URL(fileURLWithPath: "/Users/me/Library/Application Support/Discord/Cache"), category: .userCache, bytes: 1, fileCount: 1, isDirectory: true, lastModified: nil, isSelectedByDefault: true)
        #expect(QuickCleanService.applicationSupportOwner(of: item) == "Discord")
        #expect(QuickCleanService.isSafeToCleanNow(item, runningNames: names))
        #expect(!QuickCleanService.isSafeToCleanNow(item, runningNames: ["discord"]))
        let plain = CleanupItem(url: URL(fileURLWithPath: "/Users/me/Library/Caches/Google"), category: .userCache, bytes: 1, fileCount: 1, isDirectory: true, lastModified: nil, isSelectedByDefault: true)
        #expect(QuickCleanService.isSafeToCleanNow(plain, runningNames: ["google"]))
        #expect(!QuickCleanService.runningAppNames().isEmpty)
    }

    @Test("Auto clean settings default, round-trip, clamp and migrate")
    func autoCleanConfig() throws {
        let empty = try JSONDecoder().decode(QuitXConfig.self, from: Data("{}".utf8))
        #expect(!empty.quickCleanAutoEnabled)
        #expect(empty.quickCleanAutoThresholdMB == 5_000)
        #expect(empty.quickCleanAutoThresholdUnit == .gb)
        #expect(empty.quickCleanAutoThresholdBytes == 5_000_000_000)

        var config = QuitXConfig.default
        config.quickCleanAutoEnabled = true
        config.quickCleanAutoThresholdMB = 750
        config.quickCleanAutoThresholdUnit = .mb
        let decoded = try JSONDecoder().decode(QuitXConfig.self, from: JSONEncoder().encode(config))
        #expect(decoded.quickCleanAutoEnabled)
        #expect(decoded.quickCleanAutoThresholdMB == 750)
        #expect(decoded.quickCleanAutoThresholdUnit == .mb)
        #expect(decoded.quickCleanAutoThresholdBytes == 750_000_000)

        let low = try JSONDecoder().decode(QuitXConfig.self, from: Data(#"{"quickCleanAutoThresholdMB": 0}"#.utf8))
        #expect(low.quickCleanAutoThresholdMB == 100)
        let high = try JSONDecoder().decode(QuitXConfig.self, from: Data(#"{"quickCleanAutoThresholdMB": 9999999}"#.utf8))
        #expect(high.quickCleanAutoThresholdMB == 500_000)
        let badUnit = try JSONDecoder().decode(QuitXConfig.self, from: Data(#"{"quickCleanAutoThresholdUnit": "TB"}"#.utf8))
        #expect(badUnit.quickCleanAutoThresholdUnit == .gb)
        let legacy = try JSONDecoder().decode(QuitXConfig.self, from: Data(#"{"quickCleanAutoThresholdGB": 20}"#.utf8))
        #expect(legacy.quickCleanAutoThresholdMB == 20_000)
    }

    @Test("Threshold input parses sizes and units")
    func thresholdParsing() {
        func mb(_ text: String, _ unit: QuickCleanSizeUnit) -> QuickCleanThreshold.Parsed? {
            try? QuickCleanThreshold.parse(text, unit: unit).get()
        }
        #expect(mb("800", .mb) == .init(megabytes: 800, unit: .mb))
        #expect(mb(" 2.5 ", .gb) == .init(megabytes: 2_500, unit: .gb))
        #expect(mb("2,5", .gb) == .init(megabytes: 2_500, unit: .gb))
        #expect(mb("1.250", .gb) == .init(megabytes: 1_250, unit: .gb))
        #expect(mb(".5", .gb) == .init(megabytes: 500, unit: .gb))
        #expect(mb("3.", .gb) == .init(megabytes: 3_000, unit: .gb))
        #expect(mb("007", .gb) == .init(megabytes: 7_000, unit: .gb))
        #expect(mb("+300", .mb) == .init(megabytes: 300, unit: .mb))
        #expect(mb("800mb", .gb) == .init(megabytes: 800, unit: .mb))
        #expect(mb("1.5 GB", .mb) == .init(megabytes: 1_500, unit: .gb))
        #expect(mb("2g", .mb) == .init(megabytes: 2_000, unit: .gb))
        #expect(mb("500M", .gb) == .init(megabytes: 500, unit: .mb))
        #expect(mb("500", .gb) == .init(megabytes: 500_000, unit: .gb))
        #expect(mb("100", .mb) == .init(megabytes: 100, unit: .mb))
    }

    @Test("Threshold input rejects bad sizes with a reason")
    func thresholdValidation() {
        func problem(_ text: String, _ unit: QuickCleanSizeUnit) -> QuickCleanThreshold.Problem? {
            if case .failure(let problem) = QuickCleanThreshold.parse(text, unit: unit) { return problem }
            return nil
        }
        #expect(problem("", .gb) == .empty)
        #expect(problem("   ", .mb) == .empty)
        #expect(problem("abc", .gb) == .notANumber)
        #expect(problem("1.2.3", .gb) == .notANumber)
        #expect(problem("1e3", .mb) == .notANumber)
        #expect(problem(".", .gb) == .notANumber)
        #expect(problem("gb", .gb) == .notANumber)
        #expect(problem("1 000", .mb) == .notANumber)
        #expect(problem("٥", .mb) == .notANumber)
        #expect(problem("5 tb", .gb) == .notANumber)
        #expect(problem("-5", .gb) == .negative)
        #expect(problem("0", .gb) == .zero)
        #expect(problem("0.000", .gb) == .zero)
        #expect(problem("150.5", .mb) == .tooPrecise(.mb))
        #expect(problem("1.2345", .gb) == .tooPrecise(.gb))
        #expect(problem("99", .mb) == .belowMinimum)
        #expect(problem("0.05", .gb) == .belowMinimum)
        #expect(problem("500.001", .gb) == .aboveMaximum)
        #expect(problem("500001", .mb) == .aboveMaximum)
        #expect(problem("99999999999999999999", .mb) == .aboveMaximum)
        #expect(QuickCleanThreshold.Problem.belowMinimum.message == "Minimum is 100 MB.")
        #expect(QuickCleanThreshold.Problem.aboveMaximum.message == "Maximum is 500 GB.")
    }

    @Test("Threshold formats per unit and steps on unit boundaries")
    func thresholdFormatAndStep() {
        #expect(QuickCleanThreshold.format(5_000, unit: .gb) == "5")
        #expect(QuickCleanThreshold.format(1_500, unit: .gb) == "1.5")
        #expect(QuickCleanThreshold.format(1_005, unit: .gb) == "1.005")
        #expect(QuickCleanThreshold.format(1_050, unit: .gb) == "1.05")
        #expect(QuickCleanThreshold.format(1_500, unit: .mb) == "1500")
        #expect(QuickCleanThreshold.stepped(1_500, unit: .gb, up: true) == 2_000)
        #expect(QuickCleanThreshold.stepped(1_500, unit: .gb, up: false) == 1_000)
        #expect(QuickCleanThreshold.stepped(2_000, unit: .gb, up: false) == 1_000)
        #expect(QuickCleanThreshold.stepped(250, unit: .mb, up: true) == 300)
        #expect(QuickCleanThreshold.stepped(100, unit: .mb, up: false) == 100)
        #expect(QuickCleanThreshold.stepped(500_000, unit: .gb, up: true) == 500_000)
        for text in ["1.5", "0.1", "2.25", "500", "12.345"] {
            let parsed = try? QuickCleanThreshold.parse(text, unit: .gb).get()
            #expect(parsed.map { QuickCleanThreshold.format($0.megabytes, unit: .gb) } == text)
        }
    }

    @Test("Nothing selected means nothing to confirm")
    @MainActor
    func emptySelection() async {
        let monitor = QuickCleanMonitor(scanner: { [] }, remover: { _ in AppUninstaller.RemovalResult() })
        monitor.rescan()
        await monitor.waitForWork()
        #expect(monitor.groups.isEmpty)
        #expect(monitor.reclaimableBytes == 0)
        monitor.requestClean()
        #expect(!monitor.confirmationShown)
        var called = false
        monitor.clean { _ in called = true }
        #expect(!called)
        #expect(monitor.phase == .idle)
    }

    @Test("Quick clean never escalates to an administrator prompt")
    func noAdministratorEscalation() async throws {
        let fileManager = FileManager.default
        let parent = fileManager.temporaryDirectory.appendingPathComponent("quitx-noadmin-\(UUID().uuidString)")
        defer {
            try? fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: parent.path)
            try? fileManager.removeItem(at: parent)
        }
        let locked = parent.appendingPathComponent("locked")
        try fileManager.createDirectory(at: locked, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: locked.appendingPathComponent("file"))
        try fileManager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: parent.path)

        let result = await AppUninstaller.removePermanently([locked], allowAdministrator: false)

        #expect(result.trashed.isEmpty)
        #expect(result.failed.map(\.url) == [locked])
        #expect(fileManager.fileExists(atPath: locked.path))
    }

    @Test("Caches with read-only folders inside are removed without an administrator prompt")
    func readOnlyFoldersInsideCacheAreRemoved() async throws {
        let fileManager = FileManager.default
        let target = fileManager.temporaryDirectory.appendingPathComponent("quitx-readonly-\(UUID().uuidString)")
        let inner = target.appendingPathComponent("10/abc/Tool.app/Contents/MacOS")
        let middle = target.appendingPathComponent("10/abc/Tool.app/Contents")
        let lockedFolders = [inner, middle, target.appendingPathComponent("10/abc/Tool.app"), target.appendingPathComponent("10/abc")]
        defer {
            for folder in lockedFolders {
                try? fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
            }
            try? fileManager.removeItem(at: target)
        }
        try fileManager.createDirectory(at: inner, withIntermediateDirectories: true)
        try Data(count: 1_024).write(to: inner.appendingPathComponent("Tool"))
        try Data(count: 512).write(to: middle.appendingPathComponent("Info.plist"))
        for folder in lockedFolders {
            try fileManager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        }

        let result = await AppUninstaller.removePermanently([target], allowAdministrator: false)

        #expect(result.failed.isEmpty)
        #expect(result.trashed == [target])
        #expect(!fileManager.fileExists(atPath: target.path))
    }

    @Test("One undeletable file does not stop the rest of a cache folder from being removed")
    func partialFailureKeepsRemoving() async throws {
        let fileManager = FileManager.default
        let target = fileManager.temporaryDirectory.appendingPathComponent("quitx-partial-\(UUID().uuidString)")
        let pinned = target.appendingPathComponent("m/f10")
        defer {
            try? fileManager.setAttributes([.immutable: false], ofItemAtPath: pinned.path)
            try? fileManager.removeItem(at: target)
        }
        for folder in ["a", "m", "z"] {
            let directory = target.appendingPathComponent(folder)
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            for index in 0..<50 {
                try Data(count: 512).write(to: directory.appendingPathComponent("f\(index)"))
            }
        }
        try fileManager.setAttributes([.immutable: true], ofItemAtPath: pinned.path)

        let result = await AppUninstaller.removePermanently([target], allowAdministrator: false)

        #expect(result.failed.map(\.url) == [target])
        let remaining = fileManager.enumerator(atPath: target.path)?.allObjects as? [String] ?? []
        #expect(Set(remaining) == ["m", "m/f10"])
    }

    @Test("Removal finishes while another writer keeps adding files")
    func removalSurvivesConcurrentWriter() async throws {
        let fileManager = FileManager.default
        let target = fileManager.temporaryDirectory.appendingPathComponent("quitx-busy-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: target) }
        for folder in 0..<10 {
            let directory = target.appendingPathComponent("d\(folder)")
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            for index in 0..<100 {
                try Data(count: 256).write(to: directory.appendingPathComponent("f\(index)"))
            }
        }
        let busy = target.appendingPathComponent("d0")
        let writer = Task.detached {
            var index = 0
            while !Task.isCancelled, index < 2_000 {
                try? Data(count: 8).write(to: busy.appendingPathComponent("new\(index)"))
                index += 1
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
        }

        let result = await AppUninstaller.removePermanently([target], allowAdministrator: false)
        writer.cancel()
        _ = await writer.value

        #expect(result.failed.isEmpty)
        #expect(!fileManager.fileExists(atPath: target.path))
    }
}

extension QuickCleanTests {
    @Test("Cleanup scan intervals default, round-trip and clamp")
    func scanIntervals() throws {
        let empty = try JSONDecoder().decode(QuitXConfig.self, from: Data("{}".utf8))
        #expect(empty.quickCleanOpenRefreshSeconds == 60)
        #expect(empty.quickCleanBackgroundRefreshMinutes == 10)
        #expect(empty.quickCleanOpenMaxAge == 60)
        #expect(empty.quickCleanBackgroundMaxAge == 600)

        var config = QuitXConfig.default
        config.quickCleanOpenRefreshSeconds = 0
        config.quickCleanBackgroundRefreshMinutes = 60
        let decoded = try JSONDecoder().decode(QuitXConfig.self, from: JSONEncoder().encode(config))
        #expect(decoded.quickCleanOpenMaxAge == 0)
        #expect(decoded.quickCleanBackgroundMaxAge == 3_600)

        let wild = #"{"quickCleanOpenRefreshSeconds": -5, "quickCleanBackgroundRefreshMinutes": 0}"#
        let clamped = try JSONDecoder().decode(QuitXConfig.self, from: Data(wild.utf8))
        #expect(clamped.quickCleanOpenRefreshSeconds == 0)
        #expect(clamped.quickCleanBackgroundRefreshMinutes == 1)

        #expect(QuitXConfig.quickCleanOpenRefreshChoices.contains(empty.quickCleanOpenRefreshSeconds))
        #expect(QuitXConfig.quickCleanBackgroundRefreshChoices.contains(empty.quickCleanBackgroundRefreshMinutes))
        #expect(GeneralTabView.quickCleanOpenTitle(0) == "Always")
        #expect(GeneralTabView.quickCleanOpenTitle(300) == "5 min")
        #expect(GeneralTabView.quickCleanBackgroundTitle(30) == "30 min")
        #expect(GeneralTabView.quickCleanBackgroundTitle(60) == "1 hr")
    }

    @Test("A zero open interval rescans every time the window opens")
    @MainActor
    func zeroIntervalAlwaysRescans() async {
        let scans = ScanCounter()
        let monitor = QuickCleanMonitor(scanner: { await scans.bump(); return [] }, remover: { _ in AppUninstaller.RemovalResult() })
        monitor.refreshIfStale(maxAge: 0)
        await monitor.waitForWork()
        monitor.refreshIfStale(maxAge: 0)
        await monitor.waitForWork()
        monitor.refreshIfStale(maxAge: 3_600)
        await monitor.waitForWork()
        #expect(await scans.count == 2)
    }

    @Test("Installer DMG assets match the Finder layout")
    func dmgAssets() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let assets = root.appendingPathComponent("Support/DMG")
        let small = try #require(NSImage(contentsOf: assets.appendingPathComponent("background.png")))
        let large = try #require(NSImage(contentsOf: assets.appendingPathComponent("background@2x.png")))
        let smallRep = try #require(small.representations.first)
        let largeRep = try #require(large.representations.first)
        #expect(smallRep.pixelsWide == 640 && smallRep.pixelsHigh == 380)
        #expect(largeRep.pixelsWide == 1280 && largeRep.pixelsHigh == 760)
        let settings = try String(contentsOf: assets.appendingPathComponent("dmg-settings.py"), encoding: .utf8)
        #expect(settings.contains("window_rect = ((200, 160), (640, 380))"))
        #expect(settings.contains("\"Applications\": (470, 215)"))
        #expect(settings.contains("symlinks = {\"Applications\": \"/Applications\"}"))
        let script = try String(contentsOf: root.appendingPathComponent("Scripts/make-dmg.sh"), encoding: .utf8)
        #expect(script.contains("diskutil image create from"))
        #expect(FileManager.default.isExecutableFile(atPath: root.appendingPathComponent("Scripts/make-dmg.sh").path))
    }
}

extension QuickCleanTests {
    @Test("Cancelling the caller stops detached scan work")
    func cancellationReachesDetachedWork() async {
        let outer = Task {
            await detachedCancellable(priority: .utility) { () -> Bool in
                let start = Date()
                while !Task.isCancelled && Date().timeIntervalSince(start) < 5 {
                    try? await Task.sleep(nanoseconds: 10_000_000)
                }
                return Task.isCancelled
            }
        }
        try? await Task.sleep(nanoseconds: 100_000_000)
        outer.cancel()
        let cancelled = await outer.value
        #expect(cancelled)
    }

    @Test("Measuring a large tree counts every file")
    func measureLargeTree() throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appendingPathComponent("quitx-measure-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: root) }
        for folder in 0..<20 {
            let dir = root.appendingPathComponent("d\(folder)")
            try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
            for file in 0..<25 {
                try Data(count: 10).write(to: dir.appendingPathComponent("f\(file)"))
            }
        }
        let measured = AppUninstaller.measure(root)
        #expect(measured.files == 500)
        #expect(measured.bytes >= 500 * 10)
    }

    @Test("Measuring deduplicates hardlinked files so disk size is not multiplied")
    func measureDeduplicatesHardlinks() throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appendingPathComponent("quitx-hardlink-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: root) }
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        let original = root.appendingPathComponent("a.bin")
        try Data(repeating: 0xAB, count: 65_536).write(to: original)
        let single = AppUninstaller.measure(original).bytes
        try fileManager.linkItem(at: original, to: root.appendingPathComponent("b.bin"))
        try fileManager.linkItem(at: original, to: root.appendingPathComponent("c.bin"))

        let measured = AppUninstaller.measure(root)
        #expect(measured.files == 3)
        #expect(measured.bytes == single)
    }

    @Test("Already-missing paths are not reported as newly removed")
    func missingPathsNotCreditedAsRemoved() async {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("quitx-missing-\(UUID().uuidString)")
        let result = await AppUninstaller.removePermanently([missing], allowAdministrator: false)
        #expect(result.trashed.isEmpty)
        #expect(result.failed.isEmpty)
    }

    @Test("Auto clean notification gate and cooldown prevent empty or repeat alerts")
    @MainActor
    func autoCleanNotificationAndCooldown() {
        #expect(!QuickCleanAutoService.shouldNotify(outcome: .init(freedBytes: 0, removed: 0, skipped: 3)))
        #expect(!QuickCleanAutoService.shouldNotify(outcome: .init(freedBytes: 500_000, removed: 2, skipped: 1)))
        #expect(QuickCleanAutoService.shouldNotify(outcome: .init(freedBytes: 1_000_000, removed: 1, skipped: 0)))
        #expect(QuickCleanAutoService.shouldNotify(outcome: .init(freedBytes: 5_000_000, removed: 0, skipped: 1)))

        let t0 = Date(timeIntervalSince1970: 10_000)
        #expect(QuickCleanAutoService.canAutoClean(lastRun: nil, cooldown: 600, now: t0))
        #expect(!QuickCleanAutoService.canAutoClean(lastRun: t0, cooldown: 600, now: t0.addingTimeInterval(60)))
        #expect(!QuickCleanAutoService.canAutoClean(lastRun: t0, cooldown: 600, now: t0.addingTimeInterval(599)))
        #expect(QuickCleanAutoService.canAutoClean(lastRun: t0, cooldown: 600, now: t0.addingTimeInterval(600)))
    }

    @Test("Threshold field only saves when the value or unit really changes")
    func thresholdSaveSkipsNoOp() {
        #expect(!QuickCleanThresholdField.changes(megabytes: 2_000, unit: .gb, savedMB: 2_000, savedUnit: .gb))
        #expect(QuickCleanThresholdField.changes(megabytes: 3_000, unit: .gb, savedMB: 2_000, savedUnit: .gb))
        #expect(QuickCleanThresholdField.changes(megabytes: 2_000, unit: .mb, savedMB: 2_000, savedUnit: .gb))
    }
}

actor ScanCounter {
    private(set) var count = 0

    func bump() {
        count += 1
    }
}

actor RemovedURLs {
    private(set) var all: [URL] = []

    func add(_ urls: [URL]) {
        all.append(contentsOf: urls)
    }
}

actor StuckSize {
    private(set) var value: Int64

    init(_ value: Int64) {
        self.value = value
    }

    func set(_ newValue: Int64) {
        value = newValue
    }
}

actor ScanGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters.removeAll()
    }
}
