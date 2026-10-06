import Foundation
import Observation

/// Persists the set of starred device MACs on this device.
///
/// The Go/web version shares one favorites list across every browser via a
/// server-side JSON file (web/internal/favorites/store.go), because it has a
/// backend to hold that shared state. The iOS app talks directly to the
/// router with no backend of its own, so there's nothing to share favorites
/// across — they're local to this device, in `UserDefaults`.
@MainActor
@Observable
public final class FavoritesStore {
    private static let key = "favorites.macs"

    private let defaults: UserDefaults
    private var macs: Set<String>

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.macs = Set((defaults.stringArray(forKey: Self.key) ?? []).map(normalizeMAC))
    }

    public func contains(_ mac: String) -> Bool {
        macs.contains(normalizeMAC(mac))
    }

    /// Idempotent: favoriting an already-favorited MAC (or unfavoriting one
    /// that isn't) is a no-op beyond the redundant write.
    public func setFavorite(_ favorite: Bool, for mac: String) {
        let normalized = normalizeMAC(mac)
        if favorite {
            macs.insert(normalized)
        } else {
            macs.remove(normalized)
        }
        persist()
    }

    public func toggle(_ mac: String) {
        setFavorite(!contains(mac), for: mac)
    }

    private func persist() {
        defaults.set(macs.sorted(), forKey: Self.key)
    }
}
