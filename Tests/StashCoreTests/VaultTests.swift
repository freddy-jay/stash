import CryptoKit
import Foundation
import XCTest
@testable import StashCore

/// Private pins: sealed with the vault key, so their text never reaches disk, and opened
/// again by a later run (after a restart) that has the same key.
final class VaultTests: XCTestCase {
    var dir: URL!
    let key = SymmetricKey(size: .bits256)
    let vault = SymmetricKey(size: .bits256)
    let secret = "correct horse battery staple"

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    func makeStore(vault: SymmetricKey?) -> Store { Store(dir: dir, privacyKey: key, vaultKey: vault) }

    /// Everything Stash wrote, as one string.
    func disk() throws -> String {
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        return files.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    }

    func privatePin(_ store: Store, rtf: Data? = nil, html: Data? = nil) -> UUID {
        store.addText(secret, rtf: rtf, html: html)
        let id = store.items[0].id
        store.togglePrivate(id)
        store.togglePin(id)
        return id
    }

    func testPrivatePinIsSealedInMemoryAndOnDisk() throws {
        let store = makeStore(vault: vault)
        let id = privatePin(store, rtf: Data("{\\rtf1 horse}".utf8))
        let item = store.items[0]
        XCTAssertTrue(item.pinned)
        XCTAssertTrue(item.isPrivate)
        XCTAssertTrue(item.isLocked)
        XCTAssertNil(item.text)
        XCTAssertNil(item.rtf)
        XCTAssertEqual(item.content, RowContent(kind: .private, title: "co  ••••••  le", detail: ""))
        let raw = try disk()
        XCTAssertFalse(raw.contains("horse"))
        XCTAssertFalse(raw.contains("co  "), "the mask is sealed too")
        XCTAssertEqual(store.reveal(id)?.text, secret)
        XCTAssertEqual(store.reveal(id)?.rtf, Data("{\\rtf1 horse}".utf8))
        XCTAssertNil(store.items[0].text, "reveal gives a copy and keeps the store sealed")
    }

    func testPrivatePinSealsItsHTML() {
        let html = Data("<b>horse</b>".utf8)
        let store = makeStore(vault: vault)
        let id = privatePin(store, html: html)
        XCTAssertNil(store.items[0].html)
        store.addText(secret, html: html) // copied again: the new copy's HTML is not kept in the clear
        XCTAssertNil(store.items[0].html)
        XCTAssertEqual(makeStore(vault: vault).reveal(id)?.html, html)
        store.togglePrivate(id)
        XCTAssertEqual(store.items[0].html, html)
    }

    func testPrivatePinSurvivesARestart() {
        let id = privatePin(makeStore(vault: vault))
        let again = makeStore(vault: vault)
        XCTAssertEqual(again.items.count, 1)
        XCTAssertTrue(again.items[0].pinned)
        XCTAssertTrue(again.items[0].isPrivate)
        XCTAssertEqual(again.items[0].content.title, "co  ••••••  le")
        XCTAssertEqual(again.reveal(id)?.text, secret)
    }

    func testRenamedPrivatePinKeepsItsName() {
        let store = makeStore(vault: vault)
        let id = privatePin(store)
        store.rename(id, to: "Router")
        let again = makeStore(vault: vault)
        XCTAssertEqual(again.items[0].content.title, "Router")
        XCTAssertTrue(again.items[0].matches("rout"))
        XCTAssertFalse(again.items[0].matches("horse"))
    }

    func testLockedKeychainKeepsPinsUntilTheKeyComesBack() throws {
        let id = privatePin(makeStore(vault: vault))
        let before = try Data(contentsOf: dir.appendingPathComponent("vault.json"))
        let locked = makeStore(vault: nil)
        XCTAssertTrue(locked.items[0].isLocked)
        XCTAssertEqual(locked.items[0].content.title, "••••••")
        XCTAssertNil(locked.reveal(id))
        locked.togglePin(id)     // cannot open it, so it stays pinned
        locked.togglePrivate(id) // nor unmark it
        XCTAssertTrue(locked.items[0].pinned && locked.items[0].isPrivate)
        locked.addText("something else") // a save must keep the sealed pin as it was
        let after = try JSONDecoder().decode([Item].self, from: Data(contentsOf: dir.appendingPathComponent("vault.json")))
        let old = try JSONDecoder().decode([Item].self, from: before)
        XCTAssertEqual(after.first { $0.id == id }?.sealed, old[0].sealed)
        locked.setVaultKey(vault)
        XCTAssertEqual(locked.items.first { $0.id == id }?.content.title, "co  ••••••  le")
        XCTAssertEqual(locked.reveal(id)?.text, secret)
    }

