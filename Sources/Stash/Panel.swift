import AppKit
import StashCore
import SwiftUI

@Observable
final class PanelModel {
    let store: Store
    var query = "" { didSet { selection = 0 } }
    var selection = 0
    var shown = 0 // bumped on each show, to refocus the search field
    var onPick: ((Item, _ plain: Bool) -> Void)?

    init(store: Store) { self.store = store }

    var visible: [Item] {
        let all = store.ordered
        guard !query.isEmpty else { return all }
        return all.filter { $0.text?.localizedCaseInsensitiveContains(query) ?? false }
    }

    var selected: Item? { visible.indices.contains(selection) ? visible[selection] : nil }

    func move(_ delta: Int) {
        selection = max(0, min(visible.count - 1, selection + delta))
    }
}

/// A panel that takes keyboard focus without making Stash the active app,
/// so ⌘V lands in the app the user was in.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class PanelController {
    let model: PanelModel
    private let panel: KeyPanel
    private var monitor: Any?

    init(store: Store) {
        model = PanelModel(store: store)
        panel = KeyPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 480),
            styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
            backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        [.closeButton, .miniaturizeButton, .zoomButton].forEach { panel.standardWindowButton($0)?.isHidden = true }
        panel.contentView = NSHostingView(rootView: PanelView(model: model))
        NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in self?.hide() }
    }

    func toggle() { panel.isVisible ? hide() : show() }

    func show() {
        model.query = ""
        model.selection = 0
        model.shown += 1
        positionAtMouse()
        panel.makeKeyAndOrderFront(nil)
        if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] in self?.handle($0) }
        }
    }

    func hide() {
        panel.orderOut(nil)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// Returns nil when the key was handled here, so the search field does not see it.
    private func handle(_ event: NSEvent) -> NSEvent? {
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift]) // ignore Caps Lock, fn
        switch (event.keyCode, mods) {
        case (126, _): model.move(-1)                                   // ↑
        case (125, _): model.move(1)                                    // ↓
        case (53, _): hide()                                            // esc
        case (36, let m): if let item = model.selected { model.onPick?(item, m.contains(.option)) } // ↵, ⌥↵
        case (35, .command): if let item = model.selected { model.store.togglePin(item.id) }       // ⌘P
        case (51, .command): if let item = model.selected { model.store.delete(item.id); model.move(0) } // ⌘⌫
        default: return event
        }
        return nil
    }

    private func positionAtMouse() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main!
        let size = panel.frame.size
        let area = screen.visibleFrame
        let x = min(max(mouse.x - size.width / 2, area.minX), area.maxX - size.width)
        let y = min(max(mouse.y - size.height, area.minY), area.maxY - size.height)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

struct PanelView: View {
    @Bindable var model: PanelModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search clipboard history", text: $model.query)
                .textFieldStyle(.plain)
                .font(.title3)
                .padding(12)
                .focused($searchFocused)
            Divider()
            if model.visible.isEmpty {
                Spacer()
                Text(model.query.isEmpty ? "Nothing copied yet" : "No matches").foregroundStyle(.secondary)
                Spacer()
            } else {
                list
            }
            Divider()
            Text("↵ paste   ⌥↵ plain text   ⌘P pin   ⌘⌫ delete   esc close")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(8)
        }
        .frame(width: 440, height: 480)
        .background(.regularMaterial)
        .onAppear { searchFocused = true }
        .onChange(of: model.shown) { searchFocused = true }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(model.visible.enumerated()), id: \.element.id) { index, item in
                        Row(item: item, store: model.store, selected: index == model.selection)
                            .id(item.id)
                            .onTapGesture { model.onPick?(item, false) }
                    }
                }
                .padding(6)
            }
            .onChange(of: model.selection) {
                if let id = model.selected?.id { proxy.scrollTo(id) }
            }
        }
    }
}

struct Row: View {
    let item: Item
    let store: Store
    let selected: Bool

    var body: some View {
        HStack(spacing: 8) {
            if item.kind == .image, let url = store.imageURL(for: item), let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().scaledToFit().frame(height: 48)
                Spacer()
            } else {
                Text(preview).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            }
            if item.isSecret && !item.pinned {
                Image(systemName: "lock.fill").help("Looks like a key. Hidden here, kept in memory only, never saved to disk.")
            }
            if item.pinned { Image(systemName: "pin.fill") }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(selected ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
    }

    private var preview: String {
        // Mask before cutting, so a key cut in half is still hidden.
        let masked = Secrets.masked(String((item.text ?? "").prefix(2000)))
        let text = masked.prefix(300).split(whereSeparator: \.isNewline).joined(separator: " ⏎ ")
        return text.trimmingCharacters(in: .whitespaces)
    }
}
