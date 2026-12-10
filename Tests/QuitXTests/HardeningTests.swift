import Foundation
import Testing
@testable import QuitX

@Suite("Production hardening")
struct HardeningTests {
    @Test("A background child holding the output pipe can't stall a command")
    func grandchildDoesNotBlock() {
        let started = Date()
        let output = ProcessRunner.runSync(executable: "/bin/sh", arguments: ["-c", "sleep 30 & echo hi"], timeout: 10)
        #expect(Date().timeIntervalSince(started) < 8)
        #expect(output?.text.trimmingCharacters(in: .whitespacesAndNewlines) == "hi")
        #expect(output?.status == 0)
    }

    @Test("Normal output is read in full")
    func fullOutput() {
        let output = ProcessRunner.runSync(executable: "/bin/sh", arguments: ["-c", "yes x | head -n 200000"], timeout: 10)
        #expect(output?.data.count == 400_000)
    }

    @Test("The menu bar asks for a fresh sample only when an enabled stat has no reading")
    func freshSample() {
        var config = QuitXConfig.default
        #expect(StatusItemController.needsFreshSample(nil, config: config))
        let sample = StatusItemController.MenuBarSample(cpu: 1, memoryUsed: 1, battery: nil, gpu: nil)
        #expect(!StatusItemController.needsFreshSample(sample, config: config))
        config.menuBarShowDisk = true
        #expect(StatusItemController.needsFreshSample(sample, config: config))
    }

    @Test("Only web links from update feeds can be opened")
    func feedLinks() {
        #expect(AppUpdateScanner.webURL(URL(string: "https://example.com/a.dmg")) != nil)
        #expect(AppUpdateScanner.webURL(URL(string: "http://example.com/a.dmg")) != nil)
        #expect(AppUpdateScanner.webURL(URL(string: "file:///Applications/Calculator.app")) == nil)
        #expect(AppUpdateScanner.webURL(URL(string: "x-apple.systempreferences:com.apple.preference")) == nil)
        #expect(AppUpdateScanner.webURL(URL(string: "javascript:alert(1)")) == nil)
        let item = AppcastItem(version: "2", shortVersion: "2", downloadURL: URL(string: "file:///tmp/evil"), releaseNotesURL: URL(string: "ssh://host"))
        let app = InstalledApp(url: URL(fileURLWithPath: "/Applications/A.app"), name: "A", bundleIdentifier: "com.example.a", shortVersion: "1", buildVersion: "1", feedURL: nil, isAppStore: false)
        let update = AppUpdateScanner.sparkleUpdate(for: app, item: item)
        #expect(update?.downloadURL == nil)
        #expect(update?.releaseNotesURL == nil)
    }

    @Test("Items that changed after the scan are not removed")
    func revalidation() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("quitx-reval-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: dir) }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let dmg = dir.appendingPathComponent("App.dmg")
        var image = Data(count: 1_024)
        image.replaceSubrange(512..<516, with: Data("koly".utf8))
        try image.write(to: dmg)
        func item(_ url: URL, _ category: CleanupCategory) -> CleanupItem {
            CleanupItem(url: url, category: category, bytes: 1, fileCount: 1, isDirectory: false, lastModified: nil, isSelectedByDefault: true)
        }
        #expect(CleanupService.isStillEligible(item(dmg, .installers)))
        try Data("replaced".utf8).write(to: dmg)
        #expect(!CleanupService.isStillEligible(item(dmg, .installers)))

        let project = dir.appendingPathComponent("web")
        try fm.createDirectory(at: project.appendingPathComponent("node_modules"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: project.appendingPathComponent("package.json"))
        let modules = project.appendingPathComponent("node_modules")
        #expect(CleanupService.isStillEligible(item(modules, .projectBuilds)))
        try fm.removeItem(at: project.appendingPathComponent("package.json"))
        #expect(!CleanupService.isStillEligible(item(modules, .projectBuilds)))
        #expect(CleanupService.rescanInterval(for: .projectBuilds) >= 600)
        #expect(CleanupService.rescanInterval(for: .trashBins) == 0)
    }

    @Test("Homebrew cask names can't smuggle options or odd characters")
    func caskTokens() {
        #expect(AppUpdateScanner.isValidCaskToken("visual-studio-code"))
        #expect(AppUpdateScanner.isValidCaskToken("homebrew/cask-versions/firefox@beta"))
        #expect(!AppUpdateScanner.isValidCaskToken("--force"))
        #expect(!AppUpdateScanner.isValidCaskToken("-v"))
        #expect(!AppUpdateScanner.isValidCaskToken(""))
        #expect(!AppUpdateScanner.isValidCaskToken("app; rm -rf ~"))
        #expect(!AppUpdateScanner.isValidCaskToken(String(repeating: "a", count: 201)))
    }

    @Test("Port kills never signal launchd, the whole process group or QuitX itself")
    func signalablePids() {
        #expect(!PortService.isSignalablePid(-1))
        #expect(!PortService.isSignalablePid(0))
        #expect(!PortService.isSignalablePid(1))
        #expect(!PortService.isSignalablePid(ProcessInfo.processInfo.processIdentifier))
        #expect(PortService.isSignalablePid(4242))
    }

    @Test("Update checks and downloads keep no cookies or on-disk cache")
    func updateSessions() {
        let configuration = UpdateChecker.session.configuration
        #expect(configuration.urlCache == nil)
        #expect(configuration.httpCookieAcceptPolicy == .never)
        #expect(!configuration.httpShouldSetCookies)
    }

    @Test("App locations are looked up again when the cached copy is gone")
    func appURLCache() {
        let missing = AppURLCache.url(bundleId: "dev.quitx.tests.not-installed")
        #expect(missing == nil)
        let finder = AppURLCache.url(bundleId: "com.apple.finder")
        #expect(finder != nil)
        #expect(AppURLCache.url(bundleId: "com.apple.finder") == finder)
    }
}
