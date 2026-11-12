import Foundation

/// One protocol for every brand. Drivers implement it; the remote UI never
/// knows which one it is talking to.
@MainActor
protocol TVController: AnyObject {
    var device: TVDevice { get }
    var state: TVConnectionState { get }
    var onStateChange: ((TVConnectionState) -> Void)? { get set }

    func connect() async throws
    func disconnect() async
    func send(_ command: TVCommand) async throws
    func apps() async throws -> [TVApp]
    func ping() async -> Duration?
}

extension TVController {
    func disconnect() async {}
    func apps() async throws -> [TVApp] { [] }
    func ping() async -> Duration? { nil }
}

@MainActor
protocol TVControllerFactory {
    func makeController(for device: TVDevice) -> any TVController
}

/// The scaffold's factory: a working demo TV and an honest "not yet" for
/// hardware. Milestone 1 replaces the unsupported branch with the ADB driver.
@MainActor
struct DefaultTVControllerFactory: TVControllerFactory {
    func makeController(for device: TVDevice) -> any TVController {
        if device.isDemo {
            return DemoTVController(device: device)
        }
        if device.brand == .fireTV {
            return FireTVController(device: device)
        }
        return UnsupportedTVController(device: device)
    }
}
