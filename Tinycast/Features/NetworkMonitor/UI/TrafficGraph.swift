import SwiftUI

struct TrafficGraph: View {
    private typealias Style = Theme.NetworkMonitor
    let history: [NetworkTraffic]

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                let size = geometry.size
                let center = size.height * 45 / 74
                let scale = history.reduce(1.0) { peak, rate in
                    max(
                        peak, Double(rate.received) / (center - 1),
                        Double(rate.sent) / (size.height - center - 1))
                }
                ZStack {
                    axes(size: size, center: center).stroke(Style.rule)
                    if history.count > 1 {
                        series(size: size, center: center, scale: scale, color: Style.download) { -$0.received }
                        series(size: size, center: center, scale: scale, color: Style.upload) { $0.sent }
                    }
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

    private func axes(size: CGSize, center: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: center))
        path.addLine(to: CGPoint(x: size.width, y: center))
        for index in 1...3 {
            let x = size.width * CGFloat(index) / 4
            path.move(to: CGPoint(x: x, y: 0))
            path.addLine(to: CGPoint(x: x, y: size.height))
        }
        return path
    }

    private func series(
        size: CGSize, center: CGFloat, scale: Double, color: Color, value: (NetworkTraffic) -> Int64
    ) -> some View {
        let start = 60 - history.count
        var path = Path()
        for (index, rate) in history.enumerated() {
            let point = CGPoint(
                x: size.width * Double(start + index) / 59,
                y: center + Double(value(rate)) / scale)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        let line = path
        path.addLine(to: CGPoint(x: size.width, y: center))
        path.addLine(to: CGPoint(x: size.width * Double(start) / 59, y: center))
        return line.stroke(color, lineWidth: 1.5).overlay { path.fill(color.opacity(0.14)) }
    }
}
