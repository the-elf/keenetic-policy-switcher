import Foundation

/// A normalized registered host, merged from the router's live hotspot
/// status and its running-config policy assignment. Mirrors the Go client's
/// `Device` (web/internal/keenetic/devices.go) — see docs/api-notes.md.
struct Device: Identifiable, Equatable, Sendable {
    var id: String { mac }
    let mac: String
    let name: String
    let hostname: String
    let ip: String
    let online: Bool
    let policyID: String

    /// The router has no separate "unknown host" marker: an offline host's
    /// `name` is simply set to its MAC address (see docs/api-notes.md §2).
    /// When that happens, fall back to `hostname` if it's non-empty,
    /// otherwise a generic placeholder.
    var displayName: String {
        guard name == mac else { return name }
        if !hostname.isEmpty { return hostname }
        return "Unknown device"
    }

    /// Offline hosts report `ip == "0.0.0.0"`, which isn't a real address
    /// worth showing.
    var displayIP: String? {
        ip == "0.0.0.0" ? nil : ip
    }

    func withPolicyID(_ policyID: String) -> Device {
        Device(mac: mac, name: name, hostname: hostname, ip: ip, online: online, policyID: policyID)
    }

    func withName(_ name: String) -> Device {
        Device(mac: mac, name: name, hostname: hostname, ip: ip, online: online, policyID: policyID)
    }
}
