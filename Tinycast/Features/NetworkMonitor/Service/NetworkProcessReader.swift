import Foundation

enum NetworkProcessReader {
    @concurrent static func monitor(_ update: @MainActor @Sendable (NetworkProcesses) -> Void) async throws {
        let pipe = Pipe()
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/nettop")
        process.arguments = ["-n", "-x", "-d", "-L", "0", "-J", "bytes_in,bytes_out,rtt_avg,rtt_var"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try Task.checkCancellation()
        try process.run()
        defer {
            if process.isRunning { process.terminate() }
            try? pipe.fileHandleForReading.close()
        }
        try await withTaskCancellationHandler {
            var sample = NetworkProcessSample()
            var last: TimeInterval?
            var baseline = true
            for try await line in pipe.fileHandleForReading.bytes.lines {
                try Task.checkCancellation()
                if line.hasPrefix(",bytes_in,") {
                    let now = ProcessInfo.processInfo.systemUptime
                    if let last {
                        if !baseline { await update(sample.result(seconds: now - last)) }
                        baseline = false
                    }
                    last = now
                    sample = NetworkProcessSample()
                } else if !baseline {
                    sample.append(line)
                }
            }
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}
