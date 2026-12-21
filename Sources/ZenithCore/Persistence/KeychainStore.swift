import Foundation
#if canImport(Security)
import Security
#endif

/// Secure credential store for Google SAPISID/cookies, Last.fm session, Discord RPC, and AI API keys.
public actor KeychainStore {
    public static let shared = KeychainStore()
    private let service: String
    private var memoryFallback: [String: Data] = [:]

    public init(service: String = "com.music.zenith.ios") {
        self.service = service
    }

    public func setString(_ value: String, forKey key: String) {
        guard let data = value.data(using: .utf8) else { return }
        setData(data, forKey: key)
    }

    public func getString(forKey key: String) -> String? {
        guard let data = getData(forKey: key) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func setData(_ data: Data, forKey key: String) {
        #if canImport(Security) && (os(iOS) || os(macOS))
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        if status != errSecSuccess {
            memoryFallback[key] = data
        }
        #else
        memoryFallback[key] = data
        #endif
    }

    public func getData(forKey key: String) -> Data? {
        #if canImport(Security) && (os(iOS) || os(macOS))
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data {
            return data
        }
        #endif
        return memoryFallback[key]
    }

    public func removeValue(forKey key: String) {
        memoryFallback.removeValue(forKey: key)
        #if canImport(Security) && (os(iOS) || os(macOS))
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
        #endif
    }
}
