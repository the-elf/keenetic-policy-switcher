import Foundation
import Observation

/// Router connection settings. Host and login live in `UserDefaults`; the
/// password is Keychain-only (see `KeychainStore`) and never touches
/// `UserDefaults`.
@MainActor
@Observable
public final class Settings {
    private enum Keys {
        static let host = "router.host"
        static let login = "router.login"
    }

    /// Fixed Keychain account — this app manages exactly one router.
    private static let keychainAccount = "router"

    private let defaults: UserDefaults

    public var host: String {
        didSet { defaults.set(host, forKey: Keys.host) }
    }
    public var login: String {
        didSet { defaults.set(login, forKey: Keys.login) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.host = defaults.string(forKey: Keys.host) ?? "http://192.168.1.1"
        self.login = defaults.string(forKey: Keys.login) ?? ""
    }

    public var password: String {
        KeychainStore.readPassword(account: Self.keychainAccount) ?? ""
    }

    /// Throws on a Keychain write failure instead of silently discarding
    /// it — callers (see `SettingsView`) must surface that to the user
    /// rather than reporting "Saved" for a password that never persisted.
    public func setPassword(_ password: String) throws {
        if password.isEmpty {
            KeychainStore.deletePassword(account: Self.keychainAccount)
        } else {
            try KeychainStore.savePassword(password, account: Self.keychainAccount)
        }
    }

    public var hasCredentials: Bool {
        !host.isEmpty && !login.isEmpty && !password.isEmpty
    }

    /// Clears everything, including the Keychain-stored password.
    public func reset() {
        host = "http://192.168.1.1"
        login = ""
        KeychainStore.deletePassword(account: Self.keychainAccount)
    }
}
