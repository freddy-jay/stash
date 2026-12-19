import Foundation

public struct Item: Codable, Identifiable, Equatable {
    public enum Kind: String, Codable { case text, image }

    public var id = UUID()
    public var kind: Kind
    public var text: String? = nil
    public var rtf: Data? = nil
    public var imageHash: String? = nil
    public var date: Date
    public var pinned = false
    /// Name the user gave a pinned clip, shown instead of its text. Cleared on unpin.
    public var title: String? = nil
    /// Set only when the optional secret timer is on.
    public var expiresAt: Date? = nil
    public var sourceApp: String? = nil
    /// Marked private by the user. Not encoded: private items never touch disk.
    public var isPrivate = false

    enum CodingKeys: String, CodingKey {
        case id, kind, text, rtf, imageHash, date, pinned, title, expiresAt, sourceApp
    }

    /// Text that looks like a key or token. Unpinned secrets are kept in memory only.
    public var isSecret: Bool { kind == .text && Secrets.looksSecret(text ?? "") }

    /// Kept in memory only, never written to `history.json`.
    public var memoryOnly: Bool { !pinned && (isPrivate || isSecret) }
}
