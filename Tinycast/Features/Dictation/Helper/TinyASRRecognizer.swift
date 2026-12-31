import Foundation
import zlib

final class TinyASRRecognizer: DictationRecognizer {
    private struct Word: Decodable {
        let text: String
        let join: Bool?
    }

    private let model: OpaquePointer

    init(directory: URL) throws {
        let weights = try Self.inflate(directory.appending(path: DictationModel.tinyASRWeights), bytes: 36_923_569)
        let detector = try Self.inflate(directory.appending(path: DictationModel.tinyASRVoiceDetector), bytes: 2_204_103)
        guard let model = tinyasr_load(weights, weights.count, detector, detector.count, nil, 0) else {
            throw DictationInferenceError.incompatibleModel
        }
        self.model = model
        tinyasr_set_threads(model, 4)
    }

    deinit { tinyasr_free(model) }

    private static func inflate(_ url: URL, bytes: Int) throws -> [UInt8] {
        guard let file = gzopen(url.path, "rb") else { throw DictationInferenceError.incompatibleModel }
        defer { gzclose(file) }
        // One extra byte distinguishes a full buffer from the end of the gzip stream.
        var buffer = [UInt8](repeating: 0, count: bytes + 1)
        let count = buffer.withUnsafeMutableBytes { gzread(file, $0.baseAddress, UInt32($0.count)) }
        guard count == bytes, gzeof(file) != 0 else { throw DictationInferenceError.incompatibleModel }
        buffer.removeLast()
        return buffer
    }

    func recognize(_ samples: [Float], language: String?) throws -> DictationRecognition {
        try DictationTensor.checkParent()
        guard let file = tinyasr_file_new(model, "en", 16, nil, 0) else {
            throw DictationInferenceError.incompatibleModel
        }
        defer { tinyasr_file_free(file) }
        let decoder = JSONDecoder()
        var text = ""
        func drain() throws {
            while let piece = tinyasr_file_next(file) {
                let data = Data(bytes: piece, count: strlen(piece))
                for word in try decoder.decode([Word].self, from: data) {
                    if !text.isEmpty, word.join != true { text.append(" ") }
                    text.append(word.text)
                }
                guard text.utf8.count < DictationWire.maximumMessageBytes else {
                    throw DictationInferenceError.outputLimit
                }
                try DictationTensor.checkParent()
            }
        }
        let step = DictationWire.sampleRate
        try samples.withUnsafeBufferPointer { audio in
            guard let base = audio.baseAddress else { throw DictationInferenceError.invalidAudio }
            for offset in stride(from: 0, to: audio.count, by: step) {
                tinyasr_file_push(file, base + offset, min(step, audio.count - offset))
                try drain()
            }
        }
        tinyasr_file_finish(file)
        try drain()
        return DictationRecognition(text: text)
    }
}
