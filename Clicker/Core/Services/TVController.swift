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

    /// Whether the TV has this key. The remote dims keys that return false.
    func supports(_ command: TVCommand) -> Bool

    /// For TVs that show a pairing code on screen (Google TV). Called while
    /// `state == .awaitingCode`.
    func submitPairingCode(_ code: String) async throws

    /// Forget any stored pairing (tokens, client keys) for this TV.
    func forgetPairing()

    /// Whether the connection still works, checked when the app returns to
    /// the foreground. Defaults to a successful ping.
    func isAlive() async -> Bool
}

extension TVController {
    func disconnect() async {}
    func apps() async throws -> [TVApp] { [] }
    func ping() async -> Duration? { nil }
    func supports(_ command: TVCommand) -> Bool { true }
    func submitPairingCode(_ code: String) async throws {
        throw TVControllerError.unsupported("This TV doesn't use a pairing code.")
    }
    func forgetPairing() {}
    func isAlive() async -> Bool { await ping() != nil }
}

@MainActor
protocol TVControllerFactory {
    func makeController(for device: TVDevice) -> any TVController
}

/// Picks the driver for a TV's brand.
@MainActor
struct DefaultTVControllerFactory: TVControllerFactory {
    func makeController(for device: TVDevice) -> any TVController {
        if device.isDemo {
            return DemoTVController(device: device)
        }
        switch device.brand {
        case .fireTV: return FireTVController(device: device)
        case .roku: return RokuController(device: device)
        case .samsung: return SamsungController(device: device)
        case .lg: return LGController(device: device)
        case .androidTV: return AndroidTVController(device: device)
        default: return UnsupportedTVController(device: device)
        }
    }
}
