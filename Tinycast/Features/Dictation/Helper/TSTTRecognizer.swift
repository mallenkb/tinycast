import Foundation

final class TSTTRecognizer: DictationRecognizer {
    private let model: OpaquePointer

    init(file: URL) throws {
        guard let model = tstt_load(file.path) else { throw DictationInferenceError.incompatibleModel }
        self.model = model
        tstt_set_threads(model, 2)
    }

    deinit { tstt_free(model) }

    func recognize(_ samples: [Float], language: String?) throws -> DictationRecognition {
        try DictationTensor.checkParent()
        guard !samples.isEmpty, samples.count <= DictationWire.maximumSamples else {
            throw DictationInferenceError.invalidAudio
        }
        // Tiny can decode a short silent window as a filler word.
        let floor = DictationPausePolicy.noiseFloor(samples[...])
        guard DictationPausePolicy.containsVoice(samples[...], noiseFloor: floor) else {
            return DictationRecognition(text: "")
        }
        let capacity = DictationWire.maximumMessageBytes
        var output = [CChar](repeating: 0, count: capacity)
        // Bound attention memory when a long recording needs a full retry.
        let length = samples.withUnsafeBufferPointer { audio in
            tstt_transcribe_chunked(model, audio.baseAddress, Int32(audio.count), 20, &output, capacity)
        }
        guard length >= 0, Int(length) < capacity - 1,
            let text = output.withUnsafeBytes({ String(validating: $0.prefix(Int(length)), as: UTF8.self) })
        else { throw DictationInferenceError.invalidAudio }
        return DictationRecognition(text: text.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
