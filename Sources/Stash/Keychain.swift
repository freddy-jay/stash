import CryptoKit
import Foundation
import Security

enum Keychain {
    /// The key for the private list. Made once and kept in the login keychain, apart from the
    /// list on disk. If the keychain fails, this run gets a key of its own, so the private
    /// list does not match texts marked in earlier runs.
    static func privacyKey() -> SymmetricKey {
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "io.github.freddy-jay.stash",
            kSecAttrAccount as String: "privacy-key",
        ]
        var read = item
        read[kSecReturnData as String] = true
        var result: CFTypeRef?
        let found = SecItemCopyMatching(read as CFDictionary, &result)
        if found == errSecSuccess, let data = result as? Data, data.count == 32 {
            return SymmetricKey(data: data)
        }
        let key = SymmetricKey(size: .bits256)
        var add = item
        add[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let added = SecItemAdd(add as CFDictionary, nil) // never overwrites an existing key
        if added != errSecSuccess {
            log.error("keychain: no privacy key, read=\(found, privacy: .public) add=\(added, privacy: .public)")
        }
        return key
    }
}
