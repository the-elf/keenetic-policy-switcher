import Foundation

/// A connection policy available to assign to a device. Mirrors the Go
/// client's `Policy` (web/internal/keenetic/policies.go).
public struct Policy: Identifiable, Equatable, Sendable {
    /// "default", or the router's internal name, e.g. "Policy0".
    public let id: String
    /// Human-readable description from the router admin panel. The numeric
    /// suffix of the internal id carries no meaning — see docs/api-notes.md §4.
    public let name: String

    // Explicit because the synthesized memberwise init is internal.
    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    /// The id used both for hosts with no explicit policy assignment and for
    /// resetting a host to the router's default policy. Matches the Go
    /// client's `DefaultPolicyID`.
    public static let defaultID = "default"

    /// The synthetic policy prepended to every policy list.
    public static let defaultPolicy = Policy(id: defaultID, name: "Default")
}
