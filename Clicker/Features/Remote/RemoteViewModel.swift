import Foundation
import Observation

@MainActor
@Observable
final class RemoteViewModel {
    let device: TVDevice
    private(set) var state: TVConnectionState = .disconnected
    private(set) var apps: [TVApp] = []
    private(set) var lastSent: TVCommand?
    private(set) var errorMessage: String?
    private(set) var pressCount = 0
    let health = TVHealthStore()

    private let controller: any TVController
    private let haptics: any HapticsService
    private let clock = ContinuousClock()
    private var clearErrorTask: Task<Void, Never>?
    private var didStartConnection = false

    init(device: TVDevice, controller: any TVController, haptics: any HapticsService) {
        self.device = device
        self.controller = controller
        self.haptics = haptics
        controller.onStateChange = { [weak self] state in
            self?.apply(state)
        }
    }

    var isConnected: Bool { state.isConnected }

    func connectIfNeeded() async {
        guard !didStartConnection else { return }
        didStartConnection = true

        do {
            try await controller.connect()
            if !state.isConnected {
                apply(.connected)
            }
            await loadApps()
            await ping()
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            apply(.failed(message))
            haptics.error()
        }
    }

    /// The path every key takes. Haptics and the stage react immediately; the
    /// network round trip is measured separately.
    func press(_ command: TVCommand) {
        haptics.keyPress()
        lastSent = command
        pressCount += 1
        Task { await transmit(command) }
    }

    /// Awaited version for tests and for flows that must know the key landed.
    func send(_ command: TVCommand) async {
        lastSent = command
        pressCount += 1
        await transmit(command)
    }

    func retry() async {
        didStartConnection = false
        await connectIfNeeded()
    }

    func sendText(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        haptics.keyPress()
        await send(.text(trimmed))
    }

    func ping() async {
        guard let duration = await controller.ping() else { return }
        health.record(latency: duration, command: nil)
    }

    func loadApps() async {
        do {
            apps = try await controller.apps()
        } catch {
            apps = []
        }
    }

    private func transmit(_ command: TVCommand) async {
        guard state.isConnected else { return }
        let start = clock.now
        do {
            try await controller.send(command)
            health.record(latency: clock.now - start, command: command)
            errorMessage = nil
        } catch {
            errorMessage = "That key didn't reach \(device.name)."
            scheduleErrorClear()
            haptics.error()
        }
    }

    private func apply(_ newState: TVConnectionState) {
        state = newState

        switch newState {
        case .connected:
            health.connected()
            haptics.success()
        case .disconnected:
            health.disconnected()
        case .failed:
            health.disconnected()
        case .connecting, .pairing, .awaitingCode:
            break
        }
    }

    private func scheduleErrorClear() {
        clearErrorTask?.cancel()
        clearErrorTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.errorMessage = nil
        }
    }
}
