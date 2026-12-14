import Foundation

struct NetworkProcessSample {
    private var apps: [String: NetworkTraffic] = [:]
    private var times: [Double] = []
    private var variations: [Double] = []

    mutating func append(_ line: String) {
        var fields = line.split(separator: ",", omittingEmptySubsequences: false)
        if fields.last?.isEmpty == true { fields.removeLast() }
        guard fields.count >= 5 else { return }
        let columns = fields.suffix(4)
        let name = fields.dropLast(4).joined(separator: ",").trimmingCharacters(in: .whitespaces)
        if name.hasPrefix("tcp4 ") || name.hasPrefix("tcp6 ") {
            if let time = Double(columns[fields.count - 2].prefix { $0 != " " }), time > 0 {
                times.append(time)
                if let variation = Double(columns[fields.count - 1].prefix { $0 != " " }) {
                    variations.append(variation)
                }
            }
            return
        }
        guard let dot = name.lastIndex(of: "."), Int32(name[name.index(after: dot)...]) != nil,
            let received = Int64(fields[fields.count - 4]), let sent = Int64(fields[fields.count - 3]),
            received > 0 || sent > 0
        else { return }
        let key = String(name[..<dot])
        apps[key] = (apps[key] ?? NetworkTraffic()) + NetworkTraffic(received: received, sent: sent)
    }

    func result(seconds: Double) -> NetworkProcesses {
        let entries = apps.map {
            NetworkProcesses.Entry(id: $0.key, traffic: $0.value.rate(seconds: seconds))
        }
        .sorted {
            if $0.traffic.total == $1.traffic.total { return $0.id < $1.id }
            return $0.traffic.total > $1.traffic.total
        }
        return NetworkProcesses(
            entries: entries,
            latency: times.isEmpty ? nil : times.reduce(0, +) / Double(times.count),
            jitter: variations.isEmpty ? nil : variations.reduce(0, +) / Double(variations.count))
    }
}
