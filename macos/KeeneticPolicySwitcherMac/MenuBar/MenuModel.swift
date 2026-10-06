import Foundation

/// Plain-value description of the menu (§10). The builder produces it, the
/// renderer turns it into `NSMenu`; neither this file nor the builder may
/// import AppKit, so the menu logic is testable without `NSApplication`
/// (§11.2).
struct MenuModel: Equatable {
    var entries: [Entry]

    enum Entry: Equatable {
        /// Disabled, non-interactive row (`Loading…`, `Router unavailable`, ...).
        case label(String, style: LabelStyle = .plain)
        /// Enabled service/state action row.
        case action(Action)
        /// A device with its policy submenu (§7.2, §15.2).
        case device(DeviceEntry)
        /// `Other devices (N)` — a submenu of device entries (§7.2).
        case submenu(title: String, devices: [DeviceEntry])
        case separator
    }

    enum LabelStyle: Equatable {
        case plain
        /// Smaller secondary-colored error text (§15.3).
        case errorDetail
    }

    enum Action: Equatable {
        /// State row inviting the user to the settings (no shortcut).
        case openSettings
        /// The always-present `Settings…` service item (⌘,).
        case settings
        case refresh
        case tryAgain
        case quit

        var title: String {
            switch self {
            case .openSettings: "Open Settings…"
            case .settings: "Settings…"
            case .refresh: "Refresh"
            case .tryAgain: "Try Again"
            case .quit: "Quit"
            }
        }
    }

    struct DeviceEntry: Equatable {
        let mac: String
        /// Line 1 of the two-line item (§15.2).
        let title: String
        /// Line 2: policy, `<policy> · Offline`, or `Switching to <policy>…`.
        let subtitle: String
        /// True while a write for this MAC is in flight (§7.4).
        let isSwitching: Bool
        let policies: [PolicyEntry]
    }

    struct PolicyEntry: Equatable {
        let id: String
        let title: String
        /// Native checkmark (`state = .on`), exactly on the current policy.
        let isCurrent: Bool
        /// False while a write for the device is in flight (§7.4).
        let isEnabled: Bool
    }
}

extension MenuModel.Action {
    /// §7.5: ⌘R / ⌘, / ⌘Q on the service items (the default modifier is ⌘).
    var keyEquivalent: String {
        switch self {
        case .refresh: "r"
        case .settings: ","
        case .quit: "q"
        case .openSettings, .tryAgain: ""
        }
    }
}
