import AVFoundation
import UIKit
import WebKit

/// 游戏主界面：全屏 WKWebView + 本地回环服务。
final class GameViewController: UIViewController {

    private var webView: WKWebView!
    private var server: LocalHTTPServer?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        if #available(iOS 14.0, *) {
            config.defaultWebpagePreferences.allowsContentJavaScript = true
            config.defaultWebpagePreferences.preferredContentMode = .mobile
        } else {
            config.preferences.javaScriptEnabled = true
        }

        let wv = WKWebView(frame: view.bounds, configuration: config)
        wv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        wv.navigationDelegate = self
        wv.isOpaque = false
        wv.backgroundColor = .black
        wv.scrollView.backgroundColor = .black
        wv.scrollView.bounces = false
        wv.scrollView.alwaysBounceVertical = false
        wv.scrollView.alwaysBounceHorizontal = false
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.scrollView.pinchGestureRecognizer?.isEnabled = false
        wv.allowsBackForwardNavigationGestures = false
        view.addSubview(wv)
        webView = wv

        loadGame()
    }

    private func loadGame() {
        guard let dir = Bundle.main.url(forResource: "Game", withExtension: nil) else {
            showFatal("包里没有 Game/ 目录。")
            return
        }
        do {
            let s = LocalHTTPServer(root: dir)
            let port = try s.start()
            server = s
            guard let url = URL(string: "http://127.0.0.1:\(port)/index.html") else {
                showFatal("本地地址拼装失败")
                return
            }
            webView.load(URLRequest(url: url))
        } catch {
            let file = dir.appendingPathComponent("index.html")
            webView.loadFileURL(file, allowingReadAccessTo: dir)
        }
    }

    private func showFatal(_ text: String) {
        let label = UILabel()
        label.numberOfLines = 0
        label.textAlignment = .center
        label.textColor = .white
        label.font = .systemFont(ofSize: 15, weight: .medium)
        label.text = text
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, multiplier: 0.86),
        ])
    }

    override var prefersStatusBarHidden: Bool { true }

    override var prefersHomeIndicatorAutoHidden: Bool { true }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }

    override var shouldAutorotate: Bool { true }

    deinit {
        server?.stop()
    }
}

extension GameViewController: WKNavigationDelegate {

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showFatal("页面加载失败：\(error.localizedDescription)")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        showFatal("页面加载失败：\(error.localizedDescription)")
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        if url.scheme == "http" || url.scheme == "https" {
            if url.host == "127.0.0.1" || url.host == "localhost" {
                decisionHandler(.allow)
            } else {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                decisionHandler(.cancel)
            }
            return
        }
        if url.isFileURL {
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)
    }
}
