import SwiftUI

struct NetworkStatusLabel: View {
    @Environment(NetworkMonitorCoordinator.self) private var monitor

    var body: some View {
        let down = TrafficFormat.speed(monitor.rate.received)
        let up = TrafficFormat.speed(monitor.rate.sent)
        let image = NSImage(size: NSSize(width: 68, height: 22), flipped: false) { rect in
            let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
            for (arrow, text, color, y) in [
                ("↓", down, NSColor.systemBlue, 10.5), ("↑", up, NSColor.systemRed, 0.0)
            ] {
                (arrow as NSString).draw(
                    at: NSPoint(x: 1, y: y), withAttributes: [.font: font, .foregroundColor: color])
                let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
                let width = (text as NSString).size(withAttributes: style).width
                (text as NSString).draw(at: NSPoint(x: rect.width - width - 1, y: y), withAttributes: style)
            }
            return true
        }
        Image(nsImage: image).accessibilityLabel(Text(verbatim: "↓ \(down) ↑ \(up)"))
    }
}
