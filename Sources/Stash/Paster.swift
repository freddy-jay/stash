import AppKit
import ApplicationServices
import StashCore
import os

let log = Logger(subsystem: "io.github.freddy-jay.stash", category: "app")

enum Paster {
    /// Returns false, and leaves the clipboard as it was, if the item cannot be read.
    @discardableResult
    static func write(_ item: Item, store: Store, plain: Bool) -> Bool {
        let pb = NSPasteboard.general
        switch item.kind {
        case .text:
            pb.clearContents()
            if !plain, let rtf = item.rtf { pb.setData(rtf, forType: .rtf) }
            pb.setString(item.text ?? "", forType: .string)
        case .image:
            guard let url = store.imageURL(for: item), let data = try? Data(contentsOf: url) else { return false }
            pb.clearContents()
            pb.setData(data, forType: .png)
        }
        return true
    }

    /// Sends ⌘V to the app in front. Needs the Accessibility permission.
    /// Without it, the item is still on the clipboard and the user can press ⌘V.
    static func pressCommandV() {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
        guard AXIsProcessTrusted() else {
            log.error("paste: no Accessibility permission, front=\(front, privacy: .public)")
            askForAccessibility()
            return
        }
        log.info("paste: sending cmd+V to \(front, privacy: .public)")
        let source = CGEventSource(stateID: .combinedSessionState)
        let vKey: CGKeyCode = 9
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    static func askForAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }
}
