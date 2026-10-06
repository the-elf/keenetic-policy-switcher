import AppKit
import KeeneticKit
import SwiftUI

// `Settings` is ambiguous with SwiftUI.Settings (the scene), so the router
// settings are always spelled `KeeneticKit.Settings` in files importing both.

/// Hosts the SwiftUI settings in a plain `NSWindow` (§8.1). One instance is
/// owned by `MenuBarController`, which makes the window single-instance: a
/// second "Settings…" just re-activates this one.
@MainActor
final class SettingsWindowController: NSWindowController {
    init(settings: KeeneticKit.Settings, holder: ViewModelHolder, onCredentialsChanged: @escaping () -> Void) {
        let root = SettingsRootView(settings: settings, holder: holder, onCredentialsChanged: onCredentialsChanged)
        let window = NSWindow(contentViewController: NSHostingController(rootView: root))
        window.title = "Settings"
        // Not resizable: the tab content dictates the size (§15.4).
        window.styleMask = [.titled, .closable]
        // The controller outlives the window; closing just hides it.
        window.isReleasedWhenClosed = false
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show() {
        guard let window else { return }
        if !window.isVisible { window.center() }
        // An LSUIElement app is never frontmost by itself, so activate first
        // or the window opens behind whatever the user was working in.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}
