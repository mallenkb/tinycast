import Foundation

final class NanoRecognizer: DictationRecognizer {
    private let context: OpaquePointer

    init(directory: URL) throws {
        var parameters = cohere_v2_context_default_params()
        parameters.verbosity = 0
        let file = directory.appending(path: DictationModel.nanoWeights)
        guard let context = cohere_v2_init_from_file(file.path, parameters) else {
            throw DictationInferenceError.incompatibleModel
        }
        self.context = context
    }

    deinit { cohere_v2_free(context) }

    func recognize(_ samples: [Float], language: String?) throws -> DictationRecognition {
        try DictationTensor.checkParent()
        guard !samples.isEmpty, samples.count <= DictationWire.maximumSamples else {
            throw DictationInferenceError.invalidAudio
        }
        guard let selected = DictationLanguage(rawValue: language ?? DictationLanguage.english.rawValue),
            cohere_v2_is_supported_language(context, selected.code)
        else { throw DictationInferenceError.incompatibleModel }

        // Nano can invent whole sentences when it receives only silence.
        let floor = DictationPausePolicy.noiseFloor(samples[...])
        guard DictationPausePolicy.containsVoice(samples[...], noiseFloor: floor) else {
            return DictationRecognition(text: "")
        }

        // Tinycast's cleanup pass needs the original wording, including spoken corrections.
        let result = samples.withUnsafeBufferPointer { audio in
            cohere_v2_transcribe_ex(context, audio.baseAddress, Int32(audio.count), selected.code, "verbatim")
        }
        guard let result else { throw DictationInferenceError.invalidAudio }
        defer { cohere_v2_result_free(result) }
        guard let text = result.pointee.text, let transcript = String(validatingCString: text) else {
            throw DictationInferenceError.incompatibleModel
        }
        return DictationRecognition(text: transcript.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
