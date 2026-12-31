import AVFoundation
import AudioToolbox
import CoreMedia

@MainActor
final class DictationCapture {
    nonisolated static let maximumSegmentSamples = DictationPausePolicy.maximumSegmentSamples

    enum Failure: LocalizedError {
        case microphoneUnavailable
        case microphoneDenied
        case captureUnavailable

        var errorDescription: String? {
            switch self {
            case .microphoneUnavailable: String(localized: "No microphone is available.")
            case .microphoneDenied:
                String(localized: "Allow Tinycast to use the microphone in System Settings.")
            case .captureUnavailable: String(localized: "Couldn't start recording from this microphone.")
            }
        }
    }

    nonisolated static var microphones: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified
        ).devices
    }

    var onLevels: (([Float]) -> Void)?
    var onCountdown: ((Int) -> Void)?
    var onLimit: (() -> Void)?

    private var active: CaptureSessionBox?
    var isBluetooth: Bool { active?.isBluetooth == true }

    func start(microphoneID: String?, stream: AsyncStream<[Float]>.Continuation? = nil) async throws {
        try Task.checkCancellation()
        let permission = AVCaptureDevice.authorizationStatus(for: .audio)
        let granted: Bool
        if permission == .notDetermined {
            granted = await AVCaptureDevice.requestAccess(for: .audio)
        } else {
            granted = permission == .authorized
        }
        guard granted else { throw Failure.microphoneDenied }
        let id = UUID()
        let box = try await CaptureSessionBox.configure(
            id: id, microphoneID: microphoneID, stream: stream,
            onLevels: { [weak self] levels in
                Task { @MainActor [weak self] in
                    guard let self, active?.id == id else { return }
                    onLevels?(levels)
                }
            },
            onCountdown: { [weak self] seconds in
                Task { @MainActor [weak self] in
                    guard let self, active?.id == id else { return }
                    onCountdown?(seconds)
                }
            },
            onLimit: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, active?.id == id else { return }
                    onLimit?()
                }
            })
        try Task.checkCancellation()
        active = box
        guard await box.start() else {
            _ = await stop()
            try Task.checkCancellation()
            throw Failure.captureUnavailable
        }
    }

    func stop() async -> [Float] {
        guard let active else { return [] }
        self.active = nil
        return await active.stop()
    }

    func recentSamples(seconds: Int) async -> [Float] {
        guard let active else { return [] }
        return await active.recentSamples(seconds: seconds)
    }

    func samples(from start: Int, limit: Int, fallback: Int) async -> (start: Int, samples: [Float]) {
        guard let active else { return (start, []) }
        return await active.samples(from: start, limit: limit, fallback: fallback)
    }

    func nextSegment(after start: Int) async -> (end: Int, samples: [Float])? {
        guard let active else { return nil }
        return await active.nextSegment(after: start)
    }
}

// The coordinator waits for startup before stopping, so the capture graph has one caller at a time.
private struct CaptureSessionBox: @unchecked Sendable {
    let id: UUID
    let isBluetooth: Bool
    private let session: AVCaptureSession
    private let output: AVCaptureAudioDataOutput
    private let collector: AudioCollector

    @concurrent static func configure(
        id: UUID, microphoneID: String?, stream: AsyncStream<[Float]>.Continuation?,
        onLevels: @escaping @Sendable ([Float]) -> Void,
        onCountdown: @escaping @Sendable (Int) -> Void,
        onLimit: @escaping @Sendable () -> Void
    ) async throws -> Self {
        try Task.checkCancellation()
        let device =
            microphoneID.map { id in DictationCapture.microphones.first { $0.uniqueID == id } }
            ?? AVCaptureDevice.default(for: .audio)
        guard let device else { throw DictationCapture.Failure.microphoneUnavailable }
        let isBluetooth = [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE]
            .contains(UInt32(bitPattern: device.transportType))
        guard let input = try? AVCaptureDeviceInput(device: device) else {
            throw DictationCapture.Failure.captureUnavailable
        }

        let capture = AVCaptureSession()
        let output = AVCaptureAudioDataOutput()
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: DictationWire.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false
        ]
        guard capture.canAddInput(input), capture.canAddOutput(output) else {
            throw DictationCapture.Failure.captureUnavailable
        }
        capture.addInput(input)
        capture.addOutput(output)
        let collector = try AudioCollector(
            stream: stream, onLevels: onLevels, onCountdown: onCountdown, onLimit: onLimit)
        output.setSampleBufferDelegate(collector, queue: collector.queue)
        return Self(id: id, isBluetooth: isBluetooth, session: capture, output: output, collector: collector)
    }

    @concurrent func start() async -> Bool {
        guard !Task.isCancelled else { return false }
        return Signposts.interval("Dictation capture start") {
            session.startRunning()
            return session.isRunning
        }
    }

    @concurrent func stop() async -> [Float] {
        session.stopRunning()
        output.setSampleBufferDelegate(nil, queue: nil)
        return collector.finish()
    }

    @concurrent func recentSamples(seconds: Int) async -> [Float] { collector.recentSamples(seconds: seconds) }

    @concurrent func samples(from start: Int, limit: Int, fallback: Int) async -> (start: Int, samples: [Float]) {
        collector.samples(from: start, limit: limit, fallback: fallback)
    }

    @concurrent func nextSegment(after start: Int) async -> (end: Int, samples: [Float])? {
        collector.nextSegment(after: start)
    }
}

