import CryptoKit
import Foundation
import XCTest
@testable import StashCore

final class CodeTests: XCTestCase {
    func content(_ text: String) -> RowContent { Item(kind: .text, text: text, date: Date()).content }

    func testCode() {
        for text in [
            "func greet(name: String) -> String {\n    \"Hi \\(name)\"\n}",
            "def add(a, b):\n    return a + b",
            "import os\n\nfor name in os.listdir():\n    print(name)",
            "const total = items.reduce((a, b) => a + b, 0)",
            "import { useState } from 'react'",
            "{\n  \"name\": \"stash\",\n  \"private\": true\n}",
            ".card {\n  color: red;\n}",
            "<div class=\"card\">\n  <p>Hi</p>\n</div>",
            "SELECT id, name FROM users WHERE id = 1",
            "SELECT id\nFROM users\nWHERE id = 1",
            "git commit --amend",
            "#!/bin/sh\nset -e\necho \"hi\";",
            "if (ready) {\n\tstart();\n} else {\n\twait();\n}",
        ] {
            XCTAssertEqual(content(text).kind, .code, text)
        }
    }

    func testProseIsNotCode() {
        for text in [
            "hello",
            "Let me know if you're free (I am).",
            "let me check = maybe",
            "Select an item from the list",
            "Dear Anna,\nthanks for the file; I read it.\nBest,\nTom",
            "Shopping:\n- milk\n- eggs (6)\n- bread",
            "for example:\nwe could meet on Monday\nor on Tuesday",
            "Meeting notes\n=====\nWe agreed to ship.",
            "Name: Anna\nCity: Rome\nPhone: 12345",
            "I ran git push and it failed - any idea?",
            "Go to Settings -> Privacy\nThen turn it on",
        ] {
            XCTAssertNotEqual(content(text).kind, .code, text)
        }
    }

    func testRowKeepsRelativeIndent() {
        XCTAssertEqual(content("    if (a) {\n        b();\n    }"), RowContent(kind: .code, title: "if (a) {", detail: "    b();\n}"))
        XCTAssertEqual(content("if (a) {\n\n\tb();\n}").detail, "    b();\n}")
        XCTAssertEqual(content("        }\n    }").detail, "}")
    }

    func testRowShowsFiveLinesAtMost() {
        let it = Item(kind: .text, text: "a = 1\nb = 2\nc = 3\nd = 4\ne = 5\nf = 6", date: Date())
        XCTAssertEqual(it.content, RowContent(kind: .code, title: "a = 1", detail: "b = 2\nc = 3\nd = 4\ne = 5"))
        var named = it
        named.title = "Letters"
        XCTAssertEqual(named.content, RowContent(kind: .code, title: "Letters", detail: "a = 1\nb = 2\nc = 3\nd = 4\ne = 5"))
    }

    func testMaskedClipsNeverShowAsCode() {
        var it = Item(kind: .text, text: "const password = \"hunter2\";", date: Date())
        it.isPrivate = true
        XCTAssertEqual(it.content.kind, .private)
        XCTAssertEqual(content("sk-ant-api03-abcdefghijklmnopqrstuvwxyz").kind, .secret)
    }

    func testHTMLSurvivesARestart() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let key = SymmetricKey(size: .bits256)
        let html = Data("<pre>let x = 1</pre>".utf8)
        Store(dir: dir, privacyKey: key).addText("let x = 1", html: html)
        XCTAssertEqual(Store(dir: dir, privacyKey: key).items.first?.html, html)
    }
}
