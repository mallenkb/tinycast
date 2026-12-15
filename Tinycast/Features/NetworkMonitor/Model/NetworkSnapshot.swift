import Foundation

struct NetworkSnapshot: Sendable {
    let time: TimeInterval
    let interfaces: [String: NetworkTraffic]
    let name: String?
    let address: String?
    let displayName: String?
    let isWireless: Bool
    let wirelessName: String?
    let configurationChanged: Bool

    func change(since previous: Self) -> NetworkTraffic {
        interfaces.reduce(NetworkTraffic()) { sum, pair in
            guard let before = previous.interfaces[pair.key] else { return sum }
            return sum + pair.value.delta(from: before)
        }
    }
}
