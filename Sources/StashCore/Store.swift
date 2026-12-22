import CryptoKit
import Foundation
import Observation

/// Clipboard history. Newest first. Persists to `dir/history.json` and `dir/images/`, and
/// private pins, sealed, to `dir/vault.json`.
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
    /// Encrypts private pins. Nil when the keychain could not give it: private clips then stay
    /// in memory only, and pins sealed in earlier runs are kept on disk as they are.
    private var vaultKey: SymmetricKey?

    var file: URL { dir.appendingPathComponent("history.json") }
    var imagesDir: URL { dir.appendingPathComponent("images") }
    var privateFile: URL { dir.appendingPathComponent("private.json") }
    /// Private pins, apart from `history.json`: a Stash from before private pins does not
    /// know the `sealed` field and would drop it when it saves history, but it never opens
    /// this file.
    var vaultFile: URL { dir.appendingPathComponent("vault.json") }

    /// `privacyKey` must stay the same across launches for the private list to work, and
    /// `vaultKey` for private pins to open after a restart.
    public init(dir: URL, privacyKey: SymmetricKey, vaultKey: SymmetricKey? = nil,
                limit: Int = 200, secretTTL: TimeInterval = 0) {
        self.dir = dir
        self.limit = limit
        self.secretTTL = secretTTL
        self.privacyKey = privacyKey
        self.vaultKey = vaultKey
        if let data = try? Data(contentsOf: privateFile),
           let saved = try? JSONDecoder().decode([String].self, from: data) {
            privateHashes = Set(saved)
        }
        try? FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: file),
           let saved = try? JSONDecoder().decode([Item].self, from: data) {
            items = saved
        }
        if let data = try? Data(contentsOf: vaultFile),
           let sealed = try? JSONDecoder().decode([Item].self, from: data) {
            let known = Set(items.map(\.id))
            items += sealed.filter { $0.sealed != nil && !known.contains($0.id) }
            items.sort { $0.date > $1.date } // the stable order of one list, newest first
        }
        for i in items.indices {
            guard let sealed = items[i].sealed else { continue }
            items[i].isPrivate = true
            privateHashes.insert(sealed.hash)
        }
        openHints()
    }

    /// True when a private clip can be pinned: the vault key is here.
    public var canSealPins: Bool { vaultKey != nil }

    /// For a vault key that comes later, as when the keychain was locked at launch.
    public func setVaultKey(_ key: SymmetricKey) {
        vaultKey = key
        openHints()
    }

    /// The item with a private pin's text and formatting decrypted, for one paste. The store
    /// keeps only the sealed copy. Nil when the item is gone or cannot be opened.
    public func reveal(_ id: UUID) -> Item? {
        guard var item = items.first(where: { $0.id == id }) else { return nil }
        guard let sealed = item.sealed else { return item }
        guard let payload = open(sealed) else { return nil }
        item.text = payload.text
        item.rtf = payload.rtf
        item.html = payload.html
        item.sealed = nil
        return item
    }

    /// Pinned items first, then the rest, each newest first.
    public var ordered: [Item] { items.filter(\.pinned) + items.filter { !$0.pinned } }

    public func addText(_ text: String, rtf: Data? = nil, html: Data? = nil,
                        sourceApp: String? = nil, now: Date = Date()) {
        var item = Item(kind: .text, text: text, rtf: rtf, html: html, date: now, sourceApp: sourceApp)
        let hash = privacyHash(text)
        item.isPrivate = privateHashes.contains(hash)
        if secretTTL > 0, item.isSecret { item.expiresAt = now.addingTimeInterval(secretTTL) }
        insert(item) { $0.kind == .text && ($0.text == text || $0.sealed?.hash == hash) }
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
        if items[i].isPrivate && !items[i].pinned && vaultKey == nil { return } // nothing to seal it with
        if items[i].isLocked && !unseal(i) { return } // unpinned, a private clip lives in memory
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

    /// Marks a text item private (hidden in the list) or back to normal. A private clip stays
    /// in memory, and a private pin is saved sealed. Remembers the text as a keyed hash, so the
    /// same text is hidden when copied again.
    public func togglePrivate(_ id: UUID, now: Date = Date()) {
        guard let item = items.first(where: { $0.id == id }), item.allows(.privacy) else { return }
        let hash = hashOf(item)
        let mark = !item.isPrivate
        if !mark && vaultKey == nil && items.contains(where: { $0.sealed?.hash == hash }) { return } // cannot open it
        if mark { privateHashes.insert(hash) } else { privateHashes.remove(hash) }
        // Every item with the same text, as the hash sees it ("abc" and "abc\n").
        for i in items.indices where items[i].kind == .text && hashOf(items[i]) == hash {
            if !mark && items[i].isLocked { unseal(i) }
            items[i].isPrivate = mark
            if mark && items[i].pinned && vaultKey == nil { // no key: unpin, as before private pins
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

    func hashOf(_ item: Item) -> String { item.sealed?.hash ?? privacyHash(item.text ?? "") }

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
            if let sealed = old.sealed { // the same text as a private pin: keep it sealed
                new.sealed = sealed
                new.sealedMask = old.sealedMask
                new.text = nil
                new.rtf = nil
                new.html = nil
                new.isPrivate = true
            }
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

    // MARK: - Sealing

    private struct Payload: Codable {
        var text: String?
        var rtf: Data?
        var html: Data? // nil in pins sealed before Stash kept HTML
    }

    /// Encrypts a private pin's text in place. False when there is no vault key.
    @discardableResult
    private func seal(_ i: Int) -> Bool {
        guard let vaultKey, items[i].sealed == nil, let text = items[i].text,
              let payload = try? JSONEncoder().encode(Payload(text: text, rtf: items[i].rtf, html: items[i].html)) else { return false }
        let mask = Item.privateMask(text)
        guard let body = try? AES.GCM.seal(payload, using: vaultKey).combined,
              let hint = try? AES.GCM.seal(Data(mask.utf8), using: vaultKey).combined else { return false }
        items[i].sealed = Item.Sealed(body: body, hint: hint, hash: privacyHash(text))
        items[i].sealedMask = mask
        items[i].text = nil
        items[i].rtf = nil
        items[i].html = nil
        return true
    }

    /// Decrypts a private pin back into the item. False when it cannot be opened.
    @discardableResult
    private func unseal(_ i: Int) -> Bool {
        guard let sealed = items[i].sealed, let payload = open(sealed) else { return false }
        items[i].text = payload.text
        items[i].rtf = payload.rtf
        items[i].html = payload.html
        items[i].sealed = nil
        items[i].sealedMask = nil
        return true
    }

    private func open(_ sealed: Item.Sealed) -> Payload? {
        guard let vaultKey, let box = try? AES.GCM.SealedBox(combined: sealed.body),
              let data = try? AES.GCM.open(box, using: vaultKey) else { return nil }
        return try? JSONDecoder().decode(Payload.self, from: data)
    }

    private func openHints() {
        guard let vaultKey else { return }
        for i in items.indices where items[i].sealedMask == nil {
            guard let hint = items[i].sealed?.hint, let box = try? AES.GCM.SealedBox(combined: hint),
                  let data = try? AES.GCM.open(box, using: vaultKey) else { continue }
            items[i].sealedMask = String(decoding: data, as: UTF8.self)
        }
    }

    private func save() {
        // A private pin is written sealed. With no vault key it goes back to memory only.
        for i in items.indices where items[i].pinned && items[i].isPrivate && !items[i].isLocked {
            if !seal(i) {
                items[i].pinned = false
                items[i].title = nil
            }
        }
        let keep = items.filter { !$0.memoryOnly } // unpinned private items and secrets never touch disk
        guard let history = try? JSONEncoder().encode(keep.filter { $0.sealed == nil }),
              let vault = try? JSONEncoder().encode(keep.filter { $0.sealed != nil }) else { return }
        try? history.write(to: file, options: .atomic)
        try? vault.write(to: vaultFile, options: .atomic)
    }
}
