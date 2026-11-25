import Foundation

/// LG webOS TVs over SSAP. The first connection shows an accept prompt on the
/// TV; the client key it returns is kept in the Keychain. Arrow and number
/// keys go over a second "pointer input" socket the TV hands out.
///
/// Written from public protocol notes and unit-tested offline only. It has
/// not been run against a real LG TV yet.
@MainActor
final class LGController: TVController {
    let device: TVDevice
    private(set) var state: TVConnectionState = .disconnected
    var onStateChange: ((TVConnectionState) -> Void)?

    private var channel: WebSocketChannel?
    private var pointer: WebSocketChannel?
    private var nextRequestID = 1
    private var assumePlaying = false
    private let keychain: DriverKeychain
    private let pairingTimeout: Duration
    private let requestTimeout: Duration = .seconds(5)
    private let securePort: Int
    private let plainPort: Int

    /// The ports are only changed by tests.
    init(
        device: TVDevice,
        keychain: DriverKeychain = .shared,
        pairingTimeout: Duration = .seconds(30),
        securePort: Int = LGMessages.securePort,
        plainPort: Int = LGMessages.plainPort
    ) {
        self.device = device
        self.keychain = keychain
        self.pairingTimeout = pairingTimeout
        self.securePort = securePort
        self.plainPort = plainPort
    }

    private var account: String { DriverKeychain.account(brand: .lg, host: device.host) }

    /// Bumped by every connect and disconnect. An attempt that finishes after
    /// a newer one started closes its own socket and leaves state alone.
    private var attempt = 0

    func connect() async throws {
        attempt += 1
        let current = attempt
        await closeChannels()
        transition(.connecting)

        do {
            let channel = try await openChannel()
            guard current == attempt else {
                await channel.close()
                throw CancellationError()
            }
            self.channel = channel
            let clientKey = try await register(on: channel, savedKey: keychain.string(for: account))
            guard current == attempt else {
                await channel.close()
                throw CancellationError()
            }
            if let clientKey, !clientKey.isEmpty {
                keychain.set(clientKey, for: account)
            }
            await channel.setCloseHandler { [weak self, weak channel] _ in
                Task { @MainActor in
                    guard let channel else { return }
                    self?.channelDropped(channel)
                }
            }
            transition(.connected)
        } catch {
            guard current == attempt else { throw CancellationError() }
            await closeChannels()
            transition(.failed(Self.message(for: error, device: device)))
            throw error
        }
    }

    func disconnect() async {
        attempt += 1
        await closeChannels()
        transition(.disconnected)
    }

    func send(_ command: TVCommand) async throws {
        guard channel != nil, state.isConnected else {
            throw TVControllerError.notConnected
        }

        switch command {
        case .text(let text):
            try await call { LGMessages.insertText(id: $0, text: text) }
        case .backspace:
            try await call { LGMessages.deleteCharacters(id: $0) }
        case .enter:
            try await call { LGMessages.request(id: $0, uri: LGMessages.URI.sendEnterKey) }
        case .launchApp(let appID):
            try await call { LGMessages.launch(id: $0, appID: appID) }
        case .playPause:
            let uri = assumePlaying ? LGMessages.URI.pause : LGMessages.URI.play
            try await call { LGMessages.request(id: $0, uri: uri) }
            assumePlaying.toggle()
        default:
            switch LGKeyMapper.action(for: command) {
            case .button(let name):
                try await pressButton(name)
            case .request(let uri):
                try await call { LGMessages.request(id: $0, uri: uri) }
                if command == .play { assumePlaying = true }
                if command == .pause || command == .stop { assumePlaying = false }
            case nil:
                throw TVControllerError.unsupported("LG TVs don't have that key.")
            }
        }
    }

    func supports(_ command: TVCommand) -> Bool {
        LGKeyMapper.supports(command)
    }

    func apps() async throws -> [TVApp] {
        guard channel != nil, state.isConnected else { return [] }
        guard let response = try? await call({
            LGMessages.request(id: $0, uri: LGMessages.URI.listLaunchPoints)
        }) else {
            return []
        }
        return LGMessages.launchPoints(in: response).map {
            StreamingAppStyle.app(id: $0.id, name: $0.title)
        }
    }

    func ping() async -> Duration? {
        guard channel != nil, state.isConnected else { return nil }
        let start = ContinuousClock.now
        do {
            try await call { LGMessages.request(id: $0, uri: LGMessages.URI.getVolume) }
            return ContinuousClock.now - start
        } catch {
            return nil
        }
    }

    func forgetPairing() {
        keychain.delete(account)
    }

    // MARK: - Connection steps

