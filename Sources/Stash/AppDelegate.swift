import AppKit
import Carbon.HIToolbox
import StashCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    var store: Store!
    var clipboard: Clipboard!
    var panel: PanelController!
    var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ note: Notification) {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Stash")
        // Optional secret timer: defaults write io.github.freddy-jay.stash secretTTL -int 120
        store = Store(dir: dir, privacyKey: Keychain.privacyKey(), vaultKey: Keychain.vaultKey(),
                      secretTTL: UserDefaults.standard.double(forKey: "secretTTL"))
        clipboard = Clipboard(store: store)
        clipboard.start()

        panel = PanelController(store: store)
        panel.model.onPick = { [unowned self] item, plain in paste(item, plain: plain) }
        panel.model.onCopy = { [unowned self] in clipboard.copy($0) }

        Hotkey.register(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(cmdKey | shiftKey)) { [unowned self] in
            panel.toggle()
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Self.menuBarIcon()
        statusItem.button?.setAccessibilityLabel("Stash")
        let menu = NSMenu()
        menu.addItem(withTitle: "Show History (⌘⇧V)", action: #selector(showPanel), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Clear History (keeps pins)", action: #selector(clear), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Launch at Login", action: #selector(toggleLoginItem), keyEquivalent: "").target = self
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        menu.addItem(withTitle: "Check for Updates (you have \(version))…", action: #selector(openReleases), keyEquivalent: "")
            .target = self
        menu.addItem(withTitle: "Quit Stash", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu

        Clipboard.askForAccessibility()
    }

    /// 16 pt template image, so the menu bar tints it for light and dark.
    static func menuBarIcon() -> NSImage? {
        let style = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium, scale: .medium)
            .applying(.preferringMonochrome())
        guard let mark = NSImage(systemSymbolName: "list.clipboard", accessibilityDescription: "Stash")?
            .withSymbolConfiguration(style) else { return nil }
        let icon = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in
            mark.draw(in: NSRect(x: 0.75, y: -1, width: 15, height: 19))
            return true
        }
        icon.isTemplate = true
        return icon
    }

    @objc func showPanel() { panel.show() }
    @objc func clear() { store.clearUnpinned() }
    @objc func toggleLoginItem() { LoginItem.toggle() }
    /// Runs each time the menu opens, so the checkmark follows changes made in System Settings.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleLoginItem) { item.state = LoginItem.isOn ? .on : .off }
        return true
    }
    /// Opens the latest release in the browser. Stash itself never uses the network (SECURITY.md).
    @objc func openReleases() {
        NSWorkspace.shared.open(URL(string: "https://github.com/freddy-jay/stash/releases/latest")!)
    }

    func paste(_ item: Item, plain: Bool) {
        panel.hide()
        guard item.isLocked else { return clipboard.paste(item, plain: plain) }
        Unlock.run(reason: "paste a private clip") { [self] in
            // The keychain may have been locked at launch; try it again.
            if !store.canSealPins, let key = Keychain.vaultKey() { store.setVaultKey(key) }
            guard let open = store.reveal(item.id) else {
                log.error("paste: cannot open a private pin")
                return
            }
            // Wait for the Touch ID sheet to go, so ⌘V reaches the app the user was in.
            clipboard.paste(open, plain: plain, after: 0.3)
        }
    }
}
