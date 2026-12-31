import Foundation

protocol DictationRecognizer {
    func recognize(_ samples: [Float], language: String?) throws -> DictationRecognition
}

extension QwenRecognizer: DictationRecognizer {
    func recognize(_ samples: [Float], language: String?) throws -> DictationRecognition {
        DictationRecognition(text: try transcribe(samples, language: language))
    }
}

extension CohereRecognizer: DictationRecognizer {
    func recognize(_ samples: [Float], language: String?) throws -> DictationRecognition {
        DictationRecognition(text: try transcribe(samples, language: language))
    }
}

extension UnifiedRecognizer: DictationRecognizer {
    func recognize(_ samples: [Float], language: String?) throws -> DictationRecognition {
        DictationRecognition(text: try transcribe(samples, language: language))
    }
}

extension ParakeetRecognizer: DictationRecognizer {
    func recognize(_ samples: [Float], language: String?) throws -> DictationRecognition {
        try transcribe(samples)
    }
}

@main
enum DictationHelper {
    static func main() {
        let input = FileHandle.standardInput
        let output = FileHandle.standardOutput
        guard fcntl(output.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else { exit(1) }
        var recognizer: (any DictationRecognizer)?
        var loaded: DictationModel?
        do {
            while let request = try DictationWire.read(DictationWire.Request.self, from: input) {
                try DictationTensor.checkParent()
                guard (0...DictationWire.maximumSamples).contains(request.sampleCount),
                    request.directory.isFileURL
                else {
                    throw DictationInferenceError.invalidAudio
                }
                if loaded != request.model {
                    recognizer = nil
                    loaded = nil
                    do {
                        recognizer = try Signposts.interval("Dictation helper load") {
                            try autoreleasepool { () throws -> any DictationRecognizer in
                                if request.model == .tinyASR {
                                    return try TinyASRRecognizer(directory: request.directory)
                                }
                                if request.model == .whisperBase {
                                    return try WhisperBloodRecognizer(directory: request.directory)
                                }
                                if request.model.family == .tstt, let weights = request.model.pinnedFiles.first {
                                    return try TSTTRecognizer(file: request.directory.appending(path: weights.filename))
                                }
                                if request.model == .cohereNano {
                                    return try NanoRecognizer(directory: request.directory)
                                }
                                if request.model == .cohereQ8 {
                                    return try CohereRecognizer(directory: request.directory)
                                }
                                if request.model == .unified {
                                    return try UnifiedRecognizer(directory: request.directory)
                                }
                                if request.model.isQwen { return try QwenRecognizer(directory: request.directory) }
                                return try ParakeetRecognizer(directory: request.directory, model: request.model)
                            }
                        }
                        loaded = request.model
                    } catch {
                        try DictationWire.write(
                            DictationWire.Response(id: request.id, status: .failed), to: output)
                        continue
                    }
                }
                guard let recognizer else { throw DictationInferenceError.incompatibleModel }
                try DictationWire.write(DictationWire.Response(id: request.id, status: .ready), to: output)
                if request.isPreparation { continue }
                try autoreleasepool {
                    let samples = try [Float](unsafeUninitializedCapacity: request.sampleCount) { buffer, count in
                        try DictationWire.readExactly(into: UnsafeMutableRawBufferPointer(buffer), from: input)
                        count = request.sampleCount
                    }
                    guard samples.allSatisfy({ $0.isFinite }) else {
                        throw DictationInferenceError.invalidAudio
                    }
                    do {
                        let recognition = try recognizer.recognize(samples, language: request.language)
                        try DictationWire.write(
                            DictationWire.Response(
                                id: request.id, status: .result, text: recognition.text, pauses: recognition.pauses),
                            to: output)
                    } catch {
                        try DictationWire.write(
                            DictationWire.Response(id: request.id, status: .failed), to: output)
                    }
                }
            }
        } catch {
            exit(1)
        }
    }
}
