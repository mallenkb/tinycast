import Foundation

struct NetworkProcesses: Sendable {
    struct Owner: Hashable, Sendable {
        let name: String
        let path: String?
    }

    struct Entry: Identifiable, Sendable {
        let id: Owner
        let processID: Int32
        let traffic: NetworkTraffic?
    }

    var entries: [Entry] = []
    var latency: Double?
    var jitter: Double?
}
