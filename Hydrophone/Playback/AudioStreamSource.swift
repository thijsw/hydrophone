import AVFoundation

/// Transfers ownership of a decoded PCM buffer across task boundaries. The
/// buffer is produced by the decoder and consumed by the player exactly once,
/// so unchecked Sendable is safe here.
struct SendablePCMBuffer: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
}

/// Abstraction over a streaming PCM source, so the engine/scheduler is
/// independent of how audio is fetched and decoded.
/// `ProgressiveAudioSource` is the implementation.
protocol AudioStreamSource: AnyObject {
    /// Decoded PCM buffers in playback order; finishes when the input ends.
    var buffers: AsyncStream<SendablePCMBuffer> { get }
    /// Feed freshly-received compressed bytes into the parser.
    func parse(_ data: Data)
    /// Signal end-of-input; flushes and finishes the `buffers` stream.
    func finish()
}
