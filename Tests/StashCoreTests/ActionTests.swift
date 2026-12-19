import Foundation
import XCTest
@testable import StashCore

final class ActionTests: XCTestCase {
    func item(_ text: String, pinned: Bool = false, isPrivate: Bool = false) -> Item {
        var it = Item(kind: .text, text: text, date: Date())
        it.pinned = pinned
        it.isPrivate = isPrivate
        return it
    }

    func labels(_ it: Item) -> [String] { it.actions.map { "\($0.key) \($0.label)" } }

    func testText() {
        XCTAssertEqual(labels(item("hello")), ["↵ Paste", "⌥↵ Plain text", "⌘P Pin", "⌘L Private", "⌘⌫ Delete"])
        XCTAssertEqual(labels(item("hello", pinned: true)), ["↵ Paste", "⌥↵ Plain text", "⌘P Unpin", "⌘R Rename", "⌘L Private", "⌘⌫ Delete"])
        XCTAssertFalse(item("hello").allows(.rename)) // only pinned clips get a name
        XCTAssertEqual(item("hello", pinned: true).actions.first { $0.kind == .privacy }?.menuTitle, "Make Private")
    }

    func testSecret() {
        let key = "sk-ant-api03-abcdefghijklmnopqrstuvwxyz"
        XCTAssertEqual(labels(item(key)), ["↵ Paste", "⌘P Pin to disk", "⌘L Private", "⌘⌫ Delete"])
        XCTAssertFalse(item(key).allows(.plainText))
        XCTAssertEqual(item(key).actions.first { $0.kind == .pin }?.menuTitle, "Pin to disk") // warns in the menu too
    }

    func testPrivate() {
        let it = item("my diary", isPrivate: true)
        XCTAssertEqual(labels(it), ["↵ Paste", "⌥↵ Plain text", "⌘P Pin", "⌘L Unmark", "⌘⌫ Delete"])
        XCTAssertEqual(labels(item("my diary", pinned: true, isPrivate: true)),
                       ["↵ Paste", "⌥↵ Plain text", "⌘P Unpin", "⌘R Rename", "⌘L Unmark", "⌘⌫ Delete"])
        // A private key is pinned encrypted, so the menu does not warn that it goes to disk.
        XCTAssertEqual(item("sk-ant-api03-abcdefghijklmnopqrstuvwxyz", isPrivate: true).actions.first { $0.kind == .pin }?.label, "Pin")
        XCTAssertEqual(it.actions.first { $0.kind == .privacy }?.menuTitle, "Remove Privacy")
    }

    func testImage() {
        let it = Item(kind: .image, imageHash: "x", date: Date())
        XCTAssertEqual(labels(it), ["↵ Paste", "⌘P Pin", "⌘⌫ Delete"])
        XCTAssertFalse(it.allows(.privacy))
    }
}
