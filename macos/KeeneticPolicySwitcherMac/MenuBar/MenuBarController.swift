import AppKit
import KeeneticKit

/// Owns the status item and everything long-lived behind it: `Settings`,
/// `FavoritesStore`, and the current `KeeneticClient` + `DeviceListViewModel`.
/// The menu (AppKit) and the settings window (SwiftUI) share these instances
/// so a change on one side shows up on the other (§8.3).
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let settings = KeeneticKit.Settings()
    private let favorites = FavoritesStore()
    /// Observable box shared with the settings window so the Devices tab
    /// always sees the current view model, including after a credentials
    /// change replaced it (§8.3).
    private let holder = ViewModelHolder()
    var viewModel: DeviceListViewModel? { holder.current }

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private lazy var settingsWindowController = SettingsWindowController(
        settings: settings,
        holder: holder,
        onCredentialsChanged: { [weak self] in self?.rebuildClient() }
    )
    private lazy var renderer = MenuRenderer(
        onAction: { [weak self] in self?.perform($0) },
        onSelectPolicy: { [weak self] mac, policyID in self?.selectPolicy(mac: mac, policyID: policyID) }
    )
    /// What is currently rendered; lets us skip no-op rebuilds so an open
    /// menu (and its open submenu) isn't torn down for nothing.
    private var renderedModel: MenuModel?
    /// Cached `Settings.hasCredentials`. That property reads the Keychain, and
    /// the menu is rebuilt on every observed change and every open — §9 says
    /// it must never block. Credentials only change via `rebuildClient()`
    /// (launch, Save, Reset), which is the only place this is refreshed.
    private var hasCredentials = false

    override init() {
        super.init()
        // §15.1: template SF Symbol so Light/Dark and menu bar highlight work
        // without any custom asset.
        let image = NSImage(
            systemSymbolName: "shield.lefthalf.filled",
            accessibilityDescription: "Policy Switcher"
        )
        image?.isTemplate = true
        statusItem.button?.image = image

        menu.delegate = self
        // We build items ourselves and set their isEnabled explicitly.
        menu.autoenablesItems = false
        statusItem.menu = menu

        rebuildClient()
    }

    // MARK: - Client lifecycle

    /// macOS counterpart of iOS `RootView.rebuildClient()`: called at launch
    /// and after every Save/Reset in the Router tab, so new credentials apply
    /// without restarting the app (§8.2). Incomplete credentials drop the
    /// view model, which puts the menu back into "Router not configured".
    func rebuildClient() {
        hasCredentials = settings.hasCredentials
        if hasCredentials, let url = URL(string: settings.host) {
            let client = KeeneticClient(baseURL: url, login: settings.login, password: settings.password)
            let model = DeviceListViewModel(client: client, favorites: favorites)
            holder.current = model
            observe(model)
            // A fresh view model has no data yet; read the router right away
            // rather than waiting for the next menu open.
            Task { await model.load() }
        } else {
            holder.current = nil
        }
        rebuildMenu()
        updateIcon()
    }

    /// Re-renders the menu and icon whenever anything the menu shows
    /// changes — a load finishing, a write starting or ending, a star
    /// toggled in the Devices tab. This is what updates an *open* menu in
    /// place (§9) and shows a switched policy straight from view-model state
    /// without another request (§7.4). It is not polling: it only reacts to
    /// state changes and never touches the network.
    private func observe(_ model: DeviceListViewModel) {
        withObservationTracking {
            _ = model.devices
            _ = model.policies
            _ = model.loadState
            _ = model.updatingMACs
            _ = model.alertMessage
            _ = model.favoriteDevices
        } onChange: { [weak self] in
            // Fires before the change lands; hop so we read the new state.
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard self.viewModel === model else {
                    // Superseded by a credentials change (Save/Reset) while a
                    // write may still be in flight. Its menu state is gone, so
                    // it must never touch the menu or icon, but a failure must
                    // not vanish silently (§7.4). The first change after the
                    // supersede need not be that failure (e.g. a `load()`
                    // finishing), so keep observing until no write is left
                    // that could still fail. `updatingMACs` is emptied in the
                    // same synchronous step that sets `alertMessage`, so once
                    // it is empty, the alert surfaced below is the last one
                    // this model can produce; stopping then releases the model.
                    // Re-arm before the modal alert, as for the current model.
                    if !model.updatingMACs.isEmpty { self.observe(model) }
                    self.presentAlertIfNeeded(for: model)
                    return
                }
                self.rebuildMenu()
                self.updateIcon()
                // Re-arm before any modal alert, which blocks this task.
                self.observe(model)
                self.presentAlertIfNeeded(for: model)
            }
        }
    }

    /// §15.1: muted when not configured, or when the last load failed and
    /// there is nothing to show.
    private func updateIcon() {
        guard hasCredentials, let viewModel else {
            statusItem.button?.appearsDisabled = true
            return
        }
        switch viewModel.loadState {
        case .routerUnreachable, .authenticationFailed:
            statusItem.button?.appearsDisabled = viewModel.devices.isEmpty
        case .idle, .loading, .loaded:
            statusItem.button?.appearsDisabled = false
        }
    }

    // MARK: - Menu

    func menuWillOpen(_ menu: NSMenu) {
        // §9: open instantly from cached state; if it is older than the TTL,
        // refresh in the background. `observe` swaps the `Updating…` row in
        // and then the fresh data, in place. Never awaited here — the menu
        // must not block on the network.
        rebuildMenu()
        guard let viewModel, viewModel.isStale else { return }
        Task { await viewModel.loadIfStale() }
    }

    /// The single place the menu body is built: pure builder, dumb renderer.
    private func rebuildMenu() {
        let model = MenuModelBuilder.build(
            devices: viewModel?.devices ?? [],
            policies: viewModel?.policies ?? [],
            loadState: viewModel?.loadState ?? .idle,
            updatingMACs: viewModel?.updatingMACs ?? [],
            favoriteMACs: Set(viewModel?.favoriteDevices.map(\.mac) ?? []),
            hasCredentials: hasCredentials && viewModel != nil
        )
        guard model != renderedModel else { return }
        renderedModel = model
        renderer.render(model, into: menu)
    }

    // MARK: - Actions

    private func perform(_ action: MenuModel.Action) {
        switch action {
        case .refresh, .tryAgain:
            // Forced load: ignores the TTL (§9).
            guard let viewModel else { return }
            Task { await viewModel.load() }
        case .openSettings, .settings:
            settingsWindowController.show()
            // §9: the Devices tab loads by the same TTL rule.
            if let viewModel { Task { await viewModel.loadIfStale() } }
        case .quit:
            // §6.6: the only way out of an LSUIElement app.
            NSApplication.shared.terminate(nil)
        }
    }

    /// §7.4: the write-in-flight guard. The builder already disables the
    /// items; this covers anything that slips through.
    private func selectPolicy(mac: String, policyID: String) {
        guard let viewModel, !viewModel.updatingMACs.contains(mac) else { return }
        Task { await viewModel.setPolicy(mac: mac, policyID: policyID) }
    }

    /// §7.4 decision (documented in macos/README.md): a failed write shows a
    /// standard `NSAlert`. While the settings window is key its own `.alert`
    /// (bound to the same `alertMessage`) handles it, so only one shows.
    private func presentAlertIfNeeded(for model: DeviceListViewModel) {
        guard let message = model.alertMessage else { return }
        // Only defer to the SwiftUI `.alert` when the user would actually see
        // it: `isVisible` is also true for an occluded window or one of an
        // inactive LSUIElement app, which would swallow the error. The
        // window's alert is bound to the *current* model, so a superseded
        // model always gets the NSAlert.
        if model === viewModel, settingsWindowController.window?.isKeyWindow == true { return }
        model.alertMessage = nil
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Something went wrong"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        NSApp.activate()
        alert.runModal()
    }
}
