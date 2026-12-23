import CryptoKit
import Foundation
import XCTest
@testable import StashCore

final class PrivacyTests: XCTestCase {
    var dir: URL!
    let key = SymmetricKey(size: .bits256)

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    func testOldHistoryFileStillLoads() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let old = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"text","text":"hello","date":700000000,"pinned":true}]"#
        try Data(old.utf8).write(to: dir.appendingPathComponent("history.json"))
        let store = Store(dir: dir, privacyKey: key)
        XCTAssertEqual(store.items.map(\.text), ["hello"])
        XCTAssertTrue(store.items[0].pinned)
        XCTAssertFalse(store.items[0].isPrivate)
    }

    func testPrivateItemStaysOffDiskAndUnpins() {
        let store = Store(dir: dir, privacyKey: key)
        store.addText("my diary")
        let id = store.items[0].id
        store.togglePin(id)
        store.togglePrivate(id)
        XCTAssertTrue(store.items[0].isPrivate)
        XCTAssertFalse(store.items[0].pinned)
        store.togglePin(id) // no vault key: a private clip cannot be pinned
        XCTAssertFalse(store.items[0].pinned)
        XCTAssertEqual(Store(dir: dir, privacyKey: key).items.count, 0)
        let raw = try? String(contentsOf: dir.appendingPathComponent("private.json"), encoding: .utf8)
        XCTAssertFalse(raw?.contains("diary") ?? true) // only hashes on disk
    }

    func testPrivateTextIsHiddenWhenCopiedAgainAfterRestart() {
        let store = Store(dir: dir, privacyKey: key)
        store.addText("hunter2")
        store.togglePrivate(store.items[0].id)
        let again = Store(dir: dir, privacyKey: key)
        again.addText("hunter2\n") // trailing newline still matches
        XCTAssertTrue(again.items[0].isPrivate)
        again.addText("other")
        XCTAssertFalse(again.items[0].isPrivate)
    }

    func testUnmarkForgetsTheText() {
        let store = Store(dir: dir, privacyKey: key)
        store.addText("hunter2")
        let id = store.items[0].id
        store.togglePrivate(id)
        store.togglePrivate(id)
        XCTAssertFalse(store.items[0].isPrivate)
        let again = Store(dir: dir, privacyKey: key)
        again.addText("hunter2")
        XCTAssertFalse(again.items[0].isPrivate)
    }

    func testUnmarkClearsEveryCopyOfTheText() {
        let store = Store(dir: dir, privacyKey: key)
        store.addText("abc")
        store.togglePrivate(store.items[0].id)
        store.addText("abc\n") // same text as the hash sees it: private, kept as its own item
        XCTAssertEqual(store.items.filter(\.isPrivate).count, 2)
        store.togglePrivate(store.items[1].id)
        XCTAssertEqual(store.items.filter(\.isPrivate).count, 0)
    }

    func testAnotherKeyDoesNotMatch() {
        let store = Store(dir: dir, privacyKey: key)
        store.addText("hunter2")
        store.togglePrivate(store.items[0].id)
        let other = Store(dir: dir, privacyKey: SymmetricKey(size: .bits256))
        other.addText("hunter2")
        XCTAssertFalse(other.items[0].isPrivate)
    }

    func testImagesCannotBePrivate() {
        let store = Store(dir: dir, privacyKey: key)
        store.addImage(png: Data([1, 2, 3]))
        store.togglePrivate(store.items[0].id)
        XCTAssertFalse(store.items[0].isPrivate)
    }
}

final class RowContentTests: XCTestCase {
    func item(_ text: String) -> Item { Item(kind: .text, text: text, date: Date()) }

