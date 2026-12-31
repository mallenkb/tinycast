import AppKit
import SwiftUI

struct ClipboardList: View {

    @Environment(\.metrics) private var metrics
    let results: [ClipboardItem]
    let selectedID: ClipboardItem.ID?
    /// Changes only when the list should scroll, so mouse selection never yanks it.
    let scroll: ScrollIntent
    let onSelect: (ClipboardItem) -> Void
    let onActivate: () -> Void
    let onActions: (ClipboardItem) -> Void
    /// Nil when the entry has nothing left to hand over, which is reported rather than dragged.
    let onDragPayload: (ClipboardItem) -> ClipDragPayload?
    let onDropped: () -> Void
    var rowSymbolName: String?
    @Environment(ClipboardStore.self) private var store
    @Environment(PaletteState.self) private var palette

    private func fileSelection(for item: ClipboardItem) -> RowMultiSelection? {
        guard item.filePath != nil, palette.mode == .clipboard else { return nil }
        return RowMultiSelection(isGrouped: palette.clipboardFiles?.ids.contains(item.id) == true) {
            palette.modifyClipboardFiles(item, in: results, modifiers: $0)
        }
    }

    private func dragItems(for item: ClipboardItem) -> [RowDragItem] {
        guard let group = palette.clipboardFiles, group.ids.contains(item.id) else {
            return onDragPayload(item).map { [$0.dragItem] } ?? []
        }
        var items: [RowDragItem] = []
        for row in results where group.ids.contains(row.id) {
            // Refuse the whole drag if a file disappeared so the drop can't silently omit it.
            guard row.filePath != nil, let payload = onDragPayload(row) else { return [] }
            items.append(payload.dragItem)
        }
        return items.count == group.ids.count ? items : []
    }

    private enum Row: Identifiable {
        case header(String)
        case item(ClipboardItem, slot: Character?)
        var id: String {
            switch self {
            case .header(let title): return "header-" + title
            case .item(let item, _): return item.id.uuidString
            }
        }
    }

    /// Whether the selection sits on flat index 0, whose section header should stay visible.
    private var firstRowSelected: Bool {
        selectedID != nil && selectedID == results.first?.id
    }

    /// Pins share one header; the rest are newest-first, a header per date bucket.
    private var rows: [Row] {
        var rows: [Row] = []
        var currentTitle: String?
        var pinnedSlot = 0
        for item in results {
            let title = item.isPinned ? String(localized: "Pinned") : DateBucket(for: item.createdAt).title
            if title != currentTitle {
                rows.append(.header(title))
                currentTitle = title
            }
            let slot = item.isPinned ? FavoriteSlots.digit(at: pinnedSlot) : nil
            if item.isPinned { pinnedSlot += 1 }
            rows.append(.item(item, slot: slot))
        }
        return rows
    }

    var body: some View {
        let rows = rows
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        switch row {
                        case .header(let title):
                            SectionHeader(title: title, isFirst: row.id == rows.first?.id)
                        case .item(let item, let slot):
                            let multiSelection = fileSelection(for: item)
                            ClipboardRow(
                                item: item, selected: item.id == selectedID || multiSelection?.isGrouped == true,
                                imageURL: store.imageURL(for: item),
                                ownsImage: store.ownsImage(of: item), slot: slot,
                                symbolName: rowSymbolName
                            )
                            .selectionFrame(item.id == selectedID)
                            .contentShape(Rectangle())
                            // The light catcher: `.contextMenu` stalls.
                            .onRightClick { onActions(item) }
                            .onRowClick(
                                select: { onSelect(item) },
                                activate: {
                                    onSelect(item)
                                    onActivate()
                                },
                                drag: RowDrag(items: { dragItems(for: item) }, dropped: onDropped),
                                multiSelection: multiSelection
                            )
                        }
                    }
                }
                .padding(.horizontal, metrics.spacing.md)
                .padding(.top, metrics.spacing.xs)
                .padding(.bottom, metrics.spacing.md)
                .hideNativeScrollers()
                .scrollOriginAnchor()
            }
            .edgeDissolve()
            .thinScrollbar()
            // Snap to the origin on the first row so its section header shows too.
            .scrollFollowsSelection(
                scroll, row: selectedID?.uuidString, atOrigin: firstRowSelected, proxy: proxy)
        }
    }
}

