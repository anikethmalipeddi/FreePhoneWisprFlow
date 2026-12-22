// Records the microphone from inside the keyboard.
//
// iOS doesn't let a keyboard open the microphone itself. A web view can: this
// one is 2x2 points and nearly transparent, asks for the mic with
// getUserMedia, and WebKit records under the FreePhoneWisprFlow app's mic permission. The
// page then hands the audio back to Swift.
//
// Adapted from tgrozier25/parakeet-keyboard (MIT), with the stop-if-abandoned
// timer from stephancill/ios-keyboard-dictation (MIT). See THIRD-PARTY.md.

import UIKit
import WebKit

@MainActor
final class WebMicCapture: NSObject, WKUIDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    enum Event {
        case started(sampleRate: Double)
        case samples([Float])
        case stopped
        case failed(String)
        /// The page is stuck or its process died. It needs replacing.
        case broken
    }

    var onEvent: ((Event) -> Void)?
    private let webView: WKWebView
    private var loaded = false
    private var startWhenLoaded = false
    private var answeredHealthCheck = false
    /// Numbers each recording, so late messages from an old one are ignored.
    private var session = 0
    private var heartbeat: Timer?

    init(host: UIView) {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 2, height: 2), configuration: config)
        super.init()
        config.userContentController.add(WeakHandler(self), name: "mic")
        webView.uiDelegate = self
        webView.navigationDelegate = self
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
        webView.alpha = 0.02  // WebKit pauses pages that are hidden or detached
        host.addSubview(webView)
        // getUserMedia needs an https origin. Nothing is fetched from it.
        webView.loadHTMLString(Self.page, baseURL: URL(string: "https://freephonewisprflow.invalid/"))
    }

    func isHosted(in host: UIView) -> Bool { webView.superview === host }

    func start() {
        session += 1
        heartbeat?.invalidate()
        heartbeat = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.run("micHeartbeat()") }
        }
        if loaded { run("micStart(\(session))") } else { startWhenLoaded = true }
    }

    func stop() {
        startWhenLoaded = false
        heartbeat?.invalidate()
        if loaded { run("micStop()") }
    }

    func tearDown() {
        onEvent = nil
        stop()
        webView.stopLoading()
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "mic")
        webView.removeFromSuperview()
    }

    private func run(_ script: String) { webView.evaluateJavaScript(script, completionHandler: nil) }

    // MARK: - WebKit callbacks

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        // Starts WebKit's audio process ahead of the first tap, without
        // opening the mic. Cuts the first start from about 1.9 s to 0.5 s.
        run("micWarm(); micCheck()")
        // A page that can't list devices within a second is one whose mic
        // request would hang later.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, !self.answeredHealthCheck else { return }
            self.onEvent?(.broken)
        }
        if startWhenLoaded {
            startWhenLoaded = false
            run("micStart(\(session))")
        }
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(type == .microphone ? .grant : .deny)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loaded = false
        onEvent?(.broken)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        if let from = body["session"] as? Int, from != session { return }
        switch type {
        case "healthy":
            answeredHealthCheck = true
        case "started":
            onEvent?(.started(sampleRate: body["rate"] as? Double ?? 0))
        case "pcm":
            guard let encoded = body["data"] as? String, let data = Data(base64Encoded: encoded) else { return }
            onEvent?(.samples(data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }))
        case "stopped":
            onEvent?(.stopped)
        case "error":
            onEvent?(.failed(body["message"] as? String ?? "unknown"))
        default:
            break
        }
    }

    static let page = """
    <!doctype html><meta charset="utf-8"><script>
    let ctx = null, stream = null, src = null, node = null, on = false, session = 0;
    let lastBeat = 0, watch = null;
    const post = (m) => webkit.messageHandlers.mic.postMessage(m);
    const release = (s) => s.getTracks().forEach((t) => t.stop());
    function dropContext() { const c = ctx; ctx = null; if (c) c.close().catch(() => {}); }
    // A suspended AudioContext doesn't open the mic, so no orange dot.
    function micWarm() {
      if (ctx) return;
      try { ctx = new AudioContext(); if (ctx.state === "running") ctx.suspend(); } catch (e) { ctx = null; }
    }
    function micCheck() {
      navigator.mediaDevices.enumerateDevices().then(() => post({ type: "healthy" })).catch(() => {});
    }
    // A context made before AirPods connect can come up at 0 Hz afterwards.
    navigator.mediaDevices.addEventListener("devicechange", () => { if (!on && ctx) { dropContext(); micWarm(); } });
    function micHeartbeat() { lastBeat = Date.now(); }
    async function micStart(s) {
      if (on) return;
      on = true; session = s; lastBeat = Date.now();
      try {
        if (ctx && !(ctx.sampleRate > 0)) dropContext();
        micWarm();
        const c = ctx;
        const mic = navigator.mediaDevices.getUserMedia({ audio: { channelCount: 1,
          echoCancellation: false, noiseSuppression: false, autoGainControl: false } });
        let m;
        try { [m] = await Promise.all([mic, c.resume()]); }
        catch (err) { mic.then(release, () => {}); throw err; }
        // Stopped or restarted while the mic was opening: let it go.
        if (!on || session !== s) { release(m); return; }
        stream = m;
        const track = m.getAudioTracks()[0];
        if (track) track.onended = () => { if (on && session === s) micStop(); };
        src = c.createMediaStreamSource(m);
        node = c.createScriptProcessor(4096, 1, 1);
        node.onaudioprocess = (e) => {
          if (!on || session !== s) return;
          const bytes = new Uint8Array(new Float32Array(e.inputBuffer.getChannelData(0)).buffer);
          let str = "";
          for (let i = 0; i < bytes.length; i += 0x8000) str += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
          post({ type: "pcm", session: s, data: btoa(str) });
        };
        src.connect(node); node.connect(c.destination);
        // If the keyboard goes away without saying stop, turn the mic off.
        watch = setInterval(() => { if (Date.now() - lastBeat > 5000) micStop(); }, 1000);
        post({ type: "started", session: s, rate: c.sampleRate });
      } catch (err) {
        if (!on || session !== s) return;
        on = false;
        post({ type: "error", session: s, message: String((err && err.message) || err) });
      }
    }
    async function micStop() {
      const wasOpen = on && !!stream, s = session, c = ctx, m = stream, a = src, n = node;
      clearInterval(watch);
      // Clear these before waiting, so a new recording can start meanwhile.
      on = false; ctx = null; stream = src = node = null;
      try { if (n) n.disconnect(); if (a) a.disconnect(); } catch (e) {}
      if (m) release(m);
      if (wasOpen) post({ type: "stopped", session: s });
      if (c) { try { await c.close(); } catch (e) {} }
      micWarm();
    }
    </script>
    """
}

/// WebKit holds on to its message handler; this avoids a retain cycle.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
