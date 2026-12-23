import SwiftUI
import UIKit
import WebKit

/// Shows index.html, which holds every screen of the planner.
/// PlannerBridge gives it storage, speech and reminders.
struct PlannerView: UIViewRepresentable {
    func makeCoordinator() -> PlannerBridge { PlannerBridge() }

    func makeUIView(context: Context) -> WKWebView {
        let bridge = context.coordinator
        let content = WKUserContentController()
        content.add(bridge, name: "daylark")
        content.addUserScript(WKUserScript(
            source: bridge.startScript(),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        ))

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = content
        configuration.mediaTypesRequiringUserActionForPlayback = []

        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = bridge
        view.isOpaque = false
        view.backgroundColor = .clear
        // The page pads itself with the CSS safe-area values.
        view.scrollView.contentInsetAdjustmentBehavior = .never
        #if DEBUG
        view.isInspectable = true
        #endif
        bridge.webView = view

        if let page = Bundle.main.url(forResource: "index", withExtension: "html") {
            view.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}
}
