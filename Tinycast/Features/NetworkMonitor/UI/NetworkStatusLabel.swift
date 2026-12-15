import SwiftUI

struct NetworkStatusLabel: View {
    @Environment(NetworkMonitorCoordinator.self) private var monitor

    var body: some View {
        let down = TrafficFormat.parts(monitor.rate.received)
        let up = TrafficFormat.parts(monitor.rate.sent)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
        let unitX = Theme.NetworkMonitor.statusUnitX
        let valueEnd = unitX - Theme.Spacing.xxs
        let image = NSImage(size: Theme.NetworkMonitor.statusSize, flipped: false) { _ in
            let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
            for (arrow, rate, color, y) in [
                ("↓", down, NSColor.systemBlue, 10.5), ("↑", up, NSColor.systemRed, 0.0)
            ] {
                (arrow as NSString).draw(
                    at: NSPoint(x: 0, y: y), withAttributes: [.font: font, .foregroundColor: color])
                let number = rate.value as NSString
                let x = valueEnd - number.size(withAttributes: style).width
                number.draw(at: NSPoint(x: x, y: y), withAttributes: style)
                ((rate.unit + "/s") as NSString).draw(at: NSPoint(x: unitX, y: y), withAttributes: style)
            }
            return true
        }
        Image(nsImage: image)
            .accessibilityLabel(Text(verbatim: "↓ \(down.value) \(down.unit)/s ↑ \(up.value) \(up.unit)/s"))
    }
}
