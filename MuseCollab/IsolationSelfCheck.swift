import Foundation
import WebKit

/// 容器隔离自检：用两个临时 UUID 容器，
/// 在 A 写入 Cookie，验证 B 读不到、A 自己读得到，
/// 最后删除两个临时容器，不碰任何真实账号数据。
/// 既供 App 内一键自检，也供单元测试在模拟器里验证。
enum IsolationSelfCheck {
    struct Report {
        var passed: Bool
        var lines: [String]
    }

    /// WebKit 的 UI 进程 API 是 MainActor 隔离的，必须在主线程调用。
    @MainActor
    static func run() async -> Report {
        let idA = UUID()
        let idB = UUID()
        // 先在内层作用域完成验证，让两个 store 实例释放后再删容器，
        // 否则删除可能因实例仍存活而静默失败、留下孤儿容器。
        let report = await runProbe(idA: idA, idB: idB)
        WKWebsiteDataStore.remove(forIdentifier: idA) { _ in }
        WKWebsiteDataStore.remove(forIdentifier: idB) { _ in }
        return report
    }

    @MainActor
    private static func runProbe(idA: UUID, idB: UUID) async -> Report {
        var lines: [String] = []
        let cookieName = "musecollab_isolation_probe"
        let cookieValue = UUID().uuidString

        let storeA = WKWebsiteDataStore(forIdentifier: idA)
        let storeB = WKWebsiteDataStore(forIdentifier: idB)

        guard let cookie = HTTPCookie(properties: [
            .name: cookieName,
            .value: cookieValue,
            .domain: "example.com",
            .path: "/",
            .expires: Date().addingTimeInterval(3600)
        ]) else {
            return Report(passed: false, lines: ["无法构造测试 Cookie"])
        }

        await setCookie(cookie, in: storeA)
        lines.append("已向容器 A 写入测试 Cookie")

        let cookiesA = await allCookies(in: storeA)
        let cookiesB = await allCookies(in: storeB)

        let aHasIt = cookiesA.contains { $0.name == cookieName && $0.value == cookieValue }
        let bHasIt = cookiesB.contains { $0.name == cookieName }

        lines.append(aHasIt ? "容器 A 能读到自己的 Cookie ✓" : "容器 A 读不到自己的 Cookie ✗")
        lines.append(bHasIt ? "容器 B 读到了 A 的 Cookie（隔离失败）✗" : "容器 B 读不到 A 的 Cookie ✓")

        // 再反向验证一次：B 写入，A 不应看到。
        let cookieNameB = "musecollab_isolation_probe_b"
        if let cookieB = HTTPCookie(properties: [
            .name: cookieNameB,
            .value: cookieValue,
            .domain: "example.com",
            .path: "/",
            .expires: Date().addingTimeInterval(3600)
        ]) {
            await setCookie(cookieB, in: storeB)
            let cookiesAAfter = await allCookies(in: storeA)
            let aSeesB = cookiesAAfter.contains { $0.name == cookieNameB }
            lines.append(aSeesB ? "容器 A 读到了 B 的 Cookie（隔离失败）✗" : "容器 A 读不到 B 的 Cookie ✓")
            let passed = aHasIt && !bHasIt && !aSeesB
            lines.append(passed ? "结论：两个账号容器互相隔离" : "结论：隔离验证未通过")
            return Report(passed: passed, lines: lines)
        }

        return Report(passed: false, lines: lines + ["无法构造反向测试 Cookie"])
    }

    private static func setCookie(_ cookie: HTTPCookie, in store: WKWebsiteDataStore) async {
        await withCheckedContinuation { continuation in
            store.httpCookieStore.setCookie(cookie) {
                continuation.resume()
            }
        }
    }

    private static func allCookies(in store: WKWebsiteDataStore) async -> [HTTPCookie] {
        await withCheckedContinuation { continuation in
            store.httpCookieStore.getAllCookies { cookies in
                continuation.resume(returning: cookies)
            }
        }
    }
}