    func testKinds() {
        XCTAssertEqual(item("hello").content, RowContent(kind: .text, title: "hello", detail: ""))
        XCTAssertEqual(item("one\n\ntwo\nthree").content, RowContent(kind: .lines, title: "one", detail: "two"))
        XCTAssertEqual(item("https://developer.apple.com/design/hig?x=1").content,
                       RowContent(kind: .link, title: "developer.apple.com", detail: "/design/hig?x=1"))
        XCTAssertEqual(item("see https://apple.com").content.kind, .text)
        XCTAssertEqual(item("#FF8800").content.kind, .color(red: 1, green: 136.0 / 255, blue: 0))
        XCTAssertEqual(item("#f80").content.kind, .color(red: 1, green: 136.0 / 255, blue: 0))
        XCTAssertEqual(item("#FF88").content.kind, .text)
        XCTAssertEqual(item("sk-ant-api03-abcdefghijklmnopqrstuvwxyz").content,
                       RowContent(kind: .secret, title: "sk-ant…wxyz ••••", detail: ""))
        XCTAssertEqual(Item(kind: .image, imageHash: "x", date: Date()).content.kind, .image)
    }

    func testPrivateMask() {
        var it = item("correct horse battery")
        it.isPrivate = true
        XCTAssertEqual(it.content, RowContent(kind: .private, title: "co  ••••••  ry", detail: ""))
        it.text = "hunter22pw!" // 4 to 11 characters: first character only
        XCTAssertEqual(it.content.title, "h  ••••••")
        it.text = "F$s3a@!"
        XCTAssertEqual(it.content.title, "F  ••••••")
        it.text = "abcd" // exactly 4
        XCTAssertEqual(it.content.title, "a  ••••••")
        it.text = "abc" // under 4: nothing shown
        XCTAssertEqual(it.content.title, "••••••")
        it.text = "   "
        XCTAssertEqual(it.content.title, "••••••")
        it.text = "\nabcd" // a leading newline is trimmed before the first character is taken
        XCTAssertEqual(it.content.title, "a  ••••••")
        it.text = "hunter22pw!x" // exactly 12
        XCTAssertEqual(it.content.title, "hu  ••••••  !x")
    }

    func testStatus() {
        let now = Date()
        var it = item("sk-ant-api03-abcdefghijklmnopqrstuvwxyz")
        XCTAssertEqual(it.status(now: now), "In memory until quit")
        it.expiresAt = now.addingTimeInterval(90)
        XCTAssertEqual(it.status(now: now), "Hides in 2 min")
        it.expiresAt = nil
        it.pinned = true
        XCTAssertEqual(it.status(now: now), "Saved on this Mac")
        var p = item("diary")
        p.isPrivate = true
        XCTAssertEqual(p.status(now: now), "Private · In memory until quit")
        p.sealed = Item.Sealed(body: Data(), hint: Data(), hash: "")
        p.pinned = true
        XCTAssertEqual(p.status(now: now), "Private · Encrypted, Touch ID to paste")
        XCTAssertNil(item("hello").status(now: now))
    }

    func testSearch() {
        XCTAssertTrue(item("The Coast photos").matches("coast"))
        var p = item("my diary")
        p.isPrivate = true
        XCTAssertFalse(p.matches("diary"))
        XCTAssertTrue(p.matches("private"))
        XCTAssertTrue(p.matches("Pri"))
        XCTAssertFalse(p.matches("e"))
        XCTAssertFalse(p.matches("vate"))
        XCTAssertFalse(item("sk-ant-api03-abcdefghijklmnopqrstuvwxyz").matches("mnop"))
        XCTAssertTrue(item("sk-ant-api03-abcdefghijklmnopqrstuvwxyz").matches("sk-ant"))
    }

    func testAge() {
        let now = Date()
        XCTAssertEqual(RowContent.age(from: now.addingTimeInterval(-20), now: now), "now")
        XCTAssertEqual(RowContent.age(from: now.addingTimeInterval(-60), now: now), "1m")
        XCTAssertEqual(RowContent.age(from: now.addingTimeInterval(-3 * 3600), now: now), "3h")
        XCTAssertEqual(RowContent.age(from: now.addingTimeInterval(-26 * 3600), now: now), "1d")
    }
}
