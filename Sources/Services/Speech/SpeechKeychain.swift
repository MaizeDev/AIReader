import Foundation
import LocalAuthentication
import Security

/// 将 Fish Audio API Key 保存在系统 Keychain，不写入 UserDefaults 或源码。
struct SpeechKeychain {
    enum Configuration: Equatable {
        case saved
        case debugDefault
        case missing
        case unavailable
    }

    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.maizedev.aireader.speech",
            kSecAttrAccount as String: "fish-audio-api-key",
        ]
    }

    private let update: (CFDictionary, CFDictionary) -> OSStatus
    private let add: (CFDictionary) -> OSStatus
    private let defaults: UserDefaults
    private let remove: (CFDictionary) -> OSStatus
    private let queryStatus: (CFDictionary) -> OSStatus
    private let configurationEnvironment: () -> [String: String]

    init(
        defaults: UserDefaults = .standard,
        update: @escaping (CFDictionary, CFDictionary) -> OSStatus = SecItemUpdate,
        add: @escaping (CFDictionary) -> OSStatus = { SecItemAdd($0, nil) },
        remove: @escaping (CFDictionary) -> OSStatus = SecItemDelete,
        queryStatus: @escaping (CFDictionary) -> OSStatus = { SecItemCopyMatching($0, nil) },
        configurationEnvironment: @escaping () -> [String: String] = { ProcessInfo.processInfo.environment }
    ) {
        self.defaults = defaults
        self.update = update
        self.add = add
        self.remove = remove
        self.queryStatus = queryStatus
        self.configurationEnvironment = configurationEnvironment
    }

    /// 只检查配置来源，不请求密钥或属性，也不允许弹出认证界面。
    func configuration() -> Configuration {
        var query = Self.query
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        let context = LAContext()
        context.interactionNotAllowed = true
        query[kSecUseAuthenticationContext as String] = context
        let status = queryStatus(query as CFDictionary)
        if status == errSecSuccess { return .saved }
        guard status == errSecItemNotFound else { return .unavailable }
        #if DEBUG
        if !defaults.bool(forKey: Self.disabledFlag),
           let key = configurationEnvironment()["AIREADER_FISH_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !key.isEmpty { return .debugDefault }
        #endif
        return .missing
    }

    static func load() -> String? {
        var query = Self.query
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        return resolve(status: status, data: item as? Data)
    }

    static func resolve(
        status: OSStatus, data: Data?,
        environment: @autoclosure () -> [String: String] = ProcessInfo.processInfo.environment,
        defaults: UserDefaults = .standard
    ) -> String? {
        #if DEBUG
        // 只在确实缺项时使用本地测试配置，设备锁定或查询失败时不能切换凭据。
        if status == errSecItemNotFound, !defaults.bool(forKey: disabledFlag),
           let key = environment()["AIREADER_FISH_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !key.isEmpty { return key }
        #endif
        guard status == errSecSuccess, let data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty else { return nil }
        return value
    }

    #if DEBUG
    private static let disabledFlag = "speech.debugDefaultDisabled"
    #endif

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
        guard status == errSecSuccess || status == errSecItemNotFound else { return false }
        #if DEBUG
        // 清除后即使再次从同一个 Scheme 启动，也不自动恢复测试 Key。
        defaults.set(true, forKey: Self.disabledFlag)
        #endif
        return true
    }
}
