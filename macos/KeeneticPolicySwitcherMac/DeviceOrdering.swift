import KeeneticKit

/// Device row order, shared by the Devices settings tab and the menu bar
/// menu (owner's change to §7.2 and §8.3: online hosts come first, because
/// a device you can actually reach is the one you want to switch).
///
/// Lives in the macOS layer on purpose: the core's name sort is shared with
/// iOS, whose list must not change.
///
/// Pure over plain values (no AppKit/SwiftUI) so the test bundle, which is
/// not app-hosted (§11.2), can compile it directly.
enum DeviceOrdering {
    /// Stable partition into online-then-offline: within each group the
    /// input order is kept, so the core's name sort carries through.
    static func onlineFirst(_ devices: [Device]) -> [Device] {
        devices.filter(\.online) + devices.filter { !$0.online }
    }

    /// Devices tab order: favorites first, then the rest, each group sorted
    /// online-first — i.e. favorite-online, favorite-offline, online, offline.
    static func settingsOrder(_ devices: [Device], favoriteMACs: Set<String>) -> [Device] {
        let favorites = devices.filter { favoriteMACs.contains($0.mac) }
        let others = devices.filter { !favoriteMACs.contains($0.mac) }
        return onlineFirst(favorites) + onlineFirst(others)
    }
}
