import AVFoundation
import UIKit
import WebKit

/// The web UI, transparent, above the native player: the layering stremio-shell-ng uses on the PC.
final class MainController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private let bridge = ShellBridge()
    private let videoLayer = VideoLayer()
    private var player: MpvPlayer!
    private var webView: WKWebView!
    private let splash = UILabel()
    private let hint = PaddedLabel()
    private var hideHint: DispatchWorkItem?
    private var routeObserver: NSKeyValueObservation?

    private var inPlayer = false
    private var landscape = false
    private var orientationBefore = UIInterfaceOrientation.portrait
    private var playing = false
    private var appReady = false
    private var pendingMedia: String?
    private var slideFrom = 0.0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        videoLayer.contentsScale = UIScreen.main.nativeScale
        videoLayer.framebufferOnly = true
        videoLayer.backgroundColor = UIColor.black.cgColor
        // mpv needs a size to start with.
        videoLayer.frame = view.bounds
        view.layer.addSublayer(videoLayer)
        player = MpvPlayer(layer: videoLayer) { [bridge] name, data in bridge.signal(name, data) }
        player.onPlayingChanged = { [weak self] in self?.playingChanged($0) }

        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        // Read by ios-shell.js.
        configuration.applicationNameForUserAgent = "LumierePhone/\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? "0")"
        configuration.userContentController.add(bridge, name: "shell")
        webView = WKWebView(frame: view.bounds, configuration: configuration)
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.bounces = false
        // The page keeps clear of the camera and the home bar itself.
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        #if targetEnvironment(simulator)
        if #available(iOS 16.4, *) { webView.isInspectable = true }
        #endif
        view.addSubview(webView)
        routeObserver = webView.observe(\.url) { [weak self] webView, _ in self?.routeChanged(webView.url) }

        bridge.webView = webView
        bridge.onMethod = { [weak self] in self?.handle($0, $1) }

        splash.text = "Starting Lumière…"
        splash.textColor = .white
        splash.textAlignment = .center
        splash.numberOfLines = 0
        splash.backgroundColor = UIColor(named: "LaunchBackground")
        splash.frame = view.bounds
        splash.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(splash)

        hint.isHidden = true
        hint.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hint)
        NSLayoutConstraint.activate([
            hint.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            hint.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 32),
        ])

        Task { await loadWebUi() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        videoLayer.frame = view.bounds
        CATransaction.commit()
    }

    /// The UI comes from the Node process inside the app, which takes a moment to start.
    private func loadWebUi() async {
        for attempt in 0..<240 {
            if await NodeRunner.answers(NodeRunner.webUi) {
                Log.write("Web UI answered at attempt \(attempt + 1)")
                // The page looks for the streaming server only once, and plays nothing without it.
                let ready = await streamingServerAnswers(seconds: 25)
                webView.load(URLRequest(url: NodeRunner.webUi))
                if !ready { await reloadOnceStreamingServerAnswers() }
                return
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        Log.write("Web UI never answered")
        splash.text = "Lumière couldn't start.\nShake the phone to share its log."
    }

    /// On the first start the server is still being downloaded.
    private func streamingServerAnswers(seconds: Double) async -> Bool {
        let start = Date()
        while Date().timeIntervalSince(start) < seconds {
            if await NodeRunner.answers(NodeRunner.streamingServerSettings) {
                Log.write("Streaming server answered after \(Int(Date().timeIntervalSince(start))) s")
                return true
            }
            if Date().timeIntervalSince(start) > 3 { splash.text = "Getting the streaming server…" }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return false
    }

    /// Without internet, say: the library and downloads of the page work, playback follows.
    private func reloadOnceStreamingServerAnswers() async {
        Log.write("Going on without the streaming server")
        while !(await NodeRunner.answers(NodeRunner.streamingServerSettings)) {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
        }
        while inPlayer { try? await Task.sleep(nanoseconds: 1_000_000_000) }
        Log.write("Streaming server answered late, loading the page again")
        webView.reload()
    }

    // MARK: Page

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard splash.superview != nil else { return }
        Log.write("Web UI loaded")
        UIView.animate(withDuration: 0.25, animations: { self.splash.alpha = 0 }, completion: { _ in self.splash.removeFromSuperview() })
        #if targetEnvironment(simulator)
        // The automatic test's steps.
        if let script = ProcessInfo.processInfo.environment["LUMIERE_TEST"] { webView.evaluateJavaScript(script) }
        #endif
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Log.write("Page failed: \(error.localizedDescription)")
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        Log.write("iOS ended the page, loading it again")
        appReady = false
        player.command(["stop"])
        webView.reload()
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, action.targetFrame?.isMainFrame ?? true, url.host != NodeRunner.webUi.host else {
            return decisionHandler(.allow)
        }
        decisionHandler(.cancel)
        openExternal(url)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { openExternal(url) }
        return nil
    }

    private func openExternal(_ url: URL) {
        UIApplication.shared.open(url)
    }

    func open(_ url: URL) {
        pendingMedia = url.absoluteString
        flushMedia()
    }

    private func flushMedia() {
        guard appReady, let media = pendingMedia else { return }
        pendingMedia = nil
        bridge.signal("open-media", media)
    }

    // MARK: Methods the page calls

    private func handle(_ method: String, _ args: [Any]) {
        let first = args.first
        switch method {
        case "mpv-command": if let command = first as? [Any] { player.command(command) }
        case "mpv-set-prop": if let pair = first as? [Any], let name = pair.first as? String { player.set(name, pair.count > 1 ? pair[1] : nil) }
        case "mpv-observe-prop": if let name = first as? String { player.observe(name) }
        case "win-set-visibility": if let on = (first as? [String: Any])?["fullscreen"] as? Bool, inPlayer { setLandscape(on) }
        case "app-ready":
            appReady = true
            flushMedia()
        case "open-external": if let text = (first as? [String: Any])?["url"] as? String, let url = URL(string: text) { openExternal(url) }
        case "log": if let text = first as? String { print("[page] \(text)") }
        case "phone-double-tap":
            switch first as? String {
            case "back": player.seek(by: -10); show("« 10 s")
            case "forward": player.seek(by: 10); show("10 s »")
            default: player.togglePause()
            }
        case "phone-slide":
            if let what = first as? String, args.count > 1, let phase = args[1] as? String {
                slide(what, phase, by: args.count > 2 ? (args[2] as? NSNumber)?.doubleValue ?? 0 : 0)
            }
        default: break
        }
    }

    // MARK: Player

    private func routeChanged(_ url: URL?) {
        let now = url?.fragment?.hasPrefix("/player") ?? false
        guard now != inPlayer else { return }
        inPlayer = now
        if now { orientationBefore = view.window?.windowScene?.interfaceOrientation ?? .portrait }
        // A swipe from the edge would leave the video.
        webView.allowsBackForwardNavigationGestures = !now
        if now { setLandscape(true) } else { leaveLandscape() }
        setNeedsStatusBarAppearanceUpdate()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
    }

    /// The page's fullscreen button turns the player between landscape and portrait.
    private func setLandscape(_ on: Bool) {
        landscape = on
        setNeedsUpdateOfSupportedInterfaceOrientations()
        view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: supportedInterfaceOrientations)) { error in
            Log.write("Can't turn: \(error.localizedDescription)")
        }
        bridge.signal("win-visibility-changed", ["visible": true, "visibility": 1, "isFullscreen": on] as [String: Any])
    }

    /// Back to how the phone was before the video; iOS would stay in landscape until the phone is turned.
    private func leaveLandscape() {
        landscape = false
        setNeedsUpdateOfSupportedInterfaceOrientations()
        let mask: UIInterfaceOrientationMask = orientationBefore.isLandscape ? .landscape : .portrait
        view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { error in
            Log.write("Can't turn back: \(error.localizedDescription)")
        }
        bridge.signal("win-visibility-changed", ["visible": true, "visibility": 1, "isFullscreen": false] as [String: Any])
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        inPlayer ? (landscape ? .landscape : .portrait) : .allButUpsideDown
    }
    override var prefersStatusBarHidden: Bool { inPlayer }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var prefersHomeIndicatorAutoHidden: Bool { inPlayer }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { inPlayer ? .all : [] }

    private func playingChanged(_ playing: Bool) {
        guard playing != self.playing else { return }
        self.playing = playing
        UIApplication.shared.isIdleTimerDisabled = playing
        if playing { try? AVAudioSession.sharedInstance().setActive(true) }
    }

    func wentToBackground() {
        player.pause()
        player.setPicture(false)
    }

    func cameBack() {
        player.setPicture(true)
    }

    private func slide(_ what: String, _ phase: String, by change: Double) {
        let volume = what == "volume"
        if phase == "start" {
            slideFrom = volume ? slideFrom : UIScreen.main.brightness
            // iOS keeps the phone's own volume to the buttons; this is the player's.
            if volume { player.volume { self.slideFrom = min($0, 100) / 100 } }
        } else if phase == "move" {
            let value = min(max(slideFrom + change, 0), 1)
            if volume { player.set("volume", (value * 100).rounded()) } else { UIScreen.main.brightness = value }
            show("\(volume ? "Volume" : "Brightness") \(Int((value * 100).rounded()))%")
        }
    }

    private func show(_ text: String) {
        hint.text = text
        hint.isHidden = false
        hideHint?.cancel()
        let hide = DispatchWorkItem { [weak self] in self?.hint.isHidden = true }
        hideHint = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: hide)
    }

    // MARK: Shaking the phone shares the log

    override var canBecomeFirstResponder: Bool { true }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        guard motion == .motionShake, presentedViewController == nil, let log = Log.export() else { return }
        let sheet = UIActivityViewController(activityItems: [log], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        present(sheet, animated: true)
    }
}

private final class PaddedLabel: UILabel {
    override init(frame: CGRect) {
        super.init(frame: frame)
        textColor = .white
        textAlignment = .center
        backgroundColor = UIColor.black.withAlphaComponent(0.7)
        layer.cornerRadius = 20
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + 36, height: 40)
    }
}
