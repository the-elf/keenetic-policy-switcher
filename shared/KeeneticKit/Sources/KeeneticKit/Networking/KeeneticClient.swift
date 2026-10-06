import Foundation

/// Talks RCI to a single Keenetic router over a cookie session. Port of the
/// Go client (web/internal/keenetic/client.go) — see docs/api-notes.md for
/// the protocol this implements.
///
/// An `actor` serializes login attempts the same way the Go client's
/// `authMu sync.Mutex` does: without it, two requests that hit an expired
/// session at the same time would each start a login, and the second
/// challenge would invalidate the first.
public actor KeeneticClient: KeeneticClientProtocol {
    private let baseURL: String
    private let login: String
    private let password: String
    private let session: URLSession

    private var authTask: Task<Void, Error>?

    /// - Parameter urlSession: injected in tests to swap in a mocked
    ///   `URLProtocol`; production code leaves this nil and gets a session
    ///   with a dedicated (non-shared) cookie storage.
    public init(baseURL: URL, login: String, password: String, timeout: TimeInterval = 10, urlSession: URLSession? = nil) {
        // Trims *every* trailing slash (not just one), matching the Go
        // client's strings.TrimRight(baseURL, "/") — a host pasted with
        // "//" at the end must not leave a residual slash that doubles up
        // into every request path ("//auth", "//rci/", ...).
        var trimmed = baseURL.absoluteString
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        self.baseURL = trimmed
        self.login = login
        self.password = password

        if let urlSession {
            self.session = urlSession
        } else {
            // .ephemeral already gives this URLSession its own private,
            // in-memory cookie storage — isolated from HTTPCookieStorage.shared
            // and from every other session in the process, which is exactly
            // the "dedicated cookie storage" this client needs.
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpCookieAcceptPolicy = .always
            configuration.httpShouldSetCookies = true
            configuration.timeoutIntervalForRequest = timeout
            self.session = URLSession(configuration: configuration)
        }
    }

    // MARK: - Public API

    public func listDevices() async throws -> [Device] {
        let statusData = try await get("/rci/show/ip/hotspot/host")
        let statuses = try JSONDecoder().decode([HostStatusDTO].self, from: statusData)

        let configData = try await get("/rci/show/rc/ip/hotspot/host")
        let configs = try JSONDecoder().decode([HostConfigDTO].self, from: configData)

        return mergeDevices(statuses: statuses, configs: configs)
    }

    public func listPolicies() async throws -> [Policy] {
        let data = try await get("/rci/show/rc/ip/policy")
        let raw = try JSONDecoder().decode([String: PolicyEntryDTO].self, from: data)
        return buildPolicyList(raw)
    }

    public func setPolicy(mac: String, policyID: String) async throws {
        guard isValidMAC(mac) else { throw KeeneticError.invalidMAC(mac) }
        let commands = setPolicyCommands(mac: mac, policyID: policyID)
        let body = try await postRCI(commands)
        try checkRCIErrors(body)
    }

    public func setName(mac: String, name: String) async throws {
        guard isValidMAC(mac) else { throw KeeneticError.invalidMAC(mac) }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw KeeneticError.emptyName }
        let commands = setNameCommands(mac: mac, name: trimmed)
        let body = try await postRCI(commands)
        try checkRCIErrors(body)
    }

    // MARK: - Authentication

    /// Performs the two-step challenge-response login: `GET /auth` to
    /// obtain `X-NDM-Realm`/`X-NDM-Challenge`, then `POST /auth` with the
    /// computed hash. Concurrent callers await the same in-flight attempt
    /// rather than each starting their own.
    func authenticate() async throws {
        if let existing = authTask {
            return try await existing.value
        }
        let task = Task { try await self.authenticateLocked() }
        authTask = task
        defer { authTask = nil }
        try await task.value
    }

    private func authenticateLocked() async throws {
        let (_, status, response) = try await rawGet("/auth")
        if status == 200 {
            // Already-authenticated session reporting 200 on /auth — nothing to do.
            return
        }
        guard status == 401 else { throw KeeneticError.unexpectedStatus(status) }

        guard let realm = response.value(forHTTPHeaderField: "X-NDM-Realm"), !realm.isEmpty,
              let challenge = response.value(forHTTPHeaderField: "X-NDM-Challenge"), !challenge.isEmpty
        else {
            throw KeeneticError.missingChallengeHeaders
        }

        let sha = Crypto.computeAuthResponse(login: login, realm: realm, password: password, challenge: challenge)
        let body = try JSONEncoder().encode(AuthRequest(login: login, password: sha))

        var request = URLRequest(url: url(for: "/auth"))
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (_, postResponse) = try await session.data(for: request)
        // Wrong login/password: the router answers the signed POST with 401
        // (or another non-200) — surface that as a credentials problem
        // rather than a generic unexpected status.
        guard let http = postResponse as? HTTPURLResponse, http.statusCode == 200 else {
            throw KeeneticError.authenticationFailed
        }
    }

    // MARK: - Requests

    /// Issues an authenticated GET, transparently logging in first if there
    /// is no session yet, and retrying once after a fresh login if the
    /// router responds 401 (session expired).
    private func get(_ path: String) async throws -> Data {
        var (data, status, _) = try await rawGet(path)
        if status == 401 {
            try await authenticate()
            (data, status, _) = try await rawGet(path)
            // A 401 straight after a successful login means the session
            // isn't being accepted — report it as an auth failure.
            if status == 401 { throw KeeneticError.authenticationFailed }
        }
        guard status == 200 else { throw KeeneticError.unexpectedStatus(status) }
        return data
    }

    private func rawGet(_ path: String) async throws -> (data: Data, status: Int, response: HTTPURLResponse) {
        let request = URLRequest(url: url(for: path))
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw KeeneticError.unexpectedStatus(-1) }
        return (data, http.statusCode, http)
    }

    /// POSTs a batch of RCI commands to `/rci/`, transparently re-logging in
    /// and retrying once on a 401. The caller inspects the body for nested
    /// `"status": "error"` entries via `checkRCIErrors`, since the router
    /// answers those with HTTP 200.
    private func postRCI(_ commands: [[String: Any]]) async throws -> Data {
        let payload = try JSONSerialization.data(withJSONObject: commands, options: [])

        var (data, status) = try await rawPostRCI(payload)
        if status == 401 {
            try await authenticate()
            (data, status) = try await rawPostRCI(payload)
            if status == 401 { throw KeeneticError.authenticationFailed }
        }
        guard status == 200 else { throw KeeneticError.unexpectedStatus(status) }
        return data
    }

    private func rawPostRCI(_ payload: Data) async throws -> (Data, Int) {
        var request = URLRequest(url: url(for: "/rci/"))
        request.httpMethod = "POST"
        request.httpBody = payload
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw KeeneticError.unexpectedStatus(-1) }
        return (data, http.statusCode)
    }

    private func url(for path: String) -> URL {
        URL(string: baseURL + path)!
    }
}

