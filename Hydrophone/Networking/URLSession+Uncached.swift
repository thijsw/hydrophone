import Foundation

extension URLSessionConfiguration {
    /// For every request to the server. Subsonic carries its credentials in
    /// the query string (token + salt, or the API key itself), and the default
    /// configuration writes request URLs to `Cache.db` in plain text. Nothing
    /// here wants HTTP caching anyway: artwork has its own cache.
    static var uncached: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return configuration
    }
}

extension URLSession {
    static let uncached = URLSession(configuration: .uncached)
}

extension URLCache {
    /// Versions through 0.6.2 did use the shared cache: remove what they left
    /// behind. Deletes the files, since emptying the cache through its API
    /// can leave the text recoverable in the database's free pages.
    static func removeLegacyStore(in caches: URL? = defaultStore) {
        guard let caches else { return }
        for name in ["Cache.db", "Cache.db-shm", "Cache.db-wal", "fsCachedData"] {
            try? FileManager.default.removeItem(at: caches.appendingPathComponent(name))
        }
    }

    private static var defaultStore: URL? {
        guard let id = Bundle.main.bundleIdentifier else { return nil }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(id, isDirectory: true)
    }
}
