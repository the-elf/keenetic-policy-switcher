import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    // Strong reference: the status item disappears when its owner deallocates.
    private var menuBarController: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBarController = MenuBarController()
    }
}
