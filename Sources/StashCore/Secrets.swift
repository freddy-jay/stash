import Foundation

/// Detects text that looks like a credential, so it can expire fast and stay off disk.
public enum Secrets {
    /// Each key must not follow a letter or digit. "_" may come before it, as in MY_KEY_sk-...
    static let patterns: [NSRegularExpression] = [
        #"(?<![A-Za-z0-9])sk-[A-Za-z0-9_-]{20,}"#,                 // OpenAI, Anthropic
        #"(?<![A-Za-z0-9])[sr]k_live_[A-Za-z0-9]{20,}"#,           // Stripe
        #"(?<![A-Za-z0-9])gh[pousr]_[A-Za-z0-9]{36,}"#,            // GitHub token
        #"(?<![A-Za-z0-9])github_pat_[A-Za-z0-9_]{22,}"#,          // GitHub fine-grained token
        #"(?<![A-Za-z0-9])AKIA[0-9A-Z]{16}\b"#,                    // AWS access key id
        #"(?<![A-Za-z0-9])AIza[0-9A-Za-z_-]{35}\b"#,               // Google API key
        #"(?<![A-Za-z0-9])xox[abprs]-[A-Za-z0-9-]{10,}"#,          // Slack
        #"(?<![A-Za-z0-9])eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"#, // JWT
        #"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(?:-----END [A-Z ]*PRIVATE KEY-----|$)"#, // PEM block, header to END
    ].map { try! NSRegularExpression(pattern: $0) }

    /// Catch-all for keys with no known prefix: the whole copy is one long word that mixes
    /// upper case, lower case and digits. Git hashes and UUIDs are lower case, so they pass.
    static let genericKey = try! NSRegularExpression(
        pattern: #"^(?=[^\s]*[a-z])(?=[^\s]*[A-Z])(?=[^\s]*[0-9])[A-Za-z0-9_+/=.-]{24,}$"#)

    public static func looksSecret(_ text: String) -> Bool {
        !matches(in: text).isEmpty
    }

    /// The text with each secret shortened to its first 6 and last 4 characters, for display.
    public static func masked(_ text: String) -> String {
        var result = text
        for range in matches(in: text).reversed() {
            let secret = text[range]
            guard secret.count > 12 else { continue }
            result.replaceSubrange(range, with: "\(secret.prefix(6))…\(secret.suffix(4)) ••••")
        }
        return result
    }

    /// Ranges of secrets in the text, sorted, without overlaps.
    static func matches(in text: String) -> [Range<String.Index>] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let nsText = text as NSString
        let full = NSRange(location: 0, length: nsText.length)
        var found = patterns.flatMap { $0.matches(in: text, range: full).map(\.range) }
        let trimmedRange = nsText.range(of: trimmed)
        if !trimmed.isEmpty, genericKey.firstMatch(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)) != nil {
            found.append(trimmedRange)
        }
        var result: [Range<String.Index>] = []
        for r in found.sorted(by: { ($0.location, -$0.length) < ($1.location, -$1.length) }) { // longest first at each start
            guard let range = Range(r, in: text) else { continue }
            if let last = result.last, range.lowerBound < last.upperBound { continue }
            result.append(range)
        }
        return result
    }
}
