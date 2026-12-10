import AppKit
import Foundation
import Testing
@testable import QuitX

@Suite("Uninstall refuses running apps")
@MainActor
struct UninstallRunningTests {
    @Test("Running message names the app and asks to quit first")
    func message() {
        #expect(UninstallViewModel.runningMessage(for: []) == nil)
        #expect(UninstallViewModel.runningMessage(for: ["Slack"]) == "Slack is running. Quit it first to uninstall. QuitX doesn't quit apps for you here.")
        #expect(UninstallViewModel.runningMessage(for: ["Slack", "Zoom"]) == "2 apps are running. Quit them first to uninstall. QuitX doesn't quit apps for you here.")
    }

    @Test("A running app can't be picked or reviewed, and is unpicked when it starts")
    func pickerBlocksRunning() throws {
        let model = UninstallViewModel()
        let finder = try #require(NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.apple.finder" })
        let target = UninstallTarget(
            name: "Finder",
            bundleIdentifier: "com.apple.finder",
            bundleURL: try #require(finder.bundleURL),
            executableName: nil
        )
        model.startReview([target], fromPicker: false)
        model.refreshRunningState()
        #expect(model.hasRunningTargets)
        #expect(model.runningMessage?.contains("is running") == true)
        model.selected = ["x"]
        model.requestRemoveSelected()
        #expect(model.confirmation == nil)
        let item = LeftoverItem(url: target.bundleURL, category: .application, bytes: 1, fileCount: 1, targetID: target.id)
        #expect(model.isBlocked(item))
    }
}
