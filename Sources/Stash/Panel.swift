import AppKit
import ImageIO
import StashCore
import SwiftUI

@Observable
final class PanelModel {
    let store: Store
    /// The search field writes its text back on focus changes, so only a real change resets the selection.
    var query = "" { didSet { if query != oldValue { selectFirst() } } }
    var selectedID: UUID? { didSet { if selectedID != oldValue { markedText = nil } } }
    /// The text marked with the mouse in the preview. See `part`.
    var markedText: String?
    var hoveredID: UUID?
    /// The pinned item whose name field is open.
    var renamingID: UUID?
    var shown = 0 // bumped on each show, to refocus the search field
    var onPick: ((Item, _ plain: Bool) -> Void)?
    var onCopy: ((String) -> Void)?
    /// Called when the selected clip gets or loses a larger preview.
    var onPreviewChange: (() -> Void)?

    init(store: Store) { self.store = store }

    var visible: [Item] {
        let all = store.ordered
        return query.isEmpty ? all : all.filter { $0.matches(query) }
    }

    var selected: Item? { visible.first { $0.id == selectedID } }

    /// The newest recent item, or the first match while searching.
    func selectFirst() {
        let items = visible
        selectedID = (query.isEmpty ? items.first { !$0.pinned } ?? items.first : items.first)?.id
    }

    func move(_ delta: Int) {
        let items = visible
        guard !items.isEmpty else { return }
        let i = items.firstIndex { $0.id == selectedID } ?? 0
        selectedID = items[max(0, min(items.count - 1, i + delta))].id
        hoveredID = nil
    }

    /// The part of the selected clip marked in the preview. Paste and copy use it in place of the whole clip.
    var part: String? { selected?.preview == nil ? nil : markedText }

    func pick(plain: Bool) {
        guard var item = selected else { return }
        if let part {
            item.text = part
            item.rtf = nil // the formatting is of the whole clip
            item.html = nil
        }
        onPick?(item, plain && item.allows(.plainText))
    }
    /// Unpinning a private pin opens it, so it asks for Touch ID first.
    func togglePin(_ item: Item? = nil) {
        guard let item = item ?? selected else { return }
        whenUnlocked(item, reason: "unpin a private clip") { [store] in store.togglePin(item.id) }
    }

    /// Removing privacy from a private pin opens it, so it asks for Touch ID first.
    func togglePrivate(_ item: Item? = nil) {
        guard let item = item ?? selected else { return }
        markedText = nil // the preview closes or opens
        whenUnlocked(item, reason: "remove privacy from a pinned clip") { [store] in store.togglePrivate(item.id) }
    }

    private func whenUnlocked(_ item: Item, reason: String, _ action: @escaping () -> Void) {
        if item.isLocked { Unlock.run(reason: reason, action) } else { action() }
    }
    func startRename() { if let selected, selected.allows(.rename) { renamingID = selected.id } }

    /// Saves the name, or closes the field with no change when `title` is nil.
    /// Acts only for the open field, so a field that closes late cannot touch another item's.
    func finishRename(_ id: UUID, _ title: String?) {
        guard id == renamingID else { return }
        if let title { store.rename(id, to: title) }
        renamingID = nil
    }

    func delete() {
        let items = visible
        guard let i = items.firstIndex(where: { $0.id == selectedID }) else { return }
        store.delete(items[i].id)
        let rest = visible
        selectedID = rest.isEmpty ? nil : rest[min(i, rest.count - 1)].id
    }
}

