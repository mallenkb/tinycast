import CoreML
import CryptoKit
import Foundation

nonisolated enum CleanupV3ModelStore {
    struct Artifact: Equatable, Sendable {
        let tag: String
        let asset: String
        let bytes: Int64
        let sha256: String
        let root: String

        var downloadURL: URL {
            return URL(string: "https://github.com/anomalyco/hex/releases/download/\(tag)/\(asset)")!
        }

    }

    static let taggerV3MacOS = Artifact(
        tag: "model-cleanup-tagger-3",
        asset: "HexCleanupTagger-3-macos.zip",
        bytes: 30_444_561,
        sha256: "7fe0c6d2d0330ad0ed7ceaf82c518cef4c04b12b28dfd12490a7dca9cdc1f603",
        root: "cleanup-v3"
    )

    static let archiveLimits = CleanupV3Archive.Limits(entries: 64, bytes: 64 << 20)
    static let packageName = "CleanupTaggerV3.mlpackage"
    static let precompiledName = "CleanupTaggerV3.mlmodelc"
    static let tokenizerName = "tokenizer.json"
    static let runtimeName = "runtime.json"
    static let pinName = ".pin"

    enum StoreError: Error, Equatable, LocalizedError {
        case notInstalled
        case compileFailed(String)

        var errorDescription: String? {
            switch self {
            case .notInstalled:
                "the cleanup model is not installed"
            case .compileFailed(let message):
                "could not compile the cleanup model: \(message)"
            }
        }
    }

    static func pinMatches(in folder: URL, artifact: Artifact = taggerV3MacOS) -> Bool {
        guard let pin = try? String(contentsOf: folder.appendingPathComponent(pinName), encoding: .utf8) else {
            return false
        }
        return pin == artifact.sha256
    }

    /// Validates an installed schema-3 folder (`v2/mod.rs::is_installed`).
    static func isInstalled(
        in folder: URL,
        requirePin: Bool = true,
        artifact: Artifact = taggerV3MacOS
    ) -> Bool {
        let fm = FileManager.default
        guard isRegularFile(folder.appendingPathComponent(tokenizerName), fileManager: fm) else {
            return false
        }
        if requirePin && !pinMatches(in: folder, artifact: artifact) {
            return false
        }
        guard let runtimeData = try? Data(contentsOf: folder.appendingPathComponent(runtimeName)),
              let config = try? JSONSerialization.jsonObject(with: runtimeData) as? [String: Any],
              config["schema_version"] as? Int == 3 else {
            return false
        }
        return isDirectory(folder.appendingPathComponent(packageName), fileManager: fm)
            || isDirectory(folder.appendingPathComponent(precompiledName), fileManager: fm)
    }

    /// Recursive content hash across all filenames and file digests inside `CleanupTaggerV3.mlpackage`
    /// (`v2/runtime.rs::compiled_name`), ensuring weight-only updates invalidate stale `.mlmodelc` caches.
    static func compiledModelName(in folder: URL, package: String = packageName) throws -> String {
        let packageURL = folder.appendingPathComponent(package, isDirectory: true)
        var hasher = SHA256()
        try hashDirectoryContents(at: packageURL, into: &hasher)
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        let stem = package.hasSuffix(".mlpackage")
            ? String(package.dropLast(".mlpackage".count))
            : package
        return "\(stem).\(digest.prefix(16)).mlmodelc"
    }

    private static func hashDirectoryContents(at directory: URL, into hasher: inout SHA256) throws {
        let fm = FileManager.default
        let urls = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for entry in urls {
            hasher.update(data: Data(entry.lastPathComponent.utf8))
            if isDirectory(entry, fileManager: fm) {
                try hashDirectoryContents(at: entry, into: &hasher)
            } else {
                let fileDigest = try sha256(of: entry)
                hasher.update(data: Data(fileDigest.utf8))
            }
        }
    }

    static func resolveCompiledModelURL(
        in folder: URL,
        compile: (URL, URL) throws -> Void = compilePackage
    ) throws -> URL {
        let fm = FileManager.default
        guard isRegularFile(folder.appendingPathComponent(tokenizerName), fileManager: fm),
              isRegularFile(folder.appendingPathComponent(runtimeName), fileManager: fm) else {
            throw StoreError.notInstalled
        }
        let precompiled = folder.appendingPathComponent(precompiledName, isDirectory: true)
        if isDirectory(precompiled, fileManager: fm) {
            return precompiled
        }
        let package = folder.appendingPathComponent(packageName, isDirectory: true)
        guard isDirectory(package, fileManager: fm) else {
            throw StoreError.notInstalled
        }

        let name: String
        do {
            name = try compiledModelName(in: folder, package: packageName)
        } catch {
            throw StoreError.compileFailed(error.localizedDescription)
        }
        let target = folder.appendingPathComponent(name, isDirectory: true)
        if isDirectory(target, fileManager: fm) {
            return target
        }

        let staging = folder.appendingPathComponent(".CleanupTaggerV3.compiling", isDirectory: true)
        try? fm.removeItem(at: staging)
        do {
            try compile(package, staging)
            if isDirectory(target, fileManager: fm) {
                try? fm.removeItem(at: staging)
            } else {
                try fm.moveItem(at: staging, to: target)
            }
        } catch {
            try? fm.removeItem(at: staging)
            throw StoreError.compileFailed(error.localizedDescription)
        }

        if let entries = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            for entry in entries {
                let other = entry.lastPathComponent
                if other != name && other.hasPrefix("CleanupTaggerV3.") && other.hasSuffix(".mlmodelc") {
                    try? fm.removeItem(at: entry)
                }
            }
        }
        return target
    }

    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while try autoreleasepool(invoking: {
            guard let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty else { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func compilePackage(from source: URL, to destination: URL) throws {
        let box = CleanupCompileResultBox()
        let done = DispatchSemaphore(value: 0)
        Task.detached(priority: .utility) {
            do {
                let temporary = try await MLModel.compileModel(at: source)
                box.set(.success(temporary))
            } catch {
                box.set(.failure(error))
            }
            done.signal()
        }
        done.wait()
        let temporary = try box.get()
        do {
            try FileManager.default.moveItem(at: temporary, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }

    private static func isDirectory(_ url: URL, fileManager: FileManager) -> Bool {
        var isDir: ObjCBool = false
        return fileManager.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    private static func isRegularFile(_ url: URL, fileManager: FileManager) -> Bool {
        var isDir: ObjCBool = false
        return fileManager.fileExists(atPath: url.path, isDirectory: &isDir) && !isDir.boolValue
    }

}

private nonisolated final class CleanupCompileResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<URL, Error> = .failure(
        CleanupV3ModelStore.StoreError.compileFailed("the cleanup model did not compile")
    )

    func set(_ value: Result<URL, Error>) {
        lock.withLock { result = value }
    }

    func get() throws -> URL {
        try lock.withLock { try result.get() }
    }
}
