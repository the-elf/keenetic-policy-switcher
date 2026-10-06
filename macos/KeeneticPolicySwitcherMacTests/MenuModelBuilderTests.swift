import KeeneticKit
import Testing

// MenuModel.swift and MenuModelBuilder.swift are compiled into this bundle
// directly (see project.yml), so no app host and no NSApplication is needed
// (§11.2).

private let mac1 = "aa:aa:aa:aa:aa:01"
private let mac2 = "aa:aa:aa:aa:aa:02"
private let mac3 = "aa:aa:aa:aa:aa:03"

private let policies = [
    Policy.defaultPolicy,
    Policy(id: "Policy0", name: "c vpn"),
    Policy(id: "Policy1", name: "без vpn"),
]

private func device(_ mac: String, _ name: String, online: Bool = true, policy: String = "default") -> Device {
    Device(mac: mac, name: name, hostname: "", ip: online ? "192.168.1.10" : "0.0.0.0", online: online, policyID: policy)
}

private let threeDevices = [
    device(mac1, "MacBook"),
    device(mac2, "Apple TV", policy: "Policy0"),
    device(mac3, "iPhone", online: false, policy: "Policy1"),
]

private func build(
    devices: [Device] = [],
    loadState: MenuModelBuilder.LoadState = .loaded,
    updating: Set<String> = [],
    favorites: Set<String> = [],
    hasCredentials: Bool = true
) -> MenuModel {
    MenuModelBuilder.build(
        devices: devices,
        policies: policies,
        loadState: loadState,
        updatingMACs: updating,
        favoriteMACs: favorites,
        hasCredentials: hasCredentials
    )
}

private extension MenuModel {
    var labels: [String] {
        entries.compactMap { if case .label(let text, _) = $0 { text } else { nil } }
    }
    var actions: [Action] {
        entries.compactMap { if case .action(let a) = $0 { a } else { nil } }
    }
    var topDevices: [DeviceEntry] {
        entries.compactMap { if case .device(let d) = $0 { d } else { nil } }
    }
    var submenus: [(title: String, devices: [DeviceEntry])] {
        entries.compactMap { if case .submenu(let t, let d) = $0 { (t, d) } else { nil } }
    }
}

@Suite struct MenuModelBuilderTests {
    @Test func notConfiguredShowsRouterNotConfiguredAndOpenSettings() {
        let model = build(devices: threeDevices, hasCredentials: false)
        #expect(model.labels == ["Router not configured"])
        #expect(model.actions.contains(.openSettings))
        #expect(model.topDevices.isEmpty)
    }

    @Test func firstLoadShowsLoading() {
        #expect(build(loadState: .loading).labels == ["Loading…"])
        #expect(build(loadState: .idle).labels == ["Loading…"])
    }

    @Test func loadingWithDataShowsListAndUpdating() {
        let model = build(devices: threeDevices, loadState: .loading)
        #expect(model.topDevices.count == 3)
        #expect(model.labels == ["Updating…"])
        // "Updating…" sits right after the list, before the service section.
        let updatingIndex = model.entries.firstIndex(of: .label("Updating…"))
        let lastDevice = model.entries.lastIndex { if case .device = $0 { true } else { false } }
        #expect(updatingIndex == lastDevice.map { $0 + 1 })
    }

    @Test func noFavoritesGivesFlatListWithoutOtherDevices() {
        let model = build(devices: threeDevices)
        #expect(model.topDevices.map(\.mac) == [mac1, mac2, mac3])
        #expect(model.submenus.isEmpty)
    }

    @Test func favoritesOnTopAndRestUnderOtherDevices() {
        let model = build(devices: threeDevices, favorites: [mac2])
        #expect(model.topDevices.map(\.mac) == [mac2])
        #expect(model.submenus.count == 1)
        #expect(model.submenus[0].title == "Other devices (2)")
        #expect(model.submenus[0].devices.map(\.mac) == [mac1, mac3])
    }

    @Test func onlineDevicesComeFirstEverywhere() {
        // Owner's change to §7.2: reachable hosts first, in the flat list,
        // among the favorites and inside `Other devices`. The input is
        // name-sorted with the offline host in the middle, so a build that
        // ignored the online flag would keep it there.
        let devices = [
            device(mac1, "Apple TV", online: true),
            device(mac2, "Laptop", online: false),
            device(mac3, "Phone", online: true),
        ]
        // Flat list (no favorites).
        #expect(build(devices: devices).topDevices.map(\.mac) == [mac1, mac3, mac2])
        // Favorites section: offline favorite sinks below the online one.
        let mixed = build(devices: devices, favorites: [mac2, mac3])
        #expect(mixed.topDevices.map(\.mac) == [mac3, mac2])
        // `Other devices` submenu is ordered the same way.
        let others = build(devices: devices, favorites: [mac1])
        #expect(others.submenus[0].devices.map(\.mac) == [mac3, mac2])
    }

    @Test func allFavoritedHasNoOtherDevicesSubmenu() {
        let model = build(devices: threeDevices, favorites: [mac1, mac2, mac3])
        #expect(model.topDevices.count == 3)
        #expect(model.submenus.isEmpty)
    }

    @Test func checkmarkIsExactlyOnCurrentPolicy() {
        let model = build(devices: threeDevices)
        for entry in model.topDevices {
            let checked = entry.policies.filter(\.isCurrent).map(\.id)
            let device = threeDevices.first { $0.mac == entry.mac }!
            #expect(checked == [device.policyID])
        }
    }

