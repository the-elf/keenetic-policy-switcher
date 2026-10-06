import KeeneticKit
import SwiftUI

// `Settings` is ambiguous with SwiftUI.Settings (the scene), so the router
// settings are always spelled `KeeneticKit.Settings` in files importing both.

/// §8.2 / §15.4. Same save/test/reset logic as iOS `SettingsView`, on macOS
/// controls.
struct RouterSettingsView: View {
    let settings: KeeneticKit.Settings
    let onCredentialsChanged: () -> Void

    @State private var host: String
    @State private var login: String
    @State private var password: String
    @State private var testState: TestState = .idle
    @State private var saveError: String?
    @State private var confirmingReset = false

    private enum TestState: Equatable {
        case idle
        case testing
        case success
        case failure(String)
    }

    init(settings: KeeneticKit.Settings, onCredentialsChanged: @escaping () -> Void) {
        self.settings = settings
        self.onCredentialsChanged = onCredentialsChanged
        _host = State(initialValue: settings.host)
        _login = State(initialValue: settings.login)
        _password = State(initialValue: settings.password)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Form {
                TextField("Host", text: $host, prompt: Text("http://192.168.1.1"))
                    .autocorrectionDisabled()
                TextField("Login", text: $login)
                    .autocorrectionDisabled()
                SecureField("Password", text: $password)
            }
            .formStyle(.grouped)
            // A grouped Form is scroll-backed, so its height is flexible and
            // the TabView (whose window is sized from its content, §8.1)
            // squeezes it to whatever the fixed rows around it leave over,
            // which on first layout is almost nothing: the fields came up
            // clipped until a tab switch forced a fresh layout. Scrolling
            // off + fixed vertical size make the Form's height its content's.
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Test Connection") {
                    Task { await testConnection() }
                }
                .disabled(!isComplete || testState == .testing)
                testStatus
                Spacer()
                Button("Reset…", role: .destructive) { confirmingReset = true }
                Button("Save", action: save)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isComplete)
            }

            Text("The password is stored in the macOS Keychain, not in the app's settings. Changes apply immediately — no restart needed.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding()
        .frame(width: 520)
        .confirmationDialog(
            "Reset router settings?",
            isPresented: $confirmingReset,
            titleVisibility: .visible
        ) {
            Button("Reset", role: .destructive, action: reset)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears the host and login and deletes the password from the Keychain.")
        }
        .alert("Couldn't save", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "")
        }
    }

    @ViewBuilder
    private var testStatus: some View {
        switch testState {
        case .idle:
            EmptyView()
        case .testing:
            Text("Checking…").foregroundStyle(.secondary)
        case .success:
            Text("Connected").foregroundStyle(.green)
        case .failure(let message):
            Text(message).foregroundStyle(.red).lineLimit(2)
        }
    }

    private var isComplete: Bool {
        !host.isEmpty && !login.isEmpty && !password.isEmpty && URL(string: host) != nil
    }

    private func save() {
        do {
            // Password first: if the Keychain write fails, host/login
            // (UserDefaults) stay untouched so the form still reflects what
            // is actually persisted (§8.2).
            try settings.setPassword(password)
            settings.host = host
            settings.login = login
            onCredentialsChanged()
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func reset() {
        settings.reset()
        host = settings.host
        login = settings.login
        password = settings.password
        testState = .idle
        // Credentials are now incomplete: the menu must fall back to
        // "Router not configured".
        onCredentialsChanged()
    }

    private func testConnection() async {
        guard let url = URL(string: host) else {
            testState = .failure("Not a valid URL.")
            return
        }
        testState = .testing
        let client = KeeneticClient(baseURL: url, login: login, password: password)
        do {
            _ = try await client.listDevices()
            testState = .success
        } catch {
            testState = .failure(error.localizedDescription)
        }
    }
}
