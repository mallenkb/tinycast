import SwiftUI

struct NetworkStatusLabel: View {
    @Environment(NetworkMonitorCoordinator.self) private var monitor

    var body: some View {
        let down = TrafficFormat.speed(monitor.rate.received)
        let up = TrafficFormat.speed(monitor.rate.sent)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
        let width: (String) -> CGFloat = { text in
            (text as NSString).size(withAttributes: [.font: font]).width
        }
        let textX = max(width("↓"), width("↑")) + Theme.Spacing.xxs
        let size = NSSize(width: ceil(textX + max(width(down), width(up))), height: 22)
        let image = NSImage(size: size, flipped: false) { _ in
            for (arrow, text, color, y) in [
                ("↓", down, NSColor.systemBlue, 10.5), ("↑", up, NSColor.systemRed, 0.0)
            ] {
                (arrow as NSString).draw(
                    at: NSPoint(x: 0, y: y), withAttributes: [.font: font, .foregroundColor: color])
                let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
                (text as NSString).draw(at: NSPoint(x: textX, y: y), withAttributes: style)
            }
            return true
        }
        Image(nsImage: image).accessibilityLabel(Text(verbatim: "↓ \(down) ↑ \(up)"))
    }
}
