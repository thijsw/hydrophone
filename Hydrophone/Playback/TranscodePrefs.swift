import Foundation

/// What the server should send: the original file (no format), or a conversion.
/// Kept in the UserDefaults, where the Mac's Settings write them directly; the
/// playback service reads them as each stream starts.
struct TranscodePrefs: Sendable, Hashable {
    var format: String?
    var maxBitRate: Int?

    /// Mobile data has its own, on the iPhone.
    enum Network: String {
        case regular = "transcode", mobile = "mobileTranscode"

        static var inUse: Network {
            #if os(iOS)
            MobileData.isInUse ? .mobile : .regular
            #else
            .regular
            #endif
        }
    }

    static func current(_ defaults: UserDefaults = .standard, on network: Network = .inUse) -> TranscodePrefs {
        let key = network.rawValue
        guard defaults.bool(forKey: key + "Enabled") else {
            return TranscodePrefs(format: nil, maxBitRate: nil)
        }
        let format = defaults.string(forKey: key + "Format") ?? "mp3"
        let bitrate = defaults.integer(forKey: key + "MaxBitRate")
        return TranscodePrefs(format: format, maxBitRate: bitrate == 0 ? 320 : bitrate)
    }

    func save(to defaults: UserDefaults = .standard, for network: Network) {
        let key = network.rawValue
        defaults.set(format != nil, forKey: key + "Enabled")
        if let format { defaults.set(format, forKey: key + "Format") }
        if let maxBitRate { defaults.set(maxBitRate, forKey: key + "MaxBitRate") }
    }
}
