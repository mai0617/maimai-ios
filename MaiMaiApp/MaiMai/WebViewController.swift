import UIKit
import WebKit

/// 麦麦 App 的壳：一个全屏 WKWebView + 下拉刷新 + 原生弹窗 + 外链跳转 + 文件下载
/// 前端（会员/免费大厅）和后台（管理面板）共用这一份代码，差异全部放在各自的 Info.plist：
///   MMHomeURL        首页地址（前台 https://mmgg.ct.ws/ ，后台 https://mmgg.ct.ws/admin.php）
///   MMPageZoom       页面缩放，后台 PC 布局建议 0.82
///   MMPullToRefresh  是否启用下拉刷新，后台建议 false（避免误触丢表单）
///   MMDarkStatusBar  状态栏字色是否用浅色，后台建议 true
final class WebViewController: UIViewController {

    // MARK: - 配置
    private let info = Bundle.main.infoDictionary ?? [:]

    private var homeURLString: String {
        (info["MMHomeURL"] as? String) ?? "https://mmgg.ct.ws/"
    }
    private var homeURL: URL {
        URL(string: homeURLString) ?? URL(string: "https://mmgg.ct.ws/")!
    }
    private var pageZoom: CGFloat {
        if let z = info["MMPageZoom"] as? NSNumber { return CGFloat(truncating: z) }
        return 1.0
    }
    private var pullToRefreshEnabled: Bool {
        (info["MMPullToRefresh"] as? Bool) ?? true
    }
    private var darkStatusBar: Bool {
        (info["MMDarkStatusBar"] as? Bool) ?? false
    }

    private var webView: WKWebView!
    private let progressBar = UIProgressView(progressViewStyle: .bar)
    private let errorBox = UIView()
    private let errorTitle = UILabel()
    private let errorDetail = UILabel()
    private let retryButton = UIButton(type: .system)

    private var progressObserver: NSKeyValueObservation?
    private var lastError: Error?
    fileprivate var pendingDownloadURL: URL?

    override var preferredStatusBarStyle: UIStatusBarStyle {
        darkStatusBar ? .lightContent : .darkContent
    }

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        setupWebView()
        setupProgressBar()
        setupErrorBox()
        load()
    }

    deinit {
        progressObserver?.invalidate()
    }

    // MARK: - 搭建

    private func setupWebView() {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()           // 持久 cookie：登录态重启不丢
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = true

        webView = WKWebView(frame: .zero, configuration: cfg)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true      // 左右滑返回
        webView.scrollView.contentInsetAdjustmentBehavior = .never  // 让网页自己用 env(safe-area-inset-*)
        webView.scrollView.keyboardDismissMode = .interactive
        webView.isOpaque = true
        webView.backgroundColor = .white
        webView.scrollView.backgroundColor = .white
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)

        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])

        if pullToRefreshEnabled {
            let rc = UIRefreshControl()
            rc.tintColor = UIColor(red: 0.42, green: 0.29, blue: 0.96, alpha: 1)
            rc.addTarget(self, action: #selector(onPullRefresh), for: .valueChanged)
            webView.scrollView.refreshControl = rc
        }

        if pageZoom != 1.0 {
            webView.pageZoom = pageZoom
        }

        progressObserver = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
            guard let self else { return }
            let p = Float(webView.estimatedProgress)
            self.progressBar.setProgress(p, animated: true)
            self.progressBar.isHidden = p >= 0.999
        }

        if #available(iOS 16.4, *) {
            webView.isInspectable = true      // 方便在 Mac 上用 Safari 调试
        }
    }

    private func setupProgressBar() {
        progressBar.progressTintColor = UIColor(red: 0.42, green: 0.29, blue: 0.96, alpha: 1)
        progressBar.trackTintColor = .clear
        progressBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(progressBar)
        NSLayoutConstraint.activate([
            progressBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressBar.heightAnchor.constraint(equalToConstant: 2.5)
        ])
        progressBar.isHidden = true
    }

    private func setupErrorBox() {
        errorBox.backgroundColor = .white
        errorBox.translatesAutoresizingMaskIntoConstraints = false
        errorBox.isHidden = true
        view.addSubview(errorBox)

        let icon = UIImageView(image: UIImage(systemName: "wifi.exclamationmark"))
        icon.tintColor = UIColor(white: 0.62, alpha: 1)
        icon.contentMode = .scaleAspectFit
        icon.translatesAutoresizingMaskIntoConstraints = false

        errorTitle.text = "网络连接不上"
        errorTitle.font = .systemFont(ofSize: 17, weight: .bold)
        errorTitle.textColor = UIColor(white: 0.13, alpha: 1)
        errorTitle.textAlignment = .center
        errorTitle.translatesAutoresizingMaskIntoConstraints = false

        errorDetail.text = "检查一下手机网络，或稍后重试"
        errorDetail.font = .systemFont(ofSize: 13, weight: .regular)
        errorDetail.textColor = UIColor(white: 0.55, alpha: 1)
        errorDetail.textAlignment = .center
        errorDetail.numberOfLines = 0
        errorDetail.translatesAutoresizingMaskIntoConstraints = false

        retryButton.setTitle("重新加载", for: .normal)
        retryButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
        retryButton.setTitleColor(.white, for: .normal)
        retryButton.backgroundColor = UIColor(red: 0.42, green: 0.29, blue: 0.96, alpha: 1)
        retryButton.layer.cornerRadius = 21
        retryButton.translatesAutoresizingMaskIntoConstraints = false
        retryButton.addTarget(self, action: #selector(onRetry), for: .touchUpInside)

        [icon, errorTitle, errorDetail, retryButton].forEach { errorBox.addSubview($0) }

        NSLayoutConstraint.activate([
            errorBox.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorBox.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            errorBox.topAnchor.constraint(equalTo: view.topAnchor),
            errorBox.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            icon.centerXAnchor.constraint(equalTo: errorBox.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: errorBox.centerYAnchor, constant: -80),
            icon.widthAnchor.constraint(equalToConstant: 52),
            icon.heightAnchor.constraint(equalToConstant: 52),

            errorTitle.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 18),
            errorTitle.centerXAnchor.constraint(equalTo: errorBox.centerXAnchor),

            errorDetail.topAnchor.constraint(equalTo: errorTitle.bottomAnchor, constant: 8),
            errorDetail.leadingAnchor.constraint(equalTo: errorBox.leadingAnchor, constant: 40),
            errorDetail.trailingAnchor.constraint(equalTo: errorBox.trailingAnchor, constant: -40),

            retryButton.topAnchor.constraint(equalTo: errorDetail.bottomAnchor, constant: 26),
            retryButton.centerXAnchor.constraint(equalTo: errorBox.centerXAnchor),
            retryButton.widthAnchor.constraint(equalToConstant: 132),
            retryButton.heightAnchor.constraint(equalToConstant: 42)
        ])
    }

    // MARK: - 加载

    private func load() {
        errorBox.isHidden = true
        var req = URLRequest(url: homeURL)
        req.cachePolicy = .useProtocolCachePolicy
        req.timeoutInterval = 20
        webView.load(req)
    }

    @objc private func onRetry() {
        load()
    }

    @objc private func onPullRefresh() {
        webView.reload()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.webView.scrollView.refreshControl?.endRefreshing()
        }
    }

    private func showError(_ error: Error) {
        lastError = error
        errorDetail.text = "检查一下手机网络，或稍后重试\n(\(error.localizedDescription))"
        errorBox.isHidden = false
        progressBar.isHidden = true
        webView.scrollView.refreshControl?.endRefreshing()
    }

    private func openExternally(_ url: URL) {
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    private func isInternal(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), let home = homeURL.host?.lowercased() else { return false }
        return host == home || host.hasSuffix("." + home) || host == "www." + home
    }
}

