import XCTest
@testable import MuseCollab

final class MuseCollabTests: XCTestCase {

    /// 核心验证：两个账号容器 Cookie 互不串。
    func testWebsiteDataStoreIsolation() async {
        let report = await IsolationSelfCheck.run()
        XCTAssertTrue(report.passed, report.lines.joined(separator: "\n"))
    }

    func testSuggestedNamesSkipUsedLetters() {
        let suite = "musecollab.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = AccountStore(defaults: defaults)
        XCTAssertEqual(store.nextSuggestedName, "成员A")
        store.addAccount(name: "成员A")
        store.addAccount(name: "成员C")
        XCTAssertEqual(store.nextSuggestedName, "成员B")
        XCTAssertEqual(store.accounts.count, 2)
        XCTAssertEqual(store.selectedAccount?.name, "成员C")
    }

    func testAccountsPersistAcrossStoreInstances() {
        let suite = "musecollab.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = AccountStore(defaults: defaults)
        let created = first.addAccount(name: "成员A")
        XCTAssertNotNil(created)

        // 新实例应读回同一账号，且容器 UUID 不变（登录态容器不变）。
        let second = AccountStore(defaults: defaults)
        XCTAssertEqual(second.accounts.count, 1)
        XCTAssertEqual(second.accounts.first?.id, created?.id)
        XCTAssertEqual(second.selectedID, created?.id)
    }
}
