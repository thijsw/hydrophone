import Testing
import Foundation
@preconcurrency import AVFoundation
import AudioToolbox
@testable import Hydrophone

/// The progressive decoder must return exactly the audio that went into a
/// file: every frame, no more, no less. A frame short is a skip at a gapless
/// seam; a frame extra (encoder padding) is a hole. See docs/03.
struct StreamingFormatTests {
    private struct Format: Sendable, CustomTestStringConvertible {
        let name: String, suffix: String, id: AudioFormatID, rate: Double, bits: Int
        /// Largest acceptable sample error (0-ish for lossless).
        let tolerance: Float
        var testDescription: String { name }
    }

    private static let formats = [
        // FLAC: constructing AVFoundation buffers in the parser callback used
        // to corrupt decoding (PROGRESS 2026-07-16), and the final frame was
        // never delivered.
        Format(name: "FLAC", suffix: "flac", id: kAudioFormatFLAC, rate: 44_100, bits: 16, tolerance: 1e-4),
        Format(name: "FLAC 24/96", suffix: "flac", id: kAudioFormatFLAC, rate: 96_000, bits: 24, tolerance: 1e-6),
        Format(name: "ALAC", suffix: "m4a", id: kAudioFormatAppleLossless, rate: 44_100, bits: 16, tolerance: 1e-4),
        Format(name: "ALAC 24/96", suffix: "m4a", id: kAudioFormatAppleLossless, rate: 96_000, bits: 24,
               tolerance: 1e-6),
        Format(name: "AAC", suffix: "m4a", id: kAudioFormatMPEG4AAC, rate: 44_100, bits: 0, tolerance: 0.1),
        Format(name: "WAV", suffix: "wav", id: kAudioFormatLinearPCM, rate: 44_100, bits: 16, tolerance: 1e-4)
    ]

    /// 2.5 s of a rising sine — unlike a steady one, no two moments look
    /// alike, so shifted output can't pass for correct.
    private func chirp(rate: Double) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let frames = AVAudioFrameCount(rate * 2.5)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for i in 0..<Int(frames) {
            let time = Double(i) / rate
            let sample = Float(0.5 * cos(2 * .pi * (200 * time + 300 * time * time)))
            buffer.floatChannelData![0][i] = sample
            buffer.floatChannelData![1][i] = -sample
        }
        return buffer
    }

    private func encode(_ audio: AVAudioPCMBuffer, as format: Format) throws -> Data {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).\(format.suffix)")
        defer { try? FileManager.default.removeItem(at: url) }
        var settings: [String: Any] = [AVFormatIDKey: format.id, AVSampleRateKey: format.rate,
                                       AVNumberOfChannelsKey: 2]
        if format.id == kAudioFormatLinearPCM {
            settings[AVLinearPCMBitDepthKey] = format.bits
        } else if format.bits > 0 {
            settings[AVEncoderBitDepthHintKey] = format.bits
        }
        // Scoped so the AVAudioFile deinits (finalizing the header) before we
        // read the bytes back — close() needs macOS 15, the target is 14.
        do {
            let file = try AVAudioFile(forWriting: url, settings: settings,
                                       commonFormat: .pcmFormatFloat32, interleaved: false)
            try file.write(from: audio)
        }
        return try Data(contentsOf: url)
    }

    private struct Decoded {
        var left: [Float] = [], right: [Float] = []
        let source: ProgressiveAudioSource
    }

    /// Stream `data` through the decoder in small chunks, so the parser's
    /// callbacks fire many times mid-stream like they do in playback.
    private func stream(_ data: Data, suffix: String, rate: Double, skip: TimeInterval = 0) async -> Decoded {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let source = ProgressiveAudioSource(outputFormat: format, skipSeconds: skip)
        source.open(fileTypeHint: audioFileTypeHint(forSuffix: suffix))
        for start in stride(from: 0, to: data.count, by: 4096) {
            source.parse(data.subdata(in: start..<min(start + 4096, data.count)))
        }
        source.finish()
        var decoded = Decoded(source: source)
        for await box in source.buffers {
            let count = Int(box.buffer.frameLength)
            decoded.left += UnsafeBufferPointer(start: box.buffer.floatChannelData![0], count: count)
            decoded.right += UnsafeBufferPointer(start: box.buffer.floatChannelData![1], count: count)
        }
        return decoded
    }

    private func maxError(_ samples: [Float], _ reference: UnsafeMutablePointer<Float>, offset: Int = 0) -> Float {
        samples.indices.reduce(0) { max($0, abs(samples[$1] - reference[$1 + offset])) }
    }

    @Test(arguments: formats)
    private func decodesExactly(_ format: Format) async throws {
        let audio = chirp(rate: format.rate)
        let decoded = await stream(try encode(audio, as: format), suffix: format.suffix, rate: format.rate)
        #expect(decoded.source.failureMessage == nil)
        try #require(decoded.left.count == Int(audio.frameLength))
        #expect(maxError(decoded.left, audio.floatChannelData![0]) <= format.tolerance)
        #expect(maxError(decoded.right, audio.floatChannelData![1]) <= format.tolerance)
        // The read-ahead throttle counts on this: every frame the consumer
        // receives was counted at yield time, synchronously with parse().
        #expect(decoded.source.yieldedFrames == decoded.left.count)
    }

    /// Seeking an original file decodes from 0 and discards; priming frames
    /// must not shift the landing point.
    @Test(arguments: formats)
    private func seeksExactly(_ format: Format) async throws {
        let audio = chirp(rate: format.rate)
        let decoded = await stream(try encode(audio, as: format), suffix: format.suffix,
                                   rate: format.rate, skip: 1.25)
        let skipped = Int(format.rate * 1.25)
        try #require(decoded.left.count == Int(audio.frameLength) - skipped)
        #expect(maxError(decoded.left, audio.floatChannelData![0], offset: skipped) <= format.tolerance)
    }

    /// The fixture: exactly 1 s (44,100 frames) encoded by LAME, whose header
    /// records the padding it added.
    private func mp3() throws -> Data {
        let bundle = Bundle(for: BundleToken.self)
        return try Data(contentsOf: #require(bundle.url(forResource: "lame-1s", withExtension: "mp3")))
    }

    @Test func mp3EncoderPaddingIsTrimmed() async throws {
        let decoded = await stream(try mp3(), suffix: "mp3", rate: 44_100)
        #expect(decoded.left.count == 44_100)
    }

    /// Joined MP3s keep the first part's header; trusting its length would
    /// silence everything after it.
    @Test func mp3LongerThanItsHeaderPlaysInFull() async throws {
        let one = try mp3()
        let decoded = await stream(one + one, suffix: "mp3", rate: 44_100)
        #expect(decoded.left.count > 88_000)
    }

    @Test func truncatedFlacDropsOnlyTheBrokenFrame() async throws {
        let audio = chirp(rate: 44_100)
        let flac = try encode(audio, as: Self.formats[0])
        let decoded = await stream(flac.dropLast(100), suffix: "flac", rate: 44_100)
        #expect(decoded.left.count > Int(audio.frameLength) - 8_192)
        #expect(maxError(decoded.left, audio.floatChannelData![0]) <= 1e-4)
    }

    @Test func unsupportedContainerFailsWithAdvice() async throws {
        let ogg = Data("OggS".utf8) + Data(repeating: 0, count: 20_000)
        let decoded = await stream(ogg, suffix: "ogg", rate: 44_100)
        #expect(decoded.left.isEmpty)
        #expect(try #require(decoded.source.failureMessage).contains("Transcode"))
    }
}

private final class BundleToken {}
