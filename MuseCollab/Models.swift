import Foundation

/// 一个本地账号位。`id` 同时用作 WKWebsiteDataStore 的容器标识，
/// 因此必须稳定不变：id 不变，Cookie / 登录态容器就不变。
struct Account: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var createdAt: Date

    init(id: UUID = UUID(), name: String, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
    }

    /// 账号栏头像里显示的短标记：取备注名最后一个字符（如「成员A」->「A」）。
    var avatarMark: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last else { return "?" }
        return String(last)
    }
}
