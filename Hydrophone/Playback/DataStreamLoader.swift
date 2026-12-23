import Foundation

/// Streams an HTTP body as it arrives, delivering `Data` chunks via an
/// `AsyncThrowingStream`. Used by the progressive decode pipeline so audio
/// starts before the whole file is downloaded. See docs/03-playback-engine.md.
final class DataStreamLoader: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private var continuation: AsyncThrowingStream<Data, Error>.Continuation?
    private var session: URLSession?
    private var task: URLSessionDataTask?

    /// Begin streaming `url`. The returned stream finishes when the transfer
    /// completes (or throws on error). Cancelling/terminating the stream
    /// cancels the underlying request.
    func stream(from url: URL) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { continuation in
            self.continuation = continuation
            let config = URLSessionConfiguration.uncached
            // Read-ahead throttling deliberately suspends this transfer for as
            // long as the buffered look-ahead lasts (TCP back-pressure), so
            // long idle stretches are expected — the default 60 s request
            // timeout was killing paused pre-buffer streams mid-track (-1001).
            config.timeoutIntervalForRequest = 600
            let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            self.session = session
            let task = session.dataTask(with: url)
            self.task = task
            continuation.onTermination = { _ in
                task.cancel()
                session.finishTasksAndInvalidate()
            }
            task.resume()
        }
    }

    /// Pause/resume the transfer for read-ahead back-pressure. Suspending the
    /// task applies TCP back-pressure so the server stops sending.
    func pause() { task?.suspend() }
    func resume() { task?.resume() }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            continuation?.finish(throwing: SubsonicError.http(status: http.statusCode))
            completionHandler(.cancel)
            return
        }
        // Subsonic reports errors as a 200 with a JSON/XML envelope.
        if let mime = response.mimeType, mime.hasSuffix("json") || mime.hasSuffix("xml") {
            continuation?.finish(throwing: SubsonicError.api(code: 0, message: "The server can't stream this track."))
            completionHandler(.cancel)
            return
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        continuation?.yield(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error, (error as? URLError)?.code != .cancelled {
            continuation?.finish(throwing: error)
        } else {
            continuation?.finish()
        }
        session.finishTasksAndInvalidate()
    }
}
