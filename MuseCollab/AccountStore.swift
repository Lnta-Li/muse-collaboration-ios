import Foundation

/// 账号列表的本地持久化。只保存备注名和容器 UUID，
/// 不保存任何邮箱、密码或登录数据——登录态只存在各账号自己的
/// WKWebsiteDataStore 容器里，由系统管理。
final class AccountStore: ObservableObject {
    @Published private(set) var accounts: [Account] = []
    @Published var selectedID: UUID? {
        didSet { persistSelection() }
    }

    /// 与桌面版一致，最多 10 个本地账号位。
    static let maxAccounts = 10

    private let defaults: UserDefaults
    private let accountsKey = "musecollab.accounts.v1"
    private let selectedKey = "musecollab.selectedAccountID.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: accountsKey),
           let decoded = try? JSONDecoder().decode([Account].self, from: data) {
            accounts = decoded
        }
        if let raw = defaults.string(forKey: selectedKey),
           let uuid = UUID(uuidString: raw),
           accounts.contains(where: { $0.id == uuid }) {
            selectedID = uuid
        } else {
            selectedID = accounts.first?.id
        }
    }

    var selectedAccount: Account? {
        accounts.first(where: { $0.id == selectedID })
    }

    var canAddAccount: Bool {
        accounts.count < Self.maxAccounts
    }

    /// 下一个未被占用的「成员X」建议名。
    var nextSuggestedName: String {
        let used = Set(accounts.map { $0.name })
        for letter in "ABCDEFGHIJKLMNOPQRSTUVWXYZ" {
            let candidate = "成员\(letter)"
            if !used.contains(candidate) { return candidate }
        }
        return "成员\(accounts.count + 1)"
    }

    @discardableResult
    func addAccount(name: String) -> Account? {
        guard canAddAccount else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let account = Account(name: trimmed.isEmpty ? nextSuggestedName : trimmed)
        accounts.append(account)
        selectedID = account.id
        persistAccounts()
        return account
    }

    func renameAccount(id: UUID, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[index].name = trimmed
        persistAccounts()
    }

    func removeAccount(id: UUID) {
        accounts.removeAll(where: { $0.id == id })
        if selectedID == id {
            selectedID = accounts.first?.id
        }
        persistAccounts()
    }

    private func persistAccounts() {
        if let data = try? JSONEncoder().encode(accounts) {
            defaults.set(data, forKey: accountsKey)
        }
    }

    private func persistSelection() {
        if let selectedID {
            defaults.set(selectedID.uuidString, forKey: selectedKey)
        } else {
            defaults.removeObject(forKey: selectedKey)
        }
    }
}
