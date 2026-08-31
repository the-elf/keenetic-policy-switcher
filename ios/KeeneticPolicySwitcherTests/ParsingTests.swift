import Foundation
import Testing
@testable import KeeneticPolicySwitcher

struct ParsingTests {
    // MARK: - Device merging

    @Test
    func mergeDevicesFromFixtures() throws {
        let statuses = try JSONDecoder().decode([HostStatusDTO].self, from: Fixtures.data("hotspot-host"))
        let configs = try JSONDecoder().decode([HostConfigDTO].self, from: Fixtures.data("rc-ip-hotspot-host"))

        let devices = mergeDevices(statuses: statuses, configs: configs)
        #expect(devices.count == statuses.count)

        let byMAC = Dictionary(uniqueKeysWithValues: devices.map { ($0.mac, $0) })

        // a4:c3:65:12:34:8f — online, explicit Policy0.
        let laptop = try #require(byMAC["a4:c3:65:12:34:8f"])
        #expect(laptop.online)
        #expect(laptop.policyID == "Policy0")
        #expect(laptop.ip == "192.168.1.42")

        // c2:1b:2c:3d:4e:53 (the TV) — present in status but has no rc-config
        // entry at all -> default policy.
        let tv = try #require(byMAC["c2:1b:2c:3d:4e:53"])
        #expect(tv.policyID == Policy.defaultID)

        // 5c:1b:2c:3d:4e:52 — offline, has an rc entry but no policy field
        // (permit only) -> also the default policy, and the name/IP fallback
        // case: name == mac, ip == "0.0.0.0".
        let offline = try #require(byMAC["5c:1b:2c:3d:4e:52"])
        #expect(!offline.online)
        #expect(offline.policyID == Policy.defaultID)
        #expect(offline.ip == "0.0.0.0")
        #expect(offline.name == offline.mac)
    }

    // MARK: - Offline-host display fallback (docs/api-notes.md §2, ТЗ §7)

    @Test
    func displayNameFallsBackToHostnameWhenNameEqualsMAC() {
        let device = Device(mac: "0a:1b:2c:3d:4e:51", name: "0a:1b:2c:3d:4e:51", hostname: "", ip: "0.0.0.0", online: false, policyID: "default")
        #expect(device.displayName == "Unknown device")
        #expect(device.displayIP == nil)
    }

    @Test
    func displayNameUsesHostnameWhenAvailable() {
        let device = Device(mac: "0a:1b:2c:3d:4e:51", name: "0a:1b:2c:3d:4e:51", hostname: "some-host", ip: "0.0.0.0", online: false, policyID: "default")
        #expect(device.displayName == "some-host")
    }

    @Test
    func displayNamePassesThroughARealName() {
        let device = Device(mac: "a4:c3:65:12:34:8f", name: "Ilya-Laptop", hostname: "MacBook-Pro", ip: "192.168.1.42", online: true, policyID: "Policy0")
        #expect(device.displayName == "Ilya-Laptop")
        #expect(device.displayIP == "192.168.1.42")
    }

    // MARK: - Policy list

    @Test
    func buildPolicyListUsesDescriptionNotSuffix() throws {
        let raw = try JSONDecoder().decode([String: PolicyEntryDTO].self, from: Fixtures.data("rc-ip-policy"))
        let policies = buildPolicyList(raw)

        #expect(policies.first == Policy.defaultPolicy)
        #expect(policies.count == raw.count + 1)

        let byID = Dictionary(uniqueKeysWithValues: policies.map { ($0.id, $0) })
        #expect(byID["Policy0"]?.name == "With VPN")
        #expect(byID["Policy1"]?.name == "ru_vpn")
        #expect(byID["Policy2"]?.name == "No VPN")
    }

    // MARK: - Write command shape

    @Test
    func setPolicyCommandsSetsExplicitPolicy() throws {
        let commands = setPolicyCommands(mac: "A4:C3:65:12:34:8F", policyID: "Policy2")
        #expect(commands.count == 2)

        let host = try #require(((commands[0]["ip"] as? [String: Any])?["hotspot"] as? [String: Any])?["host"] as? [String: Any])
        #expect(host["mac"] as? String == "a4:c3:65:12:34:8f")
        #expect(host["permit"] as? Bool == true)
        #expect(host["policy"] as? String == "Policy2")

        let save = try #require(((commands[1]["system"] as? [String: Any])?["configuration"] as? [String: Any])?["save"] as? [String: Any])
        #expect(save.isEmpty)
    }

    @Test
    func setPolicyCommandsResetsToDefault() throws {
        let commands = setPolicyCommands(mac: "a4:c3:65:12:34:8f", policyID: Policy.defaultID)
        let host = try #require(((commands[0]["ip"] as? [String: Any])?["hotspot"] as? [String: Any])?["host"] as? [String: Any])
        let policyValue = try #require(host["policy"] as? [String: Any])
        #expect(policyValue["no"] as? Bool == true)
    }

    @Test
    func setNameCommandsSetsNameOnKnownHost() throws {
        let commands = setNameCommands(mac: "A4:C3:65:12:34:8F", name: "Ilya's Phone")
        #expect(commands.count == 2)

        let host = try #require((commands[0]["known"] as? [String: Any])?["host"] as? [String: Any])
        #expect(host["mac"] as? String == "a4:c3:65:12:34:8f")
        #expect(host["name"] as? String == "Ilya's Phone")

        let save = try #require(((commands[1]["system"] as? [String: Any])?["configuration"] as? [String: Any])?["save"] as? [String: Any])
        #expect(save.isEmpty)
    }

    // MARK: - Write response parsing

    @Test
    func checkRCIErrorsAcceptsSuccessResponse() throws {
        try checkRCIErrors(Fixtures.data("write-response-success"))
    }

    @Test
    func checkRCIErrorsRejectsErrorResponseEvenAtHTTP200() {
        #expect(throws: KeeneticError.self) {
            try checkRCIErrors(Fixtures.data("write-response-error"))
        }
    }
}
