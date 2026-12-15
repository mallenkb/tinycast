import Foundation
import Darwin
@testable import Tinycast_Dev

@main enum Benchmark {
    static let pairs = [
        ("Um, send Ana the agenda.", "Send Ana the agenda."),
        ("Send the the agenda.", "Send the agenda."),
        ("I I I will send the agenda.", "I will send the agenda."),
        ("Send it on Friday, no sorry, Monday.", "Send it on Monday."),
        ("Please send the draft to Mira, actually send the draft to Leo.", "Please send the draft to Leo."),
        ("We should meet at nine thirty in the morning.", "We should meet at 9:30 AM."),
        ("Email ana at example dot com.", "Email ana@example.com."),
        ("The total is forty-five dollars.", "The total is $45."),
        ("Set the limit to fifteen, sorry, fifty.", "Set the limit to 50."),
        ("It was very very good.", "It was very very good."),
        ("She had had enough.", "She had had enough."),
        ("Keep the --dry-run flag.", "Keep the --dry-run flag."),
        ("Don't send the draft.", "Don't send the draft."),
        ("If the build fails, start over.", "If the build fails, start over."),
        ("Call Ana.\n\nSend the agenda.", "Call Ana.\n\nSend the agenda."),
        ("The report is ready.", "The report is ready.")
    ]

    static func footprint(_ pid: pid_t = getpid()) -> UInt64 {
        var info = rusage_info_v4()
        let status = withUnsafeMutableBytes(of: &info) {
            proc_pid_rusage(pid, RUSAGE_INFO_V4, $0.baseAddress!.assumingMemoryBound(to: rusage_info_t?.self))
        }
        precondition(status == 0)
        return info.ri_phys_footprint
    }

    @MainActor static func main() async throws {
        guard Bundle.main.bundleIdentifier == "org.local.hexcleanupbench" else { exit(2) }
        guard CommandLine.arguments.count == 2, ["advanced", "hexV31", "emberon2"].contains(CommandLine.arguments[1])
        else { throw CocoaError(.coderInvalidValue) }
        let name = CommandLine.arguments[1]
        let model = DictationCleanupModel.Variant(rawValue: name)
        let settings = AppSettings()
        settings.dictationCleanupMode = model == nil ? .advanced : .smart
        settings.dictationAutoTransform = false
        settings.dictationUsesApple = false
        settings.dictationHexStyle = .polished
        settings.dictationLanguage = DictationLanguage.english.rawValue
        settings.dictationModel = .ultra
        settings.dictationCleanupEngine = name
        let cleanup = DictationCleanupModel()
        if let model, !cleanup.isInstalled(model) { try await cleanup.download(model) }
        let writing = DictationWritingCoordinator(store: .init(), cleanup: cleanup, settings: settings,
            aiSettings: .init(), corrections: .init(), history: .init(retention: .day), hotKeys: .init(),
            report: { message, _ in print("FALLBACK", message) })
        print("BASE", footprint())
        for (index, pair) in pairs.enumerated() {
            writing.beginRecording()
            if index > 0 { try await Task.sleep(for: .seconds(1.5)) }
            let start = ContinuousClock.now
            let clean = model == .hexV31 ? pair.0
                : await DictationLocalCleanup.clean(pair.0, mode: settings.dictationCleanupMode, isEnglish: true)
            let output = await writing.process(clean, recognition: .init(text: pair.0), kind: .document,
                                               format: .full, isEnglish: true, sourceModel: .ultra)
            let duration = start.duration(to: .now).components
            let ms = Double(duration.seconds) * 1000 + Double(duration.attoseconds) / 1e15
            let row: [String: Any] = [
                "input": pair.0, "expected": pair.1, "output": output, "ms": ms, "match": output == pair.1
            ]
            print(String(decoding: try JSONSerialization.data(withJSONObject: row), as: UTF8.self))
        }
        print("AFTER", footprint())
        try await Task.sleep(for: .seconds(65))
        await cleanup.waitUntilStopped()
        var children = [pid_t](repeating: 0, count: 64)
        let bytes = children.withUnsafeMutableBytes {
            proc_listpids(UInt32(PROC_PPID_ONLY), UInt32(getpid()), $0.baseAddress, Int32($0.count))
        }
        guard bytes >= 0 else { throw POSIXError(.EIO) }
        let pids = children.prefix(Int(bytes) / MemoryLayout<pid_t>.size).filter { $0 > 0 }
        print("IDLE", footprint() + pids.reduce(0) { $0 + footprint($1) }, "CHILDREN", pids.count)
        if model == .hexV31 {
            cleanup.setHexIdleRelease(.afterDictation)
            try await Task.sleep(for: .seconds(5))
            print("RELEASED", footprint())
        }
    }
}
