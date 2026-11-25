import Foundation

/// Samsung Tizen TVs over the remote-control WebSocket. The first connection
/// shows an Allow prompt on the TV; the token it returns is kept in the
/// Keychain so later connections are silent.
///
/// Written from public protocol notes and unit-tested offline only. It has
/// not been run against a real Samsung TV yet.
@MainActor
final class SamsungController: TVController {
    let device: TVDevice
    private(set) var state: TVConnectionState = .disconnected
    var onStateChange: ((TVConnectionState) -> Void)?

    /// Filled from `/api/v2/` on connect.
    private(set) var info: SamsungDeviceInfo?
    var model: String? { info?.modelName }
    /// The Wi-Fi MAC, for Wake-on-LAN once that lands.
    var macAddress: String? { info?.wifiMac }

    private var channel: WebSocketChannel?
    private var appKinds: [String: SamsungAppKind] = [:]
    private var assumePlaying = false
    private let keychain: DriverKeychain
    private let pairingTimeout: Duration
    private let session: URLSession
    private let securePort: Int
    private let plainPort: Int

    /// The ports are only changed by tests.
    init(
        device: TVDevice,
        keychain: DriverKeychain = .shared,
        pairingTimeout: Duration = .seconds(30),
        securePort: Int = SamsungMessages.securePort,
        plainPort: Int = SamsungMessages.plainPort
    ) {
        self.device = device
        self.keychain = keychain
        self.pairingTimeout = pairingTimeout
        self.securePort = securePort
        self.plainPort = plainPort
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 3
        configuration.waitsForConnectivity = false
        self.session = URLSession(configuration: configuration)
    }

    private var account: String { DriverKeychain.account(brand: .samsung, host: device.host) }

    /// Bumped by every connect and disconnect. An attempt that finishes after
    /// a newer one started closes its own socket and leaves state alone.
    private var attempt = 0

