import Foundation
import Observation

@MainActor
@Observable
final class DeviceListViewModel {
    enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        case routerUnreachable(String)
    }

    private(set) var devices: [Device] = []
    private(set) var policies: [Policy] = []
    private(set) var loadState: LoadState = .idle
    private(set) var updatingMACs: Set<String> = []
    var alertMessage: String?

    private let client: KeeneticClientProtocol
    private let favorites: FavoritesStore

    init(client: KeeneticClientProtocol, favorites: FavoritesStore) {
        self.client = client
        self.favorites = favorites
    }

    /// Favorited devices first, in the order `devices` already has them
    /// (both lists are sorted by name — see `mergeDevices`).
    var favoriteDevices: [Device] {
        devices.filter { favorites.contains($0.mac) }
    }

    /// Everything not favorited — shown collapsed behind a disclosure when
    /// there's at least one favorite, same as the web UI's "Other devices".
    var otherDevices: [Device] {
        devices.filter { !favorites.contains($0.mac) }
    }

    func isFavorite(_ device: Device) -> Bool {
        favorites.contains(device.mac)
    }

    func toggleFavorite(_ device: Device) {
        favorites.toggle(device.mac)
    }

    /// Fetches devices and policies in parallel. On failure (router
    /// unreachable, auth failure, ...) leaves any previously-loaded list in
    /// place and surfaces the error via `loadState`.
    func load() async {
        loadState = .loading
        do {
            async let devicesResult = client.listDevices()
            async let policiesResult = client.listPolicies()
            let (fetchedDevices, fetchedPolicies) = try await (devicesResult, policiesResult)
            devices = fetchedDevices
            policies = fetchedPolicies
            loadState = .loaded
        } catch {
            loadState = .routerUnreachable(error.localizedDescription)
        }
    }

    /// Optimistically applies the new policy to the row, then confirms it
    /// with the router; on failure, rolls the row back and surfaces an alert.
    func setPolicy(mac: String, policyID: String) async {
        guard let index = devices.firstIndex(where: { $0.mac == mac }) else { return }
        let previousPolicyID = devices[index].policyID
        guard previousPolicyID != policyID else { return }

        devices[index] = devices[index].withPolicyID(policyID)
        updatingMACs.insert(mac)

        do {
            try await client.setPolicy(mac: mac, policyID: policyID)
        } catch {
            if let currentIndex = devices.firstIndex(where: { $0.mac == mac }) {
                devices[currentIndex] = devices[currentIndex].withPolicyID(previousPolicyID)
            }
            alertMessage = error.localizedDescription
        }

        updatingMACs.remove(mac)
    }

    /// Optimistically applies the new (trimmed) name to the row, then
    /// confirms it with the router; on failure, rolls the row back and
    /// surfaces an alert. A blank name (after trimming) is rejected before
    /// any optimistic update or request — same rule the Go handler enforces.
    func renameDevice(mac: String, name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            alertMessage = KeeneticError.emptyName.localizedDescription
            return
        }
        guard let index = devices.firstIndex(where: { $0.mac == mac }) else { return }
        let previousName = devices[index].name
        guard previousName != trimmed else { return }

        devices[index] = devices[index].withName(trimmed)
        updatingMACs.insert(mac)

        do {
            try await client.setName(mac: mac, name: trimmed)
        } catch {
            if let currentIndex = devices.firstIndex(where: { $0.mac == mac }) {
                devices[currentIndex] = devices[currentIndex].withName(previousName)
            }
            alertMessage = error.localizedDescription
        }

        updatingMACs.remove(mac)
    }
}
