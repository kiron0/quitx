import AppKit
import SwiftUI
import Testing
@testable import QuitX

@Suite("Slim overlay scroller")
struct SlimOverlayScrollerTests {
    @Test("Sensor list scroller is a small overlay scroller with a narrow gutter")
    @MainActor
    func slimScroller() async throws {
        _ = NSApplication.shared
        let list = ScrollView(.vertical, showsIndicators: true) {
            VStack(spacing: 4) {
                ForEach(0..<40, id: \.self) { Text("Sensor \($0)").frame(height: 18) }
            }
            .slimOverlayScroller()
        }
        .frame(width: 200, height: 120)
        let hosting = NSHostingView(rootView: list)
        hosting.frame = NSRect(x: 0, y: 0, width: 200, height: 120)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        try await Task.sleep(nanoseconds: 300_000_000)

        let scrollView = try #require(Self.firstScrollView(in: hosting))
        #expect(scrollView.scrollerStyle == .overlay)
        #expect(scrollView.autohidesScrollers)
        #expect(scrollView.verticalScroller?.controlSize == .small)
        #expect(StatsDetailView.sensorListScrollerGap <= 8)
        window.contentView = nil
    }

    @MainActor
    private static func firstScrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        for sub in view.subviews {
            if let found = firstScrollView(in: sub) { return found }
        }
        return nil
    }
}
