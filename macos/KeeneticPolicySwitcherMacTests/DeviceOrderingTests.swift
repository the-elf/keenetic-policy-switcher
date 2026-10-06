import KeeneticKit
import Testing

// DeviceOrdering.swift is compiled into this bundle directly (see
// project.yml): no app host, no NSApplication (§11.2).

private func device(_ mac: String, _ name: String, online: Bool) -> Device {
    Device(mac: mac, name: name, hostname: "", ip: online ? "192.168.1.10" : "0.0.0.0", online: online, policyID: "default")
}

@Suite struct DeviceOrderingTests {
    @Test func ordersFavoritesOnlineFirstThenOnlineThenRest() {
        // Input is name-sorted, as the core delivers it.
        let devices = [
            device("m1", "Apple TV", online: false),   // offline, not favorite
            device("m2", "Camera", online: true),      // online
            device("m3", "Laptop", online: false),     // offline favorite
            device("m4", "Phone", online: true),       // online favorite
            device("m5", "Printer", online: true),     // online
            device("m6", "Speaker", online: false),    // offline
        ]
        let ordered = DeviceOrdering.settingsOrder(devices, favoriteMACs: ["m3", "m4"])
        // Favorites first, online ahead of offline inside them, then the
        // remaining online devices, then the rest.
        #expect(ordered.map(\.mac) == ["m4", "m3", "m2", "m5", "m1", "m6"])
    }

    @Test func noFavoritesKeepsOnlineBeforeOffline() {
        let devices = [device("a", "A", online: false), device("b", "B", online: true)]
        #expect(DeviceOrdering.settingsOrder(devices, favoriteMACs: []).map(\.mac) == ["b", "a"])
    }

    @Test func offlineFavoriteSinksBelowOnlineFavorite() {
        // The owner's rule: being online outranks being offline even among
        // favorites, so a starred-but-offline host never sits on top.
        let devices = [
            device("off", "A offline favorite", online: false),
            device("on", "Z online favorite", online: true),
        ]
        #expect(DeviceOrdering.settingsOrder(devices, favoriteMACs: ["off", "on"]).map(\.mac) == ["on", "off"])
    }

    @Test func emptyInput() {
        #expect(DeviceOrdering.settingsOrder([], favoriteMACs: ["x"]).isEmpty)
    }
}
