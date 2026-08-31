import Foundation
import Testing
@testable import KeeneticPolicySwitcher

@MainActor
struct FavoritesStoreTests {
    /// A fresh, isolated `UserDefaults` suite per test so parallel tests
    /// (and repeated runs) never see each other's state.
    private func makeDefaults() -> UserDefaults {
        let suiteName = "FavoritesStoreTests.\(UUID().uuidString)"
        return UserDefaults(suiteName: suiteName)!
    }

    @Test
    func newStoreHasNoFavorites() {
        let store = FavoritesStore(defaults: makeDefaults())
        #expect(!store.contains("a4:c3:65:12:34:8f"))
    }

    @Test
    func setFavoriteIsIdempotent() {
        let store = FavoritesStore(defaults: makeDefaults())
        store.setFavorite(true, for: "a4:c3:65:12:34:8f")
        store.setFavorite(true, for: "a4:c3:65:12:34:8f")
        #expect(store.contains("a4:c3:65:12:34:8f"))

        store.setFavorite(false, for: "a4:c3:65:12:34:8f")
        store.setFavorite(false, for: "a4:c3:65:12:34:8f")
        #expect(!store.contains("a4:c3:65:12:34:8f"))
    }

    @Test
    func toggleFlipsState() {
        let store = FavoritesStore(defaults: makeDefaults())
        #expect(!store.contains("a4:c3:65:12:34:8f"))

        store.toggle("a4:c3:65:12:34:8f")
        #expect(store.contains("a4:c3:65:12:34:8f"))

        store.toggle("a4:c3:65:12:34:8f")
        #expect(!store.contains("a4:c3:65:12:34:8f"))
    }

    @Test
    func matchingIsCaseAndSeparatorInsensitive() {
        let store = FavoritesStore(defaults: makeDefaults())
        store.setFavorite(true, for: "A4-C3-65-12-34-8F")
        #expect(store.contains("a4:c3:65:12:34:8f"))
    }

    @Test
    func persistsAcrossStoreInstancesSharingDefaults() {
        let defaults = makeDefaults()
        FavoritesStore(defaults: defaults).setFavorite(true, for: "a4:c3:65:12:34:8f")

        let reloaded = FavoritesStore(defaults: defaults)
        #expect(reloaded.contains("a4:c3:65:12:34:8f"))
    }
}