enum DateBucket: Int {
    case today, yesterday, thisWeek, thisMonth, earlier

    var title: String {
        switch self {
        case .today: return String(localized: "Today")
        case .yesterday: return String(localized: "Yesterday")
        case .thisWeek: return String(localized: "This Week")
        case .thisMonth: return String(localized: "This Month")
        case .earlier: return String(localized: "Earlier")
        }
    }

    init(for date: Date, now: Date = Date(), calendar: Calendar = .current) {
        if calendar.isDateInToday(date) {
            self = .today
        } else if calendar.isDateInYesterday(date) {
            self = .yesterday
        } else if calendar.isDate(date, equalTo: now, toGranularity: .weekOfYear) {
            self = .thisWeek
        } else if calendar.isDate(date, equalTo: now, toGranularity: .month) {
            self = .thisMonth
        } else {
            self = .earlier
        }
    }
}

private struct ClipboardRow: View {

    @Environment(\.metrics) private var metrics
    let item: ClipboardItem
    let selected: Bool
    let imageURL: URL?
    let ownsImage: Bool
    /// This row's ⌘-digit, or nil when it is not among the first ten visible pins.
    let slot: Character?
    let symbolName: String?
    @Environment(LinkPreviewStore.self) private var previews
    @Environment(PaletteState.self) private var palette
    @State private var hovered = false

    /// Selection wins over hover when a row is both; otherwise hover shows its fainter layer.
    private var fill: Color {
        if selected { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return .clear
    }

    var body: some View {
        IconCache.observeStyle()
        return HStack(spacing: metrics.spacing.lg) {
            Group {
                if let symbolName {
                    Image(systemName: symbolName)
                        .font(.system(size: metrics.scaled(Theme.Typography.menuSymbolSize)))
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .accessibilityHidden(true)
                } else {
                    thumbnail(item.colorValue)
                }
            }
            .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)
            Text(previewText)
                .font(metrics.typography.menuRow)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            if let slot, palette.commandHeld {
                HStack(spacing: metrics.spacing.xxs) {
                    KeyCapChip(text: "⌘", style: .outline)
                    KeyCapChip(text: String(slot), style: .outline)
                }
            }
        }
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                .fill(fill)
        )
        .armedHover($hovered)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var previewText: String {
        switch item.kind {
        // Cap before trimming: never walk a multi-MB clipboard string per row.
        case .text:
            return String((item.text ?? "").prefix(200)).trimmingCharacters(
                in: .whitespacesAndNewlines)
        case .image: return String(localized: "Image")
        case .file:
            return item.filePath.map {
                URL(filePath: $0, directoryHint: .inferFromPath).lastPathComponent
            } ?? String(localized: "File")
        }
    }

