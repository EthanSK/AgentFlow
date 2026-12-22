import Foundation
import Security
import os

/// Local macOS login Keychain. The distributed Developer ID app and the
/// companion tools do not share a data-protection access group. Do not add
/// sync, a shared ACL, or a preferences write path for LOCAL_BUILD.
struct ProviderKeychain {
    enum Read: Equatable {
        case found(Data), absent, unavailable
    }
    var read: (String) -> Read
    var add: (String, Data) -> Bool
    var update: (String, Data) -> Bool
    var remove: (String) -> Bool

    static func login(service: String) -> Self {
        func query(_ account: String) -> [String: Any] {
            [kSecClass as String: kSecClassGenericPassword,
             kSecAttrService as String: service, kSecAttrAccount as String: account]
        }
        return Self(read: { account in
            var item = query(account)
            item[kSecReturnData as String] = true
            item[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: CFTypeRef?
            switch SecItemCopyMatching(item as CFDictionary, &result) {
            case errSecSuccess:
                guard let data = result as? Data else { return .unavailable }
                return .found(data)
            case errSecItemNotFound: return .absent
            default: return .unavailable
            }
        }, add: { account, data in
            var item = query(account)
            item[kSecValueData as String] = data
            return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
        }, update: { account, data in
            let attributes = [kSecValueData as String: data]
            return SecItemUpdate(query(account) as CFDictionary, attributes as CFDictionary) == errSecSuccess
        }, remove: { account in
            let status = SecItemDelete(query(account) as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        })
    }
}

final class KeychainService {
    private static let service = "com.ethansk.VoiceInkPlusPlus"
    static let shared: KeychainService = {
        #if DEBUG
        // Do not touch a developer's credentials when the app is an XCTest host.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil ||
            NSClassFromString("XCTestCase") != nil {
            var items: [String: Data] = [:]
            let store = ProviderKeychain(read: { items[$0].map(ProviderKeychain.Read.found) ?? .absent },
                add: { items[$0] = $1; return true }, update: { items[$0] = $1; return true },
                remove: { items[$0] = nil; return true })
            return KeychainService(store: store, defaults: nil)
        }
        #endif
        let local = KeychainService(store: .login(service: service), defaults: .standard)
        let result = local.migrate(domain: Bundle.main.bundleIdentifier)
        if result.checked > 0 {
            // Counts only. Never log account names, provider values or fingerprints.
            let log = Logger(subsystem: service, category: "KeychainService")
            log.notice("Provider migration checked=\(result.checked, privacy: .public) verified=\(result.verified, privacy: .public) reopened=\(result.reopened, privacy: .public) pending=\(result.checked - result.verified, privacy: .public)")
        }
        return local
    }()

    private let store: ProviderKeychain
    private let defaults: UserDefaults?
    private let prefix = "LocalKeychain_"
    private let lock = NSRecursiveLock()

    init(store: ProviderKeychain, defaults: UserDefaults?) {
        self.store = store
        self.defaults = defaults
    }

    private func legacy(_ account: String) -> Data? {
        let value = defaults?.object(forKey: prefix + account)
        if let string = value as? String { return Data(string.utf8) }
        return value as? Data
    }

    /// An interrupted upgrade may leave both copies. Only identical bytes allow
    /// removal. If a different item already exists, leave both intact and
    /// continue using the previously configured value until the conflict is resolved.
    private func move(_ account: String, old: Data) -> Bool {
        guard let defaults, !old.isEmpty, String(data: old, encoding: .utf8) != nil else { return false }
        switch store.read(account) {
        case .absent: guard store.add(account, old) else { return false }
        case .found(let existing): guard existing == old else { return false }
        case .unavailable: return false
        }
        guard store.read(account) == .found(old), legacy(account) == old else { return false }
        defaults.removeObject(forKey: prefix + account)
        return defaults.object(forKey: prefix + account) == nil
    }

    @discardableResult
    func migrate(domain: String? = nil) -> (checked: Int, verified: Int, reopened: Int) {
        lock.lock()
        defer { lock.unlock() }
        var checked = 0, verified = 0, reopened = 0
        // Includes providers that are currently disabled and custom UUID accounts.
        // Never import keys inherited from global or registered defaults.
        let stored = domain.map { defaults?.persistentDomain(forName: $0) ?? [:] }
            ?? defaults?.dictionaryRepresentation() ?? [:]
        for name in stored.keys where name.hasPrefix(prefix) && name.hasSuffix("APIKey") {
            let account = String(name.dropFirst(prefix.count))
            checked += 1
            if let data = legacy(account), move(account, old: data) {
                verified += 1
                // Exercise the normal provider read after the old preference is gone.
                if let value = getString(forKey: account), Data(value.utf8) == data { reopened += 1 }
            }
        }
        return (checked, verified, reopened)
    }

    @discardableResult
    func save(_ value: String, forKey key: String) -> Bool {
        let data = Data(value.utf8)
        guard !data.isEmpty else { return false }
        lock.lock()
        defer { lock.unlock() }
        if let old = legacy(key), !move(key, old: old) { return false }
        switch store.read(key) {
        case .found(let current):
            if current == data { return true }
            guard store.update(key, data) else { return false }
        case .absent: guard store.add(key, data) else { return false }
        case .unavailable: return false
        }
        return store.read(key) == .found(data)
    }

    /// Import old embedded records without overwriting a key from a newer save.
    func importIfAbsent(_ value: String, forKey key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let old = legacy(key), !move(key, old: old) { return false }
        switch store.read(key) {
        case .found(let existing): return existing == Data(value.utf8)
        case .unavailable: return false
        case .absent:
            let data = Data(value.utf8)
            return !data.isEmpty && store.add(key, data) && store.read(key) == .found(data)
        }
    }

    func getString(forKey key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        if let old = legacy(key) {
            return String(data: old, encoding: .utf8)
        }
        guard case .found(let data) = store.read(key) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    func delete(forKey key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let old = legacy(key), !move(key, old: old) { return false }
        return store.remove(key) && store.read(key) == .absent
    }

    func exists(forKey key: String) -> Bool {
        getString(forKey: key)?.isEmpty == false
    }
}