// MARK: - 导航

extension WebViewController: WKNavigationDelegate {

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let scheme = (url.scheme ?? "").lowercased()

        if scheme == "http" || scheme == "https" {
            // 从页面里点出去的外站链接交给 Safari，站内链接留在 App 里
            if navigationAction.navigationType == .linkActivated && !isInternal(url) {
                openExternally(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
            return
        }

        // tel: mailto: weixin: alipays: itms-apps: 等交给系统
        if ["tel", "mailto", "sms", "weixin", "wechat", "alipay", "alipays", "itms-apps", "itms"].contains(scheme) {
            openExternally(url)
        }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        // zip / apk / 其它网页显示不了的文件 → 走下载（本工程最低 iOS 15，下载 API 可直接用）
        if !navigationResponse.canShowMIMEType {
            decisionHandler(.download)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        errorBox.isHidden = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        errorBox.isHidden = true
        progressBar.isHidden = true
        webView.scrollView.refreshControl?.endRefreshing()
        if pageZoom != 1.0 { webView.pageZoom = pageZoom }   // 每次加载后重申一次，防止被页面重置
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        showError(error)
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        showError(error)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }
}

// MARK: - 原生弹窗（站点里的 alert / confirm / prompt 必须实现，否则点了没反应）

extension WebViewController: WKUIDelegate {

    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
        present(alert, animated: true)
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        alert.addTextField { tf in tf.text = defaultText }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
            completionHandler(alert.textFields?.first?.text)
        })
        present(alert, animated: true)
    }

    // target="_blank" / window.open
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            if isInternal(url) {
                webView.load(URLRequest(url: url))
            } else {
                openExternally(url)
            }
        }
        return nil
    }
}

// MARK: - 文件下载

extension WebViewController: WKDownloadDelegate {

    func download(_ download: WKDownload,
                  decideDestinationUsing response: URLResponse,
                  suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let dir = FileManager.default.temporaryDirectory
        let dest = dir.appendingPathComponent(suggestedFilename)
        try? FileManager.default.removeItem(at: dest)
        pendingDownloadURL = dest
        completionHandler(dest)
    }

    func downloadDidFinish(_ download: WKDownload) {
        // 下载完成后弹出系统分享面板，可存到「文件」或转发
        guard let file = pendingDownloadURL, FileManager.default.fileExists(atPath: file.path) else { return }
        let share = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        share.popoverPresentationController?.sourceView = view
        present(share, animated: true)
        pendingDownloadURL = nil
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        let alert = UIAlertController(title: "下载失败", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }
}
