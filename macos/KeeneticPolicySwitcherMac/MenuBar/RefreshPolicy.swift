import Foundation
import KeeneticKit

/// §9: the one place the cache TTL is defined. The menu (`menuWillOpen`) and
/// the Devices tab both go through `loadIfStale()`, so there is exactly one
/// rule. No background polling exists anywhere else.
enum RefreshPolicy {
    /// Age after which the last successful load is considered stale.
    static let cacheTTL: TimeInterval = 10
}

extension DeviceListViewModel {
    /// True when nothing has loaded yet or the last successful load is older
    /// than `RefreshPolicy.cacheTTL`. Failed loads don't move
    /// `lastLoadedAt`, so a failing router is retried on every open.
    var isStale: Bool {
        guard let lastLoadedAt else { return true }
        return Date().timeIntervalSince(lastLoadedAt) > RefreshPolicy.cacheTTL
    }

    /// TTL-gated `load()` (§9). Concurrent calls coalesce in the core.
    func loadIfStale() async {
        guard isStale else { return }
        await load()
    }
}
