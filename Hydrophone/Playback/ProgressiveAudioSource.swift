@preconcurrency import AVFoundation
import AudioToolbox
import os

/// One-shot flag for `AVAudioConverter` input blocks. The block type is
/// `@Sendable` in the SDK, but `convert(to:error:withInputFrom:)` invokes it
/// synchronously on the calling thread, so unchecked access is safe.
private final class InputFlag: @unchecked Sendable {
    var raised = false
}

/// Hands a decoded buffer to the player, which uses it exactly once: unchecked
/// Sendable is safe.
struct SendablePCMBuffer: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
}

/// Progressive streaming decoder: parses incoming compressed bytes with Audio File
/// Stream Services and converts packets to PCM, emitting `AVAudioPCMBuffer`s as
/// they're produced.
///
/// Used only from within the `PlaybackService` actor: `parse(_:)`/`finish()` are
/// called on the actor, and the AudioFileStream C callbacks fire synchronously
/// inside `parse`, so all mutable state is touched on a single executor.
final class ProgressiveAudioSource {
    /// Decoded PCM in playback order; finishes when the input ends.
    let buffers: AsyncStream<SendablePCMBuffer>
    private let continuation: AsyncStream<SendablePCMBuffer>.Continuation

    private var streamID: AudioFileStreamID?
    /// Format this track decodes to — the timeline's format, so a single player
    /// node can play tracks back-to-back gaplessly. When `chooseOutput` is set
    /// (rate matching, timeline starts only) it is re-chosen from the source's
    /// native rate once discovered.
    private(set) var outputFormat: AVAudioFormat
    /// Picks the output format from the discovered source format (nil = keep
    /// the fixed `outputFormat`).
    private let chooseOutput: (@Sendable (AVAudioFormat) -> AVAudioFormat)?

    /// How packets become PCM; nil until the stream's format is known.
    private enum Decoder {
        case compressed(PacketDecoder)
        case linearPCM(AVAudioConverter, source: AVAudioFormat)
    }
    private var decoder: Decoder?

    private static let log = Logger(subsystem: "app.hydrophone", category: "decode")

    /// Set when the stream turns out to be undecodable — a user-facing message
    /// (why + what to do). Checked by `PlaybackService` to stop the transfer
    /// and retry via server transcoding.
    private(set) var failureMessage: String?

    /// Seconds of audio to discard from the start. Used to seek on
    /// non-transcoded streams (the server can't offset the original file), by
    /// decoding from 0 and dropping everything before the seek point. Kept in
    /// seconds because the output rate may not be known until discovery.
    private let skipSeconds: TimeInterval
    /// The part of the decoded timeline to play, in output frames: from the
    /// seek point (past any encoder priming) to where the encoder's padding
    /// starts. Fixed at format discovery; no end when the file doesn't say.
    private var audibleStart: AVAudioFramePosition = 0
    private var audibleEnd: AVAudioFramePosition?
    /// Decoded audio beyond `audibleEnd`, withheld until it's clear the
    /// file's own frame count is honest (see `withhold`).
    private var withheld: [AVAudioPCMBuffer] = []
    private var withheldLimit: AVAudioFramePosition = 0
    private var producedFrames: AVAudioFramePosition = 0
    /// Total frames yielded into `buffers` so far. Updated synchronously by
    /// `parse(_:)`, so the read-ahead throttle can count decoded audio that
    /// the consumer hasn't scheduled yet — measuring scheduled frames alone
    /// let decode race a whole track ahead whenever scheduling lagged the
    /// parser.
    private(set) var yieldedFrames: AVAudioFramePosition = 0
    /// Consolidate the many small per-batch decoder outputs into ~1-second
    /// buffers before yielding. Scheduling thousands of tiny buffers in a burst
    /// (a whole track decodes far faster than real time) starves the audio IO
    /// thread → a dropped cycle → an audible click. Fewer, larger buffers fix it.
    private let chunkTarget: AVAudioFrameCount = 44_100
    private var accum: AVAudioPCMBuffer?
    /// Non-nil while the stream is, or may still turn out to be, FLAC.
    private var flacTail: FlacFrameTail? = FlacFrameTail()

