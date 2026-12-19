import Foundation

/// Something the user can do with a history item. The one place that decides which actions an
/// item allows: the panel shows this list, and the store refuses anything not in it.
public struct ItemAction: Equatable {
    public enum Kind: Equatable { case paste, plainText, pin, rename, privacy, delete }

    public let kind: Kind
    /// Shortcut, as shown on a keycap. Empty for a menu-only action, which the footer leaves out.
    public let key: String
    /// Short label for the footer.
    public let label: String
    /// Title for the right-click menu.
    public let menuTitle: String
}

extension Item {
    public var actions: [ItemAction] {
        var result = [ItemAction(kind: .paste, key: "↵", label: "Paste", menuTitle: "Paste")]
        // A key has no formatting to drop, unless it is shown masked as private.
        if kind == .text && (!isSecret || isPrivate) {
            result.append(ItemAction(kind: .plainText, key: "⌥↵", label: "Plain text", menuTitle: "Paste as Plain Text"))
        }
        // Private items stay in memory, so they cannot be pinned to disk.
        if !isPrivate {
            let label = pinned ? "Unpin" : (isSecret ? "Pin to disk" : "Pin")
            result.append(ItemAction(kind: .pin, key: "⌘P", label: label, menuTitle: pinned ? "Unpin" : label))
        }
        if pinned {
            result.append(ItemAction(kind: .rename, key: "", label: "Rename", menuTitle: "Rename…"))
        }
        if kind == .text {
            let menu = isPrivate ? "Remove Privacy" : (pinned ? "Unpin and Make Private" : "Make Private")
            result.append(ItemAction(kind: .privacy, key: "⌘L", label: isPrivate ? "Unmark" : "Private", menuTitle: menu))
        }
        result.append(ItemAction(kind: .delete, key: "⌘⌫", label: "Delete", menuTitle: "Delete"))
        return result
    }

    public func allows(_ kind: ItemAction.Kind) -> Bool { actions.contains { $0.kind == kind } }
}
