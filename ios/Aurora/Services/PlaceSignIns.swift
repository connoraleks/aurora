import Foundation
import Security

/// Where a place's sign-in is kept. The Keychain, but for tests and the sample library.
@MainActor
protocol PlaceSignInStore {
    func read(_ id: UUID) -> Data?
    /// False when it couldn't be kept.
    @discardableResult func write(_ data: Data, for id: UUID) -> Bool
    func delete(_ id: UUID)
    func ids() -> [UUID]
}

/// The addresses and sign-ins of the reader's places, in this device's Keychain and nowhere else:
/// not in a backup that another device could read, not in iCloud Keychain, never on our servers.
@MainActor
struct PlaceKeychain: PlaceSignInStore {
    /// Each kind of place has its own: at start a store deletes the sign-ins it doesn't know.
    private let service: String

    init(_ kind: String) { service = "com.connoraleks.aurora.places.\(kind)" }

    private func item(_ id: UUID?) -> [CFString: Any] {
        var item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service]
        if let id { item[kSecAttrAccount] = id.uuidString }
        return item
    }

    func read(_ id: UUID) -> Data? {
        var query = item(id)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess else { return nil }
        return found as? Data
    }

    func write(_ data: Data, for id: UUID) -> Bool {
        let values: [CFString: Any] = [
            kSecValueData: data,
            // A download may finish while the phone is locked.
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updated = SecItemUpdate(item(id) as CFDictionary, values as CFDictionary)
        if updated == errSecSuccess { return true }
        guard updated == errSecItemNotFound else { return false }
        return SecItemAdd(item(id).merging(values) { _, new in new } as CFDictionary, nil) == errSecSuccess
    }

    func delete(_ id: UUID) { SecItemDelete(item(id) as CFDictionary) }

    func ids() -> [UUID] {
        var query = item(nil)
        query[kSecReturnAttributes] = true
        query[kSecMatchLimit] = kSecMatchLimitAll
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess else { return [] }
        return (found as? [[CFString: Any]] ?? []).compactMap { ($0[kSecAttrAccount] as? String).flatMap(UUID.init) }
    }
}
