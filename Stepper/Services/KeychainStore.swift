//
//  KeychainStore.swift
//  Stepper
//
//  Minimal Security framework wrapper for persisting sensitive account metadata
//  with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` under the scoped
//  service `com.borisdev.Stepper.account`.
//

import Foundation
import Security

nonisolated enum KeychainStoreError: Error, LocalizedError, Equatable {
    case unhandledStatus(OSStatus)

    var errorDescription: String? {
        switch self {
        case .unhandledStatus(let status):
            return "Keychain operation failed with status \(status)."
        }
    }
}

/// Low-level Keychain operations boundary enabling deterministic unit testing
/// under unsigned `CODE_SIGNING_ALLOWED=NO` simulator CI runs without bypassing
/// `KeychainStore`'s query construction, duplicate-update, or Codable logic.
nonisolated protocol KeychainBacking: Sendable {
    func add(_ query: [String: Any]) -> OSStatus
    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus
    func copyMatching(_ query: [String: Any]) -> (OSStatus, Data?)
    func delete(_ query: [String: Any]) -> OSStatus
}

nonisolated struct SecurityKeychainBacking: KeychainBacking {
    func add(_ query: [String: Any]) -> OSStatus {
        SecItemAdd(query as CFDictionary, nil)
    }

    func update(_ query: [String: Any], attributes: [String: Any]) -> OSStatus {
        SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    }

    func copyMatching(_ query: [String: Any]) -> (OSStatus, Data?) {
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result as? Data)
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        SecItemDelete(query as CFDictionary)
    }
}

nonisolated struct KeychainStore: Sendable {
    static let defaultService = "com.borisdev.Stepper.account"

    let service: String
    private let backing: any KeychainBacking

    init(
        service: String = KeychainStore.defaultService,
        backing: any KeychainBacking = SecurityKeychainBacking()
    ) {
        self.service = service
        self.backing = backing
    }

    func save(_ data: Data, forKey key: String) throws {
        var addQuery = baseQuery(forKey: key)
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let addStatus = backing.add(addQuery)
        if addStatus == errSecSuccess {
            return
        }

        if addStatus == errSecDuplicateItem {
            let searchQuery = baseQuery(forKey: key)
            let attributesToUpdate: [String: Any] = [
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            ]
            let updateStatus = backing.update(searchQuery, attributes: attributesToUpdate)
            guard updateStatus == errSecSuccess else {
                throw KeychainStoreError.unhandledStatus(updateStatus)
            }
            return
        }

        throw KeychainStoreError.unhandledStatus(addStatus)
    }

    func load(forKey key: String) -> Data? {
        var query = baseQuery(forKey: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        let (status, data) = backing.copyMatching(query)
        guard status == errSecSuccess else { return nil }
        return data
    }

    func delete(forKey key: String) {
        let query = baseQuery(forKey: key)
        _ = backing.delete(query)
    }

    func saveCodable<T: Encodable>(_ value: T, forKey key: String) throws {
        let data = try JSONEncoder().encode(value)
        try save(data, forKey: key)
    }

    func loadCodable<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        guard let data = load(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    // MARK: - Internals

    private func baseQuery(forKey key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
    }
}
