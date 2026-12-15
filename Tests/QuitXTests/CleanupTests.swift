import Foundation
import Testing
@testable import QuitX

@Suite("Cleanup and leftovers")
struct CleanupTests {
    @Test("Permanent removal safety blocks roots and system paths")
    func permanentRemovalSafety() {
        let home = URL(fileURLWithPath: "/Users/example")
        #expect(!AppUninstaller.isSafePermanentRemoval(URL(fileURLWithPath: "/"), home: home))
        #expect(!AppUninstaller.isSafePermanentRemoval(URL(fileURLWithPath: "/Applications"), home: home))
        #expect(!AppUninstaller.isSafePermanentRemoval(URL(fileURLWithPath: "/System/Library/X"), home: home))
        #expect(!AppUninstaller.isSafePermanentRemoval(URL(fileURLWithPath: "/Users/example"), home: home))
        #expect(!AppUninstaller.isSafePermanentRemoval(URL(fileURLWithPath: "/Users/example/Library"), home: home))
        #expect(AppUninstaller.isSafePermanentRemoval(URL(fileURLWithPath: "/Applications/Example.app"), home: home))
        #expect(AppUninstaller.isSafePermanentRemoval(URL(fileURLWithPath: "/Users/example/Library/Caches/com.example.app"), home: home))
    }

