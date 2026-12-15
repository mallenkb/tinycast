import Darwin
import Foundation

enum NetworkProcessReader {
    private final class AppResolver {
        private var names: [String: String] = [:]
        private var owners: [Int32: NetworkProcesses.Owner] = [:]
        private var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)

        func beginSample() {
            owners.removeAll(keepingCapacity: true)
        }

        func owner(_ pid: Int32, _ fallback: String) -> NetworkProcesses.Owner {
            if let cached = owners[pid] { return cached }
            let path = appPath(for: pid)
            let name = path.map(displayName) ?? fallback
            let app = NetworkProcesses.Owner(name: name, path: path)
            owners[pid] = app
            return app
        }

        private func displayName(_ path: String) -> String {
            if let name = names[path] { return name }
            let name = Bundle(path: path)?.installedAppName
                ?? URL(filePath: path).deletingPathExtension().lastPathComponent
            names[path] = name
            return name
        }

        private func appPath(for pid: Int32) -> String? {
            var current = pid
            for _ in 0..<16 {
                guard current > 1 else { break }
                if let cached = owners[current] { return cached.path }
                let length = buffer.withUnsafeMutableBytes {
                    proc_pidpath(current, $0.baseAddress, UInt32($0.count))
                }
                guard length > 0,
                    let executable = String(bytes: buffer.prefix(Int(length)), encoding: .utf8)
                else { break }
                // The first bundle owns any nested helper apps.
                if let root = executable.range(of: ".app/Contents/", options: .caseInsensitive) {
                    return String(executable.prefix(upTo: root.lowerBound)) + String(executable[root].prefix(4))
                }
                var info = proc_bsdshortinfo()
                let size = Int32(MemoryLayout.size(ofValue: info))
                guard proc_pidinfo(current, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else { break }
                current = Int32(info.pbsi_ppid)
            }
            return nil
        }
    }

    @concurrent static func monitor(_ update: @MainActor @Sendable (NetworkProcesses) -> Void) async throws {
        // nettop spins on EOF when the app inherits a closed standard input.
        let input = Pipe()
        let pipe = Pipe()
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/nettop")
        process.arguments = ["-n", "-x", "-L", "0", "-J", "bytes_in,bytes_out,rtt_avg,rtt_var"]
        process.standardInput = input
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try Task.checkCancellation()
        try process.run()
        let reader = pipe.fileHandleForReading
        let (chunks, writer) = AsyncStream<Data>.makeStream()
        reader.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else {
                writer.finish()
                return
            }
            writer.yield(chunk)
        }
        defer {
            reader.readabilityHandler = nil
            if process.isRunning { process.terminate() }
            try? input.fileHandleForWriting.close()
        }

        var decoder = Decoder()
        for await chunk in chunks {
            try Task.checkCancellation()
            if let result = decoder.consume(chunk) {
                await update(result)
            }
        }
    }

    private struct Decoder {
        private let resolver = AppResolver()
        private var pending = Data()
        private var sample = NetworkProcessSample()
        private var last: TimeInterval?
        private var publishedCount = 0
        private var interval: TimeInterval = 0
        private var hasRates = false
        private var previous: NetworkProcessSample?

        mutating func consume(_ chunk: Data) -> NetworkProcesses? {
            pending.append(chunk)
            let newline = UInt8(ascii: "\n")
            guard let end = pending.lastIndex(of: newline) else { return nil }
            let count = pending.distance(from: pending.startIndex, to: end) + 1
            var result: NetworkProcesses?
            pending.withUnsafeBytes { raw in
                let bytes = raw.bindMemory(to: UInt8.self)
                var start = 0
                for index in 0..<count where bytes[index] == newline {
                    let line = bytes[start..<index]
                    start = index + 1
                    if line.starts(with: ",bytes_in,".utf8) {
                        let now = ProcessInfo.processInfo.systemUptime
                        if let last {
                            // Buffered headers can arrive together. Never divide by their delivery gap.
                            if let previous, interval >= 0.5 {
                                hasRates = true
                                result = sample.result(since: previous, seconds: interval, owner: resolver.owner)
                            }
                            if previous == nil, sample.processCount > publishedCount {
                                result = sample.result(owner: resolver.owner)
                            }
                            interval = now - last
                            publishedCount = 0
                            previous = sample
                        }
                        resolver.beginSample()
                        last = now
                        sample = NetworkProcessSample()
                    } else if last != nil {
                        sample.append(line)
                    }
                }
            }
            if count == pending.count {
                pending.removeAll(keepingCapacity: true)
            } else {
                pending.removeFirst(count)
            }
            guard !hasRates, sample.processCount > publishedCount else { return result }
            publishedCount = sample.processCount
            guard let previous else { return sample.result(owner: resolver.owner) }
            guard interval >= 0.5 else { return result }
            let batch = sample.result(since: previous, seconds: interval, owner: resolver.owner)
            return batch.entries.isEmpty ? result : batch
        }
    }
}
