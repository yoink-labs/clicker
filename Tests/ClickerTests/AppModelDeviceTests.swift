import Foundation
import Testing
@testable import Clicker

@MainActor
final class RecordingControllerFactory: TVControllerFactory {
    private(set) var forgotten: [UUID] = []
    var connectError: Error?

    func makeController(for device: TVDevice) -> any TVController {
        let controller = RecordingController(device: device)
        controller.connectError = connectError
        controller.onForget = { [weak self] in self?.forgotten.append(device.id) }
        return controller
    }
}

@MainActor
final class RecordingController: TVController {
    let device: TVDevice
    private(set) var state: TVConnectionState = .disconnected
    var onStateChange: ((TVConnectionState) -> Void)?
    var onForget: (() -> Void)?
    var connectError: Error?

    init(device: TVDevice) {
        self.device = device
    }

    func connect() async throws {
        if let connectError { throw connectError }
        state = .connected
        onStateChange?(.connected)
    }

    func send(_ command: TVCommand) async throws {}

    func forgetPairing() {
        onForget?()
    }
}

@MainActor
struct AppModelDeviceTests {
    struct Harness {
        let model: AppModel
        let discovery: FakeDiscovery
        let factory: RecordingControllerFactory
        let store: DeviceStore
        let settings: SettingsStore
    }

    func makeHarness(
        store: DeviceStore = .inMemory(),
        defaults: UserDefaults = freshDefaults(),
        isUITesting: Bool = false
    ) -> Harness {
        let discovery = FakeDiscovery()
        let factory = RecordingControllerFactory()
        let settings = SettingsStore(defaults: defaults)
        let model = AppModel(
            settings: settings,
            discovery: discovery,
            controllerFactory: factory,
            deviceStore: store,
            haptics: NoHaptics(),
            isUITesting: isUITesting
        )
        return Harness(model: model, discovery: discovery, factory: factory, store: store, settings: settings)
    }

    @Test func aManualTVSurvivesADiscoveryUpdate() throws {
        let h = makeHarness()
        let manual = try #require(h.model.addManualDevice(host: "192.168.1.24", port: nil, brand: .fireTV))

        h.discovery.emit([makeDevice(name: "Living Room Roku", host: "192.168.1.30")])
        h.discovery.emit([])

        #expect(h.model.devices.first?.isDemo == true)
        #expect(h.model.devices.contains { $0.id == manual.id })
        #expect(h.model.isSaved(manual))
        #expect(h.store.devices.map(\.id) == [manual.id])
    }

    @Test func discoveredTVsAppearAfterSavedOnes() throws {
        let h = makeHarness()
        let manual = try #require(h.model.addManualDevice(host: "192.168.1.24", port: nil, brand: .fireTV))
        let roku = makeDevice(name: "Living Room Roku", host: "192.168.1.30")

        h.discovery.emit([roku])

        #expect(h.model.devices.map(\.id) == [TVDevice.demo.id, manual.id, roku.id])
        #expect(h.model.otherDevices.count == 2)
        #expect(h.model.savedDevices.map(\.id) == [manual.id])
        #expect(!h.model.isSaved(roku))
    }

    @Test func addingTheSameAddressTwiceKeepsOneTV() throws {
        let h = makeHarness()
        let first = try #require(h.model.addManualDevice(host: "192.168.1.24", port: nil, brand: .fireTV))
        let second = try #require(h.model.addManualDevice(host: "192.168.1.24:5556", port: nil, brand: .fireTV))

        #expect(first.id == second.id)
        #expect(h.store.devices.count == 1)
        #expect(h.store.devices.first?.port == 5556)
    }

    @Test func aRediscoveredSavedTVKeepsItsIDAndName() throws {
        let h = makeHarness()
        let manual = try #require(h.model.addManualDevice(host: "192.168.1.30", port: nil, brand: .roku))
        h.model.rename(manual, to: "Den")

        let found = makeDevice(name: "Living Room Roku", host: "192.168.1.30", model: "Roku Ultra", lastSeen: .now)
        h.discovery.emit([found])

        let rows = h.model.devices.filter { $0.host == "192.168.1.30" }
        #expect(rows.count == 1)
        #expect(rows.first?.id == manual.id)
        #expect(rows.first?.name == "Den")
        #expect(rows.first?.model == "Roku Ultra")
        // The store learns the TV's own name and model, under the custom name.
        #expect(h.store.devices.first?.name == "Living Room Roku")
        #expect(h.store.devices.first?.customName == "Den")
    }

    @Test func aSavedTVThatChangedAddressIsUpdated() async throws {
        let h = makeHarness()
        let roku = makeDevice(name: "Living Room Roku", host: "192.168.1.30")
        h.discovery.emit([roku])
        h.model.select(roku)
        await h.model.remote?.connectIfNeeded()
        #expect(h.model.isSaved(roku))

        // Next session the router hands out a new address.
        h.discovery.emit([makeDevice(name: "Living Room Roku", host: "192.168.1.41")])

        #expect(h.model.devices.filter { !$0.isDemo }.map(\.id) == [roku.id])
        #expect(h.store.devices.first?.host == "192.168.1.41")
    }

    @Test func connectingSavesTheTVAndRemembersIt() async {
        let h = makeHarness()
        let roku = makeDevice(name: "Living Room Roku", host: "192.168.1.30")
        h.discovery.emit([roku])

        h.model.select(roku)
        await h.model.remote?.connectIfNeeded()

        #expect(h.model.remote?.isConnected == true)
        #expect(h.store.devices.map(\.id) == [roku.id])
        #expect(h.store.lastConnectedID == roku.id)
        #expect(h.model.selectedDevice?.id == roku.id)
    }