/// A panel that takes keyboard focus without making Stash the active app,
/// so ⌘V lands in the app the user was in.
final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class PanelController {
    static let size = NSSize(width: 480, height: 488)
    /// Smallest size that still fits the footer with five actions.
    static let minSize = NSSize(width: 480, height: 320)
    let model: PanelModel
    private let panel: KeyPanel
    private let preview: PreviewPanel
    private var monitor: Any?

    init(store: Store) {
        model = PanelModel(store: store)
        preview = PreviewPanel(model: model)
        panel = KeyPanel(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.minSize = Self.minSize
        panel.setFrameAutosaveName("StashPanel") // keeps the size the user picks across launches
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false

        let background = Self.background(PanelView(model: model), size: Self.size)
        let edges = ResizeEdges(frame: background.bounds)
        edges.autoresizingMask = [.width, .height]
        background.addSubview(edges)
        panel.contentView = background

        NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in self?.hide() }
        for name in [NSWindow.didResizeNotification, NSWindow.didMoveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: panel, queue: .main) { [weak self] _ in
                self?.updatePreview()
            }
        }
        model.onPreviewChange = { [weak self] in self?.updatePreview() }
    }

    private func updatePreview() {
        if panel.isVisible, model.selected?.preview != nil { preview.show(beside: panel) } else { preview.hide() }
    }

    func toggle() { panel.isVisible ? hide() : show() }

    func show() {
        model.query = ""
        model.selectFirst()
        model.markedText = nil
        model.hoveredID = nil
        model.renamingID = nil
        model.shown += 1
        centerOnScreen()
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        preview.alphaValue = 0
        updatePreview()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            preview.animator().alphaValue = 1
        }
        if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] in self?.handle($0) }
        }
    }

    /// Closes at once, with no fade: the panel must stop being key before Stash sends ⌘V (see Clipboard.paste).
    func hide() {
        model.renamingID = nil
        preview.hide()
        panel.orderOut(nil)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// Returns nil when the key was handled here, so the search field does not see it.
    private func handle(_ event: NSEvent) -> NSEvent? {
        if model.renamingID != nil {
            if event.keyCode == 53, let id = model.renamingID { model.finishRename(id, nil); return nil } // esc closes the name field only
            return event // ↵ and all other keys go to the name field
        }
        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift]) // ignore Caps Lock, fn
        switch (event.keyCode, mods) {
        case (126, _): model.move(-1)                    // ↑
        case (125, _): model.move(1)                     // ↓
        case (53, _): hide()                             // esc
        case (36, let m): model.pick(plain: m.contains(.option)) // ↵, ⌥↵
        case (35, .command): model.togglePin()           // ⌘P
        case (37, .command): model.togglePrivate()       // ⌘L
        case (15, .command): model.startRename()         // ⌘R
        case (40, .command): model.query = ""            // ⌘K
        case (51, .command): model.delete()              // ⌘⌫
        case (8, .command):                              // ⌘C, for text marked in the preview
            guard let part = model.part else { return event }
            model.onCopy?(part)
        default: return event
        }
        return nil
    }

    /// Centers the panel on the screen with the mouse, so it opens where the user looks.
    private func centerOnScreen() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main!
        let area = screen.visibleFrame
        let size = NSSize(width: min(panel.frame.width, area.width), height: min(panel.frame.height, area.height))
        panel.setFrame(NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2,
                              width: size.width, height: size.height), display: false)
    }

    /// `view` on the system material, kept in its active look: Stash itself is never the active app.
    static func background(_ view: some View, size: NSSize) -> NSVisualEffectView {
        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.maskImage = roundedMask(radius: 20)
        let content = NSHostingView(rootView: view)
        content.sizingOptions = [] // the window sets the size, so the user can resize it
        content.frame = background.bounds
        content.autoresizingMask = [.width, .height]
        background.addSubview(content)
        return background
    }

    private static func roundedMask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

// MARK: - Views

struct PanelView: View {
    @Bindable var model: PanelModel
    @FocusState private var searchFocused: Bool

    var body: some View {
        let items = model.visible
        VStack(spacing: 0) {
            header(count: items.count)
            Divider()
            Group {
                if items.isEmpty { empty } else { list(items) }
            }
            .frame(maxHeight: .infinity)
            Divider()
            Footer(model: model)
        }
        .frame(minWidth: PanelController.minSize.width, maxWidth: .infinity,
               minHeight: PanelController.minSize.height, maxHeight: .infinity)
        .overlay(PanelBorder())
        .onAppear { focusSearch() }
        .onChange(of: model.selected?.preview != nil) { model.onPreviewChange?() }
        .onChange(of: model.shown) { focusSearch() }
        .onChange(of: model.renamingID) {
            if model.renamingID == nil { focusSearch() } else { searchFocused = false } // the name field takes it
        }
    }

    /// Sets focus on the next turn of the run loop, once the panel is key. Clears it first:
    /// setting `true` when SwiftUI already thinks it is true does nothing, even if the field
    /// lost first responder in the meantime (as after a Touch ID sheet).
    private func focusSearch() {
        searchFocused = false
        DispatchQueue.main.async { searchFocused = true }
    }

