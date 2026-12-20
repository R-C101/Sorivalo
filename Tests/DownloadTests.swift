import Foundation

/// No external requests. The declared length and delivered bytes intentionally
/// disagree to exercise both paths independently.
private final class DownloadFixture: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let headers = url.path == "/declared" ? ["Content-Length": "9"] : [:]
        let response = HTTPURLResponse(
            url: url, statusCode: url.path == "/missing" ? 404 : 200,
            httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if url.path == "/pending" { return }
        client?.urlProtocol(self, didLoad: Data([1, 2, 3, 4]))
        client?.urlProtocol(self, didLoad: Data([5, 6, 7, 8]))
        if url.path == "/streamed" {
            client?.urlProtocol(self, didLoad: Data([9]))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}

func testDownloads() async throws {
    let config = BoundedDownload.configuration
    expect(
        config.urlCache == nil && config.urlCredentialStorage == nil && config.httpCookieStorage == nil
            && !config.httpShouldSetCookies && config.requestCachePolicy == .reloadIgnoringLocalCacheData,
        "artwork and lyric requests have no cache, cookie or credential stores")
    config.protocolClasses = [DownloadFixture.self]
    let session = URLSession(configuration: config)
    defer { session.invalidateAndCancel() }

    @Sendable func load(_ path: String) async throws -> BoundedDownload.Response {
        let request = URLRequest(url: URL(string: "https://fixture.invalid/" + path)!, timeoutInterval: 2)
        return try await BoundedDownload.fetch(request, maxBytes: 8, session: session)
    }
    let success = try await load("exact")
    expect(
        success.status == 200 && success.data == Data([1, 2, 3, 4, 5, 6, 7, 8]),
        "download accepts chunks totaling exactly the limit")
    for mode in ["declared", "streamed"] {
        do {
            _ = try await load(mode)
            expect(false, "oversized download must fail")
        } catch let error as URLError where error.code == .dataLengthExceedsMaximum {
            expect(true, "reject oversized \(mode) download")
        }
    }
    let missing = try await load("missing")
    expect(missing.status == 404, "preserve lyric provider status after a rejected download")

    let pending = Task { try await load("pending") }
    try await Task.sleep(for: .milliseconds(30))
    pending.cancel()
    do {
        _ = try await pending.value
        expect(false, "cancelled download must fail")
    } catch is CancellationError {
        expect(true, "track change cancels a pending download")
    }
}
