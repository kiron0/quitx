import AppKit
import SwiftUI

private struct SlimOverlayScrollerConfigurator: NSViewRepresentable {
    final class Coordinator {
        weak var scrollView: NSScrollView?
        var observer: NSObjectProtocol?

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        let coordinator = context.coordinator
        coordinator.observer = NotificationCenter.default.addObserver(
            forName: NSScroller.preferredScrollerStyleDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak coordinator] _ in
            MainActor.assumeIsolated {
                guard let scrollView = coordinator?.scrollView else { return }
                Self.apply(to: scrollView)
            }
        }
        attach(view, coordinator: coordinator)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        attach(view, coordinator: context.coordinator)
    }

    private func attach(_ view: NSView, coordinator: Coordinator) {
        DispatchQueue.main.async { [weak view, weak coordinator] in
            guard let view, let coordinator, let scrollView = view.enclosingScrollView else { return }
            coordinator.scrollView = scrollView
            Self.apply(to: scrollView)
        }
    }

    static func apply(to scrollView: NSScrollView) {
        if scrollView.scrollerStyle != .overlay {
            scrollView.scrollerStyle = .overlay
        }
        scrollView.autohidesScrollers = true
        scrollView.verticalScroller?.controlSize = .small
        scrollView.horizontalScroller?.controlSize = .small
    }
}

extension View {
    func slimOverlayScroller() -> some View {
        background(SlimOverlayScrollerConfigurator())
    }
}
