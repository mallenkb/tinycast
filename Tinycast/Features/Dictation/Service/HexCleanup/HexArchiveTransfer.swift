import Foundation
import Synchronization

nonisolated final class HexArchiveTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let file: FileHandle
    private let progress: @Sendable (Int64) -> Void
    private let expected = CleanupV3ModelStore.taggerV3MacOS.bytes
    private var received: Int64
    private var nextReport = ContinuousClock.now
    private var failure: (any Error)?
    private var completion: CheckedContinuation<Void, any Error>?

    private init(file: FileHandle, offset: Int64, progress: @escaping @Sendable (Int64) -> Void) {
        self.file = file
        self.received = offset
        self.progress = progress
    }

    static func fetch(_ archive: URL, using session: URLSession, progress: @escaping @Sendable (Int64) -> Void) async throws {
        let manager = FileManager.default
        let artifact = CleanupV3ModelStore.taggerV3MacOS
        if !manager.fileExists(atPath: archive.path) { try Data().write(to: archive) }
        let file = try FileHandle(forWritingTo: archive)
        defer { try? file.close() }
        var offset = Int64(try file.seekToEnd())
        if offset > artifact.bytes {
            try file.truncate(atOffset: 0)
            offset = 0
        }
        progress(offset)
        guard offset < artifact.bytes else { return }
        var request = URLRequest(url: artifact.downloadURL)
        if offset > 0 { request.setValue("bytes=\(offset)-", forHTTPHeaderField: "Range") }
        let writer = HexArchiveTransfer(file: file, offset: offset, progress: progress)
        let task = session.dataTask(with: request)
        task.delegate = writer
        let started = Mutex(false)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                started.withLock {
                    writer.completion = continuation
                    task.resume()
                    $0 = true
                    if Task.isCancelled { task.cancel() }
                }
            }
        } onCancel: {
            started.withLock { if $0 { task.cancel() } }
        }
        try Task.checkCancellation()
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        do {
            guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
            switch http.statusCode {
            case 200:
                try file.truncate(atOffset: 0)
                received = 0
            case 206:
                let range = "bytes \(received)-\(expected - 1)/\(expected)"
                guard http.value(forHTTPHeaderField: "Content-Range") == range else { throw URLError(.badServerResponse) }
            default: throw URLError(.badServerResponse)
            }
            completionHandler(.allow)
        } catch {
            failure = error
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard failure == nil else { return }
        do {
            guard data.count <= expected - received else { throw URLError(.dataLengthExceedsMaximum) }
            try file.write(contentsOf: data)
            received += Int64(data.count)
            if ContinuousClock.now >= nextReport || received == expected {
                progress(received)
                nextReport = .now + .milliseconds(100)
            }
        } catch {
            failure = error
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if let error = failure ?? error {
            completion?.resume(throwing: error)
        } else if received != expected {
            completion?.resume(throwing: URLError(.networkConnectionLost))
        } else {
            completion?.resume()
        }
        completion = nil
    }
}
