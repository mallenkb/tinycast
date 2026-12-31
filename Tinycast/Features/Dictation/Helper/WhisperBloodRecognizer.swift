import Foundation

final class WhisperBloodRecognizer: DictationRecognizer {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()

    init(directory: URL) throws {
        process.executableURL = Bundle.main.bundleURL.appending(path: "Contents/Helpers/TinycastWhisper")
        process.arguments = ["serve", directory.appending(path: DictationModel.whisperWeights).path]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else {
            throw DictationInferenceError.incompatibleModel
        }
        try process.run()
        try? input.fileHandleForReading.close()
        try? output.fileHandleForWriting.close()
        guard try reply() == "ready" else { throw DictationInferenceError.incompatibleModel }
    }

    deinit { stop() }

    private func stop() {
        try? input.fileHandleForWriting.close()
        try? output.fileHandleForReading.close()
        if process.isRunning { process.terminate() }
    }

    func recognize(_ samples: [Float], language: String?) throws -> DictationRecognition {
        try DictationTensor.checkParent()
        let floor = DictationPausePolicy.noiseFloor(samples[...])
        guard DictationPausePolicy.containsVoice(samples[...], noiseFloor: floor) else {
            return DictationRecognition(text: "")
        }
        guard process.isRunning else { throw DictationInferenceError.incompatibleModel }
        var count = UInt32(samples.count).littleEndian
        let pcm = samples.map { Int16(clamping: Int((min(1, max(-1, $0)) * 32768).rounded())).littleEndian }
        do {
            try withUnsafeBytes(of: &count) { try input.fileHandleForWriting.write(contentsOf: $0) }
            try pcm.withUnsafeBytes { try input.fileHandleForWriting.write(contentsOf: $0) }
            let line = try reply()
            guard line.hasPrefix("ok\t") else { throw DictationInferenceError.invalidAudio }
            return DictationRecognition(text: String(line.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            stop()
            throw error
        }
    }

    private func reply() throws -> String {
        var bytes = Data()
        while bytes.count < DictationWire.maximumMessageBytes {
            guard let part = try output.fileHandleForReading.read(upToCount: 4096), !part.isEmpty else {
                throw DictationInferenceError.incompatibleModel
            }
            bytes.append(part)
            guard bytes.count <= DictationWire.maximumMessageBytes else { throw DictationInferenceError.outputLimit }
            if bytes.last == 10 {
                guard let line = String(validating: bytes.dropLast(), as: UTF8.self) else {
                    throw DictationInferenceError.invalidAudio
                }
                return line
            }
        }
        throw DictationInferenceError.outputLimit
    }
}
