import Foundation
import Testing
@testable import KeeneticKit

private actor MockKeeneticClient: KeeneticClientProtocol {
    var devicesToReturn: [Device] = []
    var policiesToReturn: [Policy] = []
    var listDevicesError: Error?
    private(set) var listDevicesCallCount = 0
    var setPolicyError: Error?
    var setNameError: Error?
    private(set) var setPolicyCalls: [(mac: String, policyID: String)] = []
    private(set) var setNameCalls: [(mac: String, name: String)] = []

    func configure(devices: [Device], policies: [Policy]) {
        devicesToReturn = devices
        policiesToReturn = policies
    }

    func failListDevices(with error: Error) {
        listDevicesError = error
    }

    func succeedListDevices() {
        listDevicesError = nil
    }

    func failSetPolicy(with error: Error) {
        setPolicyError = error
    }

    func failSetName(with error: Error) {
        setNameError = error
    }

    func listDevices() async throws -> [Device] {
        listDevicesCallCount += 1
        if let listDevicesError { throw listDevicesError }
        return devicesToReturn
    }

    func listPolicies() async throws -> [Policy] {
        policiesToReturn
    }

    func setPolicy(mac: String, policyID: String) async throws {
        setPolicyCalls.append((mac, policyID))
        if let setPolicyError { throw setPolicyError }
    }

    func setName(mac: String, name: String) async throws {
        setNameCalls.append((mac, name))
        if let setNameError { throw setNameError }
    }
}

@MainActor
struct DeviceListViewModelTests {
    private static let device = Device(mac: "a4:c3:65:12:34:8f", name: "Laptop", hostname: "", ip: "192.168.1.42", online: true, policyID: "Policy0")
    private static let secondDevice = Device(mac: "b8:27:eb:11:22:33", name: "Phone", hostname: "", ip: "192.168.1.55", online: true, policyID: "Policy1")
    private static let policies = [Policy.defaultPolicy, Policy(id: "Policy0", name: "With VPN"), Policy(id: "Policy1", name: "No VPN")]

    /// A fresh, isolated `FavoritesStore` per test/view-model so tests don't
    /// see each other's favorites.
    private func makeFavorites() -> FavoritesStore {
        FavoritesStore(defaults: UserDefaults(suiteName: "DeviceListViewModelTests.\(UUID().uuidString)")!)
    }

    @Test
    func loadPopulatesDevicesAndPolicies() async {
        let mock = MockKeeneticClient()
        await mock.configure(devices: [Self.device], policies: Self.policies)
        let viewModel = DeviceListViewModel(client: mock, favorites: makeFavorites())

        await viewModel.load()

        #expect(viewModel.loadState == .loaded)
        #expect(viewModel.devices == [Self.device])
        #expect(viewModel.policies == Self.policies)
    }

    @Test
    func loadSurfacesRouterUnreachableOnFailure() async {
        let mock = MockKeeneticClient()
        await mock.failListDevices(with: KeeneticError.unexpectedStatus(0))
        let viewModel = DeviceListViewModel(client: mock, favorites: makeFavorites())

        await viewModel.load()

        guard case .routerUnreachable = viewModel.loadState else {
            Issue.record("expected .routerUnreachable, got \(viewModel.loadState)")
            return
        }
        #expect(viewModel.devices.isEmpty)
    }

    @Test
    func loadSurfacesAuthenticationFailedSeparately() async {
        let mock = MockKeeneticClient()
        await mock.failListDevices(with: KeeneticError.authenticationFailed)
        let viewModel = DeviceListViewModel(client: mock, favorites: makeFavorites())

        await viewModel.load()

        #expect(viewModel.loadState == .authenticationFailed(KeeneticError.authenticationFailed.localizedDescription))
        #expect(viewModel.lastLoadedAt == nil)
    }

