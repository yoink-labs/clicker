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
    private var connectTask: Task<Void, Never>?
    private var connectGeneration = 0
    /// False once this remote is disconnected for good.
    private var isActive = true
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
        if let connectTask {
            await connectTask.value
            return
        }
        guard !didStartConnection, isActive else { return }
        didStartConnection = true
        connectGeneration += 1
        let generation = connectGeneration
        let task = Task { [weak self] in
            guard let self else { return }
            await self.runConnect(generation: generation)
        }
        connectTask = task
        await task.value
        if generation == connectGeneration {
            connectTask = nil
        }
    }

    private func runConnect(generation: Int) async {
        do {
            try await controller.connect()
            guard generation == connectGeneration, isActive else { return }
            if case .awaitingCode = state { return }
            if !state.isConnected {
                apply(.connected)
            }
            await loadApps()
            await ping()
        } catch {
            // A newer attempt, a disconnect or a cancelled wait: not a failure
            // the person needs to see.
            guard generation == connectGeneration, isActive, !(error is CancellationError) else { return }
            apply(.failed(Self.message(for: error)))
            haptics.error()
        }
    }

    /// Starts over. Any attempt still waiting (for a prompt or a code) is
    /// superseded rather than raced.
    func retry() async {
        connectGeneration += 1
        connectTask?.cancel()
        connectTask = nil
        didStartConnection = false
        await connectIfNeeded()
    }

    /// Called when the app comes back to the foreground. A socket that iOS
    /// closed while suspended is reopened before the next key.
    func refreshConnection() async {
        guard !device.isDemo, didStartConnection, isActive else { return }
        switch state {
        case .connected:
            if !(await controller.isAlive()) {
                await reconnect()
            }
        case .failed, .disconnected:
            await retry()
        default:
            break
        }
    }

    /// Closes the connection for good. This remote ignores anything the TV
    /// reports afterwards; picking the TV again makes a new one.
    func disconnect() async {
        isActive = false
        connectGeneration += 1
        connectTask?.cancel()
        connectTask = nil
        endHold()
        queue.removeAll()
        await controller.disconnect()
        didStartConnection = false
    }

    /// Makes sure the TV is connected before a key from Siri, a widget or the
    /// Lock Screen goes out. Waits up to `timeout` for a connection in
    /// progress, and gives up at once if the TV needs pairing in the app.
    func connectForIntent(timeout: Duration = .seconds(8)) async throws {
        if state.isConnected { return }
        switch state {
        case .pairing, .awaitingCode:
            throw RemoteIntentError.needsPairing(tvName: device.name)
        case .disconnected where !didStartConnection:
            Task { await connectIfNeeded() }
        case .disconnected, .failed:
            Task { await retry() }
        default:
            break
        }

        let deadline = clock.now + timeout
        var sawAttempt = false
        while clock.now < deadline {
            switch state {
            case .connected:
                return
            case .pairing, .awaitingCode:
                throw RemoteIntentError.needsPairing(tvName: device.name)
            case .connecting:
                sawAttempt = true
            case .failed where sawAttempt:
                throw RemoteIntentError.notConnected(tvName: device.name)
            default:
                break
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw RemoteIntentError.notConnected(tvName: device.name)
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

    /// Awaited version for tests, intents and flows that must know the key
    /// landed. Returns whether the TV took it.
    @discardableResult
    func send(_ command: TVCommand) async -> Bool {
        lastSent = command
        pressCount += 1
        return await transmit(command)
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
        // Typing is never dropped: losing a letter or a delete would leave the
        // TV's field out of step with the phone's.
        let isTyping: Bool
        switch command {
        case .text, .backspace: isTyping = true
        default: isTyping = false
        }
        guard isTyping || queue.count < Self.maxQueued else { return }
        lastSent = command
        pressCount += 1
        // Consecutive letters go out as one piece of text.
        if case .text(let added) = command, case .text(let pending)? = queue.last {
            queue[queue.count - 1] = .text(pending + added)
            return
        }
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

    @discardableResult
    private func transmit(_ command: TVCommand, isRetry: Bool = false) async -> Bool {
        guard isActive else { return false }
        guard state.isConnected else {
            if !state.isBusy {
                showError("\(device.name) isn't connected.")
            }
            return false
        }
        guard supports(command) else {
            showError("\(device.name) doesn't have a \(command.label) key.")
            return false
        }
        let start = clock.now
        do {
            try await controller.send(command)
            health.record(latency: clock.now - start, command: command)
            errorMessage = nil
            return true
        } catch TVControllerError.unsupported(let reason) {
            showError(reason)
            return false
        } catch {
            // A dropped socket: reconnect once, then resend.
            if !isRetry, !device.isDemo {
                await reconnect()
                if state.isConnected {
                    return await transmit(command, isRetry: true)
                }
            }
            showError("That key didn't reach \(device.name).")
            return false
        }
    }

    private func reconnect() async {
        guard isActive else { return }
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
        guard isActive else { return }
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
