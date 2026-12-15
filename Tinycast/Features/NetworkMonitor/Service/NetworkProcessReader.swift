import Darwin
import Foundation

enum NetworkProcessReader {
    private final class AppResolver {
        private var names: [String: String] = [:]
        private var owners: [Int32: NetworkProcesses.Owner] = [:]
        private var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)

        func beginBatch() {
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
        try Task.checkCancellation()
        // A pipe on stdout makes nettop hold several seconds of samples before flushing.
        var parentEnd: Int32 = -1
        var childEnd: Int32 = -1
        var settings = termios()
        cfmakeraw(&settings)
        guard openpty(&parentEnd, &childEnd, nil, &settings, nil) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let reader = FileHandle(fileDescriptor: parentEnd, closeOnDealloc: true)
        let output = FileHandle(fileDescriptor: childEnd, closeOnDealloc: true)
        // nettop spins on EOF when the app inherits a closed standard input.
        let input = Pipe()
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/nettop")
        process.arguments = ["-n", "-x", "-L", "0", "-J", "bytes_in,bytes_out,rtt_avg,rtt_var"]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let exit = try process.runObservingExit()
        try? output.close()

        let (chunks, writer) = AsyncStream<(Data, TimeInterval)>.makeStream()
        reader.readabilityHandler = { handle in
            let time = ProcessInfo.processInfo.systemUptime
            let chunk = readBatch(from: handle.fileDescriptor)
            if chunk.isEmpty {
                writer.finish()
            } else {
                writer.yield((chunk, time))
            }
        }
        let resolver = AppResolver()
        var stream = NetworkProcessStream()
        for await (chunk, time) in chunks {
            guard !Task.isCancelled else { break }
            resolver.beginBatch()
            if let result = stream.consume(chunk, at: time, owner: resolver.owner) {
                await update(result)
            }
        }
        reader.readabilityHandler = nil
        if process.isRunning { process.terminate() }
        try? input.fileHandleForWriting.close()
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                exit.wait()
                continuation.resume()
            }
        }
    }

    // Coalesce a burst of line-buffered rows before ranking apps and waking the main actor.
    private static func readBatch(from descriptor: Int32) -> Data {
        let quietMilliseconds: Int32 = 3
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        var request = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        repeat {
            var count: Int
            repeat {
                count = read(descriptor, &buffer, buffer.count)
            } while count < 0 && errno == EINTR
            guard count > 0 else { break }
            data.append(buffer, count: count)
        } while poll(&request, 1, quietMilliseconds) > 0 && request.revents & Int16(POLLIN) != 0
        return data
    }
}