    private func header(count: Int) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 32)
                .accessibilityHidden(true)
            TextField("Search clipboard", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 18))
                .focused($searchFocused)
            if !model.query.isEmpty {
                Text("\(count) \(count == 1 ? "result" : "results")").meta(weight: .medium)
                Button { model.query = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 15)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear search (⌘K)")
            } else if count > 0 {
                Text("\(count) \(count == 1 ? "item" : "items")").meta(weight: .medium)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, 16)
        .frame(height: 56)
        .background(DragArea())
    }

    private func list(_ items: [Item]) -> some View {
        let pinned = items.filter(\.pinned)
        let recent = items.filter { !$0.pinned }
        return ScrollViewReader { proxy in
            ScrollView {
                TimelineView(.periodic(from: .now, by: 30)) { timeline in
                    // One ForEach for both sections: with one per section, a LazyVStack kept the
                    // old row (and its menu) for a clip that moved between them, such as one just pinned.
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(items) { item in
                            if item.id == pinned.first?.id { header("Pinned") }
                            if item.id == recent.first?.id {
                                if !pinned.isEmpty { Spacer().frame(height: 8) }
                                header("Recent")
                            }
                            row(item, now: timeline.date)
                        }
                    }
                    .padding(.bottom, 8)
                }
            }
            .onChange(of: model.selectedID) {
                if let id = model.selectedID { proxy.scrollTo(id) }
            }
        }
    }

    private func header(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 16)
            .frame(height: 24)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ item: Item, now: Date) -> some View {
        Row(item: item, store: model.store, query: model.query, now: now,
            selected: item.id == model.selectedID, hovered: item.id == model.hoveredID,
            onRename: item.id == model.renamingID ? { model.finishRename(item.id, $0) } : nil)
            .id(item.id)
            .padding(.horizontal, 8)
            .onHover { inside in
                if inside { model.hoveredID = item.id } else if model.hoveredID == item.id { model.hoveredID = nil }
            }
            .onTapGesture { if item.id != model.renamingID { model.onPick?(item, false) } }
            .contextMenu { menu(for: item) }
    }

    @ViewBuilder
    private func menu(for item: Item) -> some View {
        ForEach(item.actions, id: \.key) { action in
            if action.kind == .delete { Divider() }
            Button(action.menuTitle) { perform(action.kind, on: item) }
                .keyboardShortcut(Self.shortcut(action.key)) // shown in the menu; PanelController.handle owns the keys
        }
    }

    /// "⌘P", "⌥↵", "⌘⌫" as a shortcut the menu can show.
    static func shortcut(_ key: String) -> KeyboardShortcut? {
        var mods: EventModifiers = []
        var rest = Substring(key)
        if rest.first == "⌘" { mods.insert(.command); rest = rest.dropFirst() }
        if rest.first == "⌥" { mods.insert(.option); rest = rest.dropFirst() }
        switch rest {
        case "↵": return KeyboardShortcut(.return, modifiers: mods)
        case "⌫": return KeyboardShortcut(.delete, modifiers: mods)
        default: return rest.count == 1 ? KeyboardShortcut(KeyEquivalent(Character(rest.lowercased())), modifiers: mods) : nil
        }
    }

    private func perform(_ kind: ItemAction.Kind, on item: Item) {
        switch kind {
        case .paste: model.onPick?(item, false)
        case .plainText: model.onPick?(item, true)
        case .pin: model.togglePin(item)
        case .rename: model.selectedID = item.id; model.startRename()
        case .privacy: model.togglePrivate(item)
        case .delete: model.selectedID = item.id; model.delete()
        }
    }

    private var empty: some View {
        let first = model.query.isEmpty
        return VStack(spacing: 0) {
            Image(systemName: first ? "list.clipboard" : "magnifyingglass")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(first ? "Nothing copied yet" : "No matches")
                .font(.system(size: 17, weight: .semibold))
                .padding(.top, 16)
            Group {
                if first {
                    Text("Copy something, then press ⌘⇧V to find it here.\nStash keeps your history on this Mac.")
                } else {
                    Text("Try a different word or clear your search.")
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            .padding(.top, 8)
        }
        .padding(.bottom, 24)
    }
}

/// The thin line around the panel and the preview.
struct PanelBorder: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        RoundedRectangle(cornerRadius: 20)
            .strokeBorder(contrast == .increased ? Color.primary : Color.primary.opacity(scheme == .dark ? 0.30 : 0.18),
                          lineWidth: contrast == .increased ? 1.5 : 0.5)
    }
}

