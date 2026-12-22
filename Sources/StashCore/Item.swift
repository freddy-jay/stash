import Foundation

public struct Item: Codable, Identifiable, Equatable {
    public enum Kind: String, Codable { case text, image }

    public var id = UUID()
    public var kind: Kind
    public var text: String? = nil
    public var rtf: Data? = nil
    /// Formatting as HTML. Browsers and editors such as VS Code copy this and no RTF.
    public var html: Data? = nil
    public var imageHash: String? = nil
    public var date: Date
    public var pinned = false
    /// Name the user gave a pinned clip, shown instead of its text. Cleared on unpin.
    public var title: String? = nil
    /// Set only when the optional secret timer is on.
    public var expiresAt: Date? = nil
    public var sourceApp: String? = nil
    /// Marked private by the user. Not encoded: an unpinned private item never touches disk,
    /// and a private pin is known by its `sealed` box.
    public var isPrivate = false
    /// A private pin's text, encrypted. While it is set, `text`, `rtf` and `html` are nil,
    /// in memory and on disk. Paste reads it through `Store.reveal`, after Touch ID.
    public var sealed: Sealed? = nil
    /// A private pin's row mask, decrypted from `sealed.hint` at launch. Not encoded.
    public var sealedMask: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, kind, text, rtf, html, imageHash, date, pinned, title, expiresAt, sourceApp, sealed
    }

    /// A private pin as it is kept: AES-GCM boxes made with the vault key from the keychain.
    public struct Sealed: Codable, Equatable {
        /// Text, RTF and HTML.
        public var body: Data
        /// The row mask ("co  ••••••  ry"), so the list can show it without Touch ID.
        public var hint: Data
        /// The keyed hash from `private.json`, so a new copy of the same text finds this pin.
        public var hash: String
    }

    /// Text that looks like a key or token. Unpinned secrets are kept in memory only.
    public var isSecret: Bool { kind == .text && Secrets.looksSecret(text ?? "") }

    /// Kept in memory only, never written to `history.json`. A private pin is written sealed.
    public var memoryOnly: Bool { !pinned && (isPrivate || isSecret) }

    /// A private pin, locked behind Touch ID.
    public var isLocked: Bool { sealed != nil }
}
