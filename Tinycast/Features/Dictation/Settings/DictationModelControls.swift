import AppKit
import SwiftUI

struct DictationDownloadButton: View {
    let received: Int64?
    let total: Int64?
    let cancel: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rotating = false

    private var fraction: Double? {
        guard let received, let total, total > 0 else { return nil }
        return min(1, max(0, Double(received) / Double(total)))
    }

    private var animated: Bool { !reduceMotion && Motion.isEnabled }

    var body: some View {
        let value = fraction
        let spinning = animated && value == nil
        let stroke = Theme.Size.dictationSpinnerStroke
        let stop = Theme.Size.dictationDownloadStop
        let percent = value?.formatted(.percent.precision(.fractionLength(0)))
        Button(action: cancel) {
            HStack(spacing: Theme.Spacing.sm) {
                if let percent {
                    Text(verbatim: percent)
                        .monospacedDigit()
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText(value: (value ?? 0) * 100))
                }
                ZStack {
                    Circle().strokeBorder(Theme.Colors.border, lineWidth: stroke)
                    Circle()
                        .trim(from: 0, to: value ?? 0.25)
                        .stroke(style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                        .padding(stroke / 2)
                        .rotationEffect(.degrees(rotating ? 270 : -90))
                    RoundedRectangle(cornerRadius: Theme.Radius.glyph)
                        .frame(width: stop, height: stop)
                }
                .foregroundStyle(Color.accentColor)
                .frame(width: Theme.Size.settingsRowIcon, height: Theme.Size.settingsRowIcon)
            }
            .frame(minHeight: Theme.Size.settingsRowButton)
            .contentShape(Rectangle())
            .animation(animated ? .easeOut(duration: Theme.Duration.enter) : nil, value: value)
        }
        .buttonStyle(.plain)
        .help("Cancel download")
        .accessibilityLabel("Cancel download")
        .accessibilityValue(Text(percent ?? String(localized: "Preparing download…")))
        .onChange(of: spinning, initial: true) { _, active in
            let spin = Animation.linear(duration: Theme.Duration.dictationSpinnerRotation)
                .repeatForever(autoreverses: false)
            withTransaction(Transaction(animation: active ? spin : nil)) { rotating = active }
        }
    }
}

// Native macOS menus can discard the foreground style of a SwiftUI button label.
struct DictationModelMenu: NSViewRepresentable {
    let name: String
    let reveal: (() -> Void)?
    let canRemove: Bool
    let remove: (() -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(
            image: NSImage(systemSymbolName: "ellipsis", accessibilityDescription: nil) ?? NSImage(),
            target: context.coordinator, action: #selector(Coordinator.show(_:)))
        button.isBordered = false
        button.contentTintColor = .secondaryLabelColor
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.actions = self
        button.setAccessibilityLabel(String(localized: "More actions for \(name)"))
        button.isEnabled = reveal != nil || (canRemove && remove != nil)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSButton, context: Context) -> CGSize? {
        CGSize(width: Theme.Size.settingsRowButton, height: Theme.Size.settingsRowButton)
    }

    @MainActor
    final class Coordinator: NSObject {
        var actions: DictationModelMenu

        init(_ actions: DictationModelMenu) { self.actions = actions }

        @objc func show(_ button: NSButton) {
            let menu = NSMenu()
            menu.autoenablesItems = false
            if actions.reveal != nil {
                let item = menu.addItem(
                    withTitle: String(localized: "Show in Finder"), action: #selector(reveal), keyEquivalent: "")
                item.target = self
            }
            if actions.remove != nil {
                if !menu.items.isEmpty { menu.addItem(.separator()) }
                let title = String(localized: "Remove Download")
                let item = menu.addItem(withTitle: title, action: #selector(remove), keyEquivalent: "")
                item.target = self
                item.isEnabled = actions.canRemove
                if actions.canRemove {
                    item.attributedTitle = NSAttributedString(
                        string: title, attributes: [.foregroundColor: NSColor(Theme.Colors.destructive)])
                }
            }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.isFlipped ? button.bounds.height : 0), in: button)
        }

        @objc private func reveal() { actions.reveal?() }

        @objc private func remove() {
            if actions.canRemove { actions.remove?() }
        }
    }
}
