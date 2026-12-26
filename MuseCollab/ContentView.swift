import SwiftUI
import WebKit

struct ContentView: View {
    @EnvironmentObject private var store: AccountStore
    @EnvironmentObject private var webViews: WebViewManager

    @State private var showingAddAccount = false
    @State private var showingSelfCheck = false
    @State private var renameTarget: Account?
    @State private var renameText = ""
    @State private var deleteTarget: Account?
    @State private var clearTarget: Account?
    /// 已打开过的账号才创建 WebView，避免一启动 10 个页面同时加载；
    /// 打开后保活，切换不重载。
    @State private var visitedIDs: Set<UUID> = []

    var body: some View {
        VStack(spacing: 0) {
            header
            if webViews.isLoading {
                ProgressView(value: min(max(webViews.progress, 0), 1))
                    .progressViewStyle(.linear)
            }
            webArea
            Divider()
            accountBar
        }
        .onAppear {
            if let selectedID = store.selectedID { visitedIDs.insert(selectedID) }
            webViews.activeAccountID = store.selectedID
        }
        .onChange(of: store.selectedID) { _, newValue in
            if let newValue { visitedIDs.insert(newValue) }
            webViews.activeAccountID = newValue
        }
        .sheet(isPresented: $showingAddAccount) {
            AddAccountView()
                .environmentObject(store)
        }
        .sheet(isPresented: $showingSelfCheck) {
            SelfCheckView()
        }
        .alert("改备注名", isPresented: renameBinding) {
            TextField("备注名", text: $renameText)
            Button("取消", role: .cancel) { renameTarget = nil }
            Button("保存") {
                if let renameTarget {
                    store.renameAccount(id: renameTarget.id, to: renameText)
                }
                renameTarget = nil
            }
        }
        .confirmationDialog(
            "删除这个账号位？",
            isPresented: deleteBinding,
            titleVisibility: .visible
        ) {
            Button("删除账号并清除其登录数据", role: .destructive) {
                if let deleteTarget {
                    webViews.deleteContainer(accountID: deleteTarget.id)
                    store.removeAccount(id: deleteTarget.id)
                }
                deleteTarget = nil
            }
            Button("取消", role: .cancel) { deleteTarget = nil }
        } message: {
            Text("该账号的独立容器会被一并删除，其他账号不受影响。")
        }
        .confirmationDialog(
            "清除这个账号的登录数据？",
            isPresented: clearBinding,
            titleVisibility: .visible
        ) {
            Button("清除并重新登录", role: .destructive) {
                if let clearTarget {
                    webViews.clearData(accountID: clearTarget.id) { _ in }
                }
                clearTarget = nil
            }
            Button("取消", role: .cancel) { clearTarget = nil }
        } message: {
            Text("只清当前账号的容器，等于退出登录；其他账号不受影响。")
        }
    }

    // MARK: - 顶部栏