    /// A Stash from before private pins rewrites history.json without the `sealed` field.
    /// Private pins live in vault.json, which it never opens, so they survive it.
    func testOlderStashRewritingHistoryKeepsPrivatePins() throws {
        let store = makeStore(vault: vault)
        let id = privatePin(store)
        store.addText("plain")
        let historyURL = dir.appendingPathComponent("history.json")
        let history = try JSONDecoder().decode([Item].self, from: Data(contentsOf: historyURL))
        XCTAssertEqual(history.map(\.text), ["plain"], "history.json holds no private pin")
        try JSONEncoder().encode(history).write(to: historyURL) // what an older build saves
        let again = makeStore(vault: vault)
        XCTAssertEqual(again.items.map(\.id).first, store.items[0].id)
        XCTAssertEqual(again.reveal(id)?.text, secret)
        XCTAssertEqual(again.items.count, 2)
    }

    func testPinsSealedIntoHistoryByAnEarlierBuildMoveToTheVault() throws {
        let store = makeStore(vault: vault)
        let id = privatePin(store)
        let vaultURL = dir.appendingPathComponent("vault.json")
        let historyURL = dir.appendingPathComponent("history.json")
        try FileManager.default.moveItem(at: vaultURL, to: historyURL.appendingPathExtension("tmp"))
        try FileManager.default.removeItem(at: historyURL)
        try FileManager.default.moveItem(at: historyURL.appendingPathExtension("tmp"), to: historyURL)
        let again = makeStore(vault: vault)
        XCTAssertEqual(again.reveal(id)?.text, secret)
        again.addText("plain") // any save
        XCTAssertFalse(try String(contentsOf: historyURL, encoding: .utf8).contains("sealed"))
        XCTAssertEqual(makeStore(vault: vault).reveal(id)?.text, secret)
    }

    func testAnotherVaultKeyCannotOpenIt() {
        let id = privatePin(makeStore(vault: vault))
        XCTAssertNil(makeStore(vault: SymmetricKey(size: .bits256)).reveal(id))
    }

    func testUnpinMovesItBackToMemory() throws {
        let store = makeStore(vault: vault)
        let id = privatePin(store)
        store.togglePin(id)
        XCTAssertFalse(store.items[0].pinned)
        XCTAssertTrue(store.items[0].isPrivate)
        XCTAssertEqual(store.items[0].text, secret)
        XCTAssertEqual(makeStore(vault: vault).items.count, 0)
    }

    func testRemovePrivacyKeepsThePinInTheOpen() {
        let store = makeStore(vault: vault)
        let id = privatePin(store)
        store.togglePrivate(id)
        XCTAssertTrue(store.items[0].pinned)
        XCTAssertFalse(store.items[0].isPrivate)
        XCTAssertEqual(makeStore(vault: vault).items[0].text, secret)
    }

    func testMakingAPinPrivateKeepsItPinned() throws {
        let store = makeStore(vault: vault)
        store.addText(secret)
        let id = store.items[0].id
        store.togglePin(id)
        store.togglePrivate(id)
        XCTAssertTrue(store.items[0].pinned)
        XCTAssertTrue(store.items[0].isLocked)
        XCTAssertFalse(try disk().contains("horse"))
    }

    func testCopyingThePinnedTextAgainKeepsOneSealedPin() throws {
        let store = makeStore(vault: vault)
        let id = privatePin(store)
        store.addText(secret + "\n")
        XCTAssertEqual(store.items.count, 1)
        XCTAssertEqual(store.items[0].id, id)
        XCTAssertTrue(store.items[0].pinned)
        XCTAssertTrue(store.items[0].isLocked)
        XCTAssertNil(store.items[0].text)
        XCTAssertFalse(try disk().contains("horse"))
    }

    func testClearKeepsPrivatePins() {
        let store = makeStore(vault: vault)
        let id = privatePin(store)
        store.addText("x")
        store.clearUnpinned()
        XCTAssertEqual(store.items.map(\.id), [id])
    }
}
