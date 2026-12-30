import Foundation
import Security

/// 将 Fish Audio API Key 保存在系统 Keychain，不写入 UserDefaults 或源码。
struct SpeechKeychain {
    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.maizedev.aireader.speech",
            kSecAttrAccount as String: "fish-audio-api-key",
        ]
    }

    private let update: (CFDictionary, CFDictionary) -> OSStatus
    private let add: (CFDictionary) -> OSStatus
    private let remove: (CFDictionary) -> OSStatus

    init(
        update: @escaping (CFDictionary, CFDictionary) -> OSStatus = SecItemUpdate,
        add: @escaping (CFDictionary) -> OSStatus = { SecItemAdd($0, nil) },
        remove: @escaping (CFDictionary) -> OSStatus = SecItemDelete
    ) {
        self.update = update
        self.add = add
        self.remove = remove
    }

    static func load() -> String? {
        var query = Self.query
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty else { return nil }
        return value
    }

    func save(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let data = Data(trimmed.utf8)
        let attributes = [kSecValueData as String: data]
        let status = update(Self.query as CFDictionary, attributes as CFDictionary)
        // 只在确实缺项时新增；替换失败不能先删旧值或重试覆盖并发写入。
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        var insert = Self.query
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return add(insert as CFDictionary) == errSecSuccess
    }

    func delete() -> Bool {
        let status = remove(Self.query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
