import Darwin
import Foundation
import Synchronization

/// Per-dictation deadline calculation (`src/dictation/cleanup/v2/budget.rs`).
nonisolated enum CleanupV3Budget: Equatable, Sendable {
    case warm(TimeInterval)
    case loading

    static let warmFirstWindow: TimeInterval = 0.350
    static let perAdditionalWindow: TimeInterval = 0.250
    static let loadingCap: TimeInterval = 1.000
    static let wordsPerWindow = 300

    static func forText(_ text: String, loaded: Bool) -> CleanupV3Budget {
        guard loaded else { return .loading }
        let windows = text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .reduce(0) { acc, line in
                let wordCount = line.split(whereSeparator: \.isWhitespace).count
                let lineWindows = wordCount == 0 ? 0 : ((wordCount + wordsPerWindow - 1) / wordsPerWindow)
                return acc + lineWindows
            }
        let extra = Double(max(0, windows - 1)) * perAdditionalWindow
        return .warm(min(loadingCap, warmFirstWindow + extra))
    }

    var duration: TimeInterval {
        switch self {
        case .warm(let seconds): seconds
        case .loading: Self.loadingCap
        }
    }
}

nonisolated final class CleanupV3Engine: @unchecked Sendable {

    private let queue = DispatchQueue(label: "anomaly.hex.cleanup-tagger-v3", qos: .userInitiated)
    private let directory: URL
    private let warm = Mutex(false)
    private var loaded: HexDesktopModel?

    init(directory: URL) {
        self.directory = directory
    }

    func prepare() {
        queue.async { _ = self.loadedOnQueue() }
    }

    func unload() {
        queue.async {
            self.loaded = nil
            self.warm.withLock { $0 = false }
        }
    }

    func clean(
        _ text: String,
        asr: CleanupV3Asr,
        casual: Bool = false,
        protectedTerms: [String] = [], screenTerms: [String] = []
    ) async -> String? {
        let budget = CleanupV3Budget.forText(text, loaded: warm.withLock { $0 }).duration
        return await clean(
            text,
            asr: asr,
            casual: casual,
            protectedTerms: protectedTerms, screenTerms: screenTerms,
            within: budget
        )
    }

    func clean(
        _ text: String,
        asr: CleanupV3Asr,
        casual: Bool = false,
        protectedTerms: [String] = [], screenTerms: [String] = [],
        within budget: TimeInterval
    ) async -> String? {
        guard !Task.isCancelled else { return nil }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return text
        }

        let nanos = Int64(max(1, (budget * 1_000_000_000).rounded()))
        let deadline = ContinuousClock.now.advanced(by: .nanoseconds(nanos))
        let gate = OnceGate()

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
                let work = Task.detached(priority: .userInitiated) { [self] in
                    let cleaned: String? = self.queue.sync {
                        guard ContinuousClock.now < deadline, !Task.isCancelled else { return nil }
                        return self.cleanOnQueue(
                            text,
                            asr: asr,
                            casual: casual,
                            protectedTerms: protectedTerms, screenTerms: screenTerms,
                            deadline: deadline
                        )
                    }
                    if gate.claim() {
                        continuation.resume(returning: cleaned)
                    }
                }
                let timeout = Task.detached(priority: .userInitiated) {
                    try? await Task.sleep(for: .nanoseconds(nanos))
                    if gate.claim() {
                        work.cancel()
                        continuation.resume(returning: nil)
                    }
                }
                gate.attach(work: work, timeout: timeout) {
                    continuation.resume(returning: nil)
                }
            }
        } onCancel: {
            gate.cancel()
        }
    }

    private func loadedOnQueue() -> HexDesktopModel? {
        if let loaded { return loaded }
        loaded = HexDesktopModel(directory: directory)
        warm.withLock { $0 = loaded != nil }
        return loaded
    }

    private func cleanOnQueue(
        _ text: String, asr: CleanupV3Asr, casual: Bool, protectedTerms: [String], screenTerms: [String],
        deadline: ContinuousClock.Instant
    ) -> String? {
        guard let model = loadedOnQueue() else { return nil }
        let remaining = ContinuousClock.now.duration(to: deadline)
        guard remaining > .zero else { return nil }
        return model.clean(text, asr: asr, casual: casual, protectedTerms: protectedTerms,
                           screenTerms: screenTerms, remaining: remaining)
    }
}