    @Test
    func lastLoadedAtUpdatesOnlyOnSuccessfulLoad() async throws {
        let mock = MockKeeneticClient()
        await mock.configure(devices: [Self.device], policies: Self.policies)
        let viewModel = DeviceListViewModel(client: mock, favorites: makeFavorites())
        #expect(viewModel.lastLoadedAt == nil)

        let before = Date()
        await viewModel.load()
        let firstLoad = try #require(viewModel.lastLoadedAt)
        #expect(firstLoad >= before)

        await mock.failListDevices(with: KeeneticError.unexpectedStatus(0))
        await viewModel.load()

        #expect(viewModel.lastLoadedAt == firstLoad)
        guard case .routerUnreachable = viewModel.loadState else {
            Issue.record("expected .routerUnreachable, got \(viewModel.loadState)")
            return
        }

        await mock.succeedListDevices()
        await viewModel.load()
        let secondLoad = try #require(viewModel.lastLoadedAt)
        #expect(secondLoad >= firstLoad)
        #expect(viewModel.loadState == .loaded)
    }

    /// A view model backed by a real `KeeneticClient` talking to a fresh
    /// `MockRouter`, so requests can be counted at the router.
    private func makeRouterBackedViewModel() -> (viewModel: DeviceListViewModel, router: MockRouter, host: String) {
        let router = MockRouter()
        let host = "mock-\(UUID().uuidString).test"
        MockURLProtocol.register(router, for: host)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        configuration.httpCookieAcceptPolicy = .always
        configuration.httpShouldSetCookies = true
        let client = KeeneticClient(
            baseURL: URL(string: "http://\(host)")!,
            login: "admin",
            password: "test-password",
            urlSession: URLSession(configuration: configuration)
        )
        return (DeviceListViewModel(client: client, favorites: makeFavorites()), router, host)
    }

    @Test
    func concurrentLoadsShareOneSetOfRequests() async {
        // Baseline: what a single load costs (auth + both device endpoints + policies).
        let single = makeRouterBackedViewModel()
        defer { MockURLProtocol.unregister(host: single.host) }
        await single.viewModel.load()
        let singleLoadRequests = single.router.requestCount
        #expect(singleLoadRequests > 0)

        let concurrent = makeRouterBackedViewModel()
        defer { MockURLProtocol.unregister(host: concurrent.host) }
        let viewModel = concurrent.viewModel
        async let first: Void = viewModel.load()
        async let second: Void = viewModel.load()
        async let third: Void = viewModel.load()
        _ = await (first, second, third)

        #expect(concurrent.router.requestCount == singleLoadRequests)
        #expect(viewModel.loadState == .loaded)
    }

    @Test
    func loadCanRunAgainAfterPreviousOneFinished() async {
        let mock = MockKeeneticClient()
        await mock.configure(devices: [Self.device], policies: Self.policies)
        let viewModel = DeviceListViewModel(client: mock, favorites: makeFavorites())

        await viewModel.load()
        await viewModel.load()

        #expect(await mock.listDevicesCallCount == 2)
    }

    @Test
    func setPolicyAppliesOptimisticallyThenKeepsItOnSuccess() async {
        let mock = MockKeeneticClient()
        await mock.configure(devices: [Self.device], policies: Self.policies)
        let viewModel = DeviceListViewModel(client: mock, favorites: makeFavorites())
        await viewModel.load()

        await viewModel.setPolicy(mac: Self.device.mac, policyID: "Policy1")

        #expect(viewModel.devices.first?.policyID == "Policy1")
        #expect(viewModel.alertMessage == nil)
        #expect(viewModel.updatingMACs.isEmpty)
    }

    @Test
    func setPolicyRollsBackAndAlertsOnFailure() async {
        let mock = MockKeeneticClient()
        await mock.configure(devices: [Self.device], policies: Self.policies)
        await mock.failSetPolicy(with: KeeneticError.routerError("policy not found"))
        let viewModel = DeviceListViewModel(client: mock, favorites: makeFavorites())
        await viewModel.load()

        await viewModel.setPolicy(mac: Self.device.mac, policyID: "Policy1")

        #expect(viewModel.devices.first?.policyID == Self.device.policyID)
        #expect(viewModel.alertMessage != nil)
        #expect(viewModel.updatingMACs.isEmpty)
    }

