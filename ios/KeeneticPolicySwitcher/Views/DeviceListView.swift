import KeeneticKit
import SwiftUI

struct DeviceListView: View {
    @Bindable var viewModel: DeviceListViewModel
    let settings: Settings
    let onCredentialsChanged: () -> Void

    @State private var showSettings = false
    @State private var othersExpanded = false

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Devices")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            showSettings = true
                        } label: {
                            Image(systemName: "gearshape")
                        }
                    }
                }
                .sheet(isPresented: $showSettings) {
                    NavigationStack {
                        SettingsView(settings: settings, onSaved: {
                            onCredentialsChanged()
                            showSettings = false
                        })
                    }
                }
                .task { await viewModel.load() }
                .alert("Something went wrong", isPresented: Binding(
                    get: { viewModel.alertMessage != nil },
                    set: { if !$0 { viewModel.alertMessage = nil } }
                )) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(viewModel.alertMessage ?? "")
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
                unreachableView(message: message)
            } else {
                deviceList
            }
        case .authenticationFailed(let message):
            if viewModel.devices.isEmpty {
                unreachableView(message: message, title: "Authentication failed")
            } else {
                deviceList
            }
        }
    }

    private var deviceList: some View {
        List {
            if let message = failureMessage {
                Section {
                    Label(message, systemImage: "wifi.exclamationmark")
                        .foregroundStyle(.orange)
                }
            }

            // No favorites set yet: flat list, nothing to hide behind a
            // disclosure — same as the web UI on a fresh install.
            if viewModel.favoriteDevices.isEmpty {
                ForEach(viewModel.devices) { device in row(for: device) }
            } else {
                ForEach(viewModel.favoriteDevices) { device in row(for: device) }

                if !viewModel.otherDevices.isEmpty {
                    DisclosureGroup("Other devices (\(viewModel.otherDevices.count))", isExpanded: $othersExpanded) {
                        ForEach(viewModel.otherDevices) { device in row(for: device) }
                    }
                }
            }
        }
        .refreshable { await viewModel.load() }
    }

    private func row(for device: Device) -> some View {
        DeviceRowView(
            device: device,
            policies: viewModel.policies,
            isUpdating: viewModel.updatingMACs.contains(device.mac),
            isFavorite: viewModel.isFavorite(device),
            onPolicyChange: { newPolicyID in
                Task { await viewModel.setPolicy(mac: device.mac, policyID: newPolicyID) }
            },
            onFavoriteToggle: { viewModel.toggleFavorite(device) },
            onRename: { newName in
                Task { await viewModel.renameDevice(mac: device.mac, name: newName) }
            }
        )
    }

    /// The banner text for either failure state; nil while loading/loaded.
    private var failureMessage: String? {
        switch viewModel.loadState {
        case .routerUnreachable(let message), .authenticationFailed(let message): message
        case .idle, .loading, .loaded: nil
        }
    }

    private func unreachableView(message: String, title: LocalizedStringKey = "Router unreachable") -> some View {
        ContentUnavailableView {
            Label(title, systemImage: "wifi.exclamationmark")
        } description: {
            Text(message)
        } actions: {
            Button("Try Again") {
                Task { await viewModel.load() }
            }
        }
    }
}