// MARK: - MAC address helpers

/// Canonicalizes a MAC address to lowercase colon-separated form
/// ("a4:c3:65:12:34:8f"). Input that isn't a parseable MAC is returned
/// lower-cased and trimmed rather than rejected — callers that need
/// validation use `isValidMAC`. Port of the Go client's `normalizeMAC`.
func normalizeMAC(_ mac: String) -> String {
    let trimmed = mac.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let hex = macHexDigits(trimmed) else { return trimmed.lowercased() }
    return colonSeparate(hex)
}

/// Reports whether `mac` is a well-formed 6-byte MAC address, in
/// colon-, hyphen-, or dot-separated form. Port of the Go client's
/// `validMAC` (`net.ParseMAC`).
func isValidMAC(_ mac: String) -> Bool {
    macHexDigits(mac.trimmingCharacters(in: .whitespacesAndNewlines)) != nil
}

/// Extracts the 12 lowercase hex digits of a 6-byte MAC address, or nil if
/// it isn't one. Mirrors the two forms Go's `net.ParseMAC` accepts for a
/// MAC-48/EUI-48 address — six 2-hex-digit groups separated uniformly by
/// `:` or uniformly by `-` ("a4:c3:65:12:34:8f"), or three 4-hex-digit
/// groups separated by `.` ("a4c3.6512.348f") — and rejects everything
/// else, including bare hex with no separators and mixed separators, which
/// `net.ParseMAC` also rejects.
private func macHexDigits(_ input: String) -> String? {
    let lower = input.lowercased()
    return groupedHexDigits(lower, groupCount: 6, digitsPerGroup: 2, separator: ":")
        ?? groupedHexDigits(lower, groupCount: 6, digitsPerGroup: 2, separator: "-")
        ?? groupedHexDigits(lower, groupCount: 3, digitsPerGroup: 4, separator: ".")
}

private func groupedHexDigits(_ input: String, groupCount: Int, digitsPerGroup: Int, separator: Character) -> String? {
    let groups = input.split(separator: separator, omittingEmptySubsequences: false)
    guard groups.count == groupCount else { return nil }

    var hex = ""
    for group in groups {
        guard group.count == digitsPerGroup, group.allSatisfy(\.isHexDigit) else { return nil }
        hex += group
    }
    return hex
}

private func colonSeparate(_ hex: String) -> String {
    var pairs: [Substring] = []
    var index = hex.startIndex
    while index < hex.endIndex {
        let next = hex.index(index, offsetBy: 2)
        pairs.append(hex[index..<next])
        index = next
    }
    return pairs.joined(separator: ":")
}