    @Test("Permanent admin command quotes every parent and name")
    func permanentCommand() {
        let command = AppUninstaller.adminPermanentRemovalCommand(for: [
            .init(parent: "/Applications", name: "It's Cool.app"),
            .init(parent: "/Users/me/Library/Caches", name: "cool app")
        ])
        #expect(command == AppUninstaller.adminRemovalFunction
            + "; quitx_rm '/Applications' 'It'\\''s Cool.app'; quitx_rm '/Users/me/Library/Caches' 'cool app'")
        #expect(AppUninstaller.adminRemovalFunction.contains("cd -P -- \"$1\""))
        #expect(AppUninstaller.adminRemovalFunction.contains("[ \"$(/bin/pwd -P)\" = \"$1\" ]"))
        #expect(AppUninstaller.adminRemovalFunction.contains("/bin/rm -rf -- \"./$2\""))
    }

    @Test("Admin removal commands stay under the size limit and keep every item")
    func permanentCommandBatches() {
        let targets = (0..<50).map { AppUninstaller.AdminRemovalTarget(parent: "/Users/me/Library/Caches", name: "item-\($0) it's") }
        let commands = AppUninstaller.adminPermanentRemovalCommands(for: targets, limit: 400)
        #expect(commands.count > 1)
        for command in commands {
            #expect(command.hasPrefix(AppUninstaller.adminRemovalFunction + "; quitx_rm '"))
            #expect(command.utf8.count <= 400)
        }
        let joined = commands.joined(separator: "\n")
        for target in targets {
            #expect(joined.contains(AppUninstaller.adminRemovalStep(target)))
        }
        #expect(AppUninstaller.adminPermanentRemovalCommands(for: []).isEmpty)
        #expect(AppUninstaller.adminPermanentRemovalCommands(for: Array(targets.prefix(3))).count == 1)
    }

    @Test("Admin removal targets use the physical parent and refuse unsafe items")
    func adminRemovalTargets() throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appendingPathComponent("quitx-target-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: root) }
        let item = root.appendingPathComponent("cache dir/it's here")
        try fileManager.createDirectory(at: item, withIntermediateDirectories: true)
        let target = try #require(AppUninstaller.adminRemovalTarget(for: item))
        #expect(target.name == "it's here")
        #expect(target.parent == AppUninstaller.physicalPath(item.deletingLastPathComponent().path))
        #expect(!target.parent.contains("/../"))
        #expect(AppUninstaller.adminRemovalTarget(for: URL(fileURLWithPath: "/System/Library/CoreServices")) == nil)
        #expect(AppUninstaller.adminRemovalTarget(for: URL(fileURLWithPath: "/")) == nil)
        #expect(AppUninstaller.adminRemovalTarget(for: root.appendingPathComponent("missing parent/item")) == nil)
    }

    @Test("Admin removal command deletes the item and refuses a parent swapped for a symlink")
    func adminRemovalRefusesSwappedParent() throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appendingPathComponent("quitx-admin-rm-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: root) }
        let parent = root.appendingPathComponent("cache dir")
        let moved = root.appendingPathComponent("moved")
        let victim = root.appendingPathComponent("victim")
        try fileManager.createDirectory(at: parent.appendingPathComponent("it's here"), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: victim.appendingPathComponent("it's here"), withIntermediateDirectories: true)
        let target = try #require(AppUninstaller.adminRemovalTarget(for: parent.appendingPathComponent("it's here")))
        let command = AppUninstaller.adminPermanentRemovalCommand(for: [target])

        func run() throws {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", command]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
        }

        try fileManager.moveItem(at: parent, to: moved)
        try fileManager.createSymbolicLink(at: parent, withDestinationURL: victim)
        try run()
        #expect(fileManager.fileExists(atPath: victim.appendingPathComponent("it's here").path))
        #expect(fileManager.fileExists(atPath: moved.appendingPathComponent("it's here").path))

        try fileManager.removeItem(at: parent)
        try fileManager.moveItem(at: moved, to: parent)
        try run()
        #expect(!fileManager.fileExists(atPath: parent.appendingPathComponent("it's here").path))
        #expect(fileManager.fileExists(atPath: parent.path))
        #expect(fileManager.fileExists(atPath: victim.appendingPathComponent("it's here").path))
    }

    @Test("Permanent removal deletes only the requested temporary item")
    func permanentRemoval() async throws {
        let fileManager = FileManager.default
        let parent = fileManager.temporaryDirectory.appendingPathComponent("quitx-purge-\(UUID().uuidString)")
        let target = parent.appendingPathComponent("target")
        let sibling = parent.appendingPathComponent("keep")
        defer { try? fileManager.removeItem(at: parent) }
        try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
        try Data("delete".utf8).write(to: target.appendingPathComponent("data"))
        try Data("keep".utf8).write(to: sibling)

        let result = await AppUninstaller.removePermanently([target])

        #expect(result.failed.isEmpty)
        #expect(!fileManager.fileExists(atPath: target.path))
        #expect(fileManager.fileExists(atPath: sibling.path))
    }

    @Test("Cleanup scanners stay in their category roots")
    func categoryScanning() throws {
        let fileManager = FileManager.default
        let home = fileManager.temporaryDirectory.appendingPathComponent("quitx-cleanup-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: home) }
        let cache = home.appendingPathComponent("Library/Caches/com.example.cache")
        let npm = home.appendingPathComponent("Library/Caches/npm")
        try fileManager.createDirectory(at: cache, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: npm, withIntermediateDirectories: true)
        try Data(count: 4_096).write(to: cache.appendingPathComponent("blob"))
        try Data(count: 2_048).write(to: npm.appendingPathComponent("blob"))

        let user = CleanupService.scanSynchronously(.userCache, home: home, now: Date())
        let node = CleanupService.scanSynchronously(.nodeCache, home: home, now: Date())

        #expect(user.map(\.name) == ["com.example.cache"])
        #expect(node.contains { $0.url == npm.standardizedFileURL })
    }

    @Test("Large file scan never preselects personal files")
    func largeFiles() throws {
        let fileManager = FileManager.default
        let home = fileManager.temporaryDirectory.appendingPathComponent("quitx-large-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: home) }
        let downloads = home.appendingPathComponent("Downloads")
        try fileManager.createDirectory(at: downloads, withIntermediateDirectories: true)
        let old = downloads.appendingPathComponent("archive.bin")
        try Data(count: 11 * 1024 * 1024).write(to: old)
        try fileManager.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -400 * 86_400)], ofItemAtPath: old.path)

        let items = CleanupService.scanSynchronously(.largeOldFiles, home: home, now: Date())

        #expect(items.count == 1)
        #expect(items[0].url == old.standardizedFileURL)
        #expect(!items[0].isSelectedByDefault)
    }

    @Test("Leftover matching is conservative around installed apps")
    func leftoverMatching() {
        #expect(LeftoverScanner.candidateBundleIdentifier(from: "com.example.gone.plist", rule: .bundleOnly) == "com.example.gone")
        #expect(LeftoverScanner.candidateBundleIdentifier(from: "group.com.example.shared", rule: .groupContainer) == "com.example.shared")
        #expect(LeftoverScanner.candidateBundleIdentifier(from: "Notes", rule: .bundleOnly) == nil)
        #expect(LeftoverScanner.candidateBundleIdentifier(from: "com.apple.mail.plist", rule: .bundleOnly) == nil)
        #expect(LeftoverScanner.belongsToInstalledApp("com.example.keep.helper", installed: ["com.example.keep"]))
        #expect(!LeftoverScanner.belongsToInstalledApp("com.example.gone", installed: ["com.example.keep"]))
        #expect(LeftoverScanner.candidateBundleIdentifier(from: "ABCDE12345.com.example.shared", rule: .bundleOnly) == "com.example.shared")
        #expect(LeftoverScanner.candidateBundleIdentifier(from: "homebrew.mxcl.postgresql.plist", rule: .bundleOnly) == nil)
        #expect(LeftoverScanner.candidateBundleIdentifier(from: "group.com.apple.notes", rule: .groupContainer) == nil)
    }

    @Test("Risky leftovers are not preselected")
    func leftoverDefaults() {
        let vendors: Set<String> = ["com.example"]
        #expect(!LeftoverScanner.isSelectedByDefault(identifier: "com.other.gone", category: .containers, installedVendors: vendors))
        #expect(!LeftoverScanner.isSelectedByDefault(identifier: "com.other.gone", category: .applicationSupport, installedVendors: vendors))
        #expect(!LeftoverScanner.isSelectedByDefault(identifier: "com.example.gone", category: .preferences, installedVendors: vendors))
        #expect(LeftoverScanner.isSelectedByDefault(identifier: "com.other.gone", category: .caches, installedVendors: vendors))
    }

    @Test("Leftover scan finds missing identifiers and skips installed ones")
    func leftoverScan() async throws {
        let fileManager = FileManager.default
        let home = fileManager.temporaryDirectory.appendingPathComponent("quitx-leftovers-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: home) }
        let preferences = home.appendingPathComponent("Library/Preferences")
        try fileManager.createDirectory(at: preferences, withIntermediateDirectories: true)
        try Data("gone".utf8).write(to: preferences.appendingPathComponent("com.example.gone.plist"))
        try Data("keep".utf8).write(to: preferences.appendingPathComponent("com.example.keep.plist"))
        try Data("apple".utf8).write(to: preferences.appendingPathComponent("com.apple.mail.plist"))

        let items = await LeftoverScanner.scan(installedBundleIdentifiers: ["com.example.keep"], home: home)

        #expect(items.map(\.name) == ["com.example.gone.plist"])
        #expect(items.allSatisfy { !$0.selectedByDefault })
    }

    @Test("Partly removed items show what is left, fully removed items drop out")
    func remeasureAfterPartialRemoval() async throws {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appendingPathComponent("quitx-remeasure-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: root) }
        let partial = root.appendingPathComponent("partial")
        let gone = root.appendingPathComponent("gone")
        try fileManager.createDirectory(at: partial, withIntermediateDirectories: true)
        try Data(count: 4096).write(to: partial.appendingPathComponent("left"))
        func item(_ url: URL) -> CleanupItem {
            CleanupItem(url: url, category: .userCache, bytes: 10_000_000, fileCount: 500, isDirectory: true, lastModified: nil, isSelectedByDefault: true)
        }

        let result = await CleanupService.remeasure([item(partial), item(gone)])

        #expect(result.map(\.url) == [partial])
        #expect(result.first?.fileCount == 1)
        #expect((result.first?.bytes ?? 0) < 10_000_000)
        #expect((result.first?.bytes ?? 0) > 0)
    }
}
