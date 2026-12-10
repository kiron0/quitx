import Foundation
import Testing
@testable import QuitX

@Suite("Installers, package caches and project builds")
struct DeveloperCleanupTests {
    private static let day: TimeInterval = 24 * 60 * 60

    private static func makeHome() throws -> URL {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("quitx-devclean-\(UUID().uuidString)")
            .standardizedFileURL
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private static func write(_ data: Data, to url: URL, age: TimeInterval? = nil) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        if let age { try setAge(url, age) }
    }

    private static func setAge(_ url: URL, _ age: TimeInterval) throws {
        let date = Date().addingTimeInterval(-age)
        try FileManager.default.setAttributes([.modificationDate: date, .creationDate: date], ofItemAtPath: url.path)
    }

    private static func diskImage() -> Data {
        var data = Data(count: 4_096)
        data.replaceSubrange((4_096 - 512)..<(4_096 - 508), with: Data("koly".utf8))
        return data
    }

    private static func package() -> Data {
        Data("xar!".utf8) + Data(count: 1_024)
    }

    @Test("Installers need the right ending and real installer content")
    func installerKinds() throws {
        let home = try Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let downloads = home.appendingPathComponent("Downloads")
        try Self.write(Self.diskImage(), to: downloads.appendingPathComponent("Editor.dmg"))
        try Self.write(Self.package(), to: downloads.appendingPathComponent("Tool.pkg"))
        try Self.write(Data(count: 4_096), to: downloads.appendingPathComponent("notes.dmg"))
        try Self.write(Self.diskImage(), to: downloads.appendingPathComponent("backup.bin"))
        try Self.write(Self.package(), to: downloads.appendingPathComponent("Archive.zip"))

        #expect(InstallerScanner.kind(of: downloads.appendingPathComponent("Editor.dmg")) == .diskImage)
        #expect(InstallerScanner.kind(of: downloads.appendingPathComponent("Tool.pkg")) == .macPackage)
        #expect(InstallerScanner.kind(of: downloads.appendingPathComponent("notes.dmg")) == nil)
        #expect(InstallerScanner.kind(of: downloads.appendingPathComponent("backup.bin")) == nil)
        #expect(InstallerScanner.kind(of: downloads.appendingPathComponent("Archive.zip")) == nil)
    }

