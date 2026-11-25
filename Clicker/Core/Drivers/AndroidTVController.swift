import Foundation

/// Placeholder: the driver lands in its own change.
@MainActor
final class AndroidTVController: TVController {
    let device: TVDevice
    private(set) var state: TVConnectionState = .disconnected
    var onStateChange: ((TVConnectionState) -> Void)?

    init(device: TVDevice) {
        self.device = device
    }

    func connect() async throws {
        let reason = "\(device.brand.displayName) control is coming soon."
        state = .failed(reason)
        onStateChange?(state)
        throw TVControllerError.unsupported(reason)
    }

    func send(_ command: TVCommand) async throws {
        throw TVControllerError.notConnected
    }
}
