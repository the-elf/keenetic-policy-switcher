import KeeneticKit
import SwiftUI

// `Settings` is ambiguous with SwiftUI.Settings (the scene), so the router
// settings are always spelled `KeeneticKit.Settings` in files importing both.

/// §8.1 / §15.4: native settings-style tabs, Router and Devices.
struct SettingsRootView: View {
    let settings: KeeneticKit.Settings
    /// Follows credential-change rebuilds of the shared view model (§8.3).
    let holder: ViewModelHolder
    let onCredentialsChanged: () -> Void

    var body: some View {
        TabView {
            RouterSettingsView(settings: settings, onCredentialsChanged: onCredentialsChanged)
                .tabItem { Label("Router", systemImage: "network") }
            DevicesSettingsView(viewModel: holder.current)
                .tabItem { Label("Devices", systemImage: "list.bullet") }
        }
        .scenePadding()
        // §8.3/§7.4: one alert for the shared `alertMessage`, here at the root
        // so it also fires while the Router tab is selected. The menu's
        // NSAlert stands down while this window is visible.
        .alert("Something went wrong", isPresented: Binding(
            get: { holder.current?.alertMessage != nil },
            set: { if !$0 { holder.current?.alertMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(holder.current?.alertMessage ?? "")
        }
    }
}