    @Test("Installers scan the top of Downloads and Desktop and only select settled files")
    func installerScan() throws {
        let home = try Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let downloads = home.appendingPathComponent("Downloads")
        let desktop = home.appendingPathComponent("Desktop")
        try Self.write(Self.diskImage(), to: downloads.appendingPathComponent("Old.dmg"), age: 10 * Self.day)
        try Self.write(Self.diskImage(), to: downloads.appendingPathComponent("New.dmg"), age: Self.day)
        try Self.write(Self.package(), to: desktop.appendingPathComponent("Setup.pkg"), age: 30 * Self.day)
        try Self.write(Self.diskImage(), to: downloads.appendingPathComponent("Nested/Deep.dmg"), age: 30 * Self.day)
        try Self.write(Self.diskImage(), to: downloads.appendingPathComponent(".Hidden.dmg"), age: 30 * Self.day)
        try Self.write(Self.diskImage(), to: home.appendingPathComponent("Documents/Doc.dmg"), age: 30 * Self.day)

        let items = InstallerScanner.scan(home: home, now: Date())
        let byName = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0) })
        #expect(Set(byName.keys) == ["Old.dmg", "New.dmg", "Setup.pkg"])
        #expect(byName["Old.dmg"]?.isSelectedByDefault == true)
        #expect(byName["New.dmg"]?.isSelectedByDefault == false)
        #expect(byName["Setup.pkg"]?.isSelectedByDefault == true)
        #expect(items.allSatisfy { $0.category == .installers })
    }

    @Test("A Desktop synced by iCloud is left alone")
    func installerSkipsSyncedDesktop() throws {
        let home = try Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/Desktop"),
            withIntermediateDirectories: true
        )
        try Self.write(Self.diskImage(), to: home.appendingPathComponent("Desktop/Synced.dmg"), age: 30 * Self.day)
        try Self.write(Self.diskImage(), to: home.appendingPathComponent("Downloads/Local.dmg"), age: 30 * Self.day)

        #expect(InstallerScanner.scan(home: home, now: Date()).map(\.name) == ["Local.dmg"])
        #expect(SyncedFolders.isSynced(home.appendingPathComponent("Documents/x"), home: home))
        #expect(SyncedFolders.isSynced(home.appendingPathComponent("Dropbox (Work)/code"), home: home))
        #expect(SyncedFolders.isSynced(home.appendingPathComponent("Library/CloudStorage/OneDrive-Personal"), home: home))
        #expect(!SyncedFolders.isSynced(home.appendingPathComponent("Dropbox-notes"), home: home))
    }

    @Test("Build folders need proof that a tool made them")
    func projectBuildProof() throws {
        let home = try Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let code = home.appendingPathComponent("code")
        try Self.write(Data("{}".utf8), to: code.appendingPathComponent("web/package.json"))
        try Self.write(Data(count: 2_048), to: code.appendingPathComponent("web/node_modules/left-pad/index.js"))
        try Self.write(Data(count: 2_048), to: code.appendingPathComponent("web/node_modules/dep/node_modules/x/index.js"))
        try Self.write(Data("[package]".utf8), to: code.appendingPathComponent("rust/Cargo.toml"))
        try Self.write(Data("Signature".utf8), to: code.appendingPathComponent("rust/target/CACHEDIR.TAG"))
        try Self.write(Data(count: 2_048), to: code.appendingPathComponent("rust/target/debug/app"))
        try Self.write(Data(count: 2_048), to: code.appendingPathComponent("mine/target/notes.txt"))
        try Self.write(Data("home = /usr".utf8), to: code.appendingPathComponent("py/.venv/pyvenv.cfg"))
        try Self.write(Data(count: 2_048), to: code.appendingPathComponent("loose/node_modules/x.js"))
        try Self.write(Data(count: 2_048), to: code.appendingPathComponent(".hidden/proj/node_modules/x.js"))
        try Self.write(Data("{}".utf8), to: code.appendingPathComponent(".hidden/proj/package.json"))
        try Self.write(Data("{}".utf8), to: code.appendingPathComponent("lib/Library/package.json"))
        try Self.write(Data(count: 2_048), to: code.appendingPathComponent("lib/Library/node_modules/x.js"))

        let found = ProjectBuildScanner.findBuildFolders(roots: [code], home: home).map {
            String($0.folder.path.dropFirst(code.path.count + 1))
        }
        #expect(Set(found) == ["web/node_modules", "rust/target", "py/.venv"])
    }

    @Test("Only projects idle for 30 days start selected")
    func projectBuildIdle() throws {
        let home = try Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let code = home.appendingPathComponent("Projects")
        for name in ["old", "active"] {
            try Self.write(Data("{}".utf8), to: code.appendingPathComponent("\(name)/package.json"))
            try Self.write(Data(count: 4_096), to: code.appendingPathComponent("\(name)/node_modules/x.js"))
        }
        let age = 60 * Self.day
        for path in ["old/package.json", "old/node_modules/x.js", "old/node_modules", "old"] {
            try Self.setAge(code.appendingPathComponent(path), age)
        }

        #expect(ProjectBuildScanner.defaultRoots(home: home).map(\.lastPathComponent) == ["Projects"])
        let items = ProjectBuildScanner.scan(roots: ProjectBuildScanner.defaultRoots(home: home), home: home, now: Date())
        let byName = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0) })
        #expect(byName["old/node_modules"]?.isSelectedByDefault == true)
        #expect(byName["active/node_modules"]?.isSelectedByDefault == false)
        #expect(items.allSatisfy { $0.category == .projectBuilds && $0.bytes > 0 })
    }

    @Test("Project folders must be inside home and not synced")
    func projectRootRules() throws {
        let home = try Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let code = home.appendingPathComponent("code")
        let cloud = home.appendingPathComponent("Library/CloudStorage/GoogleDrive-me/code")
        try FileManager.default.createDirectory(at: code, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)
        #expect(ProjectBuildScanner.canSearch(code, home: home))
        #expect(!ProjectBuildScanner.canSearch(cloud, home: home))
        #expect(!ProjectBuildScanner.canSearch(home, home: home))
        #expect(!ProjectBuildScanner.canSearch(URL(fileURLWithPath: "/tmp"), home: home))
    }

    @Test("Package caches list each tool's cache and keep slow downloads for review")
    func packageCaches() throws {
        let home = try Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try Self.write(Data(count: 2_048), to: home.appendingPathComponent("Library/Caches/pip/http/a"))
        try Self.write(Data(count: 2_048), to: home.appendingPathComponent(".cache/uv/a"))
        try Self.write(Data(count: 2_048), to: home.appendingPathComponent("go/pkg/mod/a"))
        try Self.write(Data(count: 2_048), to: home.appendingPathComponent(".cache/huggingface/hub/a"))

        let items = CleanupService.scanSynchronously(.packageCaches, home: home, now: Date())
        let byName = Dictionary(uniqueKeysWithValues: items.map { ($0.url.path.replacingOccurrences(of: home.path + "/", with: ""), $0) })
        #expect(byName["Library/Caches/pip"]?.isSelectedByDefault == true)
        #expect(byName[".cache/uv"]?.isSelectedByDefault == true)
        #expect(byName["go/pkg/mod"]?.isSelectedByDefault == false)
        #expect(byName[".cache/huggingface"]?.isSelectedByDefault == false)
    }

    @Test("User caches skip tool caches moved to Package Caches")
    func userCacheExclusions() throws {
        let home = try Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        try Self.write(Data(count: 2_048), to: home.appendingPathComponent("Library/Caches/pip/a"))
        try Self.write(Data(count: 2_048), to: home.appendingPathComponent("Library/Caches/JetBrains/a"))
        try Self.write(Data(count: 2_048), to: home.appendingPathComponent("Library/Caches/com.example.app/a"))
        let names = CleanupService.scanSynchronously(.userCache, home: home, now: Date()).map(\.name)
        #expect(names == ["com.example.app"])
    }

    @Test("App caches in Application Support are cleaned only when the app isn't using them")
    func electronCaches() throws {
        let home = try Self.makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let support = home.appendingPathComponent("Library/Application Support")
        let idle = 2 * 60 * 60.0
        try Self.write(Data(count: 2_048), to: support.appendingPathComponent("Slack/Cache/data_0"), age: idle)
        try Self.setAge(support.appendingPathComponent("Slack/Cache"), idle)
        try Self.write(Data(count: 2_048), to: support.appendingPathComponent("Slack/GPUCache/data_0"))
        try Self.write(Data(count: 2_048), to: support.appendingPathComponent("Slack/storage/keep.db"), age: idle)
        try Self.write(Data(count: 2_048), to: support.appendingPathComponent("Code/logs/old.log"), age: 10 * Self.day)
        try Self.setAge(support.appendingPathComponent("Code/logs"), 10 * Self.day)
        try Self.write(Data(count: 2_048), to: support.appendingPathComponent("Discord/logs/new.log"))
        try Self.write(Data(count: 2_048), to: support.appendingPathComponent("com.apple.foo/Cache/a"), age: idle)
        try Self.setAge(support.appendingPathComponent("com.apple.foo/Cache"), idle)

        let paths = CleanupService.appSupportCacheItems(home: home, now: Date(), category: .userCache)
            .map { $0.url.path.replacingOccurrences(of: support.path + "/", with: "") }
        #expect(Set(paths) == ["Slack/Cache", "Code/logs"])
    }

    @Test("Project build rows show the project name")
    func projectBuildNames() {
        let item = CleanupItem(
            url: URL(fileURLWithPath: "/Users/me/code/shop/node_modules"),
            category: .projectBuilds,
            bytes: 1,
            fileCount: 1,
            isDirectory: true,
            lastModified: nil,
            isSelectedByDefault: true
        )
        #expect(item.name == "shop/node_modules")
    }
}