// Sample buffers and mutable state are confined to the delegate queue, including finish().
private final class AudioCollector: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate,
    @unchecked Sendable
{
    let queue = DispatchQueue(label: "com.tinycast.dictation.audio")
    /// Growing by a minute at a time avoids doubling copies of a long recording on this queue.
    private static let reservationStep = 60 * DictationWire.sampleRate
    private var samples: [Float] = []
    private var streamedSamples = 0
    private var segmentScan: (start: Int, earliest: Int)?
    private let stream: AsyncStream<[Float]>.Continuation?
    private var displayedLevels: [Float]
    private let spectrum: DictationSpectrum
    private var waveformStartIndex = 0
    private var lastFloorSample = 0
    private var waveformNoiseFloor = DictationPausePolicy.quietLevel
    private var lastLevelUpdate: TimeInterval = 0
    private var reachedLimit = false
    private var lastCountdown: Int?
    private let onLevels: @Sendable ([Float]) -> Void
    private let onCountdown: @Sendable (Int) -> Void
    private let onLimit: @Sendable () -> Void

    init(
        stream: AsyncStream<[Float]>.Continuation?, onLevels: @escaping @Sendable ([Float]) -> Void,
        onCountdown: @escaping @Sendable (Int) -> Void,
        onLimit: @escaping @Sendable () -> Void
    ) throws {
        self.stream = stream
        spectrum = try DictationSpectrum()
        displayedLevels = [Float](repeating: 0, count: DictationSpectrum.barCount)
        self.onLevels = onLevels
        self.onCountdown = onCountdown
        self.onLimit = onLimit
    }

    func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        var blockBuffer: CMBlockBuffer?
        var bufferList = AudioBufferList(
            mNumberBuffers: 1,
            mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: 0, mData: nil))
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer, bufferListSizeNeededOut: nil, bufferListOut: &bufferList,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: 0, blockBufferOut: &blockBuffer)
        guard status == noErr, let data = bufferList.mBuffers.mData else { return }
        let count = Int(bufferList.mBuffers.mDataByteSize) / MemoryLayout<Float>.size
        guard count > 0, samples.count < DictationWire.maximumSamples else { return }
        let floats = data.assumingMemoryBound(to: Float.self)
        let accepted = min(count, DictationWire.maximumSamples - samples.count)
        if samples.capacity < samples.count + accepted {
            samples.reserveCapacity(
                min(DictationWire.maximumSamples, samples.count + accepted + Self.reservationStep))
        }
        samples.append(contentsOf: UnsafeBufferPointer(start: floats, count: accepted))
        if let remaining = DictationWire.remainingSeconds(afterCapturing: samples.count), remaining != lastCountdown {
            lastCountdown = remaining
            onCountdown(remaining)
        }
        if let stream, samples.count - streamedSamples >= DictationWire.sampleRate / 10 {
            stream.yield(Array(samples[streamedSamples...]))
            streamedSamples = samples.count
        }
        if samples.count == DictationWire.maximumSamples, !reachedLimit {
            reachedLimit = true
            onLimit()
        }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastLevelUpdate >= 0.05 else { return }
        lastLevelUpdate = now
        if samples.count - lastFloorSample >= DictationPausePolicy.sampleRate {
            let recent = samples.suffix(2 * DictationPausePolicy.sampleRate)
            let measured = DictationPausePolicy.noiseFloor(recent)
            let riseLimit = max(DictationPausePolicy.quietLevel, waveformNoiseFloor) * 1.1
            waveformNoiseFloor = min(measured, riseLimit, DictationPausePolicy.maximumQuietLevel)
            lastFloorSample = samples.count
        }
        let fresh = samples[waveformStartIndex...]
        let hasVoice = DictationPausePolicy.containsVoice(fresh, noiseFloor: waveformNoiseFloor)
        let levels = hasVoice ? spectrum.levels(for: fresh) : nil
        waveformStartIndex = samples.count
        for index in displayedLevels.indices {
            let target = levels?[index] ?? 0
            let response: Float = target > displayedLevels[index] ? 0.85 : 0.35
            let level = displayedLevels[index] + (target - displayedLevels[index]) * response
            displayedLevels[index] = level < 0.02 ? 0 : level
        }
        onLevels(displayedLevels)
    }

    func finish() -> [Float] {
        queue.sync {
            if let stream {
                if streamedSamples < samples.count { stream.yield(Array(samples[streamedSamples...])) }
                stream.finish()
            }
            return samples
        }
    }

    func recentSamples(seconds: Int) -> [Float] {
        queue.sync { Array(samples.suffix(DictationWire.sampleRate * seconds)) }
    }

    /// Returns the last `fallback` samples instead when more than `limit` have built up since `start`.
    func samples(from start: Int, limit: Int, fallback: Int) -> (start: Int, samples: [Float]) {
        queue.sync {
            let first = samples.count - start > limit ? samples.count - fallback : min(start, samples.count)
            return (first, Array(samples[first...]))
        }
    }

    func nextSegment(after start: Int) -> (end: Int, samples: [Float])? {
        queue.sync {
            if segmentScan?.start != start {
                segmentScan = (start, start + DictationPausePolicy.minimumSegmentSamples)
            }
            guard let earliest = segmentScan?.earliest,
                let cut = DictationPausePolicy.nextCut(in: samples, start: start, earliest: earliest)
            else { return nil }
            segmentScan = (start, cut.resume)
            return (cut.end, Array(samples[start..<cut.end]))
        }
    }
}
