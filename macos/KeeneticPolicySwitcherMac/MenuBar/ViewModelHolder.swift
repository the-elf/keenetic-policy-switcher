import KeeneticKit
import Observation

/// Box for the one shared `DeviceListViewModel` (§8.3). Credentials changes
/// replace the view model (§8.2), so the settings window can't capture the
/// instance directly: it observes this holder instead and follows the swap,
/// while `MenuBarController` remains the only writer.
@MainActor
@Observable
final class ViewModelHolder {
    var current: DeviceListViewModel?
}
