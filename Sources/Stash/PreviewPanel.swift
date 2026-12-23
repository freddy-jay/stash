import AppKit
import ImageIO
import StashCore
import SwiftUI

/// A larger look at the selected clip, in its own window beside the panel, so the panel keeps
/// the size and place the user knows. It never takes keyboard focus (a borderless window
/// cannot become key), so clicks and scrolling in it leave the panel open.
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
                content(preview, item).id(item.id) // a new clip starts at its top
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
        case let .code(text): scrolling(text, Row.codeFont, cut: isCut(item))
        case let .text(text): scrolling(text, .system(size: 13), cut: isCut(item))
        }
    }

    private func isCut(_ item: Item) -> Bool { item.text?.dropFirst(ClipPreview.limit).isEmpty == false }

    private func scrolling(_ text: String, _ font: Font, cut: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(Row.highlighted(text, model.query))
                    .font(font)
                    .lineSpacing(2)
                if cut { Text("Shows the first \(ClipPreview.limit) characters. Paste gives all of it.").meta() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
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
