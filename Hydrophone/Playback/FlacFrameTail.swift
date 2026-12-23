import Foundation

/// Recovers a FLAC stream's final frame.
///
/// A FLAC frame carries no length: AudioFileStream finds a frame's end by
/// spotting the next one's sync code. The last frame has no successor, so the
/// parser swallows it — up to 4,608 frames (~100 ms) missing from the end of
/// every track, an audible skip at gapless transitions. This keeps the raw
/// bytes after the last delivered packet; at end of input they *are* the
/// missing frame.
struct FlacFrameTail {
    private var bytes = Data()

    /// Record raw stream bytes, in order, before they are parsed.
    mutating func append(_ data: Data) { bytes.append(data) }

    /// Drop everything through the most recently delivered packet.
    mutating func consume(through packet: Data) {
        guard let range = bytes.range(of: packet, options: .backwards) else { return }
        bytes = Data(bytes[range.upperBound...])
    }

    /// The final frame, if the leftover bytes are exactly one intact frame
    /// (sync code + footer CRC). A truncated download or trailing tag isn't.
    var finalFrame: Data? {
        guard bytes.count > 8, bytes[0] == 0xFF, bytes[1] & 0xFC == 0xF8,
              Self.crc16(bytes) == 0 else { return nil }
        return bytes
    }

    /// CRC-16 (poly 0x8005) as FLAC frames use it; zero over a whole frame
    /// including its footer.
    static func crc16(_ data: Data) -> UInt16 {
        data.reduce(0) { crc, byte in
            (0..<8).reduce(crc ^ UInt16(byte) << 8) { value, _ in
                value & 0x8000 != 0 ? value << 1 ^ 0x8005 : value << 1
            }
        }
    }
}
