import CryptoKit
import Foundation
import XCTest
@testable import StashCore

final class StoreTests: XCTestCase {
    var dir: URL!
    let key = SymmetricKey(size: .bits256)

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    func testSecretDetection() {
        XCTAssertTrue(Secrets.looksSecret("key: sk-ant-api03-abcdefghijklmnopqrstuvwxyz"))
        XCTAssertTrue(Secrets.looksSecret("ghp_" + String(repeating: "a", count: 36)))
        XCTAssertTrue(Secrets.looksSecret("AKIAIOSFODNN7EXAMPLE"))
        XCTAssertTrue(Secrets.looksSecret("-----BEGIN OPENSSH PRIVATE KEY-----"))
        XCTAssertFalse(Secrets.looksSecret("hello world"))
        XCTAssertFalse(Secrets.looksSecret("ask-me-anything later"))
    }

    func testDuplicateMovesToTopAndKeepsPin() {
        let store = Store(dir: dir, privacyKey: key)
        store.addText("a")
        store.addText("b")
        store.togglePin(store.items[1].id) // pin "a"
        store.addText("a")
        XCTAssertEqual(store.items.map(\.text), ["a", "b"])
        XCTAssertTrue(store.items[0].pinned)
    }

    func testLimitDropsOldestUnpinnedOnly() {
        let store = Store(dir: dir, privacyKey: key, limit: 2)
        store.addText("pinned")
        store.togglePin(store.items[0].id)
        store.addText("1"); store.addText("2"); store.addText("3")
        XCTAssertEqual(store.ordered.map(\.text), ["pinned", "3", "2"])
    }

    func testSecretsExpireAndNeverPersist() {
        let now = Date()
        let store = Store(dir: dir, privacyKey: key, secretTTL: 60)
        store.addText("plain", now: now)
        store.addText("sk-" + String(repeating: "x", count: 30), now: now)
        XCTAssertEqual(store.items.count, 2)
        XCTAssertEqual(Store(dir: dir, privacyKey: key).items.map(\.text), ["plain"]) // reload from disk
        XCTAssertFalse(store.pruneExpired(now: now.addingTimeInterval(59)))
        XCTAssertTrue(store.pruneExpired(now: now.addingTimeInterval(60)))
        XCTAssertEqual(store.items.map(\.text), ["plain"])
    }

    func testImageDedupeAndFileCleanup() throws {
        let store = Store(dir: dir, privacyKey: key)
        let png = Data([1, 2, 3])
        store.addImage(png: png)
        store.addImage(png: png)
        XCTAssertEqual(store.items.count, 1)
        let url = try XCTUnwrap(store.imageURL(for: store.items[0]))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        store.delete(store.items[0].id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}

final class SecretPinTests: XCTestCase {
    let key = SymmetricKey(size: .bits256)

    func testSecretGluedToUnderscoreIsDetected() {
        XCTAssertTrue(Secrets.looksSecret("MYAPP_KEY_sk-proj-abcdefghijklmnopqrstuvwxyz"))
        XCTAssertFalse(Secrets.looksSecret("task-abcdefghijklmnopqrstuvwxyz"))
    }

    func testUnpinnedSecretGoesBackToMemoryOnly() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = Store(dir: dir, privacyKey: key)
        store.addText("sk-" + String(repeating: "x", count: 30))
        let id = store.items[0].id
        store.togglePin(id)
        XCTAssertEqual(Store(dir: dir, privacyKey: key).items.count, 1) // pinned on purpose: saved
        store.togglePin(id)
        XCTAssertNil(store.items[0].expiresAt) // timer is off by default
        XCTAssertEqual(Store(dir: dir, privacyKey: key).items.count, 0) // unpinned: off disk again
    }

    func testCatchAllKeyRule() {
        XCTAssertTrue(Secrets.looksSecret("  ZlLq8f3KxW2mN9pQrT5vY7bC1dE4gH6jA0sU  \n"))
        XCTAssertFalse(Secrets.looksSecret("3f786850e387550fdab836ed7e6dc881de23001b")) // git hash
        XCTAssertFalse(Secrets.looksSecret("123e4567-e89b-12d3-a456-426614174000"))   // UUID
        XCTAssertFalse(Secrets.looksSecret("ThisIsAVeryLongSentence WithSpaces1234567"))
    }

    func testMaskedHidesOnlyTheKey() {
        let key = "sk-ant-api03-abcdefghijklmnopqrstuvwxyz"
        XCTAssertEqual(Secrets.masked("KEY=\(key) done"), "KEY=sk-ant…wxyz •••• done")
        XCTAssertEqual(Secrets.masked("hello"), "hello")
        let pem = "-----BEGIN RSA PRIVATE KEY-----\nMIIEpAIBAAKCAQEAsecretbody\n-----END RSA PRIVATE KEY-----"
        XCTAssertFalse(Secrets.masked(pem).contains("secretbody"))
        XCTAssertFalse(Secrets.masked("-----BEGIN PRIVATE KEY-----\nMIIEsecretbody").contains("secretbody"))
        let token = "ghp_aB3dE5fG7hI9jK1lM3nO5pQ7rS9tU1vW3xY5z.v2"
        XCTAssertFalse(Secrets.masked(token).hasSuffix(".v2"))
    }

    func testSecretTimerOptional() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = Date()
        let off = Store(dir: dir, privacyKey: key)
        off.addText("ghp_" + String(repeating: "a", count: 36), now: now)
        XCTAssertFalse(off.pruneExpired(now: now.addingTimeInterval(3600)))
        XCTAssertEqual(off.items.count, 1)
        XCTAssertEqual(Store(dir: dir, privacyKey: key).items.count, 0) // still never on disk
    }
}
