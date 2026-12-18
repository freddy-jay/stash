import AppKit
import Carbon.HIToolbox
import StashCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    var store: Store!
    var watcher: Watcher!
    var panel: PanelController!
    var statusItem: NSStatusItem!

    func applicationDidFinishLaunching(_ note: Notification) {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Stash")
        // Optional secret timer: defaults write io.github.freddy-jay.stash secretTTL -int 120
        store = Store(dir: dir, privacyKey: Keychain.privacyKey(), secretTTL: UserDefaults.standard.double(forKey: "secretTTL"))
        watcher = Watcher(store: store)
        watcher.start()

        panel = PanelController(store: store)
        panel.model.onPick = { [unowned self] item, plain in paste(item, plain: plain) }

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
        menu.addItem(withTitle: "Quit Stash", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu

        Paster.askForAccessibility()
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

    func paste(_ item: Item, plain: Bool) {
        panel.hide()
        watcher.poll() // record a copy made since the last tick, before we overwrite it
        guard Paster.write(item, store: store, plain: plain) else { return }
        watcher.skipCurrent()
        store.bump(item.id)
        // Give focus a moment to return to the app in front, then send ⌘V.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { Paster.pressCommandV() }
    }
}
