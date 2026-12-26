import Foundation
import UIKit
import WebKit

/// 管理每个账号的 WKWebView。
///
/// 隔离核心：每个账号的 WebView 在创建时绑定
/// `WKWebsiteDataStore(forIdentifier: account.id)`，
/// 这是 iOS 17+ 的独立持久化容器，Cookie / 站点数据按账号互不串，
/// 关 App 再开登录态仍在。
///
/// 本次运行内 WebView 实例保活：切换账号只是显隐，不重载页面。
/// iOS 不允许后台保活，所以非当前账号的页面不会在后台刷新，
/// 额度 / 新消息在切回或打开时刷新，这是预期行为。
final class WebViewManager: NSObject, ObservableObject {
    static let homeURL = URL(string: "https://muse.ai/")!

    @Published private(set) var isLoading = false
    @Published private(set) var progress: Double = 0
    /// 清除数据 / 删除账号后递增，驱动界面重建对应 WebView。
    @Published private(set) var generation = 0

    private var webViews: [UUID: WKWebView] = [:]
    private var progressObservations: [UUID: NSKeyValueObservation] = [:]
    /// 正在清除数据的账号：清除完成前不重建其真实容器 WebView。
    private var clearingIDs: Set<UUID> = []
    /// 当前显示的账号，用于把加载状态只反映到当前页。
    /// 切换时立即同步新页面的加载状态，避免进度条残留上一账号的状态。
    var activeAccountID: UUID? {
        didSet {
            if let activeAccountID, let webView = webViews[activeAccountID] {
                isLoading = webView.isLoading
                progress = webView.estimatedProgress
            } else {
                isLoading = false
                progress = 0
            }
        }
    }

    func webView(for account: Account) -> WKWebView {
        if clearingIDs.contains(account.id) {
            // 清除进行中：给一个不绑定任何容器的临时空白页，
            // 避免旧容器在删除前被重新打开、把登录态写回去。
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            return WKWebView(frame: .zero, configuration: configuration)
        }
        if let existing = webViews[account.id] {
            return existing
        }

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = WKWebsiteDataStore(forIdentifier: account.id)
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        // 让网页自己处理安全区，避免底部账号栏遮挡输入框时布局错位。
        webView.scrollView.contentInsetAdjustmentBehavior = .never

        webViews[account.id] = webView
        progressObservations[account.id] = webView.observe(\.estimatedProgress) { [weak self] view, _ in
            guard let self, self.activeAccountID == account.id else { return }
            DispatchQueue.main.async {
                self.progress = view.estimatedProgress
                self.isLoading = view.isLoading
            }
        }

        // 添加账号 / 首次打开直跳 muse.ai，未登录时官网自然进入登录页。
        webView.load(URLRequest(url: Self.homeURL))
        return webView
    }

    // MARK: - 当前页操作

    private func activeWebView() -> WKWebView? {
        guard let activeAccountID else { return nil }
        return webViews[activeAccountID]
    }

    func goBack() { activeWebView()?.goBack() }
    func goForward() { activeWebView()?.goForward() }
    func reload() { activeWebView()?.reload() }
    func goHome() { activeWebView()?.load(URLRequest(url: Self.homeURL)) }
    func stopLoading() { activeWebView()?.stopLoading() }

    var canGoBack: Bool { activeWebView()?.canGoBack ?? false }
    var canGoForward: Bool { activeWebView()?.canGoForward ?? false }

    // MARK: - 数据清除

    /// 丢弃内存中的 WebView 实例（不删容器数据）。
    func discardWebView(accountID: UUID) {
        progressObservations[accountID]?.invalidate()
        progressObservations[accountID] = nil
        webViews[accountID]?.stopLoading()
        webViews[accountID] = nil
    }

    /// 清除某个账号容器的全部站点数据（等于退出登录），
    /// 完成后界面会为该账号重建一个干净的 WebView 并回到首页。
    /// 顺序很关键：先把旧 WebView 从界面层级拆掉并等它释放，
    /// 再删容器，否则旧页面可能把 Cookie 写回新容器、清了个寂寞。
    func clearData(accountID: UUID, completion: @escaping (Bool) -> Void) {
        clearingIDs.insert(accountID)
        discardWebView(accountID: accountID)
        generation += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            WKWebsiteDataStore.remove(forIdentifier: accountID) { error in
                DispatchQueue.main.async {
                    self?.clearingIDs.remove(accountID)
                    self?.generation += 1
                    completion(error == nil)
                }
            }
        }
    }

    /// 删除账号时调用：先拆掉 WebView，再删除其持久化容器。
    func deleteContainer(accountID: UUID) {
        clearingIDs.insert(accountID)
        discardWebView(accountID: accountID)
        generation += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            WKWebsiteDataStore.remove(forIdentifier: accountID) { _ in
                DispatchQueue.main.async {
                    self?.clearingIDs.remove(accountID)
                }
            }
        }
    }
}

extension WebViewManager: WKNavigationDelegate {
    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url,
              let scheme = url.scheme?.lowercased() else {
            decisionHandler(.allow)
            return
        }
        // http/https/about/blob/data 在容器内打开
        // （登录跳转链需要留在同一容器里，blob 是页面内预览/生成文件）；
        // tel/mailto 等交给系统。
        if ["http", "https", "about", "blob", "data"].contains(scheme) {
            decisionHandler(.allow)
        } else {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        updateLoadingState(from: webView)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        updateLoadingState(from: webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        updateLoadingState(from: webView)
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        updateLoadingState(from: webView)
    }

    private func updateLoadingState(from webView: WKWebView) {
        guard let activeAccountID, webViews[activeAccountID] === webView else { return }
        DispatchQueue.main.async {
            self.isLoading = webView.isLoading
            self.progress = webView.estimatedProgress
        }
    }
}

extension WebViewManager: WKUIDelegate {
    /// target=_blank / window.open：在当前容器内打开，避免跳出 App 丢登录态。
    func webView(_ webView: WKWebView,
                 createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction,
                 windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }

    /// 语音输入 / 拍照需要摄像头麦克风：交给系统 TCC 弹窗决定，
    /// Info.plist 已声明用途说明，不会因缺说明崩溃。
    func webView(_ webView: WKWebView,
                 requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.prompt)
    }

    // JS 对话框：不实现的话 alert 无声、confirm 恒为 false，页面流程会 silently 出错。
    func webView(_ webView: WKWebView,
                 runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler() })
        present(alert, from: webView) { completionHandler() }
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "好", style: .default) { _ in completionHandler(true) })
        present(alert, from: webView) { completionHandler(false) }
    }

    func webView(_ webView: WKWebView,
                 runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "好", style: .default) { _ in
            completionHandler(alert.textFields?.first?.text)
        })
        present(alert, from: webView) { completionHandler(nil) }
    }

    private func present(_ alert: UIAlertController, from webView: WKWebView, fallback: @escaping () -> Void) {
        guard let presenter = webView.window?.rootViewController else {
            fallback()
            return
        }
        var top = presenter
        while let presented = top.presentedViewController {
            top = presented
        }
        top.present(alert, animated: true)
    }
}