    @ViewBuilder
    private func thumbnail(_ color: ColorValue?) -> some View {
        switch item.kind {
        case .text:
            // A colour states itself, so it takes the tile a glyph would otherwise fill.
            if let color {
                ColorSwatch(color: color)
                    .frame(width: artworkSize, height: artworkSize)
            } else if let text = item.text, ClipboardSVGRenderer.isSVG(text) {
                Image(nsImage: IconCache.symbolIcon(named: "fileCode")).resizable()
            } else if let url = item.pageURL {
                LinkFavicon(icon: previews.cached(url)?.icon, side: artworkSize)
            } else {
                Image(nsImage: IconCache.symbolIcon(named: "fileDocument")).resizable()
            }
        case .image:
            AsyncThumbnail(url: imageURL, maxPixel: 64, source: .image(derived: ownsImage)) { image in
                image
                    .resizable()
                    .scaledToFill()
                    .frame(width: artworkSize, height: artworkSize)
                    .clipShape(
                        RoundedRectangle(cornerRadius: metrics.radius.thumbnail, style: .continuous))
            } placeholder: {
                Image(nsImage: IconCache.symbolIcon(named: "photo")).resizable()
            }
        case .file:
            if fileURL?.pathExtension.lowercased() == "svg" {
                Image(nsImage: IconCache.symbolIcon(named: "fileCode")).resizable()
            } else {
                AsyncThumbnail(url: fileURL, maxPixel: 64, source: .file) { image in
                    image
                        .resizable()
                        .scaledToFill()
                        .frame(width: artworkSize, height: artworkSize)
                        .clipShape(
                            RoundedRectangle(cornerRadius: metrics.radius.thumbnail, style: .continuous))
                } placeholder: {
                    Image(nsImage: IconCache.symbolIcon(named: fileKind.systemImage)).resizable()
                }
            }
        }
    }

    // Not `fileURLWithPath:`, which stats the path: on a network mount that stalls the render.
    private var fileURL: URL? {
        item.filePath.map { URL(filePath: $0, directoryHint: .inferFromPath) }
    }

    private var fileKind: ClipboardFileKind {
        item.filePath.map { ClipboardFileKind.of(path: $0) } ?? .other
    }

    private var artworkSize: CGFloat { metrics.size.resultRowIcon * IconCache.appIconExtent }
}

/// ImageIO for a blob we hold; QuickLook for a referenced file, which may be any type.
private enum ThumbnailSource {
    /// `derived` only for a blob we hold, so no copy is ever written beside someone else's file.
    case image(derived: Bool)
    case file

    func cached(_ url: URL, maxPixel: CGFloat) -> NSImage? {
        switch self {
        case .image: return ImageThumbnail.cached(url, maxPixel: maxPixel)
        case .file: return FilePreviewThumbnail.cached(url, maxPixel: maxPixel)
        }
    }

    func loadAsync(_ url: URL, maxPixel: CGFloat) async -> NSImage? {
        switch self {
        case .image(let derived):
            return await ImageThumbnail.loadAsync(
                url, maxPixel: maxPixel, copyingWith: derived ? ClipboardTextWorker.executable : nil)
        case .file: return await FilePreviewThumbnail.loadAsync(url, maxPixel: maxPixel)
        }
    }
}

/// A downsampled thumbnail, decoding misses off the main thread.
private struct AsyncThumbnail<Content: View, Placeholder: View>: View {
    let url: URL?
    let maxPixel: CGFloat
    /// Not nested here: the off-main decode would carry this view's isolated `View` conformances.
    var source: ThumbnailSource = .image(derived: false)
    @ViewBuilder let content: (Image) -> Content
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                content(Image(nsImage: image))
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            guard let url else {
                image = nil
                return
            }
            if let hit = source.cached(url, maxPixel: maxPixel) {
                image = hit
                return
            }
            image = nil  // show the placeholder while a new image decodes
            let loaded = await source.loadAsync(url, maxPixel: maxPixel)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}

struct ClipboardPreview: View {

    @Environment(\.metrics) private var metrics
    let item: ClipboardItem?
    @Environment(ClipboardStore.self) private var store
    @Environment(PaletteState.self) private var palette

    var body: some View {
        if palette.isVisible, let item {
            VStack(alignment: .leading, spacing: 0) {
                content(for: item)
                    .frame(
                        maxWidth: .infinity, maxHeight: .infinity,
                        alignment: .center)
                ClipboardInfoSection(item: item, imageURL: store.imageURL(for: item))
            }
            .padding(.horizontal, 12)
        } else {
            Color.clear
        }
    }

