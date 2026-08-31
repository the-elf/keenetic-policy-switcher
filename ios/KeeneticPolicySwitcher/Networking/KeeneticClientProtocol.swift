import Foundation

/// Talks RCI to a single Keenetic router. Abstracted behind a protocol so
/// the ViewModel layer can substitute a mock in tests.
protocol KeeneticClientProtocol: Sendable {
    func listDevices() async throws -> [Device]
    func listPolicies() async throws -> [Policy]
    func setPolicy(mac: String, policyID: String) async throws
    func setName(mac: String, name: String) async throws
}

enum KeeneticError: Error, LocalizedError, Equatable {
    /// `GET /auth` returned 401 without the expected challenge headers.
    case missingChallengeHeaders
    /// A request returned an HTTP status other than the one expected.
    case unexpectedStatus(Int)
    /// The router answered 200 but the body carried `status: "error"`.
    case routerError(String)
    /// The MAC address supplied to a write call isn't well-formed.
    case invalidMAC(String)
    /// The name supplied to a rename call is empty after trimming.
    case emptyName

    var errorDescription: String? {
        switch self {
        case .missingChallengeHeaders:
            return "The router didn't send the expected authentication challenge."
        case .unexpectedStatus(let code):
            return "The router responded with an unexpected status (\(code))."
        case .routerError(let message):
            return "The router reported an error: \(message)"
        case .invalidMAC(let mac):
            return "\"\(mac)\" isn't a valid MAC address."
        case .emptyName:
            return "Device name can't be empty."
        }
    }
}
