import AppKit
import WebKit

@MainActor
final class WebWallpaperRenderer: NSObject, WallpaperRenderer, WKNavigationDelegate, WKUIDelegate {
    let view: NSView
    var onFailure: ((String) -> Void)?
    private(set) var browser: WKWebView?
    private var policy: PerformancePolicy = .paused
    private var properties = WebProperties.standard
    private var generation = 0
    private var preparing = false
    private var stopped = false
    private var retried = false
    private var ready = false
    private var sending = false
    private var dirty = true
    private static let demoResources = Result { try WebResources() }
    private let resources: WebResources

    init(frame: CGRect) throws {
        resources = try Self.demoResources.get()
        let fallback = NSImageView(frame: frame)
        fallback.imageScaling = .scaleAxesIndependently
        if let cover = WebContent.demoURL?.appendingPathComponent("preview.png") {
            fallback.image = NSImage(contentsOf: cover)
        }
        view = fallback
        super.init()
    }

    func setProperties(_ value: WebProperties) {
        guard value.isValid, properties != value else { return }
        properties = value
        dirty = true
        sendState()
    }

    func apply(_ next: PerformancePolicy) {
        guard !stopped, next != policy else { return }
        policy = next
        if next == .paused {
            unload()
        } else if browser == nil {
            prepare()
        } else {
            dirty = true
            sendState()
        }
    }

    private func prepare() {
        guard !preparing, !stopped, policy != .paused else { return }
        preparing = true
        let token = generation
        let rules = #"[{"trigger":{"url-filter":".*"},"action":{"type":"block"}},{"trigger":{"url-filter":"^ws-local://demo/"},"action":{"type":"ignore-previous-rules"}}]"#
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "WallpaperStudio.Local.v1",
                                                                encodedContentRuleList: rules) { [weak self] list, _ in
            guard let self, self.generation == token, !self.stopped else { return }
            self.preparing = false
            guard let list else { self.fail("WebKit could not install the local resource rules."); return }
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .nonPersistent()
            config.userContentController.add(list)
            config.preferences.javaScriptCanOpenWindowsAutomatically = false
            config.mediaTypesRequiringUserActionForPlayback = .all
            config.setURLSchemeHandler(WebSchemeHandler(self.resources), forURLScheme: "ws-local")
            let web = WKWebView(frame: self.view.bounds, configuration: config)
            web.autoresizingMask = [.width, .height]
            web.navigationDelegate = self
            web.uiDelegate = self
            web.setAllMediaPlaybackSuspended(true) {}
            self.browser = web
            self.view.addSubview(web)
            web.load(URLRequest(url: WebResources.entry))
        }
    }

    private func sendState() {
        guard ready, dirty, !sending, let web = browser, web.url == WebResources.entry,
              let fps = policy.metalFramesPerSecond else { return }
        dirty = false
        sending = true
        let args: [String: Any] = ["version": 1, "tempo": properties.tempo, "warm": properties.warm,
                                   "fps": fps, "active": true, "muted": true]
        web.callAsyncJavaScript("""
            state.viewport = {width: window.innerWidth, height: window.innerHeight};
            window.wallpaperState(state);
            return true;
            """, arguments: ["state": args],
                                in: nil, in: .page) { [weak self, weak web] result in
            guard let self, let web, self.browser === web else { return }
            self.sending = false
            if case .failure = result { self.fail("The bundled web scene could not accept its settings."); return }
            self.sendState()
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        let allow = webView === browser && action.targetFrame?.isMainFrame == true &&
            action.request.url == WebResources.entry && action.request.httpMethod == "GET" &&
            action.navigationType == .other && !action.shouldPerformDownload
        decisionHandler(allow ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(webView === browser && response.isForMainFrame && response.response.url == WebResources.entry &&
                        response.response.mimeType == "text/html" && response.canShowMIMEType ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === browser, webView.url == WebResources.entry else { return }
        ready = true
        dirty = true
        sendState()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if webView === browser { fail("The bundled web scene could not be loaded.") }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if webView === browser { fail("The bundled web scene stopped loading.") }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === browser else { return }
        unload()
        guard !retried else { fail("Web content stopped twice."); return }
        retried = true
        prepare()
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) { decisionHandler(.deny) }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping @MainActor ([URL]?) -> Void) { completionHandler(nil) }

    func webView(_ webView: WKWebView, didReceive challenge: URLAuthenticationChallenge,
                 completionHandler: @escaping @MainActor (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        completionHandler(.cancelAuthenticationChallenge, nil)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }

    private func unload() {
        generation += 1
        preparing = false
        sending = false
        ready = false
        dirty = true
        browser?.navigationDelegate = nil
        browser?.uiDelegate = nil
        browser?.stopLoading()
        browser?.removeFromSuperview()
        browser = nil
    }

    private func fail(_ message: String) {
        stopped = true
        unload()
        onFailure?(message)
    }

    func setScalingMode(_ mode: WallpaperScalingMode) {}
    func stop() {
        stopped = true
        unload()
        onFailure = nil
    }
}