    init(outputFormat: AVAudioFormat, skipSeconds: TimeInterval = 0,
         chooseOutput: (@Sendable (AVAudioFormat) -> AVAudioFormat)? = nil) {
        self.outputFormat = outputFormat
        self.skipSeconds = skipSeconds
        self.chooseOutput = chooseOutput
        let (stream, continuation) = AsyncStream.makeStream(of: SendablePCMBuffer.self)
        self.buffers = stream
        self.continuation = continuation
    }

    deinit {
        if let streamID { AudioFileStreamClose(streamID) }
    }

    /// Open the parser. `fileTypeHint` may be 0 to let the parser auto-detect.
    func open(fileTypeHint: AudioFileTypeID = 0) {
        let context = Unmanaged.passUnretained(self).toOpaque()
        var sid: AudioFileStreamID?
        let status = AudioFileStreamOpen(context, Self.propertyProc, Self.packetsProc, fileTypeHint, &sid)
        if status == noErr { streamID = sid }
    }

    func parse(_ data: Data) {
        guard let streamID, !data.isEmpty else { return }
        flacTail?.append(data)
        let status = data.withUnsafeBytes { raw in
            AudioFileStreamParseBytes(streamID, UInt32(raw.count), raw.baseAddress,
                                      AudioFileStreamParseFlags(rawValue: 0))
        }
        if status != noErr {
            Self.log.error("AudioFileStreamParseBytes failed: \(status)")
            // Failing before any format is known is final: an unsupported
            // container, or an MP4 whose index sits after the audio. Don't
            // download the rest just to find out again.
            if decoder == nil { failureMessage = Self.unstreamable }
        }
        // Conversion happens HERE, after ParseBytes returned — constructing
        // AVFoundation buffers inside the packets callback silently corrupts
        // the FLAC parser (every subsequent ParseBytes returns 'wht?' after a
        // handful of frames; MP3 happens to tolerate it). The
        // callback only copies raw bytes.
        drainPendingPackets()
    }

    func finish() {
        if let frame = flacTail?.finalFrame {
            convert(PendingPackets(
                bytes: frame,
                descriptions: [.init(mStartOffset: 0, mVariableFramesInPacket: 0,
                                     mDataByteSize: UInt32(frame.count))]))
        }
        flushDecoder()
        flushAccum()
        // The whole stream came and went without a decodable format (a
        // container the parser can't stream, or corrupt data): report it
        // rather than ending in silent, unexplained non-playback.
        if decoder == nil, failureMessage == nil { failureMessage = Self.unstreamable }
        Self.log.debug("decode finished: produced=\(self.producedFrames) yielded=\(self.yieldedFrames)")
        continuation.finish()
        if let streamID {
            AudioFileStreamClose(streamID)
            self.streamID = nil
        }
    }

    private static let unstreamable = "This track's format can't be streamed directly. "
        + "Turn on \"Transcode on the server\" in Settings → Playback to play it."

    /// Drain any PCM the decoder/converter is still holding (codec latency) by
    /// running one final conversion with `.endOfStream`. Without this the tail of
    /// each track is silently dropped — audible as a clipped ending / a seam at
    /// gapless transitions.
    private func flushDecoder() {
        switch decoder {
        case let .compressed(decoder): decoder.flush(emit: produce)
        case let .linearPCM(converter, _): convertPCM(nil, with: converter, capacity: 16_384)
        case nil: break
        }
    }

    // MARK: - Output (trim + consolidation)

