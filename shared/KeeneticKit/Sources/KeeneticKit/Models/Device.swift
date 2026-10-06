import Foundation

/// A normalized registered host, merged from the router's live hotspot
/// status and its running-config policy assignment. Mirrors the Go client's
/// `Device` (web/internal/keenetic/devices.go) — see docs/api-notes.md.
public struct Device: Identifiable, Equatable, Sendable {
    public var id: String { mac }
    public let mac: String
    public let name: String
    public let hostname: String
    public let ip: String
    public let online: Bool
    public let policyID: String

    // Explicit because the synthesized memberwise init is internal; the
    // platform UIs (and their tests) construct devices directly.
    public init(mac: String, name: String, hostname: String, ip: String, online: Bool, policyID: String) {
        self.mac = mac
        self.name = name
        self.hostname = hostname
        self.ip = ip
        self.online = online
        self.policyID = policyID
    }

    /// The router has no separate "unknown host" marker: an offline host's
    /// `name` is simply set to its MAC address (see docs/api-notes.md §2).
    /// When that happens, fall back to `hostname` if it's non-empty,
    /// otherwise a generic placeholder.
    public var displayName: String {
        guard name == mac else { return name }
        if !hostname.isEmpty { return hostname }
        return "Unknown device"
    }

    /// Offline hosts report `ip == "0.0.0.0"`, which isn't a real address
    /// worth showing.
    public var displayIP: String? {
        ip == "0.0.0.0" ? nil : ip
    }

    public func withPolicyID(_ policyID: String) -> Device {
        Device(mac: mac, name: name, hostname: hostname, ip: ip, online: online, policyID: policyID)
    }

    public func withName(_ name: String) -> Device {
        Device(mac: mac, name: name, hostname: hostname, ip: ip, online: online, policyID: policyID)
    }
}
