import Foundation

/// What a history row shows. Derived from the item each time, never stored.
public struct RowContent: Equatable {
    public enum Kind: Equatable {
        case text, lines, code, image, link, secret, `private`
        case color(red: Double, green: Double, blue: Double)
    }

    public var kind: Kind
    public var title: String
    /// One line, or for code the lines after the first, with their indent.
    public var detail: String

    /// Short time since `date`: "now", "5m", "3h", "2d".
    public static func age(from date: Date, now: Date = Date()) -> String {
        let s = max(0, now.timeIntervalSince(date))
        switch s {
        case ..<60: return "now"
        case ..<3600: return "\(Int(s / 60))m"
        case ..<86400: return "\(Int(s / 3600))h"
        default: return "\(Int(s / 86400))d"
        }
    }
}

extension Item {
    /// The row. A named clip shows the name, then the clip itself: code as in its
    /// own row, anything else on one line.
    public var content: RowContent {
        var c = clipContent
        if let title {
            switch c.kind {
            case .link: c.detail = c.title + c.detail // host, path and query
            case .code: c.detail = c.detail.isEmpty ? c.title : c.title + "\n" + c.detail
            default: c.detail = c.title
            }
            c.title = title
        }
        return c
    }

    private var clipContent: RowContent {
        if kind == .image { return RowContent(kind: .image, title: "PNG image", detail: "") }
        let head = String((text ?? "").prefix(2000)) // more than a row shows
        if isPrivate { return RowContent(kind: .private, title: sealedMask ?? Self.privateMask(text ?? ""), detail: "") }
        if isSecret {
            // Mask before cutting, so a key cut in half is still hidden.
            let masked = Secrets.masked(head).split(whereSeparator: \.isNewline).joined(separator: " ")
            return RowContent(kind: .secret, title: masked.trimmingCharacters(in: .whitespaces), detail: "")
        }
        let trimmed = head.trimmingCharacters(in: .whitespacesAndNewlines)
        if let rgb = Self.hexColor(trimmed) {
            return RowContent(kind: .color(red: rgb.0, green: rgb.1, blue: rgb.2), title: trimmed.uppercased(), detail: "")
        }
        if let url = Self.link(trimmed), let host = url.host() {
            let query = url.query().map { "?" + $0 } ?? ""
            return RowContent(kind: .link, title: host, detail: url.path() + query)
        }
        let raw = head.split(whereSeparator: \.isNewline).map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let lines = raw.map { $0.trimmingCharacters(in: .whitespaces) }
        if Code.looksLikeCode(lines) {
            let rest = (1..<min(lines.count, Code.rowLines)).map { Code.indent(of: raw[$0], past: raw[0]) + lines[$0] }
            return RowContent(kind: .code, title: lines[0], detail: rest.joined(separator: "\n"))
        }
        if lines.count > 1 { return RowContent(kind: .lines, title: lines[0], detail: lines[1]) }
        return RowContent(kind: .text, title: lines.first ?? "", detail: "")
    }

    /// Second line for secret and private rows. Nil for other rows.
    public func status(now: Date = Date()) -> String? {
        guard isPrivate || isSecret else { return nil }
        var status = "In memory until quit"
        if isLocked {
            status = "Encrypted, Touch ID to paste"
        } else if pinned {
            status = "Saved on this Mac"
        } else if let expiresAt {
            status = "Hides in \(max(1, Int((expiresAt.timeIntervalSince(now) / 60).rounded(.up)))) min"
        }
        return isPrivate ? "Private · " + status : status
    }

    /// Search that never looks inside private items or unmasked keys.
    public func matches(_ query: String) -> Bool {
        if title?.localizedStandardContains(query) == true { return true } // a name the user gave
        if isPrivate { return query.count >= 2 && "private".hasPrefix(query.lowercased()) }
        if kind == .image || isSecret {
            let c = content
            return c.title.localizedStandardContains(query) || c.detail.localizedStandardContains(query)
        }
        return (text ?? "").localizedStandardContains(query)
    }

    /// A hint so the user can tell clips apart: dots only under 4 characters, the first character
    /// from 4 to 11, and the first and last 2 from 12 on (4 characters of a short password is most of it).
    static func privateMask(_ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let flat = { (s: Substring) in String(s.map { $0.isNewline ? " " : $0 }) }
        if t.count < 4 { return "••••••" } // one character of a very short text gives away too much
        if t.count < 12 { return "\(flat(t.prefix(1)))  ••••••" }
        return "\(flat(t.prefix(2)))  ••••••  \(flat(t.suffix(2)))"
    }

    /// "#RGB" or "#RRGGBB" as 0...1 components.
    static func hexColor(_ text: String) -> (Double, Double, Double)? {
        guard text.first == "#", [4, 7].contains(text.count) else { return nil }
        var hex = String(text.dropFirst())
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard let value = UInt32(hex, radix: 16) else { return nil }
        return (Double(value >> 16 & 0xFF) / 255, Double(value >> 8 & 0xFF) / 255, Double(value & 0xFF) / 255)
    }

    /// A single http(s) URL and nothing else.
    static func link(_ text: String) -> URL? {
        guard !text.contains(where: \.isWhitespace), let url = URL(string: text),
              ["http", "https"].contains(url.scheme?.lowercased()) else { return nil }
        return url
    }
}
