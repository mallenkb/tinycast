import Foundation

@main
enum DictationHexTest {
    struct Reference: Decodable {
        let text: String
        let asr: CleanupV3Asr
        let casual: Bool
        let terms: [String]
        let rendered: String
    }

    static func main() async throws {
        precondition(CleanupV3Budget.forText("one line", loaded: false).duration == 1)
        precondition(CleanupV3Budget.forText("one line", loaded: true).duration == 0.35)
        let missing = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let unavailable = await CleanupV3Engine(directory: missing).clean("send the the agenda", asr: .parakeet)
        precondition(unavailable == nil)
        guard CommandLine.arguments.count == 3 else { return }
        let engine = CleanupV3Engine(directory: URL(filePath: CommandLine.arguments[1]))
        let data = try Data(contentsOf: URL(filePath: CommandLine.arguments[2]))
        let cases = try JSONDecoder().decode([Reference].self, from: data)
        precondition(!cases.isEmpty)
        for reference in cases {
            let result = await engine.clean(
                reference.text, asr: reference.asr, casual: reference.casual, protectedTerms: reference.terms)
            precondition(result?.utf8.elementsEqual(reference.rendered.utf8) == true, "Desktop cleanup parity failed")
        }
        engine.unload()
        print("Matched all \(cases.count) desktop cleanup references")
    }
}
