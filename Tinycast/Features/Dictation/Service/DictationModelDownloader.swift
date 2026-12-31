import CryptoKit
import Darwin
import Foundation
import Synchronization

enum DictationModelDownloader {
    private struct File: Decodable {
        struct LargeFile: Decodable { let oid: String }
        let path: String
        let type: String
        let size: Int64
        let lfs: LargeFile?
    }

    static func download(
        _ model: DictationModel, destination: URL,
        baseURL: URL? = nil,
        protocolClasses: [AnyClass]? = nil,
        onProgress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }
    ) async throws {
        let session = makeSession(protocolClasses: protocolClasses)
        defer { session.invalidateAndCancel() }
        try await install(destination: destination, using: session, onProgress: onProgress) {
            let github = model.family == .tstt
            let base = baseURL ?? URL(string: github ? "https://github.com/" : "https://huggingface.co/")!
            let filesToDownload = model.pinnedFiles
            if !filesToDownload.isEmpty {
                let route = github ? "releases/download" : "resolve"
                let directory = base.appending(path: "\(model.repository)/\(route)/\(model.revision)")
                return filesToDownload.map { weights in
                    let file = File(path: weights.filename, type: "file", size: weights.bytes, lfs: .init(oid: weights.sha256))
                    return (file, directory.appending(path: weights.filename))
                }
            }
            var files = try await manifest(
                repository: model.repository, revision: model.revision,
                components: model.components, baseURL: base, using: session)
            if model.isQwen {
                files += try await manifest(
                    repository: "Qwen/Qwen3-ASR-0.6B",
                    revision: "5eb144179a02acc5e5ba31e748d22b0cf3e303b0",
                    components: ["vocab.json", "merges.txt"],
                    baseURL: base, using: session)
            }
            return files
        }
    }

    /// Lists each component on its own, so a repository larger than one listing page still works.
    static func download(
        repository: String, revision: String, components: Set<String>, destination: URL,
        baseURL: URL = URL(string: "https://huggingface.co/")!,
        protocolClasses: [AnyClass]? = nil,
        onProgress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }
    ) async throws {
        let session = makeSession(protocolClasses: protocolClasses)
        defer { session.invalidateAndCancel() }
        try await install(destination: destination, using: session, onProgress: onProgress) {
            try await scopedManifest(
                repository: repository, revision: revision, components: components,
                baseURL: baseURL, using: session)
        }
    }

    private static func makeSession(protocolClasses: [AnyClass]?) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.protocolClasses = protocolClasses
        return URLSession(configuration: configuration)
    }

    private static func install(
        destination: URL, using session: URLSession,
        onProgress: @escaping @Sendable (Int64, Int64) -> Void,
        files listFiles: () async throws -> [(File, URL)]
    ) async throws {
        let fileManager = FileManager.default
        let root = destination.deletingLastPathComponent()
        try fileManager.createDirectory(
            at: root,
            withIntermediateDirectories: true)
        let descriptor = open(
            root.appending(path: ".download-lock").path,
            O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            if errno == EWOULDBLOCK { throw DictationWire.Failure.busy }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        // Keep the lock file's inode stable so every instance locks the same resource.
        for directory in try fileManager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        {
            let name = directory.lastPathComponent
            guard name.hasPrefix("."), UUID(uuidString: String(name.dropFirst())) != nil else { continue }
            let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else { continue }
            try fileManager.removeItem(at: directory)
        }
        let staging = root.appendingPathComponent(".\(UUID().uuidString)")
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: staging) }
        let files = try await listFiles()
        var total: Int64 = 0
        for (file, _) in files {
            let sum = total.addingReportingOverflow(file.size)
            guard !sum.overflow else { throw URLError(.cannotParseResponse) }
            total = sum.partialValue
        }
        var received: Int64 = 0
        onProgress(received, total)
        for (file, url) in files {
            try Task.checkCancellation()
            let completed = received, expected = total, size = file.size
            let target = staging.appending(path: file.path)
            try fileManager.createDirectory(
                at: target.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            let response = try await downloadFile(from: url, to: target, using: session) { bytes in
                onProgress(completed + min(size, max(0, bytes)), expected)
            }
            try Task.checkCancellation()
            try validate(response)
            let actual = try target.resourceValues(forKeys: [.fileSizeKey]).fileSize
            guard actual.map(Int64.init) == file.size else { throw URLError(.badServerResponse) }
            if let checksum = file.lfs?.oid { try verify(target, checksum: checksum) }
            received += file.size
            onProgress(received, total)
        }
        try Task.checkCancellation()
        if fileManager.fileExists(atPath: destination.path) { throw CocoaError(.fileWriteFileExists) }
        try fileManager.moveItem(at: staging, to: destination)
    }

    private static func manifest(
        repository: String, revision: String, components: Set<String>, baseURL: URL, using session: URLSession
    ) async throws -> [(File, URL)] {
        let tree = baseURL.appending(path: "api/models/\(repository)/tree/\(revision)")
            .appending(queryItems: [
                URLQueryItem(name: "recursive", value: "true"), URLQueryItem(name: "limit", value: "1000")
            ])
        let files = try JSONDecoder().decode([File].self, from: try await data(from: tree, using: session))
            .filter { file in
                file.type == "file"
                    && components.contains { file.path == $0 || file.path.hasPrefix($0 + "/") }
            }
        guard
            components.allSatisfy({ component in
                files.contains { $0.path == component || $0.path.hasPrefix(component + "/") }
            })
        else { throw URLError(.cannotParseResponse) }

        return try files.map { try resolved($0, repository: repository, revision: revision, baseURL: baseURL) }
    }

    private static func scopedManifest(
        repository: String, revision: String, components: Set<String>, baseURL: URL, using session: URLSession
    ) async throws -> [(File, URL)] {
        var files: [File] = []
        var listed: [String: [File]] = [:]
        for component in components.sorted() {
            let parent = component.split(separator: "/").dropLast().joined(separator: "/")
            if listed[parent] == nil {
                listed[parent] = try await listing(
                    repository: repository, revision: revision, path: parent, recursive: false,
                    baseURL: baseURL, using: session)
            }
            guard let entry = listed[parent]?.first(where: { $0.path == component }) else {
                throw URLError(.cannotParseResponse)
            }
            if entry.type == "file" {
                files.append(entry)
                continue
            }
            let contents = try await listing(
                repository: repository, revision: revision, path: component, recursive: true,
                baseURL: baseURL, using: session
            ).filter { $0.type == "file" }
            guard !contents.isEmpty else { throw URLError(.cannotParseResponse) }
            files += contents
        }
        return try files.map { file in try resolved(file, repository: repository, revision: revision, baseURL: baseURL) }
    }

    private static let listingPageLimit = 50

    /// Follows the `Link: rel="next"` cursor; Hugging Face pages long listings.
    private static func listing(
        repository: String, revision: String, path: String, recursive: Bool, baseURL: URL,
        using session: URLSession
    ) async throws -> [File] {
        var tree = baseURL.appending(path: "api/models/\(repository)/tree/\(revision)")
        if !path.isEmpty { tree = tree.appending(path: path) }
        var next: URL? = tree.appending(queryItems: [
            URLQueryItem(name: "recursive", value: recursive ? "true" : "false"),
            URLQueryItem(name: "limit", value: "1000")
        ])
        var files: [File] = []
        var pages = 0
        while let url = next {
            pages += 1
            guard pages <= listingPageLimit else { throw URLError(.cannotParseResponse) }
            let (data, response) = try await session.data(from: url)
            try validate(response)
            files += try JSONDecoder().decode([File].self, from: data)
            next = (response as? HTTPURLResponse).flatMap(nextPage)
            if let next, next.host != baseURL.host { throw URLError(.badServerResponse) }
        }
        return files
    }

    private static func nextPage(_ response: HTTPURLResponse) -> URL? {
        guard let header = response.value(forHTTPHeaderField: "Link") else { return nil }
        for link in header.split(separator: ",") where link.contains("rel=\"next\"") {
            guard let start = link.firstIndex(of: "<"), let end = link.firstIndex(of: ">"), start < end
            else { continue }
            return URL(string: String(link[link.index(after: start)..<end]))
        }
        return nil
    }

    private static func resolved(_ file: File, repository: String, revision: String, baseURL: URL) throws -> (File, URL) {
        let path = file.path.split(separator: "/")
        guard file.size >= 0, !path.isEmpty, file.path == path.joined(separator: "/"),
            path.allSatisfy({ $0 != "." && $0 != ".." })
        else {
            throw URLError(.cannotParseResponse)
        }
        return (file, baseURL.appending(path: "\(repository)/resolve/\(revision)/\(file.path)"))
    }

    static func downloadFile(
        from url: URL, to destination: URL, using session: URLSession,
        onProgress: @escaping @Sendable (Int64) -> Void
    ) async throws -> URLResponse {
        let responses = AsyncThrowingStream<URLResponse, any Error> { continuation in
            let task = session.downloadTask(with: url)
            task.delegate = Transfer(
                destination: destination, responses: continuation, onProgress: onProgress)
            continuation.onTermination = { _ in task.cancel() }
            task.resume()
        }
        for try await response in responses { return response }
        throw CancellationError()
    }

    private final class Transfer: NSObject, URLSessionDownloadDelegate {
        private let destination: URL
        private let responses: AsyncThrowingStream<URLResponse, any Error>.Continuation
        private let onProgress: @Sendable (Int64) -> Void
        private let lastUpdate = Mutex<ContinuousClock.Instant?>(nil)

        init(
            destination: URL, responses: AsyncThrowingStream<URLResponse, any Error>.Continuation,
            onProgress: @escaping @Sendable (Int64) -> Void
        ) {
            self.destination = destination
            self.responses = responses
            self.onProgress = onProgress
        }

        func urlSession(
            _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64,
            totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
        ) {
            let now = ContinuousClock.now
            let shouldUpdate = lastUpdate.withLock { last in
                if let last, now - last < .milliseconds(100) { return false }
                last = now
                return true
            }
            if shouldUpdate { onProgress(totalBytesWritten) }
        }

        func urlSession(
            _ session: URLSession, downloadTask: URLSessionDownloadTask,
            didFinishDownloadingTo location: URL
        ) {
            do {
                guard let response = downloadTask.response else { throw URLError(.badServerResponse) }
                try FileManager.default.moveItem(at: location, to: destination)
                responses.yield(response)
                responses.finish()
            } catch {
                responses.finish(throwing: error)
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?)
        {
            if let error { responses.finish(throwing: error) }
        }
    }

    private static func verify(_ url: URL, checksum: String) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try handle.read(upToCount: 1_048_576), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
        }
        guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == checksum else {
            throw URLError(.badServerResponse)
        }
    }

    private static func data(from url: URL, using session: URLSession) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        try validate(response)
        return data
    }

    private static func validate(_ response: URLResponse) throws {
        guard let response = response as? HTTPURLResponse, response.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
    }
}
