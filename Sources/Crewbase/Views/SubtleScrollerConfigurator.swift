import AppKit
import SwiftUI

struct SubtleScrollerConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> ProbeView {
        ProbeView()
    }

    func updateNSView(_ nsView: ProbeView, context: Context) {
        nsView.applyStyle()
    }

    final class ProbeView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyStyle()
        }

        func applyStyle() {
            DispatchQueue.main.async { [weak self] in
                guard let root = self?.window?.contentView else { return }
                Self.styleScrollViews(in: root)
            }
        }

        private static func styleScrollViews(in view: NSView) {
            if let scrollView = view as? NSScrollView {
                style(scrollView)
            }
            for subview in view.subviews {
                styleScrollViews(in: subview)
            }
        }

        private static func style(_ scrollView: NSScrollView) {
            scrollView.scrollerStyle = .overlay
            scrollView.autohidesScrollers = true
            scrollView.verticalScroller?.controlSize = .small
            scrollView.horizontalScroller?.controlSize = .small
        }
    }
}
