import AVFoundation
import UIKit
import WebKit

/// 游戏主界面：一块全屏 WKWebView + 本地回环服务。
///
/// 竖屏/横屏都放开（游戏 1.4.1 起竖屏 HUD 已单独适配），
/// 状态栏与 Home 指示条隐藏，滚动回弹/双指缩放关掉，避免手指一划整页跟着动。
final class GameViewController: UIViewController {

    private var webView: WKWebView!
    private var server: LocalHTTPServer?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        // 掌机手感：.ambient 尊重静音键，也不打断玩家正在听的歌。
        try? AVAudioSession.sharedInstance().setCategory(.ambient, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        // 显式使用持久化数据仓：存档（localStorage）必须落在 app 容器里，
        // 不能因为某次初始化误用 .nonPersistent() 而变成“本次启动有效”。
        config.websiteDataStore = .default()
        if #available(iOS 14.0, *) {
            config.defaultWebpagePreferences.allowsContentJavaScript = true
            config.defaultWebpagePreferences.preferredContentMode = .mobile
        } else {
            // iOS 13 只有老开关；14 起这两个 API 换成 defaultWebpagePreferences。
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
            showFatal("包里没有 Game/ 目录。\n\n先在电脑上跑：\npython tools/make_ios_shell.py\n再把 index.html 重新打进包里。")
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
            // 不能降级成 file://：file:// 在 WKWebView 里是不透明源，
            // localStorage 会失效，表现就是“一退出存档全没”。
            // 端口被占用时宁可明确报错，也不能悄悄换源。
            showFatal("本地存档服务启动失败。\n\n端口 \(LocalHTTPServer.fixedPort) 可能被占用。\n请关闭其他正在运行的 PokemonWorld 实例，或重启设备后再打开。\n\n（不会改用 file://，否则存档会再次丢失。）")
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

    // MARK: - 全屏取向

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

    /// 壳里只跑本地这一页：外链一律不开（游戏没有联网内容，防止误触跳走）。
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