    /// Pass on the audible part of a decoded buffer: nothing before the seek
    /// point or inside the encoder's priming, nothing from its padding.
    private func produce(_ pcm: AVAudioPCMBuffer) {
        let start = producedFrames
        let end = start + AVAudioFramePosition(pcm.frameLength)
        producedFrames = end
        let audibleEnd = audibleEnd ?? end
        if let audible = slice(pcm, at: start, from: max(start, audibleStart), to: min(end, audibleEnd)) {
            emitConsolidated(audible)
        }
        if let excess = slice(pcm, at: start, from: max(start, audibleStart, audibleEnd), to: end) {
            withhold(excess)
        }
    }

    /// Encoder padding is dropped by simply never releasing it. But a file
    /// that keeps going well past its declared length (concatenated MP3s keep
    /// the first part's header) is lying about it — play it all.
    private func withhold(_ pcm: AVAudioPCMBuffer) {
        withheld.append(pcm)
        guard withheld.reduce(0, { $0 + AVAudioFramePosition($1.frameLength) }) > withheldLimit else { return }
        audibleEnd = nil
        withheld.forEach(emitConsolidated)
        withheld = []
    }

    /// The part of `pcm` (whose first frame sits at timeline position `origin`)
    /// between two timeline positions; nil when empty.
    private func slice(_ pcm: AVAudioPCMBuffer, at origin: AVAudioFramePosition,
                       from lower: AVAudioFramePosition, to upper: AVAudioFramePosition) -> AVAudioPCMBuffer? {
        guard lower < upper else { return nil }
        let count = AVAudioFrameCount(upper - lower)
        if count == pcm.frameLength { return pcm }
        guard let part = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: count) else { return nil }
        copyFrames(from: pcm, at: Int(lower - origin), count: Int(count), appendingTo: part)
        return part
    }

    private func copyFrames(from source: AVAudioPCMBuffer, at offset: Int, count: Int,
                            appendingTo target: AVAudioPCMBuffer) {
        guard let src = source.floatChannelData, let dst = target.floatChannelData else { return }
        let end = Int(target.frameLength)
        for channel in 0..<Int(outputFormat.channelCount) {
            memcpy(dst[channel] + end, src[channel] + offset, count * MemoryLayout<Float>.size)
        }
        target.frameLength += AVAudioFrameCount(count)
    }

    /// Append small outputs into `accum`, yielding ~1s buffers. Buffers already at
    /// least the target size pass straight through.
    private func emitConsolidated(_ pcm: AVAudioPCMBuffer) {
        if pcm.frameLength >= chunkTarget {
            flushAccum()
            yieldBuffer(pcm)
            return
        }
        if let pending = accum, pending.frameCapacity - pending.frameLength < pcm.frameLength { flushAccum() }
        if accum == nil {
            accum = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: chunkTarget + pcm.frameLength)
        }
        guard let pending = accum else { yieldBuffer(pcm); return }
        copyFrames(from: pcm, at: 0, count: Int(pcm.frameLength), appendingTo: pending)
        if pending.frameLength >= chunkTarget { flushAccum() }
    }

    private func flushAccum() {
        if let pending = accum, pending.frameLength > 0 { yieldBuffer(pending) }
        accum = nil
    }

    private func yieldBuffer(_ buffer: AVAudioPCMBuffer) {
        yieldedFrames += AVAudioFramePosition(buffer.frameLength)
        continuation.yield(SendablePCMBuffer(buffer: buffer))
    }

    /// One packets-callback batch, copied verbatim (plain memory only — no
    /// AVFoundation objects may be constructed inside the callback).
    private struct PendingPackets {
        var bytes: Data
        /// Empty for constant-size packets (linear PCM).
        var descriptions: [AudioStreamPacketDescription]
    }
    private var pendingPackets: [PendingPackets] = []
}

// MARK: - Parser callbacks (no captured context → convert to C function pointers)

private extension ProgressiveAudioSource {
    static let propertyProc: AudioFileStream_PropertyListenerProc = { clientData, _, propertyID, _ in
        // Ready-to-produce arrives before the first packet, once every other
        // property (format, cookie, packet table) has been parsed.
        guard propertyID == kAudioFileStreamProperty_ReadyToProducePackets else { return }
        Unmanaged<ProgressiveAudioSource>.fromOpaque(clientData).takeUnretainedValue().configureDecoder()
    }

