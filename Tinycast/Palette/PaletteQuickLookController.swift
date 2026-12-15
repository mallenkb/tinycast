import AppKit
import QuickLookUI

/// The system Quick Look window, over a palette that stays up behind it.
@MainActor
final class PaletteQuickLookController: NSObject {
    var onKeyLost: (() -> Void)?
    private var item: PreviewItem?
    private var keyObserver: NotificationToken?

    var isVisible: Bool {
        acceptsControl && QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared()?.isVisible == true
    }

    var acceptsControl: Bool { item != nil }

    func toggle(_ url: URL, title: String? = nil) {
        guard !isVisible || item?.previewItemURL != url else {
            close()
            return
        }
        item = PreviewItem(url: url, title: title)
        guard let panel = QLPreviewPanel.shared() else {
            self.item = nil
            return
        }
        panel.updateController()
        // A nonactivating panel can receive keys while the user's previous app stays active.
        panel.styleMask.insert(.nonactivatingPanel)
        if panel.isVisible { panel.reloadData() }
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        if isVisible { QLPreviewPanel.shared()?.orderOut(nil) }
        item = nil
    }

    func beginControl(of panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
        panel.level = .dialog
        panel.collectionBehavior.insert(.fullScreenAuxiliary)
        observeKeyLoss(of: panel)
    }

    func endControl(of panel: QLPreviewPanel) {
        panel.dataSource = nil
        panel.delegate = nil
        keyObserver = nil
        item = nil
    }

    /// Key moves between the palette and the panel, so only its leaving both is a click away.
    func noteKeyLost() {
        DispatchQueue.main.async { [weak self] in
            guard let self, isVisible, NSApp.keyWindow == nil else { return }
            onKeyLost?()
        }
    }

    private func observeKeyLoss(of panel: QLPreviewPanel) {
        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.noteKeyLost() }
        }
        keyObserver = NotificationToken(token, center: center)
    }
}

extension PaletteQuickLookController: @MainActor QLPreviewPanelDataSource {
    func numberOfPreviewItems(in panel: QLPreviewPanel?) -> Int { item == nil ? 0 : 1 }

    func previewPanel(_ panel: QLPreviewPanel?, previewItemAt index: Int) -> (any QLPreviewItem)? {
        item
    }
}

extension PaletteQuickLookController: @MainActor QLPreviewPanelDelegate {
    func previewPanel(_ panel: QLPreviewPanel?, handle event: NSEvent?) -> Bool {
        guard let event, event.type == .keyDown,
            event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
            (ASCIIKeyboardLayout.character(for: event) ?? event.charactersIgnoringModifiers)?.lowercased() == "y"
        else { return false }
        if !event.isARepeat { close() }
        return true
    }
}

private final class PreviewItem: NSObject, QLPreviewItem {
    let previewItemURL: URL?
    let previewItemTitle: String?

    init(url: URL, title: String?) {
        previewItemURL = url
        previewItemTitle = title
    }
}