    @Test
    func renameDeviceAppliesOptimisticallyThenKeepsItOnSuccess() async {
        let mock = MockKeeneticClient()
        await mock.configure(devices: [Self.device], policies: Self.policies)
        let viewModel = DeviceListViewModel(client: mock, favorites: makeFavorites())
        await viewModel.load()

        await viewModel.renameDevice(mac: Self.device.mac, name: "New Name")

        #expect(viewModel.devices.first?.name == "New Name")
        #expect(viewModel.alertMessage == nil)
        #expect(viewModel.updatingMACs.isEmpty)
        let calls = await mock.setNameCalls
        #expect(calls.count == 1)
        #expect(calls.first?.name == "New Name")
    }

    @Test
    func renameDeviceRollsBackAndAlertsOnFailure() async {
        let mock = MockKeeneticClient()
        await mock.configure(devices: [Self.device], policies: Self.policies)
        await mock.failSetName(with: KeeneticError.routerError("rename rejected"))
        let viewModel = DeviceListViewModel(client: mock, favorites: makeFavorites())
        await viewModel.load()

        await viewModel.renameDevice(mac: Self.device.mac, name: "New Name")

        #expect(viewModel.devices.first?.name == Self.device.name)
        #expect(viewModel.alertMessage != nil)
        #expect(viewModel.updatingMACs.isEmpty)
    }

    @Test
    func renameDeviceRejectsEmptyNameWithoutCallingClient() async {
        let mock = MockKeeneticClient()
        await mock.configure(devices: [Self.device], policies: Self.policies)
        let viewModel = DeviceListViewModel(client: mock, favorites: makeFavorites())
        await viewModel.load()

        await viewModel.renameDevice(mac: Self.device.mac, name: "   ")

        #expect(viewModel.devices.first?.name == Self.device.name)
        #expect(viewModel.alertMessage != nil)
        let calls = await mock.setNameCalls
        #expect(calls.isEmpty)
    }

    @Test
    func renameDeviceIsNoOpWhenNameUnchanged() async {
        let mock = MockKeeneticClient()
        await mock.configure(devices: [Self.device], policies: Self.policies)
        let viewModel = DeviceListViewModel(client: mock, favorites: makeFavorites())
        await viewModel.load()

        await viewModel.renameDevice(mac: Self.device.mac, name: Self.device.name)

        let calls = await mock.setNameCalls
        #expect(calls.isEmpty)
        #expect(viewModel.alertMessage == nil)
    }

    @Test
    func noFavoritesLeavesEverythingInOtherDevices() async {
        let mock = MockKeeneticClient()
        await mock.configure(devices: [Self.device, Self.secondDevice], policies: Self.policies)
        let viewModel = DeviceListViewModel(client: mock, favorites: makeFavorites())
        await viewModel.load()

        #expect(viewModel.favoriteDevices.isEmpty)
        #expect(viewModel.otherDevices == [Self.device, Self.secondDevice])
    }

    @Test
    func toggleFavoriteMovesDeviceBetweenGroups() async {
        let mock = MockKeeneticClient()
        await mock.configure(devices: [Self.device, Self.secondDevice], policies: Self.policies)
        let viewModel = DeviceListViewModel(client: mock, favorites: makeFavorites())
        await viewModel.load()

        viewModel.toggleFavorite(Self.device)

        #expect(viewModel.isFavorite(Self.device))
        #expect(viewModel.favoriteDevices == [Self.device])
        #expect(viewModel.otherDevices == [Self.secondDevice])

        viewModel.toggleFavorite(Self.device)

        #expect(!viewModel.isFavorite(Self.device))
        #expect(viewModel.favoriteDevices.isEmpty)
    }
}
