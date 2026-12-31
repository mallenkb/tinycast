import Foundation

@main
struct DictationPreviewTest {
    static func main() {
        testGuessThenSettle()
        testTentativeEnding()
        testCorrection()
        testShortenedResult()
        testRollingDictionary()
        testPunctuation()
        testFinishedAudio()
        testBounds()
        testWindowCut()
        print("Live preview settling, corrections, punctuation, finished audio, bounds and cuts passed")
    }

    private static func expect(_ condition: Bool, _ message: String) {
        guard condition else { fatalError(message) }
    }

    private static func shows(
        _ stabilizer: DictationPreviewStabilizer, _ settled: String, _ guess: String, _ message: String
    ) {
        let preview = stabilizer.preview
        expect(preview.settled == settled && preview.guess == guess, "\(message): \(preview)")
    }

    private static func testGuessThenSettle() {
        var stabilizer = DictationPreviewStabilizer()
        stabilizer.receive("Let's")
        shows(stabilizer, "", "Let's", "A single first word shows at once")
        stabilizer.receive("Let's meet racial")
        shows(stabilizer, "Let's", "meet racial", "A repeated word settles and new words stay a guess")
        stabilizer.receive("Let's meet Rachel at")
        shows(stabilizer, "Let's meet", "Rachel at", "A changed guess never settles its first version")
        stabilizer.receive("")
        shows(stabilizer, "Let's meet", "Rachel at", "An empty result keeps the visible text")
        stabilizer.settle()
        shows(stabilizer, "Let's meet Rachel at", "", "Silence settles the guess")
        expect(stabilizer.preview.text == "Let's meet Rachel at", "The preview joins both parts")
    }

    private static func testTentativeEnding() {
        var preview = DictationPreviewStabilizer()
        preview.receive("call Sam")
        shows(preview, "", "call Sam", "The first words appear immediately")
        preview.receive("call Pam")
        shows(preview, "call", "Sam", "An isolated change waits one update")
        preview.receive("call Sam")
        shows(preview, "call", "Sam", "A reversal never flashes the alternative")
        preview.receive("call Pam")
        preview.receive("call Pam")
        shows(preview, "call", "Pam", "A repeated alternative appears while still tentative")
        preview.receive("call Pat")
        preview.settle()
        shows(preview, "call Pat", "", "A pause settles the latest recognition")

        var growing = DictationPreviewStabilizer()
        growing.receive("send")
        growing.receive("call")
        shows(growing, "", "call", "A lone word can change immediately")
        growing.receive("call Jo")
        growing.receive("call Jordan")
        shows(growing, "call", "Jordan", "A word completion appears immediately")
        growing.receive("call Morgan")
        growing.receive("call Taylor now")
        shows(growing, "call", "Taylor now", "New speech bypasses a held ending")
    }

    private static func testCorrection() {
        var stabilizer = DictationPreviewStabilizer()
        for _ in 0..<2 { stabilizer.receive("open tiny cat now") }
        stabilizer.receive("open tiny cat now please")
        stabilizer.receive("open Tinycast now please")
        stabilizer.receive("open Tinycast now please")
        expect(stabilizer.preview.settled.hasPrefix("open tiny cat now"), "Two updates cannot change a settled word")
        stabilizer.receive("open Tinycast now please")
        shows(stabilizer, "open Tinycast now please", "", "Three matching updates correct a settled word")

        var blip = DictationPreviewStabilizer()
        for text in ["send it to Ana", "send it to Ana", "send it to Ana",
                     "send it to Anna today", "send it to Ana today"] {
            blip.receive(text)
        }
        expect(blip.preview.settled.hasPrefix("send it to Ana"), "One stray update leaves settled words alone")
        expect(blip.preview.text == "send it to Ana today", "A stray update does not duplicate words")
    }

    private static func testPunctuation() {
        var stabilizer = DictationPreviewStabilizer()
        stabilizer.receive("But this.")
        shows(stabilizer, "", "But this", "The full stop after a partial is hidden")
        stabilizer.receive("But this was,")
        shows(stabilizer, "But this", "was", "Punctuation does not stop a word from settling")
        stabilizer.receive("But, this was what.")
        stabilizer.receive("But, this was what.")
        stabilizer.settle()
        shows(stabilizer, "But, this was what.", "", "Agreed punctuation appears, and silence restores the ending")
    }

