import Foundation

/// What the larger preview beside the panel shows for the selected clip.
public enum ClipPreview: Equatable {
    case image
    case code(String)
    case text(String)

    /// Most characters of a clip the preview lays out, so a huge copy does not slow the panel.
    public static let limit = 20_000

    /// About what a row fits at the panel's smallest width.
    static let rowText = 40, rowCode = 34
}

extension Item {
    /// The clip with only `part` of its text, to paste. Drops the formatting, which is of the whole text.
    public func cut(to part: String) -> Item {
        var item = self
        item.text = part
        item.rtf = nil
        item.html = nil
        return item
    }

    /// Nil when the row already shows the whole clip, and always for private clips and detected
    /// keys: the preview must never show what the row hides.
    public var preview: ClipPreview? {
        if kind == .image { return .image }
        guard !isPrivate, !isLocked, !isSecret, let text else { return nil }
        let isCode = content.kind == .code
        // Blank lines around the clip go. The first line keeps its indent, so code stays aligned.
        let start = text.firstIndex { !$0.isWhitespace } ?? text.endIndex
        let lineStart = text[..<start].lastIndex(where: \.isNewline).map(text.index(after:)) ?? text.startIndex
        var shown = String(text[lineStart...].prefix(ClipPreview.limit))
        while shown.last?.isWhitespace == true { shown.removeLast() }

        let lines = shown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let fits = lines.count <= (isCode ? Code.rowLines : 2)
            && lines.allSatisfy { $0.count <= (isCode ? ClipPreview.rowCode : ClipPreview.rowText) }
        if fits { return nil }
        return isCode ? .code(shown) : .text(shown)
    }
}
