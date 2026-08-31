import Foundation

/// Routes intercepted requests to a `MockRouter` keyed by URL host, so
/// concurrently-running tests (Swift Testing parallelizes by default) each
/// get an isolated router instance instead of sharing global state.
final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var routers: [String: MockRouter] = [:]
    // A custom URLProtocol bypasses URLSession's automatic Set-Cookie/Cookie
    // handling (that machinery belongs to the built-in HTTP loader we're
    // replacing), so the mock keeps its own tiny per-host cookie jar.
    private nonisolated(unsafe) static var cookies: [String: String] = [:]

    static func register(_ router: MockRouter, for host: String) {
        lock.lock()
        defer { lock.unlock() }
        routers[host] = router
    }

    static func unregister(host: String) {
        lock.lock()
        defer { lock.unlock() }
        routers[host] = nil
        cookies[host] = nil
    }

    private static func router(for host: String) -> MockRouter? {
        lock.lock()
        defer { lock.unlock() }
        return routers[host]
    }

    private static func cookie(for host: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return cookies[host]
    }

    private static func storeCookie(fromSetCookieHeader header: String, for host: String) {
        guard let pair = header.split(separator: ";").first else { return }
        lock.lock()
        defer { lock.unlock() }
        cookies[host] = pair.trimmingCharacters(in: .whitespaces)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host,
              let router = MockURLProtocol.router(for: host)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }

        var outgoingRequest = request
        if let cookie = MockURLProtocol.cookie(for: host) {
            outgoingRequest.setValue(cookie, forHTTPHeaderField: "Cookie")
        }

        let body = Self.bodyData(from: outgoingRequest)
        let (status, headers, responseBody) = router.handle(outgoingRequest, body: body)

        if let setCookie = headers["Set-Cookie"] {
            MockURLProtocol.storeCookie(fromSetCookieHeader: setCookie, for: host)
        }

        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!

        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if let responseBody {
            client?.urlProtocol(self, didLoad: responseBody)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    /// `URLSession` moves a request's `httpBody` into `httpBodyStream`
    /// before handing it to a `URLProtocol`, so read from whichever is set.
    private static func bodyData(from request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }

        stream.open()
        defer { stream.close() }

        var data = Data()
        let bufferSize = 4096
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: bufferSize)
            guard read > 0 else { break }
            data.append(buffer, count: read)
        }
        return data
    }
}
