import Foundation

/// Splits rolling recognition of one recording into words that have settled and a guess that may change.
struct DictationPreviewStabilizer {
    struct Preview: Equatable, Sendable {
        var settled = ""
        var guess = ""

        var text: String { settled.isEmpty || guess.isEmpty ? settled + guess : settled + " " + guess }
    }

    private struct Word: Equatable {
        var text: String
        let key: String

        init(_ text: Substring) {
            self.text = String(text)
            let letters = text.lowercased().filter { $0.isLetter || $0.isNumber }
            key = letters.isEmpty ? self.text : letters
        }

        var withoutPunctuation: String {
            let trimmed = text.replacing(/[.,!?;:…]+$/, with: "")
            return trimmed.isEmpty ? text : trimmed
        }
    }

    static let maximumWords = 100
    private static let updatesToCorrect = 3
    private static let alignmentWords = 12
    private static let alignmentSlack = 8

    private var finished: [Word] = []
    private var settled: [Word] = []
    private var guess: [Word] = []
    private var heldEnding: Word?
    private var history: [[Word]] = []
    private var speechEnded = false
    private var rollingText = ""

    var preview: Preview {
        var shown = settled.map(\.text) + guess.map(\.text)
        // Recognizers close every partial with a full stop that the next word would remove again.
        if !speechEnded, let last = heldEnding ?? guess.last ?? settled.last {
            shown[shown.count - 1] = last.withoutPunctuation
        }
        let dropped = max(0, shown.count - Self.maximumWords)
        let boundary = max(dropped, settled.count)
        return Preview(
            settled: shown[dropped..<boundary].joined(separator: " "), guess: shown[boundary...].joined(separator: " "))
    }

    /// Takes the latest recognition of all audio after the last `finish`.
    mutating func receive(_ text: String) {
        let words = finished + Self.words(in: text)
        guard words.count > finished.count else { return }
        speechEnded = false
        let previous = history.last
        history = history.suffix(Self.updatesToCorrect - 1) + [words]
        correctSettled(from: words)
        let tail = words[Self.align(settled, in: words)...]
        var agreed = 0
        if let previous, Self.matches(settled, words.prefix(settled.count)) {
            agreed = Self.commonPrefix(tail, previous[Self.align(settled, in: previous)...])
            // A repeated word at the very end can still be a syllable of a longer word.
            if agreed > 0, agreed == tail.count,
                history.count < Self.updatesToCorrect || !Self.matches(words, history[0].prefix(words.count))
            {
                agreed -= 1
            }
        }
        let oldEnding = guess.last
        settled += tail.prefix(agreed)
        guess = Array(tail.dropFirst(agreed))
        // Hold an isolated substitution for one update. Recognition and pacing use the new guess.
        if heldEnding == nil, !settled.isEmpty, guess.count == 1,
            let oldEnding, let newEnding = guess.last, !newEnding.key.hasPrefix(oldEnding.key),
            let previous, previous.count == words.count, previous.last?.key == oldEnding.key,
            Self.matches(settled, previous.dropLast()), Self.matches(settled, words.dropLast()) {
            heldEnding = oldEnding
        } else {
            heldEnding = nil
        }
        if let previous { refreshSpelling(from: words, previous) }
    }

    /// A moving window can lose its left edge, so align it before comparing successive guesses.
    mutating func receiveRolling(_ text: String, sliding: Bool) {
        guard !text.isEmpty else { return }
        if sliding {
            let merged = DictationPreviewSequence.merge(rollingText, text)
            dropHistory(merged.discarded)
            rollingText = merged.text
        } else {
            rollingText = text
        }
        receive(rollingText)
    }

    /// Fixes the text of audio that later calls to `receive` no longer cover.
    mutating func finish(_ text: String) {
        heldEnding = nil
        finished += Self.words(in: text)
        let surplus = finished.count - Self.maximumWords
        guard surplus > 0 else { return }
        finished.removeFirst(surplus)
        dropHistory(surplus)
    }

    private mutating func dropHistory(_ count: Int) {
        guard count > 0 else { return }
        heldEnding = nil
        settled.removeFirst(min(count, settled.count))
        history = history.map { Array($0.dropFirst(count)) }
    }

    /// Accepts the guess, because silence means no further update will confirm it.
    mutating func settle() {
        heldEnding = nil
        settled += guess
        guess = []
        speechEnded = true
    }

    /// Keeps what is on screen when the audio behind it is no longer sent.
    mutating func keepShownText() {
        settle()
        finished = Array(settled.suffix(Self.maximumWords))
        settled = finished
        history = []
    }

    private mutating func correctSettled(from words: [Word]) {
        guard history.count == Self.updatesToCorrect, !Self.matches(settled, words.prefix(settled.count)) else { return }
        let agreed = history.reduce(words[...]) { $0.prefix(Self.commonPrefix($0, $1[...])) }
        if agreed.count == words.count {
            // Agreement on a shorter prefix is not agreement that its final words disappeared.
            if words.count < settled.count, history.contains(where: { $0.count > words.count }) { return }
            settled = Array(words.prefix(max(settled.count, finished.count)))
        } else {
            let corrected = Array(agreed.prefix(settled.count))
            settled = corrected + settled[Self.align(corrected, in: settled)...]
        }
    }

    private mutating func refreshSpelling(from words: [Word], _ previous: [Word]) {
        for index in 0..<min(settled.count, words.count, previous.count) {
            guard settled[index].key == words[index].key else { return }
            if words[index] == previous[index] { settled[index] = words[index] }
        }
    }

    private static func words(in text: String) -> [Word] {
        text.split(whereSeparator: \.isWhitespace).map(Word.init)
    }

    private static func matches(_ lhs: [Word], _ rhs: ArraySlice<Word>) -> Bool {
        lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { $0.key == $1.key }
    }

    private static func commonPrefix(_ lhs: ArraySlice<Word>, _ rhs: ArraySlice<Word>) -> Int {
        zip(lhs, rhs).prefix { $0.key == $1.key }.count
    }

    /// Where the words after `prefix` begin in `words`, tolerating a few insertions, deletions and changes.
    private static func align(_ prefix: [Word], in words: [Word]) -> Int {
        if matches(prefix, words.prefix(prefix.count)) { return prefix.count }
        let anchor = max(0, prefix.count - alignmentWords)
        let start = min(words.count, max(0, anchor - alignmentSlack / 2))
        let candidates = words[start...].prefix(alignmentWords + 2 * alignmentSlack)
        // Skipping leading candidates is free, because an earlier edit may have shifted the anchor.
        var row = (0...candidates.count).map { anchor == 0 ? $0 : max(0, $0 - alignmentSlack) }
        for word in prefix[anchor...] {
            var next = [row[0] + 1]
            for (index, candidate) in candidates.enumerated() {
                next.append(min(row[index] + (word.key == candidate.key ? 0 : 1), row[index + 1] + 1, next[index] + 1))
            }
            row = next
        }
        let expected = prefix.count - start
        let end = row.indices.min { (row[$0], abs($0 - expected)) < (row[$1], abs($1 - expected)) } ?? 0
        return start + end
    }
}
