import Foundation

struct NetworkProcesses: Sendable {
    struct Entry: Identifiable, Sendable {
        let id: String
        let traffic: NetworkTraffic
    }

    var entries: [Entry] = []
    var latency: Double?
    var jitter: Double?
}