    /// wss on 3001 first (newer webOS), then plain ws on 3000.
    private func openChannel() async throws -> WebSocketChannel {
        var lastError: any Error = TVControllerError.notConnected
        for secure in [true, false] {
            guard let url = LGMessages.socketURL(
                host: device.host,
                secure: secure,
                port: secure ? securePort : plainPort
            ) else { continue }
            do {
                return try await WebSocketChannel.open(
                    url: url,
                    trustedHost: secure ? device.host : nil,
                    timeout: .seconds(5)
                )
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    /// Sends the register message. A known key is accepted at once; a new
    /// one makes the TV show its prompt, and we wait for the person.
    private func register(on channel: WebSocketChannel, savedKey: String?) async throws -> String? {
        let isAnswer: WebSocketChannel.Matcher = { LGMessages.registration(in: $0) != nil }
        let isFinal: WebSocketChannel.Matcher = {
            guard let answer = LGMessages.registration(in: $0) else { return false }
            return answer != .prompt
        }

        var answer: LGRegistration?
        if let first = try? await channel.request(
            LGMessages.register(clientKey: savedKey),
            timeout: .seconds(5),
            matching: isAnswer
        ) {
            answer = LGMessages.registration(in: first)
        }

        if answer == nil || answer == .prompt {
            transition(.pairing)
            do {
                let reply = try await channel.next(timeout: pairingTimeout, matching: isFinal)
                answer = LGMessages.registration(in: reply)
            } catch TVControllerError.timedOut {
                throw TVControllerError.rejected(
                    "Nobody accepted Clicker on \(device.name) within \(pairingTimeout.components.seconds) seconds. Try again and choose Accept on the TV."
                )
            }
        }

        switch answer {
        case .registered(let clientKey):
            return clientKey
        case .error(let reason):
            if savedKey != nil { keychain.delete(account) }
            throw TVControllerError.rejected("The TV declined Clicker (\(reason)). Try again and choose Accept on the TV.")
        case .prompt, nil:
            throw TVControllerError.notConnected
        }
    }

    // MARK: - Requests

    /// Sends one SSAP request and returns the matching response. The TV's
    /// error replies become a thrown `rejected`.
    @discardableResult
    private func call(_ build: (String) -> String) async throws -> LGResponse {
        guard let channel else { throw TVControllerError.notConnected }
        let id = "clicker_\(nextRequestID)"
        nextRequestID += 1
        let reply = try await channel.request(build(id), timeout: requestTimeout) {
            LGMessages.messageID(in: $0) == id
        }
        guard let response = LGMessages.response(in: reply) else {
            throw TVControllerError.rejected("The TV sent a reply Clicker couldn't read.")
        }
        guard response.succeeded else {
            let reason = response.error ?? (response.payload["errorText"] as? String) ?? "The TV refused that."
            throw TVControllerError.rejected(reason)
        }
        return response
    }

    private func pressButton(_ name: String) async throws {
        let socket = try await pointerSocket()
        do {
            try await socket.send(LGMessages.button(name))
        } catch {
            // The pointer socket can drop on its own; reopen once.
            await socket.close()
            pointer = nil
            try await pointerSocket().send(LGMessages.button(name))
        }
    }

    private func pointerSocket() async throws -> WebSocketChannel {
        if let pointer, await pointer.isOpen {
            return pointer
        }
        let response = try await call {
            LGMessages.request(id: $0, uri: LGMessages.URI.pointerInputSocket)
        }
        guard let url = LGMessages.pointerSocketURL(in: response) else {
            throw TVControllerError.unsupported("This LG TV didn't offer a key socket.")
        }
        let secure = url.scheme?.lowercased() == "wss"
        let socket = try await WebSocketChannel.open(
            url: url,
            trustedHost: secure ? (url.host ?? device.host) : nil,
            timeout: .seconds(5)
        )
        pointer = socket
        return socket
    }

    private func channelDropped(_ dropped: WebSocketChannel) {
        guard channel === dropped else { return }
        channel = nil
        if state.isConnected {
            transition(.failed("Lost the connection to \(device.name)."))
        }
    }

    private func closeChannels() async {
        let oldChannel = channel
        let oldPointer = pointer
        channel = nil
        pointer = nil
        await oldPointer?.close()
        await oldChannel?.close()
    }

    private func transition(_ newState: TVConnectionState) {
        state = newState
        onStateChange?(newState)
    }

    private static func message(for error: any Error, device: TVDevice) -> String {
        if let controllerError = error as? TVControllerError {
            switch controllerError {
            case .timedOut, .notConnected:
                return "Couldn't reach \(device.name). Make sure the TV is on, on the same Wi-Fi, and that Settings › General › Devices › TV Management › LG Connect Apps is on."
            default:
                return controllerError.errorDescription ?? "Couldn't connect to the TV."
            }
        }
        if error is URLError {
            return "Couldn't reach \(device.name). Make sure the TV is on and on the same Wi-Fi as this iPhone."
        }
        return error.localizedDescription
    }
}