    private func textPreview(_ text: String) -> some View {
        ScrollView {
            Text(text)
                .smallScrollIndicators()
                .font(.system(.subheadline, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder
    private func content(for item: ClipboardItem) -> some View {
        switch item.kind {
        case .text:
            if let color = item.colorValue {
                ColorPreview(color: color, text: item.text ?? "")
            } else if let text = item.text, ClipboardSVGRenderer.isSVG(text) {
                ClipboardSVGImage(text: text, maxPixel: metrics.size.clipboardPreviewPixel) {
                    textPreview(text)
                }
            } else if let url = item.pageURL {
                LinkPreviewCard(url: url)
            } else {
                textPreview(item.text ?? "")
            }
        case .image:
            AsyncThumbnail(
                url: store.imageURL(for: item), maxPixel: metrics.size.clipboardPreviewPixel,
                source: .image(derived: store.ownsImage(of: item))
            ) { image in
                image
                    .resizable()
                    .scaledToFit()
                    .clipShape(
                        RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
                            .strokeBorder(Theme.Colors.cardStroke, lineWidth: 1)
                    )
            } placeholder: {
                Image(systemName: "photo").font(.system(.largeTitle))
                    .symbolRenderingMode(.hierarchical).foregroundStyle(.tertiary)
            }
        case .file:
            if let path = item.filePath { FilePreviewStage(path: path) }
        }
    }
}

/// The "Information" block; disk-touching details are gathered off the main actor.
struct ClipboardInfoSection: View {
    enum Context {
        case clipboard
        case dictation(pastedAppName: String?)
    }

    @Environment(LinkPreviewStore.self) private var previews
    @Environment(\.metrics) private var metrics
    let item: ClipboardItem
    let imageURL: URL?
    var context: Context = .clipboard

    @State private var details = Details()

    private struct Details: Equatable, Sendable {
        var characters: Int?
        var words: Int?
        var pixelSize: CGSize?
        var fileBytes: Int?
        var typeName: String?
    }

    private struct InfoRow: Identifiable {
        let label: String
        let value: String
        var icon: NSImage?
        var id: String { label }
    }

    /// Relative day plus exact time; shared, `DateFormatter` being expensive to build.
    @MainActor private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.sm) {
            Text("Information")
                .font(metrics.typography.sectionHeader)
                .foregroundStyle(.secondary)
            VStack(spacing: 0) {
                let rows = self.rows
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Divider() }
                    HStack(spacing: metrics.spacing.sm) {
                        Text(row.label).foregroundStyle(.secondary)
                        Spacer(minLength: metrics.spacing.lg)
                        if let icon = row.icon {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 20, height: 20)
                        }
                        Text(row.value).lineLimit(1).truncationMode(.middle)
                    }
                    .font(.callout)
                    .padding(.vertical, metrics.spacing.sm)
                }
            }
        }
        .padding(.top, metrics.spacing.xl)
        .task(id: item.id) { await loadDetails() }
    }

    private var rows: [InfoRow] {
        var rows: [InfoRow] = []
        if case .dictation(let pastedAppName) = context {
            let source = source
            if let name = pastedAppName ?? source?.name ?? item.sourceBundleID {
                rows.append(.init(label: String(localized: "Pasted into"), value: name, icon: source?.icon))
            }
            if let words = details.words {
                rows.append(.init(label: String(localized: "Words"), value: words.formatted()))
            }
            rows.append(.init(label: String(localized: "Date"), value: Self.dateFormatter.string(from: item.createdAt)))
            return rows
        }
        if let source {
            rows.append(InfoRow(label: String(localized: "Source"), value: source.name, icon: source.icon))
        }
        switch item.kind {
        case .text:
            if let url = item.pageURL {
                rows.append(InfoRow(label: String(localized: "Type"), value: String(localized: "Link")))
                rows.append(InfoRow(label: String(localized: "URL"), value: url.absoluteString))
                if let title = previews.cached(url)?.title {
                    rows.append(InfoRow(label: String(localized: "Title"), value: title))
                }
                break
            }
            let isColor = item.colorValue != nil
            let typeName: String
            if isColor {
                typeName = String(localized: "Color")
            } else if let text = item.text, ClipboardSVGRenderer.isSVG(text) {
                typeName = "SVG"
            } else {
                typeName = String(localized: "Text")
            }
            rows.append(
                InfoRow(
                    label: String(localized: "Type"),
                    value: typeName))
            // A colour's own notations are the pane above; its length is not what you came for.
            if !isColor {
                if let characters = details.characters {
                    rows.append(
                        InfoRow(label: String(localized: "Characters"), value: characters.formatted()))
                }
                if let words = details.words {
                    rows.append(InfoRow(label: String(localized: "Words"), value: words.formatted()))
                }
            }
        case .image:
            rows.append(InfoRow(label: String(localized: "Type"), value: String(localized: "Image")))
            if let size = details.pixelSize {
                rows.append(
                    InfoRow(
                        label: String(localized: "Dimensions"),
                        value: "\(Int(size.width))×\(Int(size.height))"))
            }
            if let bytes = details.fileBytes {
                rows.append(
                    InfoRow(
                        label: String(localized: "Size"),
                        value: Int64(bytes).formatted(.byteCount(style: .file))))
            }
        case .file:
            let path = item.filePath ?? ""
            let isSVG = URL(filePath: path, directoryHint: .inferFromPath)
                .pathExtension.lowercased() == "svg"
            rows.append(
                InfoRow(
                    label: String(localized: "Type"),
                    value: isSVG ? "SVG" : details.typeName ?? ClipboardFileKind.of(path: path).title))
            rows.append(
                InfoRow(
                    label: String(localized: "Path"),
                    value: (path as NSString).abbreviatingWithTildeInPath))
            if let bytes = details.fileBytes {
                rows.append(
                    InfoRow(
                        label: String(localized: "Size"),
                        value: Int64(bytes).formatted(.byteCount(style: .file))))
            }
        }
        rows.append(
            InfoRow(
                label: String(localized: "Copied"),
                value: Self.dateFormatter.string(from: item.createdAt)))
        return rows
    }

    private var source: (name: String, icon: NSImage)? {
        IconCache.observeStyle()
        guard let bundleID = item.sourceBundleID,
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        else { return nil }
        return (url.deletingPathExtension().lastPathComponent, IconCache.icon(forFile: url.path))
    }

    private func loadDetails() async {
        // Only a text entry: a file's `text` is its path, and counting its words says nothing.
        let text = item.kind == .text ? item.text : nil
        let url = imageURL
        let filePath = item.filePath
        let isDictation = if case .dictation = context { true } else { false }
        let updated = await Task.detached(priority: .userInitiated) {
            var details = Details()
            if let text {
                if isDictation {
                    var words = 0
                    text.enumerateSubstrings(
                        in: text.startIndex..<text.endIndex, options: [.byWords, .substringNotRequired]
                    ) { _, _, _, _ in
                        words += 1
                    }
                    details.words = words
                } else {
                    details.characters = text.count
                    details.words = Self.wordCount(text)
                }
            }
            if let url {
                details.pixelSize = ImageThumbnail.pixelSize(of: url)
                details.fileBytes = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
            }
            if let filePath {
                let fileURL = URL(fileURLWithPath: filePath)
                let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
                details.fileBytes = values?.fileSize
                details.typeName = values?.contentType?.localizedDescription
            }
            return details
        }.value
        guard !Task.isCancelled else { return }
        details = updated
    }

    /// Single pass: `split(whereSeparator:)` allocates per word, which a multi-MB copy feels.
    private nonisolated static func wordCount(_ text: String) -> Int {
        var count = 0
        var inWord = false
        for scalar in text.unicodeScalars {
            let separator = CharacterSet.whitespacesAndNewlines.contains(scalar)
            if !separator && !inWord { count += 1 }
            inWord = !separator
        }
        return count
    }
}

extension ClipboardItem {
    var pageURL: URL? {
        guard textForm == .link, let text else { return nil }
        return LinkPreviewDocument.pageURL(from: text)
    }
}