    static let packetsProc: AudioFileStream_PacketsProc = { context, byteCount, packetCount, data, packets in
        // Mid-ParseBytes: copy and get out.
        guard packetCount > 0 else { return }
        let source = Unmanaged<ProgressiveAudioSource>.fromOpaque(context).takeUnretainedValue()
        source.pendingPackets.append(PendingPackets(
            bytes: Data(bytes: data, count: Int(byteCount)),
            descriptions: packets.map {
                Array(UnsafeBufferPointer(start: $0, count: Int(packetCount)))
            } ?? []))
    }

    func property<T>(_ id: AudioFileStreamPropertyID, _ initial: T) -> T? {
        guard let streamID else { return nil }
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutableBytes(of: &value) {
            AudioFileStreamGetProperty(streamID, id, &size, $0.baseAddress!)
        }
        return status == noErr ? value : nil
    }

    func arrayProperty<T>(_ id: AudioFileStreamPropertyID, of _: T.Type) -> [T] {
        var size: UInt32 = 0
        guard let streamID,
              AudioFileStreamGetPropertyInfo(streamID, id, &size, nil) == noErr, size > 0 else { return [] }
        let capacity = Int(size) / MemoryLayout<T>.stride
        return Array(unsafeUninitializedCapacity: capacity) { buffer, count in
            let status = AudioFileStreamGetProperty(streamID, id, &size, buffer.baseAddress!)
            count = status == noErr ? Int(size) / MemoryLayout<T>.stride : 0
        }
    }

    func configureDecoder() {
        guard decoder == nil,
              let base = property(kAudioFileStreamProperty_DataFormat, AudioStreamBasicDescription()) else { return }
        // HE-AAC lists its layers best first; the plain data format is only
        // the half-rate core, which would play dull.
        var asbd = arrayProperty(kAudioFileStreamProperty_FormatList, of: AudioFormatListItem.self)
            .first?.mASBD ?? base
        guard let source = AVAudioFormat(streamDescription: &asbd) else { return }
        if asbd.mFormatID != kAudioFormatFLAC { flacTail = nil }
        if let chooseOutput { outputFormat = chooseOutput(source) }

        if asbd.mFormatID == kAudioFormatLinearPCM {
            // Linear PCM goes through AVAudioPCMBuffers: its "packets" are raw
            // frames, not something a decoder unpacks.
            decoder = AVAudioConverter(from: source, to: outputFormat).map { .linearPCM($0, source: source) }
        } else {
            let cookie = Data(arrayProperty(kAudioFileStreamProperty_MagicCookieData, of: UInt8.self))
            // FLAC's "cookie" is its stream header; the decoder doesn't want it.
            let needsCookie = !cookie.isEmpty && asbd.mFormatID != kAudioFormatFLAC
            decoder = PacketDecoder(from: asbd, cookie: needsCookie ? cookie : nil, to: outputFormat)
                .map(Decoder.compressed)
        }
        if decoder == nil { failureMessage = Self.unstreamable }
        setAudibleRange(sourceRate: base.mSampleRate)
        Self.log.debug("""
        source format id=\(asbd.mFormatID) sr=\(asbd.mSampleRate) → out sr=\(self.outputFormat.sampleRate) \
        audible=\(self.audibleStart)..<\(self.audibleEnd ?? -1) decoder=\(self.decoder != nil)
        """)
    }