    private static func testShortenedResult() {
        var stabilizer = DictationPreviewStabilizer()
        for _ in 0..<3 { stabilizer.receive("open the settings") }
        for _ in 0..<2 {
            stabilizer.receive("open the")
            shows(stabilizer, "open the settings", "", "A shorter partial cannot delete a settled ending")
        }
        stabilizer.receive("open the")
        shows(stabilizer, "open the", "", "Three shorter results can remove a word")
        stabilizer.receive("open the file")
        stabilizer.receive("open the file")
        shows(stabilizer, "open the", "file", "The last word still lacks right context")
        stabilizer.receive("open the file now")
        shows(stabilizer, "open the file", "now", "A following word confirms the earlier one")
    }

    private static func testRollingDictionary() {
        let dictionary = DictationCorrection.Replacements([
            DictationCorrection(original: "tiny cast", spelling: "Tinycast", isManual: true),
            DictationCorrection(original: "ana", spelling: "Anna", context: .init(before: "call", after: nil))
        ])
        var stabilizer = DictationPreviewStabilizer()
        for text in ["open tiny cast settings", "open tiny cast settings and", "settings and call ana"] {
            stabilizer.receiveRolling(dictionary?.applying(to: text) ?? text, sliding: true)
        }
        shows(stabilizer, "open Tinycast settings and", "call Anna", "Overlapping windows keep dictionary spellings")
        expect(dictionary?.applying(to: "tell ana") == "tell ana", "A context rule cannot leak to other phrases")
    }

    private static func testFinishedAudio() {
        var stabilizer = DictationPreviewStabilizer()
        for _ in 0..<2 { stabilizer.receive("one two three four five") }
        stabilizer.finish("one two three")
        stabilizer.receive("four five six")
        shows(stabilizer, "one two three four five", "six", "Moving the audio start keeps settled words settled")
        stabilizer.receive("four five six seven")
        shows(stabilizer, "one two three four five six", "seven", "Settling continues after the audio start moves")
        stabilizer.keepShownText()
        stabilizer.receive("eight")
        shows(stabilizer, "one two three four five six seven", "eight", "Skipped audio keeps the shown text")
    }

    private static func testBounds() {
        var stabilizer = DictationPreviewStabilizer()
        for block in 0..<30 {
            let words = (0..<10).map { "w\(block)x\($0)" }
            for count in 1...10 { stabilizer.receive(words.prefix(count).joined(separator: " ")) }
            stabilizer.finish(words.joined(separator: " "))
        }
        stabilizer.receive("last")
        let shown = stabilizer.preview.text.split(separator: " ")
        expect(shown.count == DictationPreviewStabilizer.maximumWords, "A long recording keeps a bounded preview")
        expect(shown.last == "last" && shown.dropLast().last == "w29x9", "The bounded preview keeps the newest words")
        expect(Set(shown).count == shown.count, "Trimming never repeats words")
    }

    private static func testWindowCut() {
        let second = DictationPausePolicy.sampleRate
        func tone(_ seconds: Int) -> [Float] { (0..<seconds * second).map { 0.2 * sin(Float($0) * 0.0864) } }
        expect(DictationPausePolicy.previewCut(in: tone(13)) == nil, "Continuous speech waits for the window limit")
        guard let forced = DictationPausePolicy.previewCut(in: tone(14)) else { fatalError("A full window must be cut") }
        expect((10 * second...14 * second).contains(forced), "A forced cut keeps the first ten seconds together")
        let paused = tone(10) + [Float](repeating: 0, count: second) + tone(1)
        guard let cut = DictationPausePolicy.previewCut(in: paused) else { fatalError("A pause was not used") }
        expect(abs(cut - 21 * second / 2) <= 640, "A pause is cut at its middle")
        let early = tone(4) + [Float](repeating: 0, count: second) + tone(4)
        expect(DictationPausePolicy.previewCut(in: early) == nil, "A short window is never cut")
    }
}
