import AudioToolbox
import AVFoundation

/// Decodes compressed packets (MP3, AAC, ALAC, FLAC, …) to PCM through the C
/// `AudioConverter` API.
///
/// Not `AVAudioConverter`: that wrapper rejects every ALAC packet with
/// `'!dat'`, with or without its `magicCookie` set, while the C converter it
/// wraps decodes the same packets bit-exactly. For the formats both handle,
/// their output is sample-identical. See docs/03-playback-engine.md.
final class PacketDecoder {
    private let converter: AudioConverterRef
    private let outputFormat: AVAudioFormat
    private static let framesPerPull: AVAudioFrameCount = 16_384

    /// `cookie` is the container's codec configuration (required for AAC and
    /// ALAC in MP4; self-describing streams have none).
    init?(from source: AudioStreamBasicDescription, cookie: Data?, to outputFormat: AVAudioFormat) {
        var input = source
        var output = outputFormat.streamDescription.pointee
        var created: AudioConverterRef?
        guard AudioConverterNew(&input, &output, &created) == noErr, let created else { return nil }
        if let cookie {
            let status = cookie.withUnsafeBytes { raw in
                AudioConverterSetProperty(created, kAudioConverterDecompressionMagicCookie,
                                          UInt32(raw.count), raw.baseAddress!)
            }
            guard status == noErr else {
                AudioConverterDispose(created)
                return nil
            }
        }
        converter = created
        self.outputFormat = outputFormat
    }

    deinit { AudioConverterDispose(converter) }

    /// Decode one batch of packets, handing over PCM as it is produced.
    /// Returns the converter's error, if any.
    @discardableResult
    func decode(_ bytes: Data, packets: [AudioStreamPacketDescription],
                emit: (AVAudioPCMBuffer) -> Void) -> OSStatus {
        guard !bytes.isEmpty, !packets.isEmpty else { return noErr }
        var packets = packets
        return bytes.withUnsafeBytes { raw in
            packets.withUnsafeMutableBufferPointer { descriptions in
                var input = Input(bytes: raw, packets: descriptions, endOfStream: false)
                return drain(&input, emit: emit)
            }
        }
    }

    /// Signal end-of-stream and hand over whatever the codec still holds.
    func flush(emit: (AVAudioPCMBuffer) -> Void) {
        var input = Input(bytes: nil, packets: nil, endOfStream: true)
        _ = drain(&input, emit: emit)
    }

    // MARK: - Converter plumbing

    private struct Input {
        /// The batch still to be handed to the converter (nil once consumed).
        var bytes: UnsafeRawBufferPointer?
        var packets: UnsafeMutableBufferPointer<AudioStreamPacketDescription>?
        let endOfStream: Bool
    }

    /// Returned by the input callback for "no more data *for now*"; any
    /// non-zero status keeps the converter's state for the next batch.
    private static let needsMoreInput: OSStatus = 1

    /// Pulls until the converter asks for input beyond this batch. That last
    /// request is also what makes the borrowed pointers safe: the converter
    /// is done with a batch once it calls back for the next.
    private func drain(_ input: inout Input, emit: (AVAudioPCMBuffer) -> Void) -> OSStatus {
        while true {
            guard let pcm = AVAudioPCMBuffer(pcmFormat: outputFormat,
                                             frameCapacity: Self.framesPerPull) else { return noErr }
            pcm.frameLength = Self.framesPerPull
            var frames = Self.framesPerPull
            let status = AudioConverterFillComplexBuffer(converter, Self.supplyInput, &input,
                                                         &frames, pcm.mutableAudioBufferList, nil)
            pcm.frameLength = frames
            if frames > 0 { emit(pcm) }
            if status == Self.needsMoreInput { return noErr }
            if status != noErr || frames == 0 { return status }
        }
    }

    private static let supplyInput: AudioConverterComplexInputDataProc = { _, count, buffers, descriptions, context in
        let input = context!.assumingMemoryBound(to: Input.self)
        guard let bytes = input.pointee.bytes, let packets = input.pointee.packets else {
            count.pointee = 0
            return input.pointee.endOfStream ? noErr : PacketDecoder.needsMoreInput
        }
        input.pointee.bytes = nil
        buffers.pointee.mNumberBuffers = 1
        buffers.pointee.mBuffers.mData = UnsafeMutableRawPointer(mutating: bytes.baseAddress)
        buffers.pointee.mBuffers.mDataByteSize = UInt32(bytes.count)
        descriptions?.pointee = packets.baseAddress
        count.pointee = UInt32(packets.count)
        return noErr
    }
}
