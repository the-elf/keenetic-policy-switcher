import Foundation
import Observation

@MainActor
@Observable
public final class DeviceListViewModel {
    public enum LoadState: Equatable {
        case idle
        case loading
        case loaded
        /// Network/protocol failure — the router didn't answer (or answered
        /// something unusable). The payload is the user-facing message.
        case routerUnreachable(String)
        /// The router was reached but rejected the login
        /// (`KeeneticError.authenticationFailed`). A separate case, not a
        /// message to string-match, so each UI can send the user to the
        /// credentials instead of suggesting a retry.
        case authenticationFailed(String)
    }

    public private(set) var devices: [Device] = []
    public private(set) var policies: [Policy] = []
    public private(set) var loadState: LoadState = .idle
    public private(set) var updatingMACs: Set<String> = []
    public var alertMessage: String?
    /// When the last *successful* `load()` finished; failures leave it
    /// untouched. Lets a UI decide whether cached data is fresh enough to
    /// skip a reload.
    public private(set) var lastLoadedAt: Date?

    private let client: KeeneticClientProtocol
    private let favorites: FavoritesStore
    /// The in-flight `load()`, if any — concurrent callers join it instead
    /// of each hitting the router.
    private var loadTask: Task<Void, Never>?

    public init(client: KeeneticClientProtocol, favorites: FavoritesStore) {
        self.client = client
        self.favorites = favorites
    }

    /// Favorited devices first, in the order `devices` already has them
    /// (both lists are sorted by name — see `mergeDevices`).
    public var favoriteDevices: [Device] {
        devices.filter { favorites.contains($0.mac) }
    }

    /// Everything not favorited — shown collapsed behind a disclosure when
    /// there's at least one favorite, same as the web UI's "Other devices".
    public var otherDevices: [Device] {
        devices.filter { !favorites.contains($0.mac) }
    }

    public func isFavorite(_ device: Device) -> Bool {
        favorites.contains(device.mac)
    }

    public func toggleFavorite(_ device: Device) {
        favorites.toggle(device.mac)
    }

    /// Fetches devices and policies in parallel. On failure (router
    /// unreachable, auth failure, ...) leaves any previously-loaded list in
    /// place and surfaces the error via `loadState`.
    ///
    /// Concurrent calls coalesce: while a load is in flight, further calls
    /// just wait for it rather than issuing a second set of requests. The
    /// request runs in its own unstructured `Task`, so cancelling one
    /// caller (e.g. a dismissed pull-to-refresh) doesn't abort the load the
    /// other callers are waiting on.
    public func load() async {
        if let loadTask {
            await loadTask.value
            return
        }
        let task = Task { [self] in
            await performLoad()
            loadTask = nil
        }
        loadTask = task
        await task.value
    }

    private func performLoad() async {
        loadState = .loading
        do {
            async let devicesResult = client.listDevices()
            async let policiesResult = client.listPolicies()
            let (fetchedDevices, fetchedPolicies) = try await (devicesResult, policiesResult)
            devices = fetchedDevices
            policies = fetchedPolicies
            lastLoadedAt = Date()
            loadState = .loaded
        } catch KeeneticError.authenticationFailed {
            loadState = .authenticationFailed(KeeneticError.authenticationFailed.localizedDescription)
        } catch {
            loadState = .routerUnreachable(error.localizedDescription)
        }
    }

    /// Optimistically applies the new policy to the row, then confirms it
    /// with the router; on failure, rolls the row back and surfaces an alert.
    public func setPolicy(mac: String, policyID: String) async {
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
    public func renameDevice(mac: String, name: String) async {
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
