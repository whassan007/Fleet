import Foundation
#if canImport(Security)
import Security
#endif

/// Secrets live only here: the macOS Keychain in production, memory in tests.
/// Resource metadata stores only the `credentialRef` account name.
public protocol CredentialVault: Sendable {
    func read(_ ref: String) -> String?
    func write(_ secret: String, ref: String) -> Result<Void, ResourceError>
    func delete(_ ref: String)
}

public final class InMemoryCredentialVault: CredentialVault, @unchecked Sendable {
    private var items: [String: String] = [:]
    private let lock = NSLock()
    public init() {}
    public func read(_ ref: String) -> String? { lock.withLock { items[ref] } }
    public func write(_ secret: String, ref: String) -> Result<Void, ResourceError> { lock.withLock { items[ref] = secret }; return .success(()) }
    public func delete(_ ref: String) { _ = lock.withLock { items.removeValue(forKey: ref) } }
}

#if canImport(Security)
public struct KeychainCredentialVault: CredentialVault {
    public let service: String
    public init(service: String = "dev.fleet.resources") { self.service = service }

    private func base(_ ref: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: ref]
    }

    public func read(_ ref: String) -> String? {
        var q = base(ref)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func write(_ secret: String, ref: String) -> Result<Void, ResourceError> {
        let data = Data(secret.utf8)
        let update = [kSecValueData as String: data] as CFDictionary
        var status = SecItemUpdate(base(ref) as CFDictionary, update)
        if status == errSecItemNotFound {
            var add = base(ref)
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            status = SecItemAdd(add as CFDictionary, nil)
        }
        return status == errSecSuccess ? .success(()) : .failure(ResourceError(.unknown, "Keychain write failed (OSStatus \(status))"))
    }

    public func delete(_ ref: String) { SecItemDelete(base(ref) as CFDictionary) }
}
#endif
