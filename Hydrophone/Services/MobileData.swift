#if os(iOS)
import Network

/// Whether the internet comes through a connection that is paid by use: mobile
/// data, or someone's hotspot.
enum MobileData {
    private static let monitor: NWPathMonitor = {
        let monitor = NWPathMonitor()
        monitor.start(queue: .global(qos: .utility))
        return monitor
    }()

    /// The first answer takes a moment, so have it ready before it's needed.
    static func startWatching() { _ = monitor }

    static var isInUse: Bool { monitor.currentPath.isExpensive }
}
#endif
