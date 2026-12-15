import Foundation

struct NetworkProcessSample {
    private var counters: [String: NetworkTraffic] = [:]
    private var latency = Mean()
    private var jitter = Mean()

    private struct Mean {
        private var sum = 0.0
        private var count = 0

        var value: Double? { count > 0 ? sum / Double(count) : nil }

        mutating func add(_ value: Double) {
            sum += value
            count += 1
        }
    }

    mutating func append(_ bytes: Slice<UnsafeBufferPointer<UInt8>>) {
        var fields = bytes
        if fields.last == UInt8(ascii: ",") { fields = fields.dropLast() }
        guard let variation = Self.popField(&fields), let time = Self.popField(&fields) else { return }
        if fields.starts(with: "udp4 ".utf8) || fields.starts(with: "udp6 ".utf8) { return }
        if fields.starts(with: "tcp4 ".utf8) || fields.starts(with: "tcp6 ".utf8) {
            if let value = Self.milliseconds(time), value > 0 {
                latency.add(value)
                if let value = Self.milliseconds(variation) { jitter.add(value) }
            }
            return
        }
        guard let outgoing = Self.popField(&fields), let incoming = Self.popField(&fields),
            let name = String(bytes: fields, encoding: .utf8)?.trimmingCharacters(in: .whitespaces),
            let dot = name.lastIndex(of: "."), Int32(name[name.index(after: dot)...]) != nil,
            let received = String(validating: incoming, as: UTF8.self).flatMap(Int64.init),
            let sent = String(validating: outgoing, as: UTF8.self).flatMap(Int64.init),
            received >= 0 && sent >= 0
        else { return }
        counters[name] = NetworkTraffic(received: received, sent: sent)
    }

    private typealias Field = Slice<UnsafeBufferPointer<UInt8>>

    // Work backwards because process names can contain commas.
    private static func popField(_ fields: inout Field) -> Field? {
        guard let comma = fields.lastIndex(of: UInt8(ascii: ",")) else { return nil }
        let value = fields[(comma + 1)...]
        fields = fields[..<comma]
        return value
    }

    private static func milliseconds(_ field: Field) -> Double? {
        String(validating: field.prefix { $0 != UInt8(ascii: " ") }, as: UTF8.self).flatMap(Double.init)
    }

    func result(since previous: Self, seconds: Double) -> NetworkProcesses {
        var apps: [String: NetworkTraffic] = [:]
        for (process, current) in counters {
            guard let baseline = previous.counters[process], let dot = process.lastIndex(of: ".") else {
                continue
            }
            let change = current.delta(from: baseline)
            guard change.total > 0 else { continue }
            let name = String(process[..<dot])
            apps[name] = (apps[name] ?? NetworkTraffic()) + change
        }
        let entries = apps.map {
            NetworkProcesses.Entry(id: $0.key, traffic: $0.value.rate(seconds: seconds))
        }
        .sorted {
            if $0.traffic.total == $1.traffic.total { return $0.id < $1.id }
            return $0.traffic.total > $1.traffic.total
        }
        return NetworkProcesses(
            entries: entries,
            latency: latency.value,
            jitter: jitter.value)
    }
}