struct Row: View {
    let item: Item
    let store: Store
    let query: String
    let now: Date
    let selected: Bool
    let hovered: Bool
    /// Set while the name field is open in place of the title.
    var onRename: ((String?) -> Void)? = nil
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let content = item.content
        HStack(spacing: 8) {
            leading(content).frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                if let onRename {
                    RenameField(initial: item.title ?? "", done: onRename)
                } else {
                    title(content)
                }
                subtitle(content)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if selected { symbol("return", 12, .semibold).accessibilityLabel("Return pastes") }
            if item.pinned { symbol("pin.fill", 11).accessibilityLabel("Pinned") }
            AppIcon(bundleID: item.sourceApp).frame(width: 20, height: 20)
            Text(RowContent.age(from: item.date, now: now))
                .meta()
                .monospacedDigit()
                .frame(minWidth: 24, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, content.kind == .code ? 6 : 0) // code rows grow with their lines
        .frame(minHeight: Self.isShort(content) ? 40 : 48)
        .background(background)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    static let codeFont = Font.system(size: 12, design: .monospaced)

    static func isShort(_ content: RowContent) -> Bool {
        guard content.detail.isEmpty else { return false } // a named clip shows its text below
        if case .color = content.kind { return true }
        return content.kind == .text || content.kind == .code
    }

    @ViewBuilder
    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        let increased = contrast == .increased
        if selected {
            shape.fill(Color.accentColor.opacity(0.16))
                .overlay(increased ? shape.strokeBorder(Color.primary, lineWidth: 2) : nil)
        } else if hovered {
            shape.fill(Color.primary.opacity(increased ? 0.12 : 0.06))
                .overlay(increased ? shape.strokeBorder(Color.secondary, lineWidth: 1) : nil)
        }
    }

    @ViewBuilder
    private func leading(_ content: RowContent) -> some View {
        switch content.kind {
        case .image:
            Thumbnail(url: store.imageURL(for: item))
        case let .color(red, green, blue):
            // Clipboard content, never an interface accent.
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(.sRGB, red: red, green: green, blue: blue))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.5))
                .frame(width: 24, height: 24)
        case .link: symbol("link", 16, .medium).foregroundStyle(.secondary)
        case .secret: symbol("lock", 16, .medium).foregroundStyle(.secondary)
        case .private: symbol("lock.fill", 16, .medium).foregroundStyle(.secondary)
        case .code: symbol("chevron.left.forwardslash.chevron.right", 14, .medium).foregroundStyle(.secondary)
        case .text, .lines: symbol("text.alignleft", 16, .medium).foregroundStyle(.secondary)
        }
    }

    private func title(_ content: RowContent) -> some View {
        let code = content.kind == .code
        let plain = content.kind == .text || content.kind == .lines || code
        let highlight = plain || content.kind == .link
        return Text(highlight ? Self.highlighted(content.title, query) : AttributedString(content.title))
            .font(code && item.title == nil ? Self.codeFont : .system(size: 13, weight: plain ? .regular : .medium)) // a name is not code
            .lineLimit(1)
            .truncationMode(.tail)
    }

    @ViewBuilder
    private func subtitle(_ content: RowContent) -> some View {
        if let status = item.status(now: now) {
            HStack(spacing: 4) {
                if item.expiresAt != nil && !item.pinned { symbol("timer", 10, .medium) }
                Text(status)
            }
            .meta()
        } else if content.kind == .lines {
            Text(Self.highlighted(content.detail, query)).font(.system(size: 13)).lineLimit(1)
        } else if content.kind == .code {
            // One Text per line, so a long line is cut and does not wrap.
            let lines = content.detail.split(separator: "\n").map(String.init)
            ForEach(lines.indices, id: \.self) { i in
                Text(Self.highlighted(lines[i], query)).font(Self.codeFont).foregroundStyle(.secondary).lineLimit(1)
            }
        } else if content.kind == .image, let size = Thumbnail.pixelSize(store.imageURL(for: item)) {
            Text("\(Int(size.width)) × \(Int(size.height)) pixels").meta()
        } else if !content.detail.isEmpty {
            Text(Self.highlighted(content.detail, query)).meta().lineLimit(1).truncationMode(.middle)
        }
    }

    private func symbol(_ name: String, _ size: CGFloat, _ weight: Font.Weight = .regular) -> some View {
        Image(systemName: name).font(.system(size: size, weight: weight))
    }

    /// Bold and underline the search matches.
    static func highlighted(_ text: String, _ query: String) -> AttributedString {
        var result = AttributedString(text)
        for found in matches(in: text, query) {
            if let range = Range(found, in: result) {
                result[range].inlinePresentationIntent = .stronglyEmphasized
                result[range].underlineStyle = .single
            }
        }
        return result
    }

    static func matches(in text: String, _ query: String) -> [Range<String.Index>] {
        guard !query.isEmpty else { return [] }
        var result: [Range<String.Index>] = []
        var start = text.startIndex
        while let found = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: start..<text.endIndex),
              !found.isEmpty {
            result.append(found)
            start = found.upperBound
        }
        return result
    }
}

