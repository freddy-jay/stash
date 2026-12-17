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
    /// Set only when the optional secret timer is on.
    public var expiresAt: Date? = nil
    public var sourceApp: String? = nil

    /// Text that looks like a key or token. Unpinned secrets are kept in memory only.
    public var isSecret: Bool { kind == .text && Secrets.looksSecret(text ?? "") }
}
