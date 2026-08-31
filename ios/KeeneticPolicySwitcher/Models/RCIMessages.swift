import Foundation

// Codable/JSON bodies for the RCI protocol described in docs/api-notes.md.
// Ports of web/internal/keenetic/{devices,policies,policy_set,status}.go.

/// Mirrors `GET /rci/show/ip/hotspot/host` — no `policy` field at all.
struct HostStatusDTO: Decodable {
    let mac: String
    let name: String
    let hostname: String?
    let ip: String
    let active: Bool
}

/// Mirrors `GET /rci/show/rc/ip/hotspot/host` — `policy` is present only for
/// hosts with an explicit assignment.
struct HostConfigDTO: Decodable {
    let mac: String
    let permit: Bool
    let policy: String?
}

/// One value in `GET /rci/show/rc/ip/policy`, keyed by `PolicyN`.
struct PolicyEntryDTO: Decodable {
    let description: String
}

/// Body of `POST /auth`.
struct AuthRequest: Codable {
    let login: String
    let password: String
}

/// Merges live hotspot status (name/ip/online) with running-config policy
/// assignments (policy/permit, keyed by MAC). A host missing from `configs`,
/// or present but with no `policy`, runs on the router's default policy.
/// Sorted by name, matching the Go client.
func mergeDevices(statuses: [HostStatusDTO], configs: [HostConfigDTO]) -> [Device] {
    var policyByMAC: [String: String] = [:]
    for config in configs {
        if let policy = config.policy, !policy.isEmpty {
            policyByMAC[normalizeMAC(config.mac)] = policy
        }
    }

    let devices = statuses.map { status -> Device in
        let mac = normalizeMAC(status.mac)
        return Device(
            mac: mac,
            name: status.name,
            hostname: status.hostname ?? "",
            ip: status.ip,
            online: status.active,
            policyID: policyByMAC[mac] ?? Policy.defaultID
        )
    }

    return devices.sorted { $0.name < $1.name }
}

/// Turns the router's `PolicyN -> description` map into an ordered list,
/// prefixed with the synthetic default policy.
func buildPolicyList(_ raw: [String: PolicyEntryDTO]) -> [Policy] {
    let ids = raw.keys.sorted()
    return [Policy.defaultPolicy] + ids.map { Policy(id: $0, name: raw[$0]!.description) }
}

/// Builds the batch body for `SetPolicy`: a host policy write followed by a
/// configuration save, in one request (docs/api-notes.md §5 — this is the
/// router-recommended, power-loss-safe shape). `policyID == Policy.defaultID`
/// resets to the router's default policy via RCI's `{"no": true}`.
func setPolicyCommands(mac: String, policyID: String) -> [[String: Any]] {
    let policyValue: Any = policyID == Policy.defaultID ? ["no": true] : policyID

    let policyCommand: [String: Any] = [
        "ip": [
            "hotspot": [
                "host": [
                    "mac": normalizeMAC(mac),
                    "permit": true,
                    "policy": policyValue,
                ]
            ]
        ]
    ]

    return [policyCommand, saveCommand()]
}

/// Builds the batch body for `setName`: a known-host name write followed by
/// a configuration save, in one request — same shape as
/// `setPolicyCommands`, but against `known.host` rather than
/// `ip.hotspot.host` (that node silently ignores a `name` key — confirmed
/// live; see docs/api-notes.md §5a). This shape was captured from the
/// router's own admin UI, not guessed.
func setNameCommands(mac: String, name: String) -> [[String: Any]] {
    let nameCommand: [String: Any] = [
        "known": [
            "host": [
                "mac": normalizeMAC(mac),
                "name": name,
            ]
        ]
    ]
    return [nameCommand, saveCommand()]
}

func saveCommand() -> [String: Any] {
    ["system": ["configuration": ["save": [String: Any]()]]]
}

/// Parses a raw RCI response body and throws if any nested `status` entry
/// has a status other than `"message"` — the router answers writes with
/// HTTP 200 even when a command failed (docs/api-notes.md §5). Port of
/// `checkRCIErrors`/`collectStatusErrors`.
func checkRCIErrors(_ body: Data) throws {
    let value = try JSONSerialization.jsonObject(with: body, options: [.fragmentsAllowed])

    var errors: [String] = []
    collectStatusErrors(value, into: &errors)
    guard errors.isEmpty else {
        throw KeeneticError.routerError(errors.joined(separator: "; "))
    }
}

private func collectStatusErrors(_ value: Any, into errors: inout [String]) {
    if let dict = value as? [String: Any] {
        for (key, sub) in dict {
            if key == "status", let array = sub as? [Any] {
                collectStatusArray(array, into: &errors)
                continue
            }
            collectStatusErrors(sub, into: &errors)
        }
    } else if let array = value as? [Any] {
        for item in array {
            collectStatusErrors(item, into: &errors)
        }
    }
}

private func collectStatusArray(_ array: [Any], into errors: inout [String]) {
    for item in array {
        guard let entry = item as? [String: Any],
              let status = entry["status"] as? String,
              status != "message"
        else { continue }
        let ident = entry["ident"] as? String ?? ""
        let message = entry["message"] as? String ?? ""
        errors.append("\(ident): \(message)")
    }
}
