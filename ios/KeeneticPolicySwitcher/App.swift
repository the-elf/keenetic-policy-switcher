import KeeneticKit
import SwiftUI

@main
struct KeeneticPolicySwitcherApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// Picks between the settings screen (first run, or credentials missing)
/// and the device list, and rebuilds the `KeeneticClient` whenever the
/// router settings change.
struct RootView: View {
    @State private var settings = Settings()
    @State private var favorites = FavoritesStore()
    @State private var viewModel: DeviceListViewModel?

    var body: some View {
        Group {
            if let viewModel {
                DeviceListView(viewModel: viewModel, settings: settings, onCredentialsChanged: rebuildClient)
            } else {
                NavigationStack {
                    SettingsView(settings: settings, onSaved: rebuildClient)
                }
            }
        }
        .onAppear(perform: rebuildClient)
    }

    private func rebuildClient() {
        guard settings.hasCredentials, let url = URL(string: settings.host) else {
            viewModel = nil
            return
        }
        let client = KeeneticClient(baseURL: url, login: settings.login, password: settings.password)
        viewModel = DeviceListViewModel(client: client, favorites: favorites)
    }
}
