import Foundation

/// A TV that answers as if it were on the network. The demo is a real
/// controller: every key goes through the same code path as hardware, so the
/// UI, latency, health and tests are honest about what they exercise.
@MainActor
final class DemoTVController: TVController {
    let device: TVDevice
    private(set) var state: TVConnectionState = .disconnected
    var onStateChange: ((TVConnectionState) -> Void)?

    init(device: TVDevice) {
        self.device = device
    }

    func connect() async throws {
        guard !state.isConnected else { return }
        transition(.connecting)
        try await Task.sleep(for: .milliseconds(700))
        transition(.connected)
    }

    func disconnect() async {
        transition(.disconnected)
    }

    func send(_ command: TVCommand) async throws {
        guard state.isConnected else { throw TVControllerError.notConnected }
        try await Task.sleep(for: .milliseconds(Int.random(in: 26...58)))
    }

    func apps() async throws -> [TVApp] {
        guard state.isConnected else { throw TVControllerError.notConnected }
        try await Task.sleep(for: .milliseconds(180))
        return TVApp.demoApps
    }

    func ping() async -> Duration? {
        guard state.isConnected else { return nil }
        try? await Task.sleep(for: .milliseconds(Int.random(in: 14...32)))
        return .milliseconds(Int.random(in: 22...44))
    }

    private func transition(_ newState: TVConnectionState) {
        state = newState
        onStateChange?(newState)
    }
}

/// A discovered TV that this build cannot drive yet. It fails clearly instead
/// of pretending to work.
@MainActor
final class UnsupportedTVController: TVController {
    let device: TVDevice
    private(set) var state: TVConnectionState = .disconnected
    var onStateChange: ((TVConnectionState) -> Void)?

    init(device: TVDevice) {
        self.device = device
    }

    func connect() async throws {
        transition(.connecting)
        try await Task.sleep(for: .milliseconds(420))
        let reason = "\(device.brand.displayName) control is not in this build yet. Fire TV is next, then Roku."
        transition(.failed(reason))
        throw TVControllerError.unsupported(reason)
    }

    func send(_ command: TVCommand) async throws {
        throw TVControllerError.notConnected
    }

    private func transition(_ newState: TVConnectionState) {
        state = newState
        onStateChange?(newState)
    }
}