/// Name field for a pinned item. ↵ saves, esc or a click elsewhere closes it with no change.
struct RenameField: View {
    let done: (String?) -> Void
    @State private var text: String
    @FocusState private var focused: Bool

    init(initial: String, done: @escaping (String?) -> Void) {
        self.done = done
        _text = State(initialValue: initial)
    }

    var body: some View {
        TextField("Name", text: $text)
            .textFieldStyle(.plain)
            .font(.system(size: 13, weight: .medium))
            .focused($focused)
            .onAppear { DispatchQueue.main.async { focused = true } } // once the field is in the window
            .onSubmit { done(text) }
            .onChange(of: focused) { if !focused { done(nil) } }
    }
}

struct Footer: View {
    let model: PanelModel

    var body: some View {
        let actions = self.actions
        HStack(spacing: 12) {
            ForEach(actions, id: \.key) { action in
                HStack(spacing: 8) {
                    Keycap(label: action.key)
                    Text(action.label).font(.system(size: 11))
                }
                .fixedSize()
            }
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Keycap(label: "esc")
                if actions.count < 5 { Text("Close").font(.system(size: 11)) }
            }
            .fixedSize()
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
        .background(DragArea())
    }

    private var actions: [(key: String, label: String)] {
        guard let item = model.selected else {
            return model.query.isEmpty ? [] : [("⌘K", "Clear search")]
        }
        // Six actions do not fit at the panel's smallest width. A pinned clip shows Rename and
        // leaves out Private; the right-click menu still lists both.
        return item.actions.filter { $0.kind != (item.pinned ? .privacy : .rename) }.map { ($0.key, $0.label) }
    }

}

struct Keycap: View {
    let label: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4)
        let increased = contrast == .increased
        return Text(label)
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 5)
            .frame(minWidth: 20, minHeight: 18)
            .background(shape.fill(Color.primary.opacity(scheme == .dark ? 0.13 : 0.065)))
            .overlay(shape.strokeBorder(increased ? Color.primary : Color.primary.opacity(0.16),
                                        lineWidth: increased ? 1 : 0.5))
    }
}

/// Small image preview and pixel size, read once per file and cached.
struct Thumbnail: View {
    let url: URL?
    private static var cache: [URL: (image: NSImage, size: CGSize)] = [:]

    var body: some View {
        if let url, let entry = Self.load(url) {
            Image(nsImage: entry.image)
                .resizable()
                .scaledToFill()
                .frame(width: 32, height: 24)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.primary.opacity(0.22), lineWidth: 0.5))
        } else {
            Image(systemName: "photo").font(.system(size: 18)).foregroundStyle(.secondary)
        }
    }

    static func pixelSize(_ url: URL?) -> CGSize? { url.flatMap(load)?.size }

    private static func load(_ url: URL) -> (image: NSImage, size: CGSize)? {
        if let hit = cache[url] { return hit }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              let thumb = scaled(source, maxPixels: 96)
        else { return nil }
        let entry = (NSImage(cgImage: thumb, size: .zero), CGSize(width: width, height: height))
        cache[url] = entry
        return entry
    }

    /// The small cached image, to show while a larger one loads.
    static func image(_ url: URL) -> NSImage? { load(url)?.image }

    /// The image scaled down to `maxPixels` on its longer side. Slow for a large file, so it
    /// may run off the main thread.
    nonisolated static func scaled(_ source: CGImageSource, maxPixels: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ] as CFDictionary)
    }
}

/// The icon of the app a clip was copied from, cached by bundle id.
struct AppIcon: View {
    let bundleID: String?
    private static var cache: [String: NSImage] = [:]

    var body: some View {
        if let bundleID, let icon = Self.icon(bundleID) {
            Image(nsImage: icon).resizable().interpolation(.high).accessibilityLabel(Self.name(bundleID))
        } else {
            Color.clear
        }
    }

    private static func icon(_ id: String) -> NSImage? {
        if let hit = cache[id] { return hit }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        cache[id] = icon
        return icon
    }

    private static func name(_ id: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)?
            .deletingPathExtension().lastPathComponent ?? id
    }
}

