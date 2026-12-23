import AppKit
import ImageIO
import StashCore
import SwiftUI

/// A larger look at the selected clip, in its own window beside the panel, so the panel keeps
/// the size and place the user knows. It never takes keyboard focus (a borderless window
/// cannot become key), so the panel stays open and keeps the keys while the mouse scrolls or marks text here.
final class PreviewPanel: NSPanel {
    private static let maxWidth: CGFloat = 480
    private static let minWidth: CGFloat = 240
    private static let gap: CGFloat = 8

    init(model: PanelModel) {
        super.init(contentRect: NSRect(origin: .zero, size: PanelController.size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        contentView = PanelController.background(PreviewView(model: model), size: PanelController.size)
    }

    /// Opens to the right of `panel`, at its height. Uses the left when the right has no room,
    /// and stays closed when neither side has.
    func show(beside panel: NSWindow) {
        guard let area = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        let main = panel.frame
        let right = area.maxX - main.maxX - 2 * Self.gap
        let left = main.minX - area.minX - 2 * Self.gap
        let onRight = right >= Self.minWidth
        guard onRight || left >= Self.minWidth else { return hide() }
        let width = min(Self.maxWidth, onRight ? right : left)
        let x = onRight ? main.maxX + Self.gap : main.minX - Self.gap - width
        let target = NSRect(x: x, y: main.minY, width: width, height: main.height)
        if frame != target { setFrame(target, display: true) }
        if parent == nil { panel.addChildWindow(self, ordered: .above) } // moves with the panel
        invalidateShadow()
    }

    func hide() {
        parent?.removeChildWindow(self)
        orderOut(nil)
    }
}

struct PreviewView: View {
    let model: PanelModel

    var body: some View {
        Group {
            if let item = model.selected, let preview = item.preview {
                content(preview, item)
                    .id([AnyHashable(item.id), AnyHashable(model.shown)]) // starts at the top, with nothing marked
            } else {
                Color.clear
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(PanelBorder())
    }

    @ViewBuilder
    private func content(_ preview: ClipPreview, _ item: Item) -> some View {
        switch preview {
        case .image: PreviewImage(url: model.store.imageURL(for: item))
        case let .code(text): reader(text, .monospacedSystemFont(ofSize: 12, weight: .regular), cut: isCut(item))
        case let .text(text): reader(text, .systemFont(ofSize: 13), cut: isCut(item))
        }
    }

    private func isCut(_ item: Item) -> Bool { item.text?.dropFirst(ClipPreview.limit).isEmpty == false }

    private func reader(_ text: String, _ font: NSFont, cut: Bool) -> some View {
        VStack(spacing: 0) {
            SelectableText(text: text, font: font, query: model.query) { model.markedText = $0 }
            if model.part != nil {
                bar {
                    Keycap(label: "↵")
                    Text("Paste selection").font(.system(size: 11)).padding(.trailing, 4)
                    Keycap(label: "⌘C")
                    Text("Copy selection").font(.system(size: 11))
                }
            } else if cut {
                bar { Text("Shows the first \(ClipPreview.limit) characters. Paste gives all of it.").meta() }
            }
        }
    }

    private func bar(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 8) {
                content()
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(height: 40)
        }
    }
}

/// Scrolling text to mark with the mouse. An AppKit view, because SwiftUI's selectable `Text`
/// does not say what is marked, and needs a window with keyboard focus.
private struct SelectableText: NSViewRepresentable {
    let text: String
    let font: NSFont
    let query: String
    let onMark: (String?) -> Void

    final class TextView: NSTextView {
        // The preview is never the key window, so every click in it is a "first" one.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        /// Only Copy. The items of the standard menu go to the key window, which is the panel.
        override func menu(for event: NSEvent) -> NSMenu? {
            guard selectedRange().length > 0 else { return nil }
            let menu = NSMenu()
            menu.addItem(withTitle: "Copy", action: #selector(copy(_:)), keyEquivalent: "").target = self
            return menu
        }
    }

    /// Fills marked text with the accent color. AppKit marks it gray in a window that is not key.
    final class LayoutManager: NSLayoutManager {
        override func fillBackgroundRectArray(_ rects: UnsafePointer<NSRect>, count: Int,
                                              forCharacterRange range: NSRange, color: NSColor) {
            // The text has no background color of its own, so this is always the selection.
            NSColor.selectedTextBackgroundColor.setFill()
            super.fillBackgroundRectArray(rects, count: count, forCharacterRange: range, color: .selectedTextBackgroundColor)
            color.setFill()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onMark: ((String?) -> Void)?
        var query: String?

        func textViewDidChangeSelection(_ note: Notification) {
            guard let view = note.object as? NSTextView else { return }
            let range = view.selectedRange()
            onMark?(range.length > 0 ? (view.string as NSString).substring(with: range) : nil)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let view = TextView(usingTextLayoutManager: false) // TextKit 1, for LayoutManager
        view.textContainer?.replaceLayoutManager(LayoutManager())
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false // copies plain text
        view.drawsBackground = false
        view.textContainerInset = NSSize(width: 16, height: 16)
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.autoresizingMask = [.width]
        view.setAccessibilityLabel("Clip preview")
        view.string = text
        view.delegate = context.coordinator // after the text, so only the user's marks are reported

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.documentView = view
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.onMark = onMark
        // The view is made anew for each clip, so only the search can change. Styling keeps the marks.
        guard context.coordinator.query != query, let storage = (scroll.documentView as? NSTextView)?.textStorage else { return }
        context.coordinator.query = query
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        let bold = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        storage.beginEditing()
        storage.setAttributes([.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph],
                              range: NSRange(location: 0, length: storage.length))
        for range in Row.matches(in: text, query) {
            storage.addAttributes([.font: bold, .underlineStyle: NSUnderlineStyle.single.rawValue],
                                  range: NSRange(range, in: text))
        }
        storage.endEditing()
    }
}

/// The image, fitted to the preview and never enlarged past its own size.
private struct PreviewImage: View {
    let url: URL?
    @State private var large: NSImage?

    var body: some View {
        Group {
            if let url, let small = Thumbnail.image(url), let size = Thumbnail.pixelSize(url) {
                Image(nsImage: large ?? small)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(size, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .frame(maxWidth: size.width, maxHeight: size.height)
                    .accessibilityLabel("Image preview")
            } else {
                Image(systemName: "photo").font(.system(size: 36, weight: .light)).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: url) {
            guard let url else { return }
            // Off the main thread: a full-screen screenshot takes long enough to make ↑↓ stutter.
            let image = await Task.detached(priority: .userInitiated) {
                CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { Thumbnail.scaled($0, maxPixels: 1600) }
            }.value
            if let image, !Task.isCancelled { large = NSImage(cgImage: image, size: .zero) }
        }
    }
}
