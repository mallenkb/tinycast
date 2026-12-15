import Foundation

@main
enum VerifyHexWindow {
    static func readFixture(_ flags: [String], known: [String] = []) async throws -> [String] {
        let child = Process()
        child.executableURL = URL(filePath: CommandLine.arguments[1])
        child.arguments = flags
        let ready = Pipe()
        child.standardOutput = ready
        try child.run()
        defer {
            child.terminate()
            child.waitUntilExit()
        }
        precondition(ready.fileHandleForReading.readData(ofLength: 1) == Data([1]))
        return await HexWindowVocabulary.read(pid: child.processIdentifier, known: known)
    }

    static func main() async throws {
        let terms = try await readFixture([])
        precondition(Set(terms) == ["GraphKit", "tsx", "Qdrant", "k8s"])
        let known = try await readFixture([], known: ["Qdrant"])
        precondition(!known.contains("Qdrant"))
        for flag in ["--secure", "--application"] {
            let skipped = try await readFixture([flag])
            precondition(skipped.isEmpty)
        }
        let engine = CleanupV3Engine(directory: URL(filePath: CommandLine.arguments[2]))
        let plain = await engine.clean("use k 8 s", asr: .parakeet)
        let contextual = await engine.clean("use k 8 s", asr: .parakeet, screenTerms: terms)
        precondition(plain == "Use k 8 s." && contextual == "Use k8s.")
        print("Passed window vocabulary, basename, secure field, application scope and cleanup checks")
    }
}
