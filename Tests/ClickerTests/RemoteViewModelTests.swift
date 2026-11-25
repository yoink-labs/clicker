import Foundation
import Testing
@testable import Clicker

@MainActor
final class FakeTVController: TVController {
    let device: TVDevice
    private(set) var state: TVConnectionState = .disconnected
    var onStateChange: ((TVConnectionState) -> Void)?

    private(set) var sent: [TVCommand] = []
    var connectError: Error?
    var sendError: Error?
    var latency: Duration = .milliseconds(5)

    init(device: TVDevice) {
        self.device = device
    }

    func connect() async throws {
        if let connectError {
            throw connectError
        }
        state = .connected
        onStateChange?(.connected)
    }

    func send(_ command: TVCommand) async throws {
        if let sendError {
            throw sendError
        }
        sent.append(command)
        try await Task.sleep(for: latency)
    }

    func apps() async throws -> [TVApp] {
        TVApp.demoApps
    }

    func ping() async -> Duration? {
        latency
    }
}

@MainActor
struct RemoteViewModelTests {
    @Test func connectsAndLoadsApps() async {
        let controller = FakeTVController(device: .demo)
        let model = RemoteViewModel(device: .demo, controller: controller, haptics: NoHaptics())

        await model.connectIfNeeded()

        #expect(model.isConnected)
        #expect(model.apps == TVApp.demoApps)
        #expect(model.health.totalCommands == 0)
    }

    @Test func sendsACommandAndCountsIt() async {
        let controller = FakeTVController(device: .demo)
        let model = RemoteViewModel(device: .demo, controller: controller, haptics: NoHaptics())
        await model.connectIfNeeded()

        await model.send(.select)

        #expect(controller.sent == [.select])
        #expect(model.health.totalCommands == 1)
        #expect(model.health.count(for: .navigation) == 1)
        #expect(model.lastSent == .select)
        #expect(model.errorMessage == nil)
    }

    @Test func aFailedSendSurfacesAMessage() async {
        let controller = FakeTVController(device: .demo)
        let model = RemoteViewModel(device: .demo, controller: controller, haptics: NoHaptics())
        await model.connectIfNeeded()
        controller.sendError = TVControllerError.notConnected

        await model.send(.up)

        #expect(model.errorMessage != nil)
        #expect(model.health.totalCommands == 0)
    }

    @Test func aFailedConnectionIsReported() async {
        let controller = FakeTVController(device: .demo)
        controller.connectError = TVControllerError.unsupported("Not today")
        let model = RemoteViewModel(device: .demo, controller: controller, haptics: NoHaptics())

        await model.connectIfNeeded()

        guard case .failed(let message) = model.state else {
            Issue.record("Expected a failed state")
            return
        }
        #expect(message == "Not today")
    }

    @Test func textIsTrimmedBeforeSending() async {
        let controller = FakeTVController(device: .demo)
        let model = RemoteViewModel(device: .demo, controller: controller, haptics: NoHaptics())
        await model.connectIfNeeded()

        await model.sendText("  hello  ")

        #expect(controller.sent == [.text("hello")])
    }

    @Test func pingAddsALatencySampleWithoutACommand() async {
        let controller = FakeTVController(device: .demo)
        let model = RemoteViewModel(device: .demo, controller: controller, haptics: NoHaptics())
        await model.connectIfNeeded()

        let before = model.health.samples.count
        await model.ping()

        #expect(model.health.samples.count == before + 1)
        #expect(model.health.totalCommands == 0)
    }
}

@MainActor
struct AppModelTests {
    @Test func startsWithTheDemoTV() {
        let model = AppModel(
            settings: SettingsStore(defaults: UserDefaults(suiteName: "app-model-tests")!),
            haptics: NoHaptics()
        )
        #expect(model.devices.count == 1)
        #expect(model.devices.first?.isDemo == true)
        #expect(model.selectedDevice == nil)
    }

    @Test func selectingADeviceCreatesARemote() {
        let model = AppModel(
            settings: SettingsStore(defaults: UserDefaults(suiteName: "app-model-tests")!),
            haptics: NoHaptics()
        )
        model.select(.demo)
        #expect(model.selectedDeviceID == TVDevice.demo.id)
        #expect(model.remote?.device.id == TVDevice.demo.id)
    }

    @Test func manualAddressBecomesADevice() {
        let model = AppModel(
            settings: SettingsStore(defaults: UserDefaults(suiteName: "app-model-tests")!),
            haptics: NoHaptics()
        )
        let device = model.addManualDevice(host: "192.168.1.24", port: nil, brand: .fireTV)

        #expect(device?.host == "192.168.1.24")
        #expect(device?.port == 5555)
        #expect(model.devices.contains { $0.id == device?.id })
    }
}

/// A TV that shows a code and waits until the code arrives.
@MainActor
final class CodePairingFakeController: TVController {
    let device: TVDevice
    private(set) var state: TVConnectionState = .disconnected
    var onStateChange: ((TVConnectionState) -> Void)?

    init(device: TVDevice) {
        self.device = device
    }

    func connect() async throws {
        state = .awaitingCode
        onStateChange?(.awaitingCode)
        try await Task.sleep(for: .seconds(60))
    }

    func send(_ command: TVCommand) async throws {}

    func fireLateConnected() {
        state = .connected
        onStateChange?(.connected)
    }
}

@MainActor
struct RemoteViewModelRobustnessTests {
    private static let tv = TVDevice(
        id: UUID(),
        name: "Den TV",
        brand: .androidTV,
        host: "192.168.1.40",
        port: 6466,
        model: nil,
        discovery: .manual,
        lastSeen: .now
    )

    @Test func clearingALongFieldSendsEveryDelete() async throws {
        let controller = FakeTVController(device: .demo)
        controller.latency = .milliseconds(1)
        let model = RemoteViewModel(device: .demo, controller: controller, haptics: NoHaptics())
        await model.connectIfNeeded()

        let typed = String(repeating: "a", count: 20)
        model.typeChange(from: "", to: typed)
        model.typeChange(from: typed, to: "")

        for _ in 0..<200 where controller.sent.filter({ $0 == .backspace }).count < 20 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(controller.sent.filter { $0 == .backspace }.count == 20)
        let textSent = controller.sent.compactMap { command -> String? in
            if case .text(let value) = command { return value }
            return nil
        }.joined()
        #expect(textSent == typed)
    }

    @Test func anIntentStopsAtAPairingPrompt() async {
        let controller = CodePairingFakeController(device: Self.tv)
        let model = RemoteViewModel(device: Self.tv, controller: controller, haptics: NoHaptics())

        await #expect(throws: RemoteIntentError.needsPairing(tvName: "Den TV")) {
            try await model.connectForIntent(timeout: .seconds(2))
        }
        await model.disconnect()
    }

    @Test func aDisconnectedRemoteIgnoresLateNews() async {
        let controller = CodePairingFakeController(device: Self.tv)
        let model = RemoteViewModel(device: Self.tv, controller: controller, haptics: NoHaptics())

        await model.disconnect()
        controller.fireLateConnected()

        #expect(!model.isConnected)
    }
}
