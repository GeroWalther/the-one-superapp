import AVFoundation

/// Plays James' voice while ElevenLabs is still making it.
///
/// The whole reply used to be made first and played afterwards, about five
/// seconds of silence for an ordinary answer. Streamed, the first words are
/// heard after about one second, in the same voice and as one continuous
/// recording (owner, 2026-12-13: "James antwortet nicht gleich").
///
/// The server sends raw 16 bit mono PCM at 24 kHz; it is made about three
/// times faster than it is spoken, so playback never runs dry.
final class VoiceStreamPlayer: @unchecked Sendable {
    private static let sampleRate = 24_000.0
    /// About a third of a second is buffered before the first word plays,
    /// a fifth of a second for every piece after that.
    private static let firstChunk = 16_000
    private static let chunk = 9_600

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)!
    private let lock = NSLock()
    private var stopped = false
    private var task: Task<Void, Never>?

    init() {
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }

    private var isStopped: Bool {
        lock.lock(); defer { lock.unlock() }
        return stopped
    }

    /// Streams `request` into the speaker. `onStart` comes with the first
    /// sound; `onFinish(true)` when the last word has been heard,
    /// `onFinish(false)` when no sound came at all or it was stopped. `onFinish`
    /// always comes, exactly once, so whoever waits is never left waiting.
    func play(
        _ request: URLRequest,
        onStart: @escaping @Sendable () -> Void,
        onFinish: @escaping @Sendable (Bool) -> Void
    ) {
        task = Task.detached(priority: .userInitiated) { [self] in
            var started = false
            do {
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                    onFinish(false)
                    return
                }
                var pending = Data()
                pending.reserveCapacity(Self.firstChunk)
                for try await byte in bytes {
                    if isStopped { onFinish(false); return }
                    pending.append(byte)
                    if pending.count >= (started ? Self.chunk : Self.firstChunk) {
                        schedule(pending)
                        pending.removeAll(keepingCapacity: true)
                        if !started {
                            try engine.start()
                            node.play()
                            started = true
                            onStart()
                        }
                    }
                }
                if isStopped { onFinish(false); return }
                if !pending.isEmpty { schedule(pending) }
                if !started {
                    guard !pending.isEmpty else { onFinish(false); return }
                    try engine.start()
                    node.play()
                    started = true
                    onStart()
                }
                // A moment of silence at the end tells when the last word was heard.
                let tail = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1_200)!
                tail.frameLength = 1_200
                memset(tail.floatChannelData![0], 0, 1_200 * MemoryLayout<Float>.size)
                node.scheduleBuffer(tail, completionCallbackType: .dataPlayedBack) { [self] _ in
                    onFinish(!isStopped)
                }
            } catch {
                onFinish(started && !isStopped)
            }
        }
    }

    func stop() {
        lock.lock(); stopped = true; lock.unlock()
        task?.cancel()
        node.stop()
        engine.stop()
    }

    /// 16 bit little endian samples into a buffer the speaker can play.
    private func schedule(_ data: Data) {
        let samples = data.count / 2
        guard samples > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples)) else { return }
        buffer.frameLength = AVAudioFrameCount(samples)
        let out = buffer.floatChannelData![0]
        data.withUnsafeBytes { raw in
            for index in 0..<samples {
                let value = Int16(littleEndian: raw.loadUnaligned(fromByteOffset: index * 2, as: Int16.self))
                out[index] = Float(value) / 32_768
            }
        }
        node.scheduleBuffer(buffer)
    }
}
