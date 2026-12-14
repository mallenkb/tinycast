import SwiftUI

struct TrafficGraph: View {
    let history: [NetworkTraffic]

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            Canvas { context, size in
                let center = size.height / 2
                let peak = Double(max(1, history.map { max($0.received, $0.sent) }.max() ?? 0))
                var axis = Path()
                axis.move(to: CGPoint(x: 0, y: center))
                axis.addLine(to: CGPoint(x: size.width, y: center))
                context.stroke(axis, with: .color(.secondary.opacity(0.3)))
                guard history.count > 1 else { return }
                for down in [true, false] {
                    let color: Color = down ? .blue : .red
                    var path = Path()
                    let start = 60 - history.count
                    for (index, rate) in history.enumerated() {
                        let amount = down ? -rate.received : rate.sent
                        let point = CGPoint(
                            x: size.width * Double(start + index) / 59,
                            y: center + Double(amount) / peak * (center - 1))
                        if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    context.stroke(path, with: .color(color), lineWidth: 1.5)
                    path.addLine(to: CGPoint(x: size.width, y: center))
                    path.addLine(to: CGPoint(x: size.width * Double(start) / 59, y: center))
                    context.fill(path, with: .color(color.opacity(0.14)))
                }
            }
            .frame(height: 72)
            .accessibilityHidden(true)
            HStack {
                Text("60s ago")
                Spacer()
                Text("Now")
            }.foregroundStyle(.secondary).font(.caption)
        }
    }
}