    @Test func aFailedConnectionDoesNotSave() async {
        let h = makeHarness()
        h.factory.connectError = TVControllerError.timedOut
        let roku = makeDevice(name: "Living Room Roku", host: "192.168.1.30")
        h.discovery.emit([roku])

        h.model.select(roku)
        await h.model.remote?.connectIfNeeded()

        #expect(h.store.devices.isEmpty)
        #expect(h.store.lastConnectedID == nil)
    }

    @Test func theDemoTVIsNeverSaved() async {
        let h = makeHarness()
        h.model.select(.demo)
        await h.model.remote?.connectIfNeeded()
        h.model.rename(.demo, to: "Mine")
        h.model.toggleFavorite(.demo)
        h.model.forget(.demo)

        #expect(h.store.devices.isEmpty)
        #expect(h.store.lastConnectedID == nil)
        #expect(h.model.devices.first == .demo)
        #expect(h.factory.forgotten.isEmpty)
    }

    @Test func renameAndFavorite() throws {
        let h = makeHarness()
        let first = try #require(h.model.addManualDevice(host: "192.168.1.24", port: nil, brand: .fireTV))
        let second = try #require(h.model.addManualDevice(host: "192.168.1.25", port: nil, brand: .roku))

        h.model.rename(second, to: "  Bedroom ")
        h.model.toggleFavorite(second)

        #expect(h.model.devices.map(\.id) == [TVDevice.demo.id, second.id, first.id])
        #expect(h.model.devices[1].name == "Bedroom")
        #expect(h.model.devices[1].isFavorite)

        h.model.toggleFavorite(h.model.devices[1])
        #expect(h.model.devices.map(\.id) == [TVDevice.demo.id, first.id, second.id])

        h.model.rename(h.model.devices[2], to: "")
        #expect(h.model.devices[2].name == "Roku at 192.168.1.25")
    }

    @Test func favoritingADiscoveredTVSavesIt() {
        let h = makeHarness()
        let roku = makeDevice(name: "Living Room Roku", host: "192.168.1.30")
        h.discovery.emit([roku])

        h.model.toggleFavorite(roku)

        #expect(h.model.isSaved(roku))
        #expect(h.model.savedDevices.first?.isFavorite == true)
    }

    @Test func forgetRemovesTheTVItsPairingAndTheSelection() throws {
        let h = makeHarness()
        let manual = try #require(h.model.addManualDevice(host: "192.168.1.24", port: nil, brand: .fireTV))
        h.model.open(manual, push: true)
        #expect(h.model.selectedDeviceID == manual.id)

        h.model.forget(manual)

        #expect(h.factory.forgotten == [manual.id])
        #expect(!h.model.isSaved(manual))
        #expect(!h.model.devices.contains { $0.id == manual.id })
        #expect(h.model.selectedDeviceID == nil)
        #expect(h.model.remote == nil)
        #expect(h.model.navigationPath.isEmpty)
    }

    @Test func aForgottenTVStillOnTheNetworkStaysAsUnsaved() async {
        let h = makeHarness()
        let roku = makeDevice(name: "Living Room Roku", host: "192.168.1.30")
        h.discovery.emit([roku])
        h.model.select(roku)
        await h.model.remote?.connectIfNeeded()

        h.model.forget(roku)

        #expect(h.store.devices.isEmpty)
        #expect(h.model.devices.contains { $0.host == "192.168.1.30" })
        #expect(h.model.savedDevices.isEmpty)
    }

    @Test func theLastTVReopensOnLaunch() throws {
        let defaults = freshDefaults()
        let store = DeviceStore.userDefaults(defaults)
        let saved = try #require(store.upsert(makeDevice(name: "Living Room Roku", host: "192.168.1.30")))
        store.recordConnection(id: saved.id)

        let h = makeHarness(store: DeviceStore.userDefaults(defaults))
        h.model.restoreLastConnectedTV()

        #expect(h.model.selectedDeviceID == saved.id)
        #expect(h.model.remote?.device.id == saved.id)

        // Only once per launch.
        h.model.clearSelection()
        h.model.restoreLastConnectedTV()
        #expect(h.model.selectedDeviceID == nil)
    }

    @Test func autoConnectCanBeTurnedOff() throws {
        let defaults = freshDefaults()
        let store = DeviceStore.userDefaults(defaults)
        let saved = try #require(store.upsert(makeDevice()))
        store.recordConnection(id: saved.id)
        let settingsDefaults = freshDefaults()
        SettingsStore(defaults: settingsDefaults).autoConnectLastTV = false

        let h = makeHarness(store: DeviceStore.userDefaults(defaults), defaults: settingsDefaults)
        #expect(h.settings.autoConnectLastTV == false)
        h.model.restoreLastConnectedTV()

        #expect(h.model.selectedDeviceID == nil)
    }

    @Test func uiTestingNeverAutoConnects() throws {
        let store = DeviceStore.inMemory()
        let saved = try #require(store.upsert(makeDevice()))
        store.recordConnection(id: saved.id)

        let h = makeHarness(store: store, isUITesting: true)
        h.model.launch()

        #expect(h.model.selectedDeviceID == nil)
        #expect(h.discovery.startCount == 0)
    }

    @Test func autoConnectDefaultsOn() {
        #expect(SettingsStore(defaults: freshDefaults()).autoConnectLastTV)
    }

    @Test func scanningCoversTheSweep() async {
        let h = makeHarness()
        #expect(AppModel.scanDuration >= .seconds(8))

        h.model.scan(duration: .milliseconds(50))
        #expect(h.model.isScanning)
        #expect(h.discovery.isScanning)

        for _ in 0..<50 where h.model.isScanning {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(!h.model.isScanning)
        #expect(!h.discovery.isScanning)
    }
}
