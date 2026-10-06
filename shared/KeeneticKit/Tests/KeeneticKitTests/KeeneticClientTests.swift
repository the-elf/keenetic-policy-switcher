import Foundation
import Testing
@testable import KeeneticKit

struct KeeneticClientTests {
    private func makeClient(router: MockRouter, baseURLSuffix: String = "") -> (client: KeeneticClient, host: String) {
        let host = "mock-\(UUID().uuidString).test"
        MockURLProtocol.register(router, for: host)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        configuration.httpCookieAcceptPolicy = .always
        configuration.httpShouldSetCookies = true

        let client = KeeneticClient(
            baseURL: URL(string: "http://\(host)\(baseURLSuffix)")!,
            login: "admin",
            password: "test-password",
            urlSession: URLSession(configuration: configuration)
        )
        return (client, host)
    }

    /// Walks the full scenario: login → read devices and policies → change
    /// policy → save, all within one session (a single login for the whole
    /// sequence). Port of Go's `TestClient_EndToEnd`.
    @Test
    func endToEnd() async throws {
        let router = MockRouter()
        let (client, host) = makeClient(router: router)
        defer { MockURLProtocol.unregister(host: host) }

        let devices = try await client.listDevices()
        #expect(!devices.isEmpty)

        let policies = try await client.listPolicies()
        #expect(!policies.isEmpty)

        try await client.setPolicy(mac: "a4:c3:65:12:34:8f", policyID: "Policy2")

        #expect(router.authAttemptCount == 1)

        let sentCommands = try #require(router.lastWrite)
        let decoded = try JSONSerialization.jsonObject(with: sentCommands) as? [[String: Any]]
        #expect(decoded?.count == 2)
    }

    /// Checks transparent re-authentication: an expired session answers 401
    /// on a working request, the client logs in again and retries the
    /// request once, without surfacing an error. Port of Go's
    /// `TestClient_ReauthOn401`.
    @Test
    func reauthenticatesOn401() async throws {
        let router = MockRouter()
        let (client, host) = makeClient(router: router)
        defer { MockURLProtocol.unregister(host: host) }

        _ = try await client.listDevices()
        #expect(router.authAttemptCount == 1)

        router.expireSession()

        let devices = try await client.listDevices()
        #expect(!devices.isEmpty)
        #expect(router.authAttemptCount == 2)
    }

    /// A wrong password makes the signed `POST /auth` answer 401, which must
    /// surface as `authenticationFailed` rather than `unexpectedStatus`.
    @Test
    func wrongPasswordThrowsAuthenticationFailed() async {
        let router = MockRouter(password: "some-other-password")
        let (client, host) = makeClient(router: router)
        defer { MockURLProtocol.unregister(host: host) }

        await #expect(throws: KeeneticError.authenticationFailed) {
            _ = try await client.listDevices()
        }
        #expect(router.authAttemptCount == 0)
    }

    /// Login succeeds but the retried request still gets 401 — that's an
    /// authentication failure too, not an `unexpectedStatus(401)`.
    @Test
    func repeated401AfterReauthThrowsAuthenticationFailed() async {
        let router = MockRouter()
        router.rejectAllSessions()
        let (client, host) = makeClient(router: router)
        defer { MockURLProtocol.unregister(host: host) }

        await #expect(throws: KeeneticError.authenticationFailed) {
            _ = try await client.listDevices()
        }
        await #expect(throws: KeeneticError.authenticationFailed) {
            try await client.setPolicy(mac: "a4:c3:65:12:34:8f", policyID: "Policy2")
        }
    }

    @Test
    func authenticationFailedMessageNamesCredentials() {
        #expect(KeeneticError.authenticationFailed.localizedDescription
            == "The router rejected the login — check the username and password in Settings.")
    }

    /// Checks that `status: "error"` in the response body (under HTTP 200)
    /// is recognized as an error, not a silent success. Port of Go's
    /// `TestClient_SetPolicy_RouterError`.
    @Test
    func setPolicyFailsOnRouterError() async throws {
        let router = MockRouter()
        router.writeBody = Fixtures.data("write-response-error")
        let (client, host) = makeClient(router: router)
        defer { MockURLProtocol.unregister(host: host) }

        do {
            try await client.setPolicy(mac: "a4:c3:65:12:34:8f", policyID: "PolicyNope")
            Issue.record("expected setPolicy to throw")
        } catch let error as KeeneticError {
            guard case .routerError = error else {
                Issue.record("expected .routerError, got \(error)")
                return
            }
        }
    }

    /// Checks the rename write shape end-to-end against the mock router:
    /// login → setName → the batch is 2 commands (name write + save).
    @Test
    func setNameSendsNameWriteAndSave() async throws {
        let router = MockRouter()
        let (client, host) = makeClient(router: router)
        defer { MockURLProtocol.unregister(host: host) }

        try await client.setName(mac: "a4:c3:65:12:34:8f", name: "New Name")

        let sentCommands = try #require(router.lastWrite)
        let decoded = try JSONSerialization.jsonObject(with: sentCommands) as? [[String: Any]]
        #expect(decoded?.count == 2)
    }

    /// Checks that `status: "error"` in the response body is recognized as
    /// an error for a rename write too, not just for setPolicy.
    @Test
    func setNameFailsOnRouterError() async throws {
        let router = MockRouter()
        router.writeBody = Fixtures.data("write-response-error")
        let (client, host) = makeClient(router: router)
        defer { MockURLProtocol.unregister(host: host) }

        do {
            try await client.setName(mac: "a4:c3:65:12:34:8f", name: "New Name")
            Issue.record("expected setName to throw")
        } catch let error as KeeneticError {
            guard case .routerError = error else {
                Issue.record("expected .routerError, got \(error)")
                return
            }
        }
    }

    /// An empty/whitespace-only name must be rejected locally, before any
    /// request reaches the router.
    @Test
    func setNameRejectsBlankNameWithoutSendingARequest() async throws {
        let router = MockRouter()
        let (client, host) = makeClient(router: router)
        defer { MockURLProtocol.unregister(host: host) }

        do {
            try await client.setName(mac: "a4:c3:65:12:34:8f", name: "   ")
            Issue.record("expected setName to throw")
        } catch let error as KeeneticError {
            #expect(error == .emptyName)
        }
        #expect(router.lastWrite == nil)
    }

    /// A host pasted with multiple trailing slashes ("http://host//") must
    /// not leave a residual slash that doubles up into every request path
    /// ("//auth", "//rci/show/..."), which the mock router — like a real
    /// one — won't recognize. Matches the Go client's
    /// `strings.TrimRight(baseURL, "/")`, which strips all of them.
    @Test
    func trimsAllTrailingSlashesFromBaseURL() async throws {
        let router = MockRouter()
        let (client, host) = makeClient(router: router, baseURLSuffix: "//")
        defer { MockURLProtocol.unregister(host: host) }

        let devices = try await client.listDevices()
        #expect(!devices.isEmpty)
    }
}
