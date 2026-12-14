import Foundation

struct NetworkTraffic: Equatable, Sendable {
    var received: Int64 = 0
    var sent: Int64 = 0
    var total: Int64 { received + sent }

    static func + (lhs: Self, rhs: Self) -> Self {
        Self(received: lhs.received + rhs.received, sent: lhs.sent + rhs.sent)
    }

    func delta(from previous: Self) -> Self {
        Self(received: max(0, received - previous.received), sent: max(0, sent - previous.sent))
    }

    func rate(seconds: Double) -> Self {
        guard seconds > 0 else { return Self() }
        return Self(received: Int64(Double(received) / seconds), sent: Int64(Double(sent) / seconds))
    }
}
