import SwiftUI
import UIKit
import QuartzCore
import WebKit
import Network

@MainActor
final class Browser: NSObject, ObservableObject {
    @Published private(set) var settings = ConfigurationStore().read()
    @Published private(set) var hasMenu = false
    @Published private(set) var syncing = false
    @Published private(set) var schedule = RefreshPlan()
    @Published private(set) var online = true

    let surface = UIView()
    var unlock: (() -> Void)?
    private var current: WKWebView?
    private var candidate: WKWebView?
    private var deadline: Date?
    private var waitingForTouchEnd = false
    private var active = false
    private var showingCustomer = false
    private var tracking = false
    private var timer: Timer?
    private var displayLink: CADisplayLink?
    private var motion = ScrollPlan(now: CACurrentMediaTime())
    private let monitor = NWPathMonitor()
    private let pageScript = PageProtections.source

    override init() {
        super.init()
        surface.backgroundColor = .black
        surface.clipsToBounds = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(openGate))
        tap.numberOfTapsRequired = 5
        let touch = UILongPressGestureRecognizer(target: self, action: #selector(touched(_:)))
        touch.minimumPressDuration = 0
        touch.allowableMovement = .greatestFiniteMagnitude
        for recognizer in [tap as UIGestureRecognizer, touch as UIGestureRecognizer] {
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            surface.addGestureRecognizer(recognizer)
        }

        monitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let restored = !self.online && connected
                self.online = connected
                if restored, self.schedule.retryAt != nil, !self.syncing { self.sync() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "com.burger777.network"))
    }

    deinit { monitor.cancel() }

    func apply(_ next: Burger777Configuration) throws {
        guard next.isValid else { throw URLError(.badURL) }
        try ConfigurationStore().save(next)
        let changed = next.home != settings.home
        settings = next
        if changed {
            discardCandidate()
            detach(current)
            current = nil
            hasMenu = false
            schedule = RefreshPlan()
        }
        motion = ScrollPlan(now: CACurrentMediaTime())
        if (current?.scrollView.contentOffset.y ?? 0) > 0 {
            motion.touched(at: CACurrentMediaTime())
        }
        tick()
        updateAnimation()
    }

    func setPresentation(active: Bool, customer: Bool) {
        self.active = active
        if showingCustomer && !customer { surface.endEditing(true) }
        showingCustomer = customer
        surface.isUserInteractionEnabled = active && customer
        UIApplication.shared.isIdleTimerDisabled = active
        if active {
            if timer == nil {
                let clock = Timer(timeInterval: 1, target: self, selector: #selector(tick),
                                  userInfo: nil, repeats: true)
                RunLoop.main.add(clock, forMode: .common)
                timer = clock
            }
            tick()
        } else {
            timer?.invalidate()
            timer = nil
        }
        if !customer || !active { tracking = false }
        updateAnimation()
    }

    @objc private func tick() {
        guard active else { return }
        let now = Date()
        if waitingForTouchEnd, let candidate {
            commit(candidate)
        } else if let deadline, now >= deadline {
            failed()
        } else if !syncing && schedule.isDue(at: now, intervalMinutes: settings.refreshMinutes) {
            sync()
        }
    }

    /// Load in a fresh, nonpersistent store and keep the working page until
    /// WebKit has finished the replacement, including the gallery images.
    func sync() {
        guard active, !syncing else { return }
        guard online, let pageScript else { failed(); return }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.preferences.isTextInteractionEnabled = false
        config.ignoresViewportScaleLimits = false
        config.defaultWebpagePreferences.allowsContentJavaScript = !MenuAddress.isOriginalGallery(settings.home)
        config.userContentController.addUserScript(
            WKUserScript(source: pageScript, injectionTime: .atDocumentEnd,
                         forMainFrameOnly: false, in: .defaultClient)
        )

        let web = WKWebView(frame: surface.bounds, configuration: config)
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = false
        web.allowsLinkPreview = false
        web.isOpaque = false
        web.backgroundColor = .black
        web.isUserInteractionEnabled = false
        web.accessibilityElementsHidden = true
        let scroll = web.scrollView
        scroll.delegate = self
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.showsVerticalScrollIndicator = false
        scroll.showsHorizontalScrollIndicator = false
        scroll.isDirectionalLockEnabled = true
        scroll.bounces = false
        scroll.bouncesZoom = false
        scroll.scrollsToTop = false
        scroll.alwaysBounceHorizontal = false
        restrictScale(scroll)
        surface.insertSubview(web, at: 0)
        web.alpha = 0
        candidate = web
        syncing = true
        deadline = Date().addingTimeInterval(90)

        var request = URLRequest(url: settings.home, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 45)
        request.setValue("no-cache, no-store, max-age=0", forHTTPHeaderField: "Cache-Control")
        request.setValue("no-cache", forHTTPHeaderField: "Pragma")
        if web.load(request) == nil { failed() }
    }

    private func restrictScale(_ scroll: UIScrollView) {
        scroll.pinchGestureRecognizer?.isEnabled = false
        scroll.minimumZoomScale = 1
        scroll.maximumZoomScale = 1
        if abs(scroll.zoomScale - 1) > 0.001 { scroll.setZoomScale(1, animated: false) }
    }

    private func detach(_ web: WKWebView?) {
        web?.navigationDelegate = nil
        web?.uiDelegate = nil
        web?.scrollView.delegate = nil
        web?.stopLoading()
        web?.removeFromSuperview()
    }

    private func discardCandidate() {
        detach(candidate)
        candidate = nil
        waitingForTouchEnd = false
        syncing = false
        deadline = nil
    }

    private func failed() {
        discardCandidate()
        schedule.failed(at: Date())
    }

    private func commit(_ web: WKWebView) {
        guard web === candidate else { return }
        let old = current
        if let scroll = old?.scrollView, showingCustomer,
           tracking || scroll.isTracking || scroll.isDragging || scroll.isDecelerating {
            waitingForTouchEnd = true
            deadline = nil
            return
        }
        waitingForTouchEnd = false
        // Preserve the customer's position during a scheduled refresh.
        let y = old?.scrollView.contentOffset.y ?? 0
        let scroll = web.scrollView
        let limit = max(0, scroll.contentSize.height - scroll.bounds.height)
        scroll.setContentOffset(CGPoint(x: 0, y: min(max(0, y), limit)), animated: false)
        if old == nil { motion = ScrollPlan(now: CACurrentMediaTime()) }
        web.alpha = 1
        web.isUserInteractionEnabled = true
        web.accessibilityElementsHidden = false
        current = web
        candidate = nil
        detach(old)
        deadline = nil
        syncing = false
        hasMenu = true
        schedule.succeeded(at: Date())
        updateAnimation()
    }

    private func updateAnimation() {
        if active && showingCustomer && current != nil {
            if displayLink == nil {
                let link = CADisplayLink(target: self, selector: #selector(frame(_:)))
                link.add(to: .main, forMode: .common)
                displayLink = link
            }
            displayLink?.preferredFramesPerSecond = settings.autoScroll ? 30 : 5
        } else {
            displayLink?.invalidate()
            displayLink = nil
        }
    }

    @objc private func frame(_ link: CADisplayLink) {
        guard let scroll = current?.scrollView else { return }
        if tracking || scroll.isTracking || scroll.isDragging || scroll.isDecelerating {
            motion.touched(at: link.timestamp)
            return
        }
        let limit = max(0, scroll.contentSize.height - scroll.bounds.height)
        switch motion.step(now: link.timestamp, position: Double(scroll.contentOffset.y),
                           limit: Double(limit), configuration: settings) {
        case .none: break
        case .move(let y): scroll.setContentOffset(CGPoint(x: 0, y: CGFloat(y)), animated: false)
        case .returnToTop: scroll.setContentOffset(.zero, animated: true)
        }
    }
}

