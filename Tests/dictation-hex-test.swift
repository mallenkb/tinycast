import Foundation

@main
enum DictationHexTest {
    static func main() async {
        for input in ["12,300", "one two three", "minus thirty-five point six", "Seven hundred and six."] {
            precondition(CleanupV3ITN.containsOnlyNumbers(input))
        }
        for input in ["and", "send 12", "call Ana", "5kg", "just one", ""] {
            precondition(!CleanupV3ITN.containsOnlyNumbers(input))
        }
        let terms = CleanupV3ProtectedTerms(["Ada Lovelace"])
        precondition(terms.contains("Ada,") && terms.contains("LOVELACE"))
        precondition(!terms.contains("agenda"))
        let missing = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let engine = CleanupV3Engine(directory: missing)
        let numbers = await engine.clean("minus thirty-five", asr: .parakeet)
        precondition(numbers == "minus thirty-five")
        let unavailable = await engine.clean("send the the agenda", asr: .parakeet)
        precondition(unavailable == nil)
        print("Passed numbers-only and unavailable-model checks")
    }
}
