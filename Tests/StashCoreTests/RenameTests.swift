import CryptoKit
import Foundation
import XCTest
@testable import StashCore

final class RenameTests: XCTestCase {
    var dir: URL!
    let key = SymmetricKey(size: .bits256)

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    func pinned(_ text: String, in store: Store) -> UUID {
        store.addText(text)
        let id = store.items[0].id
        store.togglePin(id)
        return id
    }

    func testRenameShowsTitleAndPersists() {
        let store = Store(dir: dir, privacyKey: key)
        let id = pinned("ssh deploy@10.0.0.1\nsecond line", in: store)
        store.rename(id, to: "  Deploy box  ")
        XCTAssertEqual(store.items[0].content.title, "Deploy box")
        XCTAssertEqual(store.items[0].content.detail, "ssh deploy@10.0.0.1") // the clip's first line
        XCTAssertEqual(store.items[0].content.kind, .lines)
        XCTAssertEqual(Store(dir: dir, privacyKey: key).items[0].title, "Deploy box")
        store.rename(id, to: " ")
        XCTAssertNil(store.items[0].title) // blank removes the name
    }

    func testNamedClipStillShowsItsText() {
        let store = Store(dir: dir, privacyKey: key)
        let link = pinned("https://example.com/sitemap.xml?page=2", in: store)
        store.rename(link, to: "Sitemap")
        XCTAssertEqual(store.items[0].content, RowContent(kind: .link, title: "Sitemap", detail: "example.com/sitemap.xml?page=2"))
        let text = pinned("hello", in: store)
        store.rename(text, to: "Greeting")
        XCTAssertEqual(store.items[0].content, RowContent(kind: .text, title: "Greeting", detail: "hello"))
        let secret = pinned("sk-ant-api03-abcdefghijklmnopqrstuvwxyz", in: store)
        store.rename(secret, to: "API key")
        XCTAssertFalse(store.items[0].content.detail.contains("abcdefghij")) // still masked
    }

    func testOnlyPinnedCanBeRenamed() {
        let store = Store(dir: dir, privacyKey: key)
        store.addText("loose")
        store.rename(store.items[0].id, to: "Name")
        XCTAssertNil(store.items[0].title)
    }

    func testUnpinClearsTitle() {
        let store = Store(dir: dir, privacyKey: key)
        let id = pinned("a", in: store)
        store.rename(id, to: "Name")
        store.togglePin(id)
        XCTAssertNil(store.items[0].title)
        store.togglePin(id)
        XCTAssertNil(store.items[0].title) // pinning again does not bring the old name back
    }

    func testMakePrivateClearsTitle() {
        let store = Store(dir: dir, privacyKey: key)
        let id = pinned("a", in: store)
        store.rename(id, to: "Name")
        store.togglePrivate(id)
        XCTAssertFalse(store.items[0].pinned)
        XCTAssertNil(store.items[0].title)
    }

    func testCopyAgainKeepsTitle() {
        let store = Store(dir: dir, privacyKey: key)
        let id = pinned("a", in: store)
        store.rename(id, to: "Name")
        store.addText("b")
        store.addText("a")
        XCTAssertEqual(store.items[0].id, id)
        XCTAssertEqual(store.items[0].title, "Name")
    }

    func testSearchFindsTitle() {
        let store = Store(dir: dir, privacyKey: key)
        let id = pinned("ssh deploy@10.0.0.1", in: store)
        store.rename(id, to: "Server")
        XCTAssertTrue(store.items[0].matches("serv"))
        XCTAssertTrue(store.items[0].matches("deploy")) // the clip text still matches
    }

    func testOldHistoryWithoutTitleDecodes() throws {
        let json = #"[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","kind":"text","text":"a","date":0,"pinned":true}]"#
        let items = try JSONDecoder().decode([Item].self, from: Data(json.utf8))
        XCTAssertNil(items[0].title)
        XCTAssertTrue(items[0].pinned)
    }
}
