import Foundation

struct DictationPreviewStart {
    static let ultra = Self(checksMS: [400, 500, 600, 700, 800, 900], minimumVoicedFrames: 10, minimumWords: 1)
    static let nano = Self(checksMS: [700, 900, 1050], minimumVoicedFrames: 15)
    static let tsttTiny = Self(checksMS: [700, 1000, 1150], minimumVoicedFrames: 18)
    static let tsttAccurate = Self(checksMS: [700, 950, 1150], minimumVoicedFrames: 18)

    /// Recording lengths at which to look for speech. The last one asks for recognition regardless.
    private let checksMS: [Int]
    private let minimumVoicedFrames: Int
    // One early word is often a guess, so a card that can't show guesses waits for a second.
    private var minimumWords = 2
    // Audio buffers can arrive a little behind the clock that wakes the preview loop.
    private let toleranceMS = 50

    var firstCheck: Duration { .milliseconds(checksMS[0]) }

    private func delay(after milliseconds: Int) -> Duration? {
        checksMS.first { milliseconds < $0 - toleranceMS }.map { .milliseconds($0 - milliseconds) }
    }

    func retryDelay(for samples: [Float]) -> Duration? {
        let milliseconds = samples.count * 1000 / DictationPausePolicy.sampleRate
        guard let delay = delay(after: milliseconds) else { return nil }
        guard milliseconds >= checksMS[0] - toleranceMS else { return delay }
        let levels = DictationPausePolicy.frameLevels(samples[...]).sorted()
        let threshold = max(2 * DictationPausePolicy.voiceLevel, 3 * levels[levels.count / 10])
        return levels[levels.count - minimumVoicedFrames] <= threshold ? delay : nil
    }

    func retryDelay(after text: String, sampleCount: Int) -> Duration? {
        guard text.split(whereSeparator: \.isWhitespace).count < minimumWords,
            let last = checksMS.last
        else { return nil }
        let milliseconds = sampleCount * 1000 / DictationPausePolicy.sampleRate
        if minimumWords == 1 { return delay(after: milliseconds) }
        return milliseconds < last - toleranceMS ? .milliseconds(last - milliseconds) : nil
    }
}

/// Decides when the live preview asks for recognition, so silence and stable text cost less.
struct DictationPreviewPacing {
    /// Multiplies the model's preview cadence while recognized text stays the same.
    private(set) var stretch = 1
    private var noiseFloor: Float?
    private var lastRequest: ContinuousClock.Instant?
    private var settledAfterVoice = false
    private var lastText: String?
    private var unchangedResults = 0
    private static let floorRise: Float = 1.05
    private static let resultsPerStretch = 3
    private static let maximumStretch = 3

    /// Skips quiet audio once a request has already covered the end of speech.
    mutating func shouldRequest(_ window: [Float], at now: ContinuousClock.Instant) -> Bool {
        let floor = DictationPausePolicy.noiseFloor(window[...])
        if floor > 0 { noiseFloor = noiseFloor.map { min(floor, $0 * Self.floorRise) } ?? floor }
        let fresh = lastRequest.map { Self.sampleCount(in: now - $0) } ?? window.count
        let hasVoice = DictationPausePolicy.containsVoice(
            window.suffix(min(window.count, fresh)), noiseFloor: noiseFloor ?? 0)
        guard hasVoice || !settledAfterVoice else { return false }
        settledAfterVoice = !hasVoice
        lastRequest = now
        return true
    }

    mutating func received(_ text: String) {
        unchangedResults = text == lastText ? unchangedResults + 1 : 0
        lastText = text
        stretch = min(Self.maximumStretch, 1 + unchangedResults / Self.resultsPerStretch)
    }

    /// Recheck a changing phrase promptly and spend less time decoding settled speech.
    func ultraInterval(tentative: Bool, first: Bool) -> Duration {
        if first { return .milliseconds(200) }
        if !tentative || unchangedResults > 0 { return .milliseconds(350) * min(2, stretch) }
        return .milliseconds(275)
    }

    private static func sampleCount(in duration: Duration) -> Int {
        let (seconds, attoseconds) = duration.components
        let rate = Int64(DictationPausePolicy.sampleRate)
        return max(0, Int(seconds * rate + attoseconds / (1_000_000_000_000_000_000 / rate)))
    }
}