    private var header: some View {
        HStack(spacing: 14) {
            Text(store.selectedAccount?.name ?? "多AI协作")
                .font(.headline)
                .lineLimit(1)
            Spacer()
            Button { webViews.goBack() } label: {
                Image(systemName: "chevron.left")
            }
            .accessibilityLabel("后退")
            Button { webViews.goForward() } label: {
                Image(systemName: "chevron.right")
            }
            .accessibilityLabel("前进")
            Button {
                if webViews.isLoading { webViews.stopLoading() } else { webViews.reload() }
            } label: {
                Image(systemName: webViews.isLoading ? "xmark" : "arrow.clockwise")
            }
            .accessibilityLabel(webViews.isLoading ? "停止" : "刷新")
            Button { webViews.goHome() } label: {
                Image(systemName: "house")
            }
            .accessibilityLabel("回到 muse.ai 首页")
            Menu {
                if let account = store.selectedAccount {
                    Button("改备注名") {
                        renameText = account.name
                        renameTarget = account
                    }
                    Button("清除登录数据") { clearTarget = account }
                    Button("删除账号位", role: .destructive) { deleteTarget = account }
                    Divider()
                }
                Button("容器隔离自检") { showingSelfCheck = true }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("更多")
        }
        .font(.body)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    // MARK: - 网页区

    @ViewBuilder
    private var webArea: some View {
        if store.accounts.isEmpty {
            emptyState
        } else {
            ZStack {
                ForEach(store.accounts.filter { visitedIDs.contains($0.id) }) { account in
                    WebViewRepresentable(webView: webViews.webView(for: account))
                        .opacity(account.id == store.selectedID ? 1 : 0)
                        .allowsHitTesting(account.id == store.selectedID)
                        .accessibilityHidden(account.id != store.selectedID)
                }
            }
            // generation 变化（清除数据后）强制重建 WebView 视图层级。
            .id(webViews.generation)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "person.2.circle")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
            Text("多AI协作平台")
                .font(.title2.bold())
            Text("添加账号位后直跳 muse.ai 登录。\n每个账号独立容器，登录态互不串。\n建议用邮箱验证码登录。")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("添加第一个账号") { showingAddAccount = true }
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    // MARK: - 底部账号栏

    private var accountBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(store.accounts) { account in
                    accountButton(account)
                }
                if store.canAddAccount {
                    Button { showingAddAccount = true } label: {
                        VStack(spacing: 4) {
                            Image(systemName: "plus.circle.fill")
                                .font(.title2)
                            Text("添加")
                                .font(.subheadline.bold())
                        }
                        .frame(minWidth: 72)
                        .padding(.vertical, 8)
                    }
                    .accessibilityLabel("添加账号")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(.bar)
    }

    private func accountButton(_ account: Account) -> some View {
        let selected = account.id == store.selectedID
        return Button {
            store.selectedID = account.id
        } label: {
            VStack(spacing: 4) {
                Text(account.avatarMark)
                    .font(.headline.bold())
                    .frame(width: 36, height: 36)
                    .background(selected ? Color.accentColor : Color.secondary.opacity(0.25))
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .clipShape(Circle())
                Text(account.name)
                    .font(.subheadline.bold())
                    .lineLimit(1)
            }
            .frame(minWidth: 72)
            .padding(.vertical, 8)
            .padding(.horizontal, 6)
            .background(selected ? Color.accentColor.opacity(0.14) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("改备注名") {
                renameText = account.name
                renameTarget = account
            }
            Button("清除登录数据") { clearTarget = account }
            Button("删除账号位", role: .destructive) { deleteTarget = account }
        }
    }

    // MARK: - 弹窗绑定

    private var renameBinding: Binding<Bool> {
        Binding(get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } })
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { deleteTarget != nil },
                set: { if !$0 { deleteTarget = nil } })
    }

    private var clearBinding: Binding<Bool> {
        Binding(get: { clearTarget != nil },
                set: { if !$0 { clearTarget = nil } })
    }
}

/// 把已存在的 WKWebView 实例放进 SwiftUI，不重建、不重载。
struct WebViewRepresentable: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

// MARK: - 添加账号

struct AddAccountView: View {
    @EnvironmentObject private var store: AccountStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("备注名") {
                    TextField(store.nextSuggestedName, text: $name)
                        .textInputAutocapitalization(.never)
                }
                Section {
                    Text("创建后直跳 muse.ai，未登录会进入登录页。建议使用邮箱验证码登录；Google 登录在内嵌网页中可能被 Google 拦截，如遇拦截请改用邮箱验证码。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Text("每个账号使用独立的持久化容器，Cookie 与登录态与其他账号互不串，关 App 再开仍保留。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("添加账号")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("创建并登录") {
                        store.addAccount(name: name.isEmpty ? store.nextSuggestedName : name)
                        dismiss()
                    }
                }
            }
            .onAppear { name = store.nextSuggestedName }
        }
    }
}

// MARK: - 隔离自检

struct SelfCheckView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var running = false
    @State private var report: IsolationSelfCheck.Report?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("用两个临时容器互写 Cookie 验证隔离，不碰真实账号数据，测完自动删除临时容器。")
                    .foregroundStyle(.secondary)
                if running {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在自检…")
                    }
                }
                if let report {
                    ForEach(Array(report.lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.callout)
                    }
                    Label(report.passed ? "隔离验证通过" : "隔离验证未通过",
                          systemImage: report.passed ? "checkmark.seal.fill" : "xmark.seal.fill")
                        .foregroundStyle(report.passed ? .green : .red)
                        .font(.headline)
                }
                Spacer()
                Button(running ? "自检中…" : "开始自检") {
                    running = true
                    report = nil
                    Task {
                        let result = await IsolationSelfCheck.run()
                        await MainActor.run {
                            report = result
                            running = false
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(running)
                .frame(maxWidth: .infinity)
            }
            .padding()
            .navigationTitle("容器隔离自检")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
