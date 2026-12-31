import AppKit

extension PaletteState {
    func selectAllClipboardFiles(in rows: [ClipboardItem]) -> Bool {
        let files = rows.indices.filter { rows[$0].filePath != nil }
        guard let first = files.first else { return false }
        let focus = files.contains(selection) ? selection : first
        selectClipboardFiles(Set(files.map { rows[$0].id }), in: rows, focus: focus, anchor: focus)
        return true
    }

    func modifyClipboardFiles(
        _ item: ClipboardItem, in rows: [ClipboardItem], modifiers: NSEvent.ModifierFlags
    ) {
        guard item.filePath != nil, let target = rows.firstIndex(where: { $0.id == item.id }) else {
            return
        }
        let current = rows.indices.contains(selection) && rows[selection].filePath != nil
            ? selection : target
        var ids = clipboardFiles?.ids ?? [rows[current].id]
        if modifiers.contains(.shift) {
            let anchor = clipboardFiles.flatMap { group in
                rows.firstIndex { $0.id == group.anchor }
            } ?? current
            let range = min(anchor, target)...max(anchor, target)
            if !modifiers.contains(.command) { ids.removeAll() }
            for index in range where rows[index].filePath != nil { ids.insert(rows[index].id) }
            selectClipboardFiles(ids, in: rows, focus: target, anchor: anchor)
        } else if ids.remove(item.id) != nil {
            guard !ids.isEmpty else { selection = target; return }
            let focus = ids.contains(rows[current].id) ? current : rows.firstIndex { ids.contains($0.id) }
            guard let focus else { return }
            selectClipboardFiles(ids, in: rows, focus: focus, anchor: focus)
        } else {
            ids.insert(item.id)
            selectClipboardFiles(ids, in: rows, focus: target, anchor: target)
        }
    }

    private func selectClipboardFiles(
        _ ids: Set<UUID>, in rows: [ClipboardItem], focus: Int, anchor: Int
    ) {
        selection = focus
        if ids.count > 1 { clipboardFiles = (ids, rows[anchor].id) }
    }
}

extension ClipDragPayload {
    /// The row tile is already cached at this size, so the preview costs no decode.
    private static let previewPixel: CGFloat = 64

    /// A link writes two types from one item, so the receiver takes whichever it reads.
    var dragItem: RowDragItem {
        switch self {
        case .file(let url):
            let tile =
                ImageThumbnail.cached(url, maxPixel: Self.previewPixel)
                ?? FilePreviewThumbnail.cached(url, maxPixel: Self.previewPixel)
            return .file(url, image: tile)
        case .link(let url, let text):
            let item = NSPasteboardItem()
            item.setString(url.absoluteString, forType: .URL)
            item.setString(text, forType: .string)
            return RowDragItem(writer: item, image: Self.textImage(text))
        case .text(let text):
            return RowDragItem(writer: text as NSString, image: Self.textImage(text))
        }
    }

    /// Drawn, not snapshotted: SwiftUI draws into layers, so `cacheDisplay` returns a clear bitmap.
    private static func textImage(_ copy: String) -> NSImage {
        let line = copy.replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
        let string = NSAttributedString(
            string: String(line.prefix(60)),
            attributes: [
                .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.labelColor
            ])
        let inset = NSSize(width: 10, height: 6)
        let text = string.size()
        let size = NSSize(
            width: min(text.width, 320) + inset.width * 2, height: text.height + inset.height * 2)
        return NSImage(size: size, flipped: false) { rect in
            NSColor.controlBackgroundColor.withAlphaComponent(0.95).setFill()
            NSBezierPath(
                roundedRect: rect, xRadius: Theme.Radius.thumbnail, yRadius: Theme.Radius.thumbnail
            ).fill()
            string.draw(
                in: NSRect(
                    x: inset.width, y: inset.height, width: rect.width - inset.width * 2,
                    height: text.height))
            return true
        }
    }
}
