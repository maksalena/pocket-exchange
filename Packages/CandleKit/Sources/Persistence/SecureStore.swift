import Foundation
import Security

/// Small secret storage (PIN hash, salt, lockout state).
public protocol SecureStore: Sendable {
    func data(for key: String) throws -> Data?
    func set(_ data: Data, for key: String) throws
    func remove(_ key: String) throws
}

public enum SecureStoreError: Error, Equatable {
    case unexpectedStatus(OSStatus)
}

/// Keychain-backed store. Items are device-only and unavailable while the device is locked.
public final class KeychainStore: SecureStore {
    private let service: String

    public init(service: String = "com.maksimova.candle.app.secure") {
        self.service = service
    }

    private func query(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }

    public func data(for key: String) throws -> Data? {
        var query = query(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess: return result as? Data
        case errSecItemNotFound: return nil
        default: throw SecureStoreError.unexpectedStatus(status)
        }
    }

    public func set(_ data: Data, for key: String) throws {
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(query(key) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query(key)
            attributes.forEach { insert[$0.key] = $0.value }
            status = SecItemAdd(insert as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw SecureStoreError.unexpectedStatus(status) }
    }

    public func remove(_ key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SecureStoreError.unexpectedStatus(status) }
    }
}

/// In-memory store for tests and UI-test mode.
public final class InMemorySecureStore: SecureStore, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Data] = [:]

    public init(_ initial: [String: Data] = [:]) {
        storage = initial
    }

    public func data(for key: String) throws -> Data? { lock.withLock { storage[key] } }
    public func set(_ data: Data, for key: String) throws { lock.withLock { storage[key] = data } }
    public func remove(_ key: String) throws { lock.withLock { _ = storage.removeValue(forKey: key) } }
}
