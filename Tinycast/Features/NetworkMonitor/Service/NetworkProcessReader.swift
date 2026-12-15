import Foundation

enum NetworkProcessReader {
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
        private var pending = Data()
        private var sample = NetworkProcessSample()
        private var last: TimeInterval?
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
                            if let previous, now - last >= 0.5 {
                                result = sample.result(since: previous, seconds: now - last)
                            }
                            previous = sample
                        }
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
            return result
        }
    }
}
