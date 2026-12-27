import SwiftUI
import WebKit

/// The deck is served by the machine itself, through its relay address. The
/// web view opens it top-level with the relay's client cookie already set, so
/// the page and its sockets are first-party and no login page is shown.
struct DeckView: UIViewRepresentable {
    let url: URL
    let token: String?
    /// Bumped to load again after a failure.
    let attempt: Int
    @Binding var failure: String?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.uiDelegate = context.coordinator
        view.isOpaque = false
        view.backgroundColor = Theme.uiBackground
        view.scrollView.backgroundColor = Theme.uiBackground
        // The deck lays itself out with safe-area insets and never scrolls as a page.
        view.scrollView.bounces = false
        view.scrollView.contentInsetAdjustmentBehavior = .never
        view.allowsLinkPreview = false
        context.coordinator.load(view)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.attempt != attempt {
            context.coordinator.attempt = attempt
            context.coordinator.load(view)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: DeckView
        var attempt: Int

        init(_ parent: DeckView) {
            self.parent = parent
            attempt = parent.attempt
        }

        func load(_ view: WKWebView) {
            let request = URLRequest(url: parent.url)
            guard let token = parent.token, let host = parent.url.host, host.hasSuffix(".muxdeck.app"),
                  let cookie = HTTPCookie(properties: [
                      .name: "muxdeck_relay_client", .value: token, .domain: host, .path: "/",
                      .secure: "TRUE", .expires: Date(timeIntervalSinceNow: 365 * 86400),
                      HTTPCookiePropertyKey("HttpOnly"): "TRUE",
                  ])
            else {
                view.load(request)
                return
            }
            view.configuration.websiteDataStore.httpCookieStore.setCookie(cookie) { view.load(request) }
        }

        private func fail(_ message: String) {
            DispatchQueue.main.async { self.parent.failure = message }
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
            guard response.isForMainFrame, let http = response.response as? HTTPURLResponse else {
                decisionHandler(.allow)
                return
            }
            if http.url?.path == "/relay/login" || http.statusCode == 401 {
                // The relay sends an unrecognised client to its own login page.
                fail("This machine did not accept your sign-in. Sign out and in again if it keeps happening.")
                decisionHandler(.cancel)
            } else if http.statusCode >= 400 {
                fail("This machine is not reachable right now (\(http.statusCode)). It may be asleep or offline.")
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            // Links that leave the machine open in the browser, not inside the deck.
            if action.navigationType == .linkActivated, let url = action.request.url, url.host != parent.url.host {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url { UIApplication.shared.open(url) }
            return nil
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            report(error)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            report(error)
        }

        private func report(_ error: Error) {
            let e = error as NSError
            // Cancelled loads, including the ones cancelled above.
            if e.code == NSURLErrorCancelled || (e.domain == "WebKitErrorDomain" && e.code == 102) { return }
            fail(e.localizedDescription)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            load(webView)
        }

        // The deck uses the page dialogs; a web view shows none unless asked to.
        private func present(_ webView: WKWebView, _ alert: UIAlertController, fallback: @escaping () -> Void) {
            var top = webView.window?.rootViewController
            while let next = top?.presentedViewController { top = next }
            guard let top else { return fallback() }
            top.present(alert, animated: true)
        }

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
            let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
            present(webView, a, fallback: completionHandler)
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(false) })
            a.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(true) })
            present(webView, a) { completionHandler(false) }
        }

        func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
            let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            a.addTextField { $0.text = defaultText }
            a.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(nil) })
            a.addAction(UIAlertAction(title: "OK", style: .default) { [weak a] _ in completionHandler(a?.textFields?.first?.text) })
            present(webView, a) { completionHandler(nil) }
        }
    }
}
