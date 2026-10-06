import KeeneticKit
import SwiftUI

struct SettingsView: View {
    let settings: Settings
    let onSaved: () -> Void

    @State private var host: String
    @State private var login: String
    @State private var password: String
    @State private var testState: TestState = .idle
    @State private var saveError: String?

    private enum TestState: Equatable {
        case idle
        case testing
        case success
        case failure(String)
    }

    init(settings: Settings, onSaved: @escaping () -> Void) {
        self.settings = settings
        self.onSaved = onSaved
        _host = State(initialValue: settings.host)
        _login = State(initialValue: settings.login)
        _password = State(initialValue: settings.password)
    }

    var body: some View {
        Form {
            Section {
                TextField("http://192.168.1.1", text: $host)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Login", text: $login)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Password", text: $password)
            } header: {
                Text("Router")
            } footer: {
                Text("The password is stored in the Keychain, never in app settings.")
            }

            Section {
                Button("Test Connection") {
                    Task { await testConnection() }
                }
                .disabled(!canTest || testState == .testing)

                switch testState {
                case .idle:
                    EmptyView()
                case .testing:
                    Label("Checking…", systemImage: "ellipsis.circle")
                        .foregroundStyle(.secondary)
                case .success:
                    Label("Connected", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                case .failure(let message):
                    Label(message, systemImage: "xmark.octagon.fill")
                        .foregroundStyle(.red)
                }
            }

            Section {
                Button("Reset", role: .destructive) {
                    settings.reset()
                    host = settings.host
                    login = settings.login
                    password = settings.password
                    testState = .idle
                }
            }
        }
        .navigationTitle("Settings")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    do {
                        // Write the password first: if the Keychain write
                        // fails, host/login (UserDefaults, effectively
                        // infallible) are left untouched too, so the form
                        // still reflects what's actually persisted.
                        try settings.setPassword(password)
                        settings.host = host
                        settings.login = login
                        onSaved()
                    } catch {
                        saveError = error.localizedDescription
                    }
                }
                .disabled(!canSave)
            }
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

    private var canSave: Bool {
        !host.isEmpty && !login.isEmpty && !password.isEmpty && URL(string: host) != nil
    }

    private var canTest: Bool {
        !host.isEmpty && !login.isEmpty && !password.isEmpty && URL(string: host) != nil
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

#Preview {
    NavigationStack {
        SettingsView(settings: Settings(), onSaved: {})
    }
}
