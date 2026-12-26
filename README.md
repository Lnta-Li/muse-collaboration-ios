# 多AI协作平台 · iOS 版（MuseCollab）

桌面版（Electron）的 iOS 壳：SwiftUI + WKWebView 重写，
核心是多账号隔离登录态。iOS 17+。

## 功能

- **多账号隔离**：每个账号位绑定一个稳定 UUID，对应
  `WKWebsiteDataStore(forIdentifier:)` 独立持久化容器，
  Cookie / 站点数据互不串，关 App 再开登录态保留。最多 10 个账号位。
- **底部账号栏**：备注名大字切换（如成员A / 成员B / 成员C），
  已打开的账号页面在本次运行内保活，切换不重载。
- **添加账号**：直跳 muse.ai，未登录进入官网登录页。
  建议用**邮箱验证码**登录；Google 登录在内嵌网页中可能被 Google
  拦截，如遇拦截改用邮箱验证码（不做绕过）。
- **账号管理**：改备注名、清除单个账号登录数据（只清该容器）、
  删除账号位（同时删除其容器），长按底部账号或点右上角菜单。
- **容器隔离自检**：右上角菜单里一键用两个临时容器互写 Cookie
  验证隔离，不碰真实账号，测完自动删除临时容器。

## 已知打折（iOS 限制，预期内）

- 无后台保活：非当前账号页面不在后台刷新，额度 / 新消息
  切回或打开 App 时刷新。
- 无桌面版的协作中心额度卡片、未读角标、本地密码箱；
  登录凭据不由 App 保存，只由各账号容器保存登录态。
- 网页文件下载未做原生保存（原型阶段），导出类文件建议在
  桌面版或 Safari 处理；语音输入/拍照走系统权限弹窗。

## 数据与隐私

- App 只在本机保存备注名和容器 UUID（UserDefaults）。
- 代码与仓库不含任何真实账号邮箱、密码、Cookie 或登录数据。
- 登录走 Muse 官方页面，不绕过验证码、二次验证或官方限制。
- 与 Meta / Muse 官方无关。

## 构建（无 Mac / 无开发者账号路线）

构建走 GitHub Actions 的 macOS 云构建机，产物是**无签名 IPA**，
再用免费 Apple ID 通过 SideStore / AltStore 重签侧载（7 天续签）。

1. 把本目录内容放到一个 GitHub 仓库根目录
   （`.github/workflows/build-ipa.yml` 随之就位）。
   若放在子目录，把 workflow 里的 `PROJECT_DIR` 改为该子目录，
   并把 workflow 文件移到仓库根目录 `.github/workflows/`。
2. 在仓库 Actions 页手动运行 **Build IPA**（或 push 到 main）。
3. 构建先在模拟器跑单元测试（含两容器隔离验证），
   再打包 IPA，在运行结果页下载 artifact
   `MuseCollab-unsigned-ipa`。
4. 按《侧载说明.md》安装与续签。

有 Mac 时也可以直接用 Xcode 打开 `MuseCollab.xcodeproj` 运行。

## 目录结构

- `MuseCollab/` — App 源码（SwiftUI 界面、账号存储、WebView 管理、隔离自检）
- `MuseCollabTests/` — 单元测试（容器隔离、账号持久化）
- `MuseCollab.xcodeproj` — Xcode 工程（共享 scheme：MuseCollab）
- `.github/workflows/build-ipa.yml` — 云构建 + IPA 打包
- `侧载说明.md` — SideStore / AltStore 安装与 7 天续签说明
