import Foundation
@testable import KeeneticKit

/// Emulates just enough of a Keenetic router's RCI surface to exercise
/// `KeeneticClient` end to end: challenge-response auth, session cookies,
/// fixture-backed show endpoints, and a batch write endpoint whose response
/// can be told to look like success or a router-side error. Port of Go's
/// `mockRouter` (web/internal/keenetic/client_test.go).
final class MockRouter: @unchecked Sendable {
    private let lock = NSLock()

    private let login: String
    private let password: String
    private let realm: String

    private var lastChallenge = ""
    private var sessionToken: String?
    private(set) var authAttempts = 0
    private var requests = 0
    private var sessionsRejected = false
    private(set) var lastWriteRequest: Data?

    var hostStatusBody = Fixtures.data("hotspot-host")
    var hostConfigBody = Fixtures.data("rc-ip-hotspot-host")
    var policyBody = Fixtures.data("rc-ip-policy")
    var writeBody = Fixtures.data("write-response-success")

    init(login: String = "admin", password: String = "test-password", realm: String = "NDM") {
        self.login = login
        self.password = password
        self.realm = realm
    }

    func handle(_ request: URLRequest, body: Data?) -> (status: Int, headers: [String: String], body: Data?) {
        lock.lock()
        defer { lock.unlock() }

        requests += 1
        let path = request.url?.path ?? ""
        switch (path, request.httpMethod) {
        case ("/auth", "GET"):
            return handleAuthGet(request)
        case ("/auth", "POST"):
            return handleAuthPost(body)
        case ("/rci/show/ip/hotspot/host", "GET"):
            return handleShow(request, hostStatusBody)
        case ("/rci/show/rc/ip/hotspot/host", "GET"):
            return handleShow(request, hostConfigBody)
        case ("/rci/show/rc/ip/policy", "GET"):
            return handleShow(request, policyBody)
        case ("/rci", "POST"), ("/rci/", "POST"):
            return handleRCIPost(request, body)
        default:
            return (404, [:], nil)
        }
    }

    /// Invalidates the current session, simulating the router forgetting it
    /// (timeout, reboot, admin logged in elsewhere): every subsequent
    /// request — including GET /auth — 401s until the client logs in again.
    func expireSession() {
        lock.lock()
        defer { lock.unlock() }
        sessionToken = nil
    }

    /// Makes the router accept logins but never honor the resulting session,
    /// so every authenticated request keeps answering 401 — the "re-auth
    /// after a 401 leads to 401 again" case.
    func rejectAllSessions() {
        lock.lock()
        defer { lock.unlock() }
        sessionsRejected = true
    }

    /// Total requests received, of any kind — used to prove that concurrent
    /// loads coalesce into a single set of requests.
    var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    var authAttemptCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return authAttempts
    }

    var lastWrite: Data? {
        lock.lock()
        defer { lock.unlock() }
        return lastWriteRequest
    }

    // MARK: - Handlers (must run with `lock` held)

    private func handleAuthGet(_ request: URLRequest) -> (Int, [String: String], Data?) {
        if sessionValid(request) {
            return (200, [:], nil)
        }
        lastChallenge = Self.randomHex(16)
        return (401, ["X-NDM-Realm": realm, "X-NDM-Challenge": lastChallenge], nil)
    }

    private func handleAuthPost(_ body: Data?) -> (Int, [String: String], Data?) {
        guard let body, let creds = try? JSONDecoder().decode(AuthRequest.self, from: body) else {
            return (400, [:], nil)
        }
        let want = Crypto.computeAuthResponse(login: login, realm: realm, password: password, challenge: lastChallenge)
        guard creds.login == login, creds.password == want else {
            return (401, [:], nil)
        }

        authAttempts += 1
        let token = "tok\(authAttempts)"
        sessionToken = token
        return (200, ["Set-Cookie": "session=\(token); Path=/"], nil)
    }

    private func handleShow(_ request: URLRequest, _ body: Data) -> (Int, [String: String], Data?) {
        guard sessionValid(request) else { return (401, [:], nil) }
        return (200, ["Content-Type": "application/json"], body)
    }

    private func handleRCIPost(_ request: URLRequest, _ body: Data?) -> (Int, [String: String], Data?) {
        guard sessionValid(request) else { return (401, [:], nil) }
        lastWriteRequest = body
        return (200, ["Content-Type": "application/json"], writeBody)
    }

    private func sessionValid(_ request: URLRequest) -> Bool {
        guard !sessionsRejected, let token = sessionToken else { return false }
        guard let cookieHeader = request.value(forHTTPHeaderField: "Cookie") else { return false }
        return cookieHeader.contains("session=\(token)")
    }

    private static func randomHex(_ byteCount: Int) -> String {
        (0..<byteCount).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
    }
}
