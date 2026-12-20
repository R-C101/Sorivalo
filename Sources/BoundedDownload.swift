import Foundation

/// The session shares connections only. A task owns its delegate until completion,
/// and the delegate accumulates chunks on URLSession's serial delegate queue.
final class BoundedDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static var configuration: URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return config
    }

    private static let shared = URLSession(configuration: configuration)
    typealias Response = (data: Data, status: Int)
    private typealias Stream = AsyncThrowingStream<Response, Error>

    static func fetch(
        _ request: URLRequest, maxBytes: Int, session: URLSession = shared,
        allows: @escaping @Sendable (URL) -> Bool = { $0.scheme == "https" }
    ) async throws -> Response {
        try Task.checkCancellation()
        guard let url = request.url, allows(url) else { throw URLError(.badURL) }
        // Publish only the final response. Queuing every incoming chunk for
        // an async consumer could exceed the cap when that consumer is busy.
        let (results, output) = Stream.makeStream()
        let task = session.dataTask(with: request)
        task.delegate = BoundedDownload(maxBytes: maxBytes, allows: allows, output: output)
        task.resume()
        defer { if Task.isCancelled { task.cancel() } }
        for try await response in results {
            try Task.checkCancellation()
            return response
        }
        throw CancellationError()
    }

    private let maxBytes: Int
    private let allows: @Sendable (URL) -> Bool
    private let output: Stream.Continuation
    private var body = Data()
    private var oversized = false

    private init(maxBytes: Int, allows: @escaping @Sendable (URL) -> Bool, output: Stream.Continuation) {
        self.maxBytes = maxBytes
        self.allows = allows
        self.output = output
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(request.url.map(allows) == true ? request : nil)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        oversized = response.expectedContentLength > maxBytes
        completionHandler(oversized ? .cancel : .allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        // Content-Length may be absent or describe the compressed body.
        guard !oversized else { return }
        guard data.count <= maxBytes - body.count else {
            oversized = true
            body = Data()
            dataTask.cancel()
            return
        }
        body.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if oversized {
            output.finish(throwing: URLError(.dataLengthExceedsMaximum))
        } else if let error {
            output.finish(throwing: error)
        } else if let response = task.response as? HTTPURLResponse {
            output.yield((body, response.statusCode))
            output.finish()
        } else {
            output.finish(throwing: URLError(.badServerResponse))
        }
    }
}
