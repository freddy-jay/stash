import Foundation

/// Guesses whether a clip is source code, so its row can look like code. Nothing else depends
/// on it. When in doubt it says no: prose set as code looks worse than code set as prose.
enum Code {
    /// Most lines of code a row shows.
    static let rowLines = 5

    /// Marks that prose almost never has. One is enough for a clip of a single line.
    private static let strong = regex([
        #"^```"#,
        #"^#!/"#,
        #"\{$"#,
        #"^[}\])]+[;,]?$"#,
        #"^\} (else|catch|finally|while)\b"#,
        #"[)\]}"'`];$"#,
        #"^\S.* [-+*/]?= .*;$"#,
        #"^(return|import|using|package|throw|typedef)\b.*;$"#,
        #"^((export|default|public|private|static|async|final|pub|override|internal) )*(func|def|fn|function)\s+\w+\s*[(<]"#,
        #"^class \w+(\(.*\))?:$"#,
        #"^(export )?(const|let|var|val)\s+(mut\s+)?(\w+(\s*:[^=]+)?|[{\[(][^=]*)\s*=\s*\S"#,
        #"^from [\w.]+ import \S"#,
        #"^import .+ from ["']"#,
        #"^#include\s*[<"]"#,
        #"</\w[\w-]*>$"#,
        #"^<\w[\w-]*(\s+[\w:@-]+=["{].*)>$"#,
        #"^(SELECT\s.+\sFROM\s|INSERT INTO |UPDATE \w+ SET |CREATE TABLE |ALTER TABLE |DELETE FROM )"#,
        #"^(?i:select)\s+\*\s+(?i:from)\s"#,
        #"^\$ [a-z]"#,
        #"^(sudo |npx )?(git|npm|npx|pnpm|yarn|bun|brew|docker|kubectl|curl|cargo|swift|python3?|pip3?|ssh|grep|find|ls|rm|chmod|tar)\s(.*\s)?--?[a-zA-Z]"#,
    ])

    /// Marks that prose can have now and then. They count only next to others.
    private static let weak = regex([
        #"^import [\w.]+$"#,
        #"^(if|for|while|elif|else|with|switch|guard|try|except|case)\b.*:$"#,
        #"^(if|for|while|switch|catch)\s*\(.*\)"#,
        #"=>|&&|\|\||(^|[^=])[!=]==?($|[^=])"#,
        #"^[\w.]+\(.*\)[;,]?$"#,
        #"^[\w.\[\]]+(\s*:\s*[\w\[\]]+)?\s*[-+*/]?=\s*\S"#,
        #"^(//|/\*|\*/|<!--)"#,
        #"^</?\w[\w-]*\s*/?>"#,
        #"^"[^"]+"\s*:\s*\S"#,
        #"^[a-z-]+:\s*[^;]+;$"#,
        #"^(SELECT|FROM|WHERE|AND|((LEFT|RIGHT|INNER) )?JOIN|GROUP BY|ORDER BY|LIMIT|VALUES|SET)\b"#,
        #"^(return|break|continue|yield|await|throw|raise)\b"#,
    ])

    private static func regex(_ patterns: [String]) -> NSRegularExpression {
        // The patterns are constants, so a bad one fails the first test that runs.
        try! NSRegularExpression(pattern: patterns.map { "(?:\($0))" }.joined(separator: "|"))
    }

    private static func found(_ regex: NSRegularExpression, in line: String) -> Bool {
        regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    /// `lines` are the clip's first lines, trimmed, with no empty ones.
    static func looksLikeCode(_ lines: [String]) -> Bool {
        let lines = lines.prefix(40)
        if lines.count == 1 { return found(strong, in: lines[0]) }
        let marked = lines.filter { found(strong, in: $0) || found(weak, in: $0) }.count
        return marked >= 2 && marked * 5 >= lines.count * 2
    }

    /// How far `line` is indented past `first`, as spaces, so the row's other lines keep
    /// their place under the first. A tab counts as 4, and 16 is the most a row has room for.
    static func indent(of line: String, past first: String) -> String {
        let width = { (s: String) in
            s.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        }
        return String(repeating: " ", count: min(16, max(0, width(line) - width(first))))
    }
}
