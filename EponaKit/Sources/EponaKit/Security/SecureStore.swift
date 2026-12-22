import Foundation
#if canImport(Security)
import Security
#endif

/// The only place the app persists anything sensitive: the session cookie, the POS worker token,
/// the offline queue's key. Backed by the Keychain on device, by memory in tests.
public protocol SecureStore: Sendable {
    func data(for key: String) -> Data?
    func set(_ data: Data, for key: String)
    func remove(_ key: String)
    /// Everything this app stored (sign-out).
    func removeAll()
}

public enum SecureKey {
    public static let sessionCookie = "session.cookie"
    public static let posWorker = "pos.worker"
    public static let queueKey = "offline.queue.key"
    public static let device = "pos.device"
    /// `UnsentOwner`: whose writes stayed after a 401.
    public static let unsentOwner = "offline.queue.owner"
}

public final class MemorySecureStore: SecureStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]

    public init() {}

    public func data(for key: String) -> Data? {
        lock.withLock { values[key] }
    }

    public func set(_ data: Data, for key: String) {
        lock.withLock { values[key] = data }
    }

    public func remove(_ key: String) {
        _ = lock.withLock { values.removeValue(forKey: key) }
    }

    public func removeAll() {
        lock.withLock { values.removeAll() }
    }
}

#if canImport(Security)
/// Generic-password items under one service, readable only on this device after the first
/// unlock (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`), never synced to iCloud.
public struct KeychainStore: SecureStore {
    public let service: String

    public init(service: String = "com.eponaapp.business") {
        self.service = service
    }

    private func base(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }

    public func data(for key: String) -> Data? {
        var query = base(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    public func set(_ data: Data, for key: String) {
        let query = base(key)
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecAttrSynchronizable as String: false,
        ]
        let status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add.merge(attrs) { $1 }
            _ = SecItemAdd(add as CFDictionary, nil)
        }
    }

    public func remove(_ key: String) {
        _ = SecItemDelete(base(key) as CFDictionary)
    }

    public func removeAll() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        _ = SecItemDelete(query as CFDictionary)
    }
}
#endif
