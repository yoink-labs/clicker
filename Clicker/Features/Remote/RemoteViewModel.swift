import Foundation
import Observation

@MainActor
@Observable
final class RemoteViewModel {
    private(set) var device: TVDevice
    private(set) var state: TVConnectionState = .disconnected
    private(set) var apps: [TVApp] = []
    private(set) var lastSent: TVCommand?
    private(set) var errorMessage: String?
    private(set) var pairingCodeError: String?
    private(set) var isSubmittingCode = false
    private(set) var pressCount = 0
    let health = TVHealthStore()

    private let controller: any TVController
    private let haptics: any HapticsService
    private let clock = ContinuousClock()
    private var clearErrorTask: Task<Void, Never>?
    private var didStartConnection = false
    /// Called each time the TV reaches `.connected` (the app saves it).
    private let onConnected: ((TVDevice) -> Void)?

    // Keys go out one at a time, in the order they were pressed.
    private var queue: [TVCommand] = []
    private var isDraining = false
    private static let maxQueued = 12

    // Hold-to-repeat.
    private var holdTask: Task<Void, Never>?
    private var holdCommand: TVCommand?
    private var holdDidRepeat = false
    private var suppressedTap: (command: TVCommand, until: ContinuousClock.Instant)?

    init(
        device: TVDevice,
        controller: any TVController,
        haptics: any HapticsService,
        onConnected: ((TVDevice) -> Void)? = nil
    ) {
        self.device = device
        self.controller = controller
        self.haptics = haptics
        self.onConnected = onConnected
        controller.onStateChange = { [weak self] state in
            self?.apply(state)
        }
    }

    var isConnected: Bool { state.isConnected }

    /// A rename or a fresh address for the same TV.
    func updateDevice(_ newDevice: TVDevice) {
        guard newDevice.id == device.id else { return }
        device = newDevice
    }

    /// Whether this TV has the key. The demo has every key.
    func supports(_ command: TVCommand) -> Bool {
        device.isDemo || controller.supports(command)
    }

    func connectIfNeeded() async {
        guard !didStartConnection else { return }
        didStartConnection = true

        do {
            try await controller.connect()
            if case .awaitingCode = state { return }
            if !state.isConnected {
                apply(.connected)
            }
            await loadApps()
            await ping()
        } catch {
            apply(.failed(Self.message(for: error)))
            haptics.error()
        }
    }

    func retry() async {
        didStartConnection = false
        await connectIfNeeded()
    }

    /// Called when the app comes back to the foreground. A socket that iOS
    /// closed while suspended is reopened before the next key.
    func refreshConnection() async {
        guard !device.isDemo, didStartConnection else { return }
        switch state {
        case .connected:
            if await controller.ping() == nil {
                await reconnect()
            }
        case .failed, .disconnected:
            await retry()
        default:
            break
        }
    }

    func disconnect() async {
        endHold()
        queue.removeAll()
        await controller.disconnect()
        didStartConnection = false
    }

    /// For TVs that show a code on screen. Returns true once the TV accepts it.
    func submitPairingCode(_ code: String) async -> Bool {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !trimmed.isEmpty else { return false }
        isSubmittingCode = true
        pairingCodeError = nil
        defer { isSubmittingCode = false }

        do {
            try await controller.submitPairingCode(trimmed)
            await loadApps()
            await ping()
            return true
        } catch {
            pairingCodeError = Self.message(for: error)
            haptics.error()
            return false
        }
    }

    // MARK: - Keys

    /// The path every key takes. Haptics react immediately; keys go out in
    /// order and each round trip is measured.
    func press(_ command: TVCommand) {
        if let suppressedTap, suppressedTap.command == command, clock.now < suppressedTap.until {
            self.suppressedTap = nil
            return
        }
        if holdDidRepeat, holdCommand == command {
            return
        }
        haptics.keyPress()
        enqueue(command)
    }

    /// A finger went down on a key that repeats (arrows, volume, channel).
    /// After a short pause the key repeats until `endHold()`.
    func beginHold(_ command: TVCommand) {
        guard command.repeatsWhenHeld, supports(command), isConnected else { return }
        endHold()
        holdCommand = command
        holdDidRepeat = false
        holdTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(420))
            while !Task.isCancelled {
                guard let self else { return }
                self.holdDidRepeat = true
                self.haptics.selection()
                self.enqueue(command, isRepeat: true)
                try? await Task.sleep(for: .milliseconds(130))
            }
        }
    }

    func endHold() {
        holdTask?.cancel()
        holdTask = nil
        if holdDidRepeat, let holdCommand {
            // The button's own tap fires on release; skip it.
            suppressedTap = (holdCommand, clock.now + .milliseconds(450))
        }
        holdCommand = nil
        holdDidRepeat = false
    }

    /// Awaited version for tests, intents and flows that must know the key landed.
    func send(_ command: TVCommand) async {
        lastSent = command
        pressCount += 1
        await transmit(command)
    }

    func sendText(_ text: String) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        haptics.keyPress()
        await send(.text(trimmed))
    }

    /// Live typing: sends what changed between two versions of a field.
    func typeChange(from old: String, to new: String) {
        let common = zip(old, new).prefix { $0 == $1 }.count
        let deleted = old.count - common
        let added = String(new.dropFirst(common))
        for _ in 0..<max(deleted, 0) {
            enqueue(.backspace)
        }
        if !added.isEmpty {
            enqueue(.text(added))
        }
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

    // MARK: - Private

    private func enqueue(_ command: TVCommand, isRepeat: Bool = false) {
        // A slow TV should not keep scrolling long after the finger lifts.
        if isRepeat, queue.count >= 3 { return }
        guard queue.count < Self.maxQueued else { return }
        lastSent = command
        pressCount += 1
        queue.append(command)
        guard !isDraining else { return }
        isDraining = true
        Task { await drain() }
    }

    private func drain() async {
        while !queue.isEmpty {
            let next = queue.removeFirst()
            await transmit(next)
        }
        isDraining = false
    }

    private func transmit(_ command: TVCommand, isRetry: Bool = false) async {
        guard state.isConnected else {
            if !state.isBusy {
                showError("\(device.name) isn't connected.")
            }
            return
        }
        guard supports(command) else {
            showError("\(device.name) doesn't have a \(command.label) key.")
            return
        }
        let start = clock.now
        do {
            try await controller.send(command)
            health.record(latency: clock.now - start, command: command)
            errorMessage = nil
        } catch TVControllerError.unsupported(let reason) {
            showError(reason)
        } catch {
            // A dropped socket: reconnect once, then resend.
            if !isRetry, !device.isDemo {
                await reconnect()
                if state.isConnected {
                    await transmit(command, isRetry: true)
                    return
                }
            }
            showError("That key didn't reach \(device.name).")
        }
    }

    private func reconnect() async {
        await controller.disconnect()
        do {
            try await controller.connect()
            if !state.isConnected, !state.isBusy {
                apply(.connected)
            }
        } catch {
            apply(.failed(Self.message(for: error)))
        }
    }

    private func showError(_ message: String) {
        errorMessage = message
        scheduleErrorClear()
        haptics.error()
    }

    private func apply(_ newState: TVConnectionState) {
        let wasConnected = state.isConnected
        state = newState

        switch newState {
        case .connected:
            if !wasConnected {
                health.connected()
                haptics.success()
                onConnected?(device)
            }
        case .disconnected:
            endHold()
            health.disconnected()
        case .failed:
            endHold()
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

    private static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}
