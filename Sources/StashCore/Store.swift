import CryptoKit
import Foundation
import Observation

/// Clipboard history. Newest first. Persists to `dir/history.json` and `dir/images/`.
@Observable
public final class Store {
    public private(set) var items: [Item] = []
    public let dir: URL
    public var limit: Int
    /// Seconds before a secret is deleted from memory. 0 keeps it until Stash quits.
    public var secretTTL: TimeInterval
    /// Keyed hashes of text the user marked private, so a new copy of it is hidden too.
    /// Keyed, so short text such as a PIN cannot be found by hashing guesses.
    private var privateHashes: Set<String> = []
    private let privacyKey: SymmetricKey

    var file: URL { dir.appendingPathComponent("history.json") }
    var imagesDir: URL { dir.appendingPathComponent("images") }
    var privateFile: URL { dir.appendingPathComponent("private.json") }

    /// `privacyKey` must stay the same across launches for the private list to work.
    public init(dir: URL, privacyKey: SymmetricKey, limit: Int = 200, secretTTL: TimeInterval = 0) {
        self.dir = dir
        self.limit = limit
        self.secretTTL = secretTTL
        self.privacyKey = privacyKey
        if let data = try? Data(contentsOf: privateFile),
           let saved = try? JSONDecoder().decode([String].self, from: data) {
            privateHashes = Set(saved)
        }
        try? FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([Item].self, from: data) {
            items = saved
        }
    }

    /// Pinned items first, then the rest, each newest first.
    public var ordered: [Item] { items.filter(\.pinned) + items.filter { !$0.pinned } }

    public func addText(_ text: String, rtf: Data? = nil, sourceApp: String? = nil, now: Date = Date()) {
        var item = Item(kind: .text, text: text, rtf: rtf, date: now, sourceApp: sourceApp)
        item.isPrivate = privateHashes.contains(privacyHash(text))
        if secretTTL > 0, item.isSecret { item.expiresAt = now.addingTimeInterval(secretTTL) }
        insert(item) { $0.kind == .text && $0.text == text }
    }

    public func addImage(png: Data, sourceApp: String? = nil, now: Date = Date()) {
        let hash = SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined()
        let url = imageURL(hash: hash)
        if !FileManager.default.fileExists(atPath: url.path) { try? png.write(to: url) }
        insert(Item(kind: .image, imageHash: hash, date: now, sourceApp: sourceApp)) { $0.imageHash == hash }
    }

    /// Moves an item to the top, as if it was copied again.
    public func bump(_ id: UUID, now: Date = Date()) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        var item = items.remove(at: i)
        item.date = now
        items.insert(item, at: 0)
        save()
    }

    public func togglePin(_ id: UUID, now: Date = Date()) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].allows(.pin) else { return }
        items[i].pinned.toggle()
        if items[i].pinned {
            items[i].expiresAt = nil // a pinned secret is kept on purpose
        } else {
            items[i].title = nil // a name belongs to the pin
            if secretTTL > 0, items[i].isSecret {
                items[i].expiresAt = now.addingTimeInterval(secretTTL) // unpinned secret: timer again
            }
        }
        save()
    }

    /// Names a pinned item. Blank text removes the name.
    public func rename(_ id: UUID, to title: String) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].allows(.rename) else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        items[i].title = trimmed.isEmpty ? nil : trimmed
        save()
    }

    /// Marks a text item private (memory only, hidden in the list) or back to normal.
    /// Remembers the text as a keyed hash, so the same text is hidden when copied again.
    public func togglePrivate(_ id: UUID, now: Date = Date()) {
        guard let item = items.first(where: { $0.id == id }), item.allows(.privacy) else { return }
        let hash = privacyHash(item.text ?? "")
        let mark = !item.isPrivate
        if mark { privateHashes.insert(hash) } else { privateHashes.remove(hash) }
        // Every item with the same text, as the hash sees it ("abc" and "abc\n").
        for i in items.indices where items[i].kind == .text && privacyHash(items[i].text ?? "") == hash {
            items[i].isPrivate = mark
            if mark && items[i].pinned {
                items[i].pinned = false
                items[i].title = nil
                if secretTTL > 0, items[i].isSecret { items[i].expiresAt = now.addingTimeInterval(secretTTL) }
            }
        }
        if let data = try? JSONEncoder().encode(privateHashes.sorted()) {
            try? data.write(to: privateFile, options: .atomic)
        }
        save()
    }

    public func delete(_ id: UUID) {
        if remove(where: { $0.id == id }) { save() }
    }

    public func clearUnpinned() {
        if remove(where: { !$0.pinned }) { save() }
    }

    /// Drops expired items. Returns true if any were dropped.
    @discardableResult
    public func pruneExpired(now: Date = Date()) -> Bool {
        let changed = remove(where: { ($0.expiresAt ?? .distantFuture) <= now })
        if changed { save() }
        return changed
    }

    public func imageURL(for item: Item) -> URL? {
        item.imageHash.map(imageURL(hash:))
    }

    // MARK: - Private

    func imageURL(hash: String) -> URL { imagesDir.appendingPathComponent(hash + ".png") }

    func privacyHash(_ text: String) -> String {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return HMAC<SHA256>.authenticationCode(for: Data(normalized.utf8), using: privacyKey)
            .map { String(format: "%02x", $0) }.joined()
    }

    private func insert(_ new: Item, sameAs: (Item) -> Bool) {
        var new = new
        if let i = items.firstIndex(where: sameAs) {
            let old = items.remove(at: i)
            new.id = old.id
            new.pinned = old.pinned
            new.title = old.title
            if old.pinned { new.expiresAt = nil }
        }
        items.insert(new, at: 0)
        let unpinned = items.filter { !$0.pinned }
        if unpinned.count > limit {
            let drop = Set(unpinned.suffix(unpinned.count - limit).map(\.id))
            remove(where: { drop.contains($0.id) })
        }
        save()
    }

    /// Removes matching items and image files nobody uses any more. Does not save.
    @discardableResult
    private func remove(where match: (Item) -> Bool) -> Bool {
        let gone = items.filter(match)
        guard !gone.isEmpty else { return false }
        items.removeAll(where: match)
        for hash in Set(gone.compactMap(\.imageHash)) where !items.contains(where: { $0.imageHash == hash }) {
            try? FileManager.default.removeItem(at: imageURL(hash: hash))
        }
        return true
    }

    private func save() {
        let keep = items.filter { !$0.memoryOnly } // private items and unpinned secrets never touch disk
        guard let data = try? JSONEncoder().encode(keep) else { return }
        try? data.write(to: file, options: .atomic)
    }
}