/// Wide, invisible resize zones along the panel's edges and corners. A borderless window's own
/// resize zone is only a few points wide, too thin to hit. Clicks anywhere else go to the content.
final class ResizeEdges: NSView {
    struct Edges: OptionSet {
        let rawValue: Int
        static let left = Edges(rawValue: 1), right = Edges(rawValue: 2)
        static let bottom = Edges(rawValue: 4), top = Edges(rawValue: 8)
    }

    private let edge: CGFloat = 8
    private let corner: CGFloat = 20
    private var start: (frame: NSRect, mouse: NSPoint, edges: Edges)?

    private func edges(at p: NSPoint) -> Edges {
        let w = bounds.width, h = bounds.height
        let cornerX = p.x < corner || p.x > w - corner
        let cornerY = p.y < corner || p.y > h - corner
        var result: Edges = []
        if p.x < edge || (cornerY && p.x < corner) { result.insert(.left) }
        if p.x > w - edge || (cornerY && p.x > w - corner) { result.insert(.right) }
        if p.y < edge || (cornerX && p.y < corner) { result.insert(.bottom) }
        if p.y > h - edge || (cornerX && p.y > h - corner) { result.insert(.top) }
        return result
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        edges(at: convert(point, from: superview)).isEmpty ? nil : self
    }

    override func resetCursorRects() {
        let w = bounds.width, h = bounds.height
        let zones: [(NSRect, Edges)] = [
            (NSRect(x: 0, y: corner, width: edge, height: h - 2 * corner), .left),
            (NSRect(x: w - edge, y: corner, width: edge, height: h - 2 * corner), .right),
            (NSRect(x: corner, y: 0, width: w - 2 * corner, height: edge), .bottom),
            (NSRect(x: corner, y: h - edge, width: w - 2 * corner, height: edge), .top),
            (NSRect(x: 0, y: 0, width: corner, height: corner), [.left, .bottom]),
            (NSRect(x: w - corner, y: 0, width: corner, height: corner), [.right, .bottom]),
            (NSRect(x: 0, y: h - corner, width: corner, height: corner), [.left, .top]),
            (NSRect(x: w - corner, y: h - corner, width: corner, height: corner), [.right, .top]),
        ]
        for (rect, edges) in zones { if let cursor = Self.cursor(for: edges) { addCursorRect(rect, cursor: cursor) } }
    }

    private static func cursor(for edges: Edges) -> NSCursor? {
        if #available(macOS 15, *) {
            let position: NSCursor.FrameResizePosition
            switch edges {
            case .left: position = .left
            case .right: position = .right
            case .top: position = .top
            case .bottom: position = .bottom
            case [.left, .top]: position = .topLeft
            case [.right, .top]: position = .topRight
            case [.left, .bottom]: position = .bottomLeft
            default: position = .bottomRight
            }
            return .frameResize(position: position, directions: .all)
        }
        if edges == .left || edges == .right { return .resizeLeftRight }
        if edges == .top || edges == .bottom { return .resizeUpDown }
        return nil // macOS 14 has no public diagonal cursor
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        start = (window.frame, NSEvent.mouseLocation, edges(at: convert(event.locationInWindow, from: nil)))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window, let start else { return }
        let dx = NSEvent.mouseLocation.x - start.mouse.x
        let dy = NSEvent.mouseLocation.y - start.mouse.y
        let old = start.frame
        var frame = old
        if start.edges.contains(.right) { frame.size.width = max(window.minSize.width, old.width + dx) }
        if start.edges.contains(.left) {
            frame.size.width = max(window.minSize.width, old.width - dx)
            frame.origin.x = old.maxX - frame.width
        }
        if start.edges.contains(.top) { frame.size.height = max(window.minSize.height, old.height + dy) }
        if start.edges.contains(.bottom) {
            frame.size.height = max(window.minSize.height, old.height - dy)
            frame.origin.y = old.maxY - frame.height
        }
        window.setFrame(frame, display: true)
        window.invalidateShadow()
    }

    override func mouseUp(with event: NSEvent) { start = nil }
}

/// Drags the window. SwiftUI views take the mouse first, so the panel background alone cannot.
struct DragArea: NSViewRepresentable {
    final class View: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }

    func makeNSView(context: Context) -> View { View() }
    func updateNSView(_ view: View, context: Context) {}
}

extension View {
    /// Secondary text: 11 pt, secondary label color.
    func meta(weight: Font.Weight = .regular) -> some View {
        font(.system(size: 11, weight: weight)).foregroundStyle(.secondary)
    }
}
