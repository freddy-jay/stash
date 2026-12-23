import Foundation
import XCTest
@testable import StashCore

final class ClipPreviewTests: XCTestCase {
    func item(_ text: String) -> Item { Item(kind: .text, text: text, date: Date()) }

    func testImage() {
        XCTAssertEqual(Item(kind: .image, imageHash: "a", date: Date()).preview, .image)
    }

    func testShortClipsHaveNone() {
        for text in ["", " \n ", "hello", "two\nlines", "#FF8800", "https://example.com", "git commit --amend"] {
            XCTAssertNil(item(text).preview, text)
        }
    }

    func testLongText() {
        let line = String(repeating: "word ", count: 20) + "end"
        XCTAssertEqual(item("\n" + line + "\n").preview, .text(line))
        XCTAssertEqual(item("one\ntwo\nthree").preview, .text("one\ntwo\nthree"))
    }

    func testCodeKeepsIndentAndBlankLines() {
        let code = "    if (a) {\n        b();\n\n        c();\n        d();\n    }"
        XCTAssertEqual(item("\n" + code + "\n").preview, .code(code))
    }

    func testNamedClipStillPreviewsItsText() {
        var it = item("one\ntwo\nthree")
        it.pinned = true
        it.title = "Numbers"
        XCTAssertEqual(it.preview, .text("one\ntwo\nthree"))
    }

    func testLimit() {
        XCTAssertEqual(item(String(repeating: "a ", count: ClipPreview.limit)).preview,
                       .text(String(repeating: "a ", count: ClipPreview.limit / 2 - 1) + "a"))
    }

    func testCutKeepsOnlyThePartWithoutFormatting() {
        let whole = Item(kind: .text, text: "one two three", rtf: Data("r".utf8), html: Data("h".utf8), date: Date())
        let cut = whole.cut(to: "two")
        XCTAssertEqual(cut.id, whole.id) // paste moves the clip it came from to the top
        XCTAssertEqual(cut.text, "two")
        XCTAssertNil(cut.rtf)
        XCTAssertNil(cut.html)
    }

    func testHiddenClipsHaveNone() {
        let long = String(repeating: "word ", count: 50)
        var hidden = item(long)
        hidden.isPrivate = true
        XCTAssertNil(hidden.preview)
        // A key anywhere in the clip, even past what the preview would show.
        XCTAssertNil(item(long + "sk-" + String(repeating: "a1", count: 15)).preview)
        XCTAssertNil(item(String(repeating: "word ", count: 5000) + "sk-" + String(repeating: "a1", count: 15)).preview)
    }
}