    @Test func checkmarkWorksForDefaultAndDefaultIsFirst() {
        let entry = build(devices: threeDevices).topDevices[0]
        #expect(entry.policies.first?.id == "default")
        #expect(entry.policies.first?.title == "Default")
        #expect(entry.policies.first?.isCurrent == true)
        #expect(entry.policies.map(\.title) == ["Default", "c vpn", "без vpn"])
    }

    @Test func twoLineSubtitleShowsPolicyAndOffline() {
        let entries = build(devices: threeDevices).topDevices
        #expect(entries[0].subtitle == "Default")
        #expect(entries[1].subtitle == "c vpn")
        #expect(entries[2].subtitle == "без vpn · Offline")
    }

    @Test func switchingDeviceHasDisabledPoliciesAndSwitchingSubtitle() {
        // The view model has already applied the target policy optimistically.
        let devices = [device(mac1, "MacBook", policy: "Policy0"), device(mac2, "Apple TV")]
        let model = build(devices: devices, updating: [mac1])
        let switching = model.topDevices[0]
        #expect(switching.isSwitching)
        #expect(switching.policies.allSatisfy { !$0.isEnabled })
        #expect(switching.subtitle == "Switching to c vpn…")
        let idle = model.topDevices[1]
        #expect(!idle.isSwitching)
        #expect(idle.policies.allSatisfy { $0.isEnabled })
    }

    @Test func switchingInsideOtherDevicesIsDisabledToo() {
        let model = build(devices: threeDevices, updating: [mac3], favorites: [mac1])
        let other = model.submenus[0].devices.first { $0.mac == mac3 }!
        #expect(other.policies.allSatisfy { !$0.isEnabled })
    }

    @Test func routerUnavailableWithoutDataShowsErrorAndTryAgain() {
        let model = build(loadState: .routerUnreachable("The request timed out"))
        let detail = "The request timed out — check the connection and Local Network access."
        #expect(model.labels == ["Router unavailable", detail])
        #expect(model.entries.contains(.label(detail, style: .errorDetail)))
        #expect(model.actions.contains(.tryAgain))
    }

    // §6.3/§15.3: a denied Local Network permission looks like an unreachable
    // router, so only that state's detail row carries the hint, once.
    @Test func localNetworkHintIsOnlyInUnreachableDetailRowAndNotDuplicated() {
        let unreachable = build(loadState: .routerUnreachable("The request timed out."))
        #expect(unreachable.labels[1].contains("Local Network access"))
        #expect(unreachable.labels[1] == "The request timed out — check the connection and Local Network access.")

        let already = "Blocked — check Local Network access."
        let kept = build(loadState: .routerUnreachable(already))
        #expect(kept.labels[1] == already)

        let auth = build(devices: threeDevices, loadState: .authenticationFailed("Login failed"))
        #expect(auth.labels.allSatisfy { !$0.contains("Local Network") })
        let authNoData = build(loadState: .authenticationFailed("Login failed"))
        #expect(authNoData.labels.allSatisfy { !$0.contains("Local Network") })
    }

    @Test func routerUnavailableWithDataShowsListAndWarning() {
        let model = build(devices: threeDevices, loadState: .routerUnreachable("boom"))
        #expect(model.topDevices.count == 3)
        #expect(model.labels == ["Router unavailable — showing last known state"])
        #expect(!model.actions.contains(.tryAgain))
    }

    @Test func authenticationFailedShowsCheckCredentialsAndOpenSettings() {
        let model = build(devices: threeDevices, loadState: .authenticationFailed("Login failed"))
        #expect(model.labels == ["Check your credentials"])
        #expect(model.actions.contains(.openSettings))
    }

    @Test func emptyLoadedListShowsNoDevices() {
        let model = build(devices: [])
        #expect(model.labels == ["No devices"])
        #expect(model.topDevices.isEmpty)
    }

    @Test func serviceItemsArePresentInEveryState() {
        let states: [(String, MenuModel)] = [
            ("not configured", build(hasCredentials: false)),
            ("first load", build(loadState: .loading)),
            ("updating", build(devices: threeDevices, loadState: .loading)),
            ("flat", build(devices: threeDevices)),
            ("favorites", build(devices: threeDevices, favorites: [mac1])),
            ("switching", build(devices: threeDevices, updating: [mac1])),
            ("unavailable", build(loadState: .routerUnreachable("x"))),
            ("unavailable+data", build(devices: threeDevices, loadState: .routerUnreachable("x"))),
            ("auth", build(loadState: .authenticationFailed("x"))),
            ("empty", build()),
        ]
        for (name, model) in states {
            #expect(model.actions.contains(.refresh), "Refresh missing: \(name)")
            #expect(model.actions.contains(.settings), "Settings… missing: \(name)")
            #expect(model.actions.contains(.quit), "Quit missing: \(name)")
        }
        #expect(MenuModel.Action.refresh.title == "Refresh")
        #expect(MenuModel.Action.refresh.keyEquivalent == "r")
        #expect(MenuModel.Action.settings.title == "Settings…")
        #expect(MenuModel.Action.settings.keyEquivalent == ",")
        #expect(MenuModel.Action.quit.title == "Quit")
        #expect(MenuModel.Action.quit.keyEquivalent == "q")
    }

    @Test func offlineHostFallsBackToDisplayName() {
        let offline = Device(mac: mac1, name: mac1, hostname: "", ip: "0.0.0.0", online: false, policyID: "default")
        #expect(build(devices: [offline]).topDevices[0].title == "Unknown device")
    }
}
