import Foundation
import KeeneticKit

/// Pure function from plain values to `MenuModel` (§10, §11.2): every
/// decision about *which* items the menu has lives here and nowhere else.
/// Deliberately takes values rather than the view model or `FavoritesStore`
/// so tests need no app, no UserDefaults and no actor.
enum MenuModelBuilder {
    typealias LoadState = DeviceListViewModel.LoadState

    /// - Parameters:
    ///   - favoriteMACs: MACs of favorited devices, already normalized by the
    ///     core (the controller derives them from `viewModel.favoriteDevices`).
    ///   - hasCredentials: `Settings.hasCredentials`; wins over `loadState`.
    static func build(
        devices: [Device],
        policies: [Policy],
        loadState: LoadState,
        updatingMACs: Set<String>,
        favoriteMACs: Set<String>,
        hasCredentials: Bool
    ) -> MenuModel {
        var entries: [MenuModel.Entry] = []

        if !hasCredentials {
            entries += [.label("Router not configured"), .action(.openSettings)]
        } else {
            switch loadState {
            case .idle, .loading:
                if devices.isEmpty {
                    entries.append(.label("Loading…"))
                } else {
                    entries += deviceSection(devices, policies, updatingMACs, favoriteMACs)
                    entries.append(.label("Updating…"))
                }
            case .loaded:
                entries += deviceSection(devices, policies, updatingMACs, favoriteMACs)
            case .routerUnreachable(let message):
                if devices.isEmpty {
                    entries += [
                        .label("Router unavailable"),
                        .label(withLocalNetworkHint(message), style: .errorDetail),
                        .action(.tryAgain),
                    ]
                } else {
                    entries += deviceSection(devices, policies, updatingMACs, favoriteMACs)
                    entries.append(.label("Router unavailable — showing last known state"))
                }
            case .authenticationFailed:
                // §7.3: stale data is not worth showing next to a rejected
                // login; the way out is the credentials.
                entries += [.label("Check your credentials"), .action(.openSettings)]
            }
        }

        // §7.3: Refresh, Settings… and Quit are present in every state.
        entries += [
            .separator,
            .action(.refresh),
            .action(.settings),
            .separator,
            .action(.quit),
        ]
        return MenuModel(entries: entries)
    }

    /// §6.3, §13, §15.3: a denied Local Network permission looks exactly like
    /// an unreachable router, so the detail row points at both. Done here, not
    /// in the shared core, because the wording is macOS-specific (iOS shares
    /// the core). Not duplicated if the message already carries the hint.
    static func withLocalNetworkHint(_ message: String) -> String {
        guard !message.localizedCaseInsensitiveContains("Local Network") else { return message }
        var base = message.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix(".") { base.removeLast() }
        let hint = "check the connection and Local Network access."
        return base.isEmpty ? hint.prefix(1).uppercased() + hint.dropFirst() : "\(base) — \(hint)"
    }

    /// §7.2: favorites on top, the rest behind `Other devices (N)`; with no
    /// favorites at all, a flat list of everything.
    private static func deviceSection(
        _ devices: [Device],
        _ policies: [Policy],
        _ updatingMACs: Set<String>,
        _ favoriteMACs: Set<String>
    ) -> [MenuModel.Entry] {
        guard !devices.isEmpty else { return [.label("No devices")] }

        // The core already prepends `Default`; guard anyway so a device
        // submenu can never lack it (§7.2).
        let allPolicies = policies.contains { $0.id == Policy.defaultID }
            ? policies
            : [Policy.defaultPolicy] + policies

        func entry(_ device: Device) -> MenuModel.DeviceEntry {
            let switching = updatingMACs.contains(device.mac)
            // Strictly the router's name for the policy (§15.2); the raw id
            // is only a fallback for a policy missing from the list.
            let policyName = allPolicies.first { $0.id == device.policyID }?.name ?? device.policyID
            let subtitle: String
            if switching {
                subtitle = "Switching to \(policyName)…"
            } else if !device.online {
                subtitle = "\(policyName) · Offline"
            } else {
                subtitle = policyName
            }
            return MenuModel.DeviceEntry(
                mac: device.mac,
                title: device.displayName,
                subtitle: subtitle,
                isSwitching: switching,
                policies: allPolicies.map {
                    MenuModel.PolicyEntry(
                        id: $0.id,
                        title: $0.name,
                        isCurrent: $0.id == device.policyID,
                        isEnabled: !switching
                    )
                }
            )
        }

        // Owner's change to §7.2: inside both the favorites and the
        // `Other devices` submenu, reachable hosts come first (see
        // `DeviceOrdering`). The grouping itself is unchanged.
        let favorites = DeviceOrdering.onlineFirst(devices.filter { favoriteMACs.contains($0.mac) })
        if favorites.isEmpty {
            return DeviceOrdering.onlineFirst(devices).map { .device(entry($0)) }
        }
        var section: [MenuModel.Entry] = favorites.map { .device(entry($0)) }
        let others = DeviceOrdering.onlineFirst(devices.filter { !favoriteMACs.contains($0.mac) })
        if !others.isEmpty {
            section.append(.separator)
            section.append(.submenu(title: "Other devices (\(others.count))", devices: others.map(entry)))
        }
        return section
    }
}