    /// Lossy encoders add silence around the audio (priming before, padding
    /// after) and record how much — MP3 in its LAME header, AAC in the MP4
    /// packet table. Left in, it's a ~35–60 ms hole at every "gapless" seam.
    func setAudibleRange(sourceRate: Double) {
        audibleStart = AVAudioFramePosition(skipSeconds * outputFormat.sampleRate)
        guard let table = property(kAudioFileStreamProperty_PacketTableInfo, AudioFilePacketTableInfo()),
              table.mNumberValidFrames > 0, table.mPrimingFrames >= 0, table.mRemainderFrames >= 0 else { return }
        func scaled(_ frames: Int64) -> AVAudioFramePosition {
            AVAudioFramePosition((Double(frames) * outputFormat.sampleRate / sourceRate).rounded())
        }
        audibleStart += scaled(Int64(table.mPrimingFrames))
        audibleEnd = scaled(Int64(table.mPrimingFrames) + table.mNumberValidFrames)
        withheldLimit = scaled(Int64(table.mRemainderFrames) + 4_608)
    }
}

// MARK: - Conversion (outside the parser callbacks)

private extension ProgressiveAudioSource {
    func drainPendingPackets() {
        guard !pendingPackets.isEmpty else { return }
        let batches = pendingPackets
        pendingPackets.removeAll()
        if let batch = batches.last, let packet = batch.descriptions.last {
            let start = batch.bytes.startIndex + Int(packet.mStartOffset)
            flacTail?.consume(through: batch.bytes.subdata(in: start..<start + Int(packet.mDataByteSize)))
        }
        batches.forEach(convert)
    }

    private func convert(_ batch: PendingPackets) {
        switch decoder {
        case let .compressed(decoder):
            let status = decoder.decode(batch.bytes, packets: batch.descriptions, emit: produce)
            if status != noErr { Self.log.error("decode error: \(status)") }
        case let .linearPCM(converter, source):
            guard let input = makePCMInput(batch, sourceFormat: source) else { return }
            let ratio = outputFormat.sampleRate / source.sampleRate
            convertPCM(input, with: converter,
                       capacity: AVAudioFrameCount(Double(input.frameLength) * ratio) + 16_384)
        case nil:
            break
        }
    }

    /// Uncompressed source (e.g. WAV/AIFF): raw PCM frames, copied into a
    /// buffer of the source's own layout.
    private func makePCMInput(_ batch: PendingPackets, sourceFormat: AVAudioFormat) -> AVAudioPCMBuffer? {
        let bytesPerFrame = Int(sourceFormat.streamDescription.pointee.mBytesPerFrame)
        guard bytesPerFrame > 0 else { return nil }
        let frames = AVAudioFrameCount(batch.bytes.count / bytesPerFrame)
        guard frames > 0,
              let input = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: frames) else { return nil }
        input.frameLength = frames
        batch.bytes.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            memcpy(input.mutableAudioBufferList.pointee.mBuffers.mData, base, Int(frames) * bytesPerFrame)
        }
        return input
    }

    /// Convert one input buffer; nil flushes the converter (end of stream).
    func convertPCM(_ input: AVAudioPCMBuffer?, with converter: AVAudioConverter, capacity: AVAudioFrameCount) {
        guard let pcm = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return }
        let provided = InputFlag()
        var error: NSError?
        converter.convert(to: pcm, error: &error) { _, outStatus in
            guard !provided.raised else {
                outStatus.pointee = .noDataNow
                return nil
            }
            provided.raised = true
            outStatus.pointee = input == nil ? .endOfStream : .haveData
            return input
        }
        if let error { Self.log.error("convert error: \(error.localizedDescription)") }
        if pcm.frameLength > 0 { produce(pcm) }
    }
}

/// Maps a file suffix to an AudioFileStream type hint (0 = auto-detect).
func audioFileTypeHint(forSuffix suffix: String?) -> AudioFileTypeID {
    switch suffix?.lowercased() {
    case "mp3": return kAudioFileMP3Type
    case "m4a", "aac", "mp4": return kAudioFileM4AType
    case "flac": return kAudioFileFLACType
    case "wav": return kAudioFileWAVEType
    case "aif", "aiff": return kAudioFileAIFFType
    case "caf": return kAudioFileCAFType
    default: return 0
    }
}