extension Browser: UIGestureRecognizerDelegate, UIScrollViewDelegate {
    @objc private func openGate() {
        if showingCustomer && active { unlock?() }
    }

    @objc private func touched(_ gesture: UILongPressGestureRecognizer) {
        tracking = gesture.state == .began || gesture.state == .changed
        motion.touched(at: CACurrentMediaTime())
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldReceive touch: UITouch) -> Bool {
        guard showingCustomer && active else { return false }
        if gestureRecognizer is UITapGestureRecognizer {
            let point = touch.location(in: surface)
            return point.x >= surface.bounds.width - 100 && point.y <= 100
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView.contentOffset.x != 0 { scrollView.contentOffset.x = 0 }
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        restrictScale(scrollView)
    }
}

extension Browser: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        let permitted = action.targetFrame != nil && !action.shouldPerformDownload
            && MenuAddress.permits(action.request.url, from: settings.home)
        if !permitted, webView === candidate, action.targetFrame?.isMainFrame == true {
            failed()
        }
        return permitted ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let http = response.response as? HTTPURLResponse
        let permitted = MenuAddress.permits(response.response.url, from: settings.home)
            && response.canShowMIMEType && (200...299).contains(http?.statusCode ?? 0)
            && http?.statusCode != 204
        if !permitted, response.isForMainFrame, webView === candidate { failed() }
        return permitted ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        restrictScale(webView.scrollView)
        guard webView === candidate else { return }
        let gallery = MenuAddress.isOriginalGallery(settings.home)
        let check = gallery
            ? "document.images.length > 0 && Array.from(document.images).every(i => i.complete && i.naturalWidth > 0)"
            : "document.body != null"
        webView.evaluateJavaScript(check, in: nil, in: .defaultClient) { [weak self, weak webView] result in
            guard let self, let webView, webView === self.candidate else { return }
            if case .success(let value) = result, value as? Bool == true {
                self.commit(webView)
            } else {
                self.failed()
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationFailed(in: webView, error: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        navigationFailed(in: webView, error: error)
    }

    private func navigationFailed(in web: WKWebView, error: Error) {
        if web === candidate {
            failed()
        } else if web === current, (error as NSError).code != NSURLErrorCancelled {
            schedule.failed(at: Date())
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if webView === candidate {
            failed()
        } else if webView === current {
            detach(current)
            current = nil
            hasMenu = false
            schedule = RefreshPlan()
            updateAnimation()
            sync()
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        nil
    }

    func webView(_ webView: WKWebView, contextMenuConfigurationFor elementInfo: WKContextMenuElementInfo) async -> UIContextMenuConfiguration? {
        nil
    }

    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        .deny
    }
}

struct MenuSurface: UIViewRepresentable {
    let browser: Browser
    func makeUIView(context: Context) -> UIView { browser.surface }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
