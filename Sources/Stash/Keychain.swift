import CryptoKit
import Foundation
import Security

enum Keychain {
    static let service = "io.github.freddy-jay.stash"

    /// The key for the private list. Made once and kept in the login keychain, apart from the
    /// list on disk. If the keychain fails, this run gets a key of its own, so the private
    /// list does not match texts marked in earlier runs.
    static func privacyKey() -> SymmetricKey {
        stored("privacy-key") ?? SymmetricKey(size: .bits256)
    }

    /// The key that encrypts private pins in `history.json`. Kept in the login keychain, so
    /// pins open again after a restart. Nil when the keychain cannot give it: a key made up
    /// for one run would seal pins that no later run could open.
    static func vaultKey() -> SymmetricKey? {
        stored("vault-key")
    }

    /// Reads a 256-bit key, or makes and saves one when there is none yet. Nil on any other
    /// keychain error, such as a locked keychain, so an existing key is never replaced.
    private static func stored(_ account: String) -> SymmetricKey? {
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        var read = item
        read[kSecReturnData as String] = true
        var result: CFTypeRef?
        let found = SecItemCopyMatching(read as CFDictionary, &result)
        if found == errSecSuccess, let data = result as? Data, data.count == 32 {
            return SymmetricKey(data: data)
        }
        guard found == errSecItemNotFound else {
            log.error("keychain: cannot read \(account, privacy: .public), status=\(found, privacy: .public)")
            return nil
        }
        let key = SymmetricKey(size: .bits256)
        var add = item
        add[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let added = SecItemAdd(add as CFDictionary, nil) // never overwrites an existing key
        guard added == errSecSuccess else {
            log.error("keychain: cannot save \(account, privacy: .public), status=\(added, privacy: .public)")
            return nil
        }
        return key
    }
}
