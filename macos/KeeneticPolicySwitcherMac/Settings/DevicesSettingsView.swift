import KeeneticKit
import SwiftUI

/// §8.3 / §15.4: all devices in a grouped `Form` list, driven by the same
/// `DeviceListViewModel` the menu uses, so a star set here shows up in the
/// menu at once and a policy switched in the menu shows up here.
struct DevicesSettingsView: View {
    /// nil while the router isn't configured. `SettingsRootView` re-reads it
    /// from `ViewModelHolder`, so a rebuilt view model arrives here as a
    /// new value.
    let viewModel: DeviceListViewModel?

    var body: some View {
        Group {
            if let viewModel {
                DeviceList(viewModel: viewModel)
                    // Re-runs when the view model instance is replaced
                    // (credentials changed) and on first appearance: §9 TTL
                    // rule, not an unconditional load.
                    .task(id: ObjectIdentifier(viewModel)) { await viewModel.loadIfStale() }
            } else {
                ContentUnavailableView(
                    "Router not configured",
                    systemImage: "network.slash",
                    description: Text("Enter the router address and credentials in the Router tab.")
                )
            }
        }
        .frame(width: 560, height: 420)
    }
}

private struct DeviceList: View {
    @Bindable var viewModel: DeviceListViewModel

    var body: some View {
        content
            .toolbar {
                ToolbarItem {
                    Button {
                        // Explicit refresh ignores the TTL (§9).
                        Task { await viewModel.load() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Refresh")
                    .disabled(viewModel.loadState == .loading)
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.loadState {
        case .idle, .loading:
            if viewModel.devices.isEmpty {
                ProgressView("Loading…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                deviceList
            }
        case .loaded:
            deviceList
        case .routerUnreachable(let message):
            if viewModel.devices.isEmpty {
                unavailableView(message: message, title: "Router unreachable")
            } else {
                deviceList
            }
        case .authenticationFailed(let message):
            if viewModel.devices.isEmpty {
                unavailableView(message: message, title: "Authentication failed")
            } else {
                deviceList
            }
        }
    }

    private var deviceList: some View {
        VStack(spacing: 0) {
            Form {
                if let message = failureMessage {
                    Section {
                        Label(message, systemImage: "wifi.exclamationmark")
                            .foregroundStyle(.orange)
                    }
                }
                Section {
                    // Favorites, online, rest; name sort kept inside each group.
                    ForEach(DeviceOrdering.settingsOrder(
                        viewModel.devices,
                        favoriteMACs: Set(viewModel.favoriteDevices.map(\.mac))
                    )) { device in
                        DeviceSettingsRowView(
                            device: device,
                            policies: viewModel.policies,
                            isUpdating: viewModel.updatingMACs.contains(device.mac),
                            isFavorite: viewModel.isFavorite(device),
                            onPolicyChange: { policyID in
                                Task { await viewModel.setPolicy(mac: device.mac, policyID: policyID) }
                            },
                            onFavoriteToggle: { viewModel.toggleFavorite(device) },
                            onRename: { name in
                                Task { await viewModel.renameDevice(mac: device.mac, name: name) }
                            }
                        )
                    }
                }
            }
            .formStyle(.grouped)

            Text("Starred devices appear at the top level of the menu bar menu. Names and policies are written to the router; favorites stay on this Mac.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding([.horizontal, .bottom])
        }
    }

    private var failureMessage: String? {
        switch viewModel.loadState {
        case .routerUnreachable(let message), .authenticationFailed(let message): message
        case .idle, .loading, .loaded: nil
        }
    }

    private func unavailableView(message: String, title: LocalizedStringKey) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again") { Task { await viewModel.load() } }
        }
    }
}
