import Foundation

private struct NetworkProcessSample {
    private struct ProcessKey: Hashable {
        let name: String
        let pid: Int32
    }

    private var counters: [ProcessKey: NetworkTraffic] = [:]
    private var latency = Mean()
    private var jitter = Mean()

    var isEmpty: Bool { counters.isEmpty }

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
            let dot = name.lastIndex(of: "."), let pid = Int32(name[name.index(after: dot)...]),
            let received = String(validating: incoming, as: UTF8.self).flatMap(Int64.init),
            let sent = String(validating: outgoing, as: UTF8.self).flatMap(Int64.init),
            received >= 0 && sent >= 0
        else { return }
        let process = ProcessKey(name: String(name[..<dot]), pid: pid)
        counters[process] = NetworkTraffic(received: received, sent: sent)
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

    func result(
        since previous: Self? = nil, seconds: Double = 1,
        owner: (Int32, String) -> NetworkProcesses.Owner
    ) -> NetworkProcesses {
        var apps: [NetworkProcesses.Owner: (pid: Int32, traffic: NetworkTraffic)] = [:]
        for (process, current) in counters {
            var change = NetworkTraffic()
            if let previous {
                guard let baseline = previous.counters[process] else { continue }
                change = current.delta(from: baseline)
                guard change.total > 0 else { continue }
            }
            let key = owner(process.pid, process.name)
            let app = apps[key] ?? (pid: process.pid, traffic: NetworkTraffic())
            apps[key] = (min(app.pid, process.pid), app.traffic + change)
        }
        let entries = apps.sorted {
            if $0.value.traffic.total != $1.value.traffic.total {
                return $0.value.traffic.total > $1.value.traffic.total
            }
            if $0.key.name != $1.key.name { return $0.key.name < $1.key.name }
            return ($0.key.path ?? "") < ($1.key.path ?? "")
        }.map {
            NetworkProcesses.Entry(
                id: $0.key, processID: $0.value.pid,
                traffic: previous == nil ? nil : $0.value.traffic.rate(seconds: seconds))
        }
        return NetworkProcesses(entries: entries, latency: latency.value, jitter: jitter.value)
    }
}

struct NetworkProcessStream {
    private var pending = Data()
    private var sample = NetworkProcessSample()
    private var sampleStart: TimeInterval?
    private var interval: TimeInterval = 0
    private var previous: NetworkProcessSample?

    mutating func consume(
        _ chunk: Data, at now: TimeInterval, owner: (Int32, String) -> NetworkProcesses.Owner
    ) -> NetworkProcesses? {
        pending.append(chunk)
        let newline = UInt8(ascii: "\n")
        guard let end = pending.lastIndex(of: newline) else { return nil }
        let count = pending.distance(from: pending.startIndex, to: end) + 1
        pending.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            var start = 0
            for index in 0..<count where bytes[index] == newline {
                let line = bytes[start..<index]
                start = index + 1
                if line.starts(with: ",bytes_in,".utf8) {
                    if let sampleStart {
                        interval = now - sampleStart
                        previous = sample
                    }
                    sampleStart = now
                    sample = NetworkProcessSample()
                } else if sampleStart != nil {
                    sample.append(line)
                }
            }
        }
        if count == pending.count {
            pending.removeAll(keepingCapacity: true)
        } else {
            pending.removeFirst(count)
        }
        guard sampleStart != nil, !sample.isEmpty || pending.isEmpty else { return nil }
        guard let previous else { return sample.result(owner: owner) }
        // Headers delivered together cannot give a reliable time interval.
        guard interval >= 0.5 else { return nil }
        return sample.result(since: previous, seconds: interval, owner: owner)
    }
}
