import AVFoundation
import os

/// The microphone for the keyboard's takes. iOS does not let an app start recording from the
/// background, so the engine runs for the whole dictation session (the orange dot stays on) and
/// samples are kept only between `beginTake()` and `endTake()`. The tap runs on the engine's
/// thread and touches only the lock and its own converter.
final class AudioRecorder: @unchecked Sendable {
    static let sampleRate = 16_000
    /// A take stops growing after five minutes (`DictationSession` also ends it then).
    static let maxTakeSeconds = 300
    static let maxSamples = sampleRate * maxTakeSeconds

    private struct State: Sendable {
        var capturing = false
        var samples: [Float] = []
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let engine = AVAudioEngine()
    private var running = false

    var isRunning: Bool { running }

    /// Starts the engine with the tap; the audio session must be active.
    func start() throws {
        guard !running else { return }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              let converter = TapConverter(input: format, sampleRate: Double(Self.sampleRate)) else {
            throw AudioRecorderError.noInput
        }
        let state = self.state
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { @Sendable buffer, _ in
            guard state.withLock({ $0.capturing }) else { return }
            guard let samples = converter.convert(buffer), !samples.isEmpty else { return }
            state.withLock { current in
                guard current.capturing else { return }
                let room = AudioRecorder.maxSamples - current.samples.count
                guard room > 0 else { return }
                current.samples.append(contentsOf: samples.prefix(room))
            }
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        running = true
    }

    func stop() {
        state.withLock { current in
            current.capturing = false
            current.samples = []
        }
        guard running else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false
    }

    func beginTake() {
        state.withLock { current in
            current.samples.removeAll(keepingCapacity: true)
            current.capturing = true
        }
    }

    /// The take's samples, 16 kHz mono Float.
    func endTake() -> [Float] {
        state.withLock { current in
            current.capturing = false
            let samples = current.samples
            current.samples = []
            return samples
        }
    }
}

enum AudioRecorderError: LocalizedError, Equatable {
    case noInput

    var errorDescription: String? {
        String(localized: "Mikrofon jest niedostępny.")
    }
}

/// Native tap format -> 16 kHz mono Float32 through one persistent converter, used only on the
/// tap thread.
private final class TapConverter: @unchecked Sendable {
    /// Hands the current buffer to the converter exactly once per `convert` call.
    private final class Handoff: @unchecked Sendable {
        var buffer: AVAudioPCMBuffer?
        var consumed = false
    }

    private let converter: AVAudioConverter
    private let target: AVAudioFormat
    private let ratio: Double
    private let handoff = Handoff()

    init?(input: AVAudioFormat, sampleRate: Double) {
        guard let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: input, to: target) else { return nil }
        self.converter = converter
        self.target = target
        ratio = sampleRate / input.sampleRate
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> [Float]? {
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return nil }
        handoff.buffer = buffer
        handoff.consumed = false
        let handoff = self.handoff
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, outStatus in
            if handoff.consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            handoff.consumed = true
            outStatus.pointee = .haveData
            return handoff.buffer
        }
        handoff.buffer = nil
        guard status != .error, let channel = output.floatChannelData?[0] else { return nil }
        return Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
    }
}
