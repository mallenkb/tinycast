import SwiftUI

struct TrafficGraph: View {
    private typealias Style = Theme.NetworkMonitor
    let history: [NetworkTraffic]

    var body: some View {
        VStack(spacing: 0) {
            Canvas { context, size in
                let center = size.height * 45 / 74
                let scale = history.reduce(1.0) { peak, rate in
                    max(
                        peak, Double(rate.received) / (center - 1),
                        Double(rate.sent) / (size.height - center - 1))
                }
                var axis = Path()
                axis.move(to: CGPoint(x: 0, y: center))
                axis.addLine(to: CGPoint(x: size.width, y: center))
                for index in 1...3 {
                    let x = size.width * CGFloat(index) / 4
                    axis.move(to: CGPoint(x: x, y: 0))
                    axis.addLine(to: CGPoint(x: x, y: size.height))
                }
                context.stroke(axis, with: .color(Style.rule))
                guard history.count > 1 else { return }
                for down in [true, false] {
                    let color = down ? Style.download : Style.upload
                    var path = Path()
                    let start = 60 - history.count
                    for (index, rate) in history.enumerated() {
                        let amount = down ? -rate.received : rate.sent
                        let point = CGPoint(
                            x: size.width * Double(start + index) / 59,
                            y: center + Double(amount) / scale)
                        if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    context.stroke(path, with: .color(color), lineWidth: 1.5)
                    path.addLine(to: CGPoint(x: size.width, y: center))
                    path.addLine(to: CGPoint(x: size.width * Double(start) / 59, y: center))
                    context.fill(path, with: .color(color.opacity(0.14)))
                }
            }
            .frame(height: 70)
            .accessibilityHidden(true)
            HStack {
                Text("60s ago")
                Spacer()
                Text("Now")
            }.foregroundStyle(Style.secondary).font(.system(size: 11)).frame(height: 16)
        }
    }
}
