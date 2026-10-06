import SwiftUI

/// §3.1: the app is a SwiftUI `App`, but the menu lives in AppKit
/// (`NSStatusItem`), so the only scene is an empty `Settings {}`. There is
/// deliberately no `WindowGroup` — nothing may appear on screen at launch
/// but the status item (§6.1). The real settings window is opened by
/// `SettingsWindowController`, because an `LSUIElement` app has no main
/// menu and the `Settings` scene can't be opened without a private selector.
@main
struct KeeneticPolicySwitcherMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {}
    }
}