nonisolated enum CleanupV3Asr: String, Codable {
    case qwen3, parakeet, apple
}

nonisolated enum HexWindowVocabulary {
    @concurrent static func read(pid: pid_t, known: [String]) async -> [String] {
        typealias Read = @convention(c) (Int32, UnsafePointer<CChar>) -> UnsafeMutablePointer<CChar>?
        typealias Free = @convention(c) (UnsafeMutablePointer<CChar>) -> Void
        guard !Task.isCancelled, pid > 0, pid != getpid(),
              let url = Bundle.main.privateFrameworksURL?.appending(path: "TinycastHexCleanup.dylib"),
              let library = dlopen(url.path, RTLD_NOW | RTLD_LOCAL) else { return [] }
        defer { dlclose(library) }
        guard let read = dlsym(library, "tinycast_hex_window_terms"),
              let free = dlsym(library, "tinycast_hex_free"),
              let data = try? JSONEncoder().encode(known),
              let json = String(bytes: data, encoding: .utf8),
              let output = unsafeBitCast(read, to: Read.self)(pid, json) else { return [] }
        defer { unsafeBitCast(free, to: Free.self)(output) }
        return (try? JSONDecoder().decode([String].self, from: Data(bytes: output, count: strlen(output)))) ?? []
    }
}

private nonisolated final class HexDesktopModel {
    private typealias Load = @convention(c) (UnsafePointer<CChar>) -> OpaquePointer?
    private typealias Clean = @convention(c) (OpaquePointer, UnsafePointer<CChar>, UInt64) -> UnsafeMutablePointer<CChar>?
    private typealias Unload = @convention(c) (OpaquePointer) -> Void
    private typealias Free = @convention(c) (UnsafeMutablePointer<CChar>) -> Void

    private let library: UnsafeMutableRawPointer
    private let model: OpaquePointer
    private let render: Clean
    private let unload: Unload
    private let free: Free

    init?(directory: URL) {
        guard let url = Bundle.main.privateFrameworksURL?.appending(path: "TinycastHexCleanup.dylib"),
              let library = dlopen(url.path, RTLD_NOW | RTLD_LOCAL) else { return nil }
        guard let load = dlsym(library, "tinycast_hex_load"),
              let render = dlsym(library, "tinycast_hex_clean"),
              let unload = dlsym(library, "tinycast_hex_unload"),
              let free = dlsym(library, "tinycast_hex_free"),
              let model = unsafeBitCast(load, to: Load.self)(directory.path) else {
            dlclose(library)
            return nil
        }
        self.library = library
        self.model = model
        self.render = unsafeBitCast(render, to: Clean.self)
        self.unload = unsafeBitCast(unload, to: Unload.self)
        self.free = unsafeBitCast(free, to: Free.self)
    }

    deinit {
        unload(model)
        dlclose(library)
    }

    func clean(_ text: String, asr: CleanupV3Asr, casual: Bool, protectedTerms: [String], screenTerms: [String],
               remaining: Duration) -> String? {
        let request: [String: Any] = ["text": text, "asr": asr.rawValue, "casual": casual, "protected_terms": protectedTerms,
                                      "screen_terms": screenTerms]
        guard let data = try? JSONSerialization.data(withJSONObject: request) else { return nil }
        let parts = remaining.components
        let nanos = UInt64(parts.seconds) * 1_000_000_000 + UInt64(parts.attoseconds / 1_000_000_000)
        guard let result = render(model, String(decoding: data, as: UTF8.self), nanos) else { return nil }
        defer { free(result) }
        return try? JSONDecoder().decode(String.self, from: Data(bytes: result, count: strlen(result)))
    }
}