    func connect() async throws {
        attempt += 1
        let current = attempt
        await closeChannel()
        transition(.connecting)

        do {
            let fetched = await fetchInfo()
            guard current == attempt else { throw CancellationError() }
            info = fetched
            let savedToken = keychain.string(for: account)
            let channel = try await openChannel(token: savedToken)
            guard current == attempt else {
                await channel.close()
                throw CancellationError()
            }
            self.channel = channel

            let token = try await awaitAllow(on: channel, hadToken: savedToken != nil)
            guard current == attempt else {
                await channel.close()
                throw CancellationError()
            }
            if let token, !token.isEmpty {
                keychain.set(token, for: account)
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
            await closeChannel()
            transition(.failed(Self.message(for: error, device: device)))
            throw error
        }
    }

    func disconnect() async {
        attempt += 1
        await closeChannel()
        transition(.disconnected)
    }

    func send(_ command: TVCommand) async throws {
        guard let channel, state.isConnected else {
            throw TVControllerError.notConnected
        }

        switch command {
        case .text(let text):
            try await channel.send(SamsungMessages.inputText(text))
            try await channel.send(SamsungMessages.inputEnd)
        case .launchApp(let id):
            let kind = appKinds[id] ?? .deepLink
            try await channel.send(SamsungMessages.launchApp(id: id, kind: kind))
        case .playPause:
            try await channel.send(SamsungMessages.keyPress(SamsungKeyMapper.playPauseKey(wasPlaying: assumePlaying)))
            assumePlaying.toggle()
        default:
            guard let key = SamsungKeyMapper.key(for: command) else {
                throw TVControllerError.unsupported("Samsung TVs don't have that key.")
            }
            try await channel.send(SamsungMessages.keyPress(key))
            if command == .play { assumePlaying = true }
            if command == .pause || command == .stop { assumePlaying = false }
        }
    }

    func supports(_ command: TVCommand) -> Bool {
        SamsungKeyMapper.supports(command)
    }

    func apps() async throws -> [TVApp] {
        guard let channel, state.isConnected else { return [] }
        let reply: String
        do {
            reply = try await channel.request(SamsungMessages.installedApps, timeout: .seconds(5)) {
                SamsungMessages.event(in: $0) == SamsungMessages.installedAppsEvent
            }
        } catch {
            // Some firmware never answers this; an empty list is fine.
            return []
        }
        let installed = SamsungMessages.installedApps(in: reply) ?? []
        appKinds = Dictionary(installed.map { ($0.id, $0.kind) }, uniquingKeysWith: { first, _ in first })
        return installed.map { StreamingAppStyle.app(id: $0.id, name: $0.name) }
    }

    func ping() async -> Duration? {
        guard let url = SamsungMessages.infoURL(host: device.host, port: plainPort) else { return nil }
        let start = ContinuousClock.now
        do {
            let (_, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return ContinuousClock.now - start
        } catch {
            return nil
        }
    }

    func forgetPairing() {
        keychain.delete(account)
    }

    // MARK: - Connection steps

    private func fetchInfo() async -> SamsungDeviceInfo? {
        guard let url = SamsungMessages.infoURL(host: device.host, port: plainPort),
              let response = try? await session.data(from: url)
        else {
            return nil
        }
        return SamsungDeviceInfo.parse(response.0)
    }

    /// wss on 8002 first; plain ws on 8001 for TVs that predate tokens.
    private func openChannel(token: String?) async throws -> WebSocketChannel {
        var attempts: [Bool] = [true, false]
        if info?.tokenAuthSupport == false {
            attempts = [false]
        }
        var lastError: any Error = TVControllerError.notConnected
        for secure in attempts {
            guard let url = SamsungMessages.remoteURL(
                host: device.host,
                secure: secure,
                token: token,
                port: secure ? securePort : plainPort
            ) else {
                continue
            }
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

    /// Waits for the TV's answer. A known TV answers at once; otherwise the
    /// Allow prompt is up and we show the pairing state while we wait.
    private func awaitAllow(on channel: WebSocketChannel, hadToken: Bool) async throws -> String? {
        let isAnswer: WebSocketChannel.Matcher = { SamsungMessages.authorization(in: $0) != nil }
        var reply: String?
        if hadToken {
            reply = try? await channel.next(timeout: .seconds(3), matching: isAnswer)
        }
        if reply == nil {
            transition(.pairing)
            do {
                reply = try await channel.next(timeout: pairingTimeout, matching: isAnswer)
            } catch TVControllerError.timedOut {
                throw TVControllerError.rejected(
                    "Nobody answered the Allow prompt on \(device.name) within \(pairingTimeout.components.seconds) seconds. Try again and choose Allow on the TV."
                )
            }
        }

        switch reply.flatMap(SamsungMessages.authorization(in:)) {
        case .connected(let token):
            return token
        case .unauthorized:
            keychain.delete(account)
            throw TVControllerError.rejected(
                "The TV declined Clicker. To allow it again, open Settings › General › External Device Manager › Device Connection Manager on the TV."
            )
        case .timedOut:
            throw TVControllerError.rejected("The Allow prompt timed out on the TV. Try again and choose Allow.")
        case nil:
            throw TVControllerError.notConnected
        }
    }

    private func channelDropped(_ dropped: WebSocketChannel) {
        guard channel === dropped else { return }
        channel = nil
        if state.isConnected {
            transition(.failed("Lost the connection to \(device.name)."))
        }
    }

    private func closeChannel() async {
        let old = channel
        channel = nil
        await old?.close()
    }

    private func transition(_ newState: TVConnectionState) {
        state = newState
        onStateChange?(newState)
    }

    private static func message(for error: any Error, device: TVDevice) -> String {
        if let controllerError = error as? TVControllerError {
            switch controllerError {
            case .timedOut, .notConnected:
                return "Couldn't reach \(device.name). Make sure the TV is on and on the same Wi-Fi as this iPhone."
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
