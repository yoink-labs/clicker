import Foundation

// Google TV / Android TV driver: the Android TV Remote Service protocol v2,
// the one Google's own TV remote app uses.
//
// - Port 6467 (pairing): mutual TLS with Clicker's self-signed certificate.
//   PairingRequest → Options → Configuration, then the TV shows a 6-character
//   hex code. The person types it into Clicker, which sends the hashed secret.
// - Port 6466 (remote): mutual TLS with the same certificate, now trusted by
//   the TV. Configure / SetActive handshake, ping keepalive, key presses, app
//   links and IME text.
//
// Written from the protocol description, with message field numbers from the
// `.proto` files published in androidtvremote2 (Apache-2.0). No code copied.
//
// UNTESTED AGAINST REAL HARDWARE. The framing, message bytes, pairing secret
// and certificate are covered by unit tests; the TLS behaviour of real TVs
// (how an unknown certificate is refused, timing of RemoteStart) is not.

/// Remembers which TVs were paired with which client certificate. A TV only
/// counts as paired while the certificate it trusted is still ours.
@MainActor
final class AndroidTVPairingStore {
    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = "com.yoinklabs.clicker.androidtv.paired") {
        self.defaults = defaults
        self.key = key
    }

    private var records: [String: String] {
        get { defaults.dictionary(forKey: key) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: key) }
    }

    func isPaired(_ device: UUID, fingerprint: String) -> Bool {
        records[device.uuidString] == fingerprint
    }

    func remember(_ device: UUID, fingerprint: String) {
        records[device.uuidString] = fingerprint
    }

    func forget(_ device: UUID) {
        records[device.uuidString] = nil
    }

    func forgetAll() {
        defaults.removeObject(forKey: key)
    }
}

@MainActor
final class AndroidTVController: TVController {
    static let pairingPort = 6467
    static let defaultRemotePort = 6466
    static let serviceName = "com.yoinklabs.clicker"
    static let clientName = "Clicker"

    let device: TVDevice
    private(set) var state: TVConnectionState = .disconnected
    var onStateChange: ((TVConnectionState) -> Void)?

    /// The TV's power state from `RemoteStart`, if it said.
    private(set) var isTVOn: Bool?
    /// The app in front, from IME status messages.
    private(set) var currentApp: String?

    private let channelFactory: @Sendable () -> any AndroidTVChannel
    private let identityTag: String
    private let pairingStore: AndroidTVPairingStore
    private let handshakeTimeout: Duration
    private let replyTimeout: Duration
    private let idleTimeout: Duration

    private var identity: AndroidTVIdentity?
    private var remote: (any AndroidTVChannel)?
    private var readerTask: Task<Void, Never>?
    private var readyWaiter: CheckedContinuation<Void, Error>?
    private var pairingChannel: (any AndroidTVChannel)?
    private var pairingServerKey: RSAPublicComponents?
    private var pairingWaiter: CheckedContinuation<Void, Error>?
    private var isSubmittingCode = false
    private var generation = 0

    private var activeFeatures: AndroidTVFeatures?
    private var imeCounter: Int32 = 0
    private var imeFieldCounter: Int32 = 0
    private var hasImeCounter = false
    private var hasImeFieldCounter = false
    private var hasSeenImeStatus = false
    private var lastPingHandling: Duration?

    init(
        device: TVDevice,
        channelFactory: @escaping @Sendable () -> any AndroidTVChannel = { TLSAndroidTVChannel() },
        identityTag: String = AndroidTVIdentity.defaultTag,
        pairingStore: AndroidTVPairingStore = AndroidTVPairingStore(),
        handshakeTimeout: Duration = .seconds(10),
        replyTimeout: Duration = .seconds(10),
        idleTimeout: Duration = .seconds(16)
    ) {
        self.device = device
        self.channelFactory = channelFactory
        self.identityTag = identityTag
        self.pairingStore = pairingStore
        self.handshakeTimeout = handshakeTimeout
        self.replyTimeout = replyTimeout
        self.idleTimeout = idleTimeout
    }

    private var remotePort: Int { device.port ?? Self.defaultRemotePort }

    // MARK: - Connecting

    /// Returns once the remote channel is up. If the TV doesn't know Clicker
    /// yet, this waits in `.awaitingCode` until `submitPairingCode` succeeds.
    func connect() async throws {
        await teardown()
        generation += 1
        let attempt = generation
        transition(.connecting)

        do {
            let identity = try loadIdentity()

            if pairingStore.isPaired(device.id, fingerprint: identity.fingerprint) {
                do {
                    try await openRemote(identity: identity, attempt: attempt)
                    transition(.connected)
                    return
                } catch AndroidTVConnectError.notPaired {
                    // The TV forgot us (reset, cleared data, new cert): pair again.
                    pairingStore.forget(device.id)
                    await closeRemote()
                    try checkCurrent(attempt)
                }
            }

            try await pair(identity: identity, attempt: attempt)
            pairingStore.remember(device.id, fingerprint: identity.fingerprint)
            transition(.connecting)

            do {
                try await openRemote(identity: identity, attempt: attempt)
            } catch AndroidTVConnectError.notPaired {
                pairingStore.forget(device.id)
                throw TVControllerError.rejected(
                    "\(device.name) paired but then refused Clicker. Try connecting again."
                )
            }
            transition(.connected)
        } catch {
            guard attempt == generation else { throw error }
            await teardown()
            if error is CancellationError {
                transition(.disconnected)
                throw error
            }
            let mapped = mapError(error)
            transition(.failed(mapped.errorDescription ?? "Couldn't connect to the TV."))
            throw mapped
        }
    }

    func disconnect() async {
        generation += 1
        await teardown()
        transition(.disconnected)
    }

    /// Forgets this TV only. The client certificate is shared by every
    /// Google TV, so it stays; this TV asks for a new code next time.
    func forgetPairing() {
        pairingStore.forget(device.id)
        Task { await disconnect() }
    }

    /// The protocol has no request Clicker can time, so liveness is whether
    /// the remote channel is still open.
    func isAlive() async -> Bool {
        state.isConnected
    }

    private func loadIdentity() throws -> AndroidTVIdentity {
        if let identity { return identity }
        let loaded = try AndroidTVIdentity.loadOrCreate(tag: identityTag)
        identity = loaded
        return loaded
    }

    private func checkCurrent(_ attempt: Int) throws {
        if attempt != generation || Task.isCancelled {
            throw CancellationError()
        }
    }

    // MARK: - Pairing (6467)

    private func pair(identity: AndroidTVIdentity, attempt: Int) async throws {
        let channel = channelFactory()
        pairingChannel = channel
        defer {
            if pairingChannel === channel {
                pairingChannel = nil
                pairingServerKey = nil
            }
            Task { await channel.close() }
        }

        try await channel.open(host: device.host, port: Self.pairingPort, identity: identity)
        try checkCurrent(attempt)
        guard let serverKey = channel.peerPublicKey() else {
            throw TVControllerError.rejected(
                "\(device.name) uses a certificate Clicker can't pair with."
            )
        }

        try await channel.send(PoloMessages.pairingRequest(serviceName: Self.serviceName, clientName: Self.clientName))
        try await expectPairingReply(on: channel, attempt: attempt) {
            if case .pairingRequestAck = $0 { return true }
            return false
        }
        try await channel.send(PoloMessages.options())
        try await expectPairingReply(on: channel, attempt: attempt) { $0 == .options }
        try await channel.send(PoloMessages.configuration())
        try await expectPairingReply(on: channel, attempt: attempt) { $0 == .configurationAck }

        // The TV now shows the code.
        pairingServerKey = serverKey
        transition(.awaitingCode)

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                pairingWaiter = continuation
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.finishPairing(.failure(CancellationError()))
            }
        }
        try checkCurrent(attempt)
    }

    private func expectPairingReply(
        on channel: any AndroidTVChannel,
        attempt: Int,
        _ matches: (PoloMessages.Inbound) -> Bool
    ) async throws {
        let data = try await channel.receive(timeout: replyTimeout)
        try checkCurrent(attempt)
        let reply = try PoloMessages.parse(data)
        guard reply.isOK else {
            throw TVControllerError.rejected("\(device.name) refused to pair (status \(reply.status)).")
        }
        guard matches(reply.message) else {
            throw TVControllerError.rejected("\(device.name) answered pairing out of order.")
        }
    }

    func submitPairingCode(_ code: String) async throws {
        guard state == .awaitingCode, let channel = pairingChannel,
              let serverKey = pairingServerKey, let identity
        else {
            throw TVControllerError.rejected("Clicker isn't waiting for a code from this TV.")
        }
        guard !isSubmittingCode else { return }

        guard AndroidTVPairingSecret.codeBytes(code) != nil else {
            throw TVControllerError.rejected("Type the 6 letters and numbers shown on your TV.")
        }
        let secret = try AndroidTVPairingSecret.secret(
            client: identity.publicComponents,
            server: serverKey,
            code: code
        )
        guard AndroidTVPairingSecret.codeMatches(secret, code: code) else {
            // Nothing is sent, so the TV keeps showing the same code.
            throw TVControllerError.rejected("That code doesn't match. Check the code on your TV and try again.")
        }

        isSubmittingCode = true
        defer { isSubmittingCode = false }
        do {
            try await channel.send(PoloMessages.secret(secret))
            let reply = try PoloMessages.parse(try await channel.receive(timeout: replyTimeout))
            guard reply.isOK, reply.message == .secretAck else {
                throw TVControllerError.rejected("Your TV didn't accept that code. Try connecting again.")
            }
            finishPairing(.success(()))
        } catch let error as TVControllerError {
            finishPairing(.failure(error))
            throw error
        } catch {
            let failure = TVControllerError.rejected("The TV stopped pairing. Try connecting again.")
            finishPairing(.failure(failure))
            throw failure
        }
    }

    private func finishPairing(_ result: Result<Void, Error>) {
        let waiter = pairingWaiter
        pairingWaiter = nil
        waiter?.resume(with: result)
    }

    // MARK: - Remote (6466)

    private func openRemote(identity: AndroidTVIdentity, attempt: Int) async throws {
        let channel = channelFactory()
        remote = channel
        resetSession()

        do {
            try await channel.open(host: device.host, port: remotePort, identity: identity)
        } catch AndroidTVChannelError.tls {
            // TLS 1.2 TVs refuse an unknown client certificate in the handshake.
            throw AndroidTVConnectError.notPaired
        }
        try checkCurrent(attempt)

        let timeout = handshakeTimeout
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                readyWaiter = continuation
                readerTask = Task { [weak self] in
                    await self?.readLoop(channel)
                }
                Task { [weak self] in
                    try? await Task.sleep(for: timeout)
                    guard let self, self.remote === channel else { return }
                    self.finishReady(.failure(AndroidTVChannelError.timedOut))
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.finishReady(.failure(CancellationError()))
            }
        }
        try checkCurrent(attempt)
    }

    private func finishReady(_ result: Result<Void, Error>) {
        let waiter = readyWaiter
        readyWaiter = nil
        waiter?.resume(with: result)
    }

    private func readLoop(_ channel: any AndroidTVChannel) async {
        var sawConfigure = false
        while true {
            let frame: Data
            do {
                frame = try await channel.receive(timeout: idleTimeout)
            } catch {
                guard remote === channel else { return }
                if readyWaiter != nil {
                    // With TLS 1.3 the handshake completes first and an
                    // unknown certificate is refused by an alert on the first
                    // read. Only a TLS error counts; a plain hang-up doesn't.
                    let refused: Bool
                    if case .tls = error as? AndroidTVChannelError {
                        refused = !sawConfigure
                    } else {
                        refused = false
                    }
                    finishReady(.failure(refused ? AndroidTVConnectError.notPaired : error))
                } else {
                    // The TV pings every few seconds; silence or an error means it's gone.
                    await teardown()
                    transition(.failed("Lost the connection to \(device.name)."))
                }
                return
            }
            guard remote === channel else { return }
            let received = ContinuousClock.now

            guard let message = try? RemoteMessages.parse(frame) else { continue }
            switch message {
            case .configure(let features, _, _, _):
                sawConfigure = true
                let active = AndroidTVFeatures.clicker.intersection(features)
                activeFeatures = active
                try? await channel.send(RemoteMessages.configure(
                    features: active,
                    model: "iPhone",
                    vendor: "Apple",
                    packageName: Self.serviceName,
                    appVersion: Self.appVersion
                ))
            case .setActive:
                try? await channel.send(RemoteMessages.setActive(features: activeFeatures ?? .clicker))
            case .pingRequest(let value):
                if (try? await channel.send(RemoteMessages.pingResponse(value))) != nil {
                    lastPingHandling = ContinuousClock.now - received
                }
            case .start(let isOn):
                isTVOn = isOn
                finishReady(.success(()))
            case .imeKeyInject(let app, let counter, let field):
                currentApp = app.isEmpty ? nil : app
                imeCounter = counter
                imeFieldCounter = field
                hasImeCounter = counter != 0
                hasImeFieldCounter = field != 0
                hasSeenImeStatus = true
            case .imeShowRequest(let field):
                if let field {
                    imeFieldCounter = field
                    hasImeFieldCounter = true
                    hasSeenImeStatus = true
                }
            case .imeBatchEdit(let counter, let field):
                if !hasImeCounter { imeCounter = counter }
                if !hasImeFieldCounter { imeFieldCounter = field }
                hasSeenImeStatus = true
            case .volume, .error, .other:
                break
            }
        }
    }

    private func resetSession() {
        activeFeatures = nil
        imeCounter = 0
        imeFieldCounter = 0
        hasImeCounter = false
        hasImeFieldCounter = false
        hasSeenImeStatus = false
        lastPingHandling = nil
        isTVOn = nil
        currentApp = nil
    }

    private func closeRemote() async {
        readerTask?.cancel()
        readerTask = nil
        let channel = remote
        remote = nil
        finishReady(.failure(CancellationError()))
        await channel?.close()
    }

    private func teardown() async {
        await closeRemote()
        let pairing = pairingChannel
        pairingChannel = nil
        pairingServerKey = nil
        finishPairing(.failure(CancellationError()))
        await pairing?.close()
    }

    // MARK: - Commands

    func send(_ command: TVCommand) async throws {
        guard let remote, state.isConnected else {
            throw TVControllerError.notConnected
        }
        let features = activeFeatures ?? .clicker

        switch command {
        case .launchApp(let app):
            guard features.contains(.appLink) else {
                throw TVControllerError.unsupported("This TV doesn't let Clicker open apps.")
            }
            try await transmit(RemoteMessages.appLink(AndroidTVKeyMap.appLink(for: app)), on: remote)
        case .text(let text):
            guard features.contains(.ime) else {
                throw TVControllerError.unsupported("This TV doesn't accept typed text from Clicker.")
            }
            guard hasSeenImeStatus else {
                throw TVControllerError.rejected("Select a text box on the TV first, then send the text.")
            }
            try await transmit(
                RemoteMessages.imeBatchEdit(imeCounter: imeCounter, fieldCounter: imeFieldCounter, text: text),
                on: remote
            )
        default:
            guard features.contains(.key), let keyCode = AndroidTVKeyMap.keyCode(for: command) else {
                throw TVControllerError.unsupported("That key isn't supported on Google TV.")
            }
            try await transmit(RemoteMessages.keyInject(keyCode), on: remote)
        }
    }

    private func transmit(_ message: Data, on channel: any AndroidTVChannel) async throws {
        do {
            try await channel.send(message)
        } catch {
            throw TVControllerError.notConnected
        }
    }

    func supports(_ command: TVCommand) -> Bool {
        let features = activeFeatures ?? .clicker
        switch command {
        case .launchApp: return features.contains(.appLink)
        case .text: return features.contains(.ime)
        default: return features.contains(.key) && AndroidTVKeyMap.keyCode(for: command) != nil
        }
    }

    func apps() async throws -> [TVApp] {
        AndroidTVAppCatalog.apps
    }

    /// The protocol has no round trip Clicker can start, and the TV's own
    /// keepalive only measures local handling, so there is no latency to show.
    func ping() async -> Duration? {
        nil
    }

    // MARK: - Helpers

    private func transition(_ newState: TVConnectionState) {
        guard state != newState else { return }
        state = newState
        onStateChange?(newState)
    }

    private func mapError(_ error: Error) -> TVControllerError {
        if let error = error as? TVControllerError {
            return error
        }
        if let error = error as? AndroidTVChannelError {
            switch error {
            case .timedOut:
                return .timedOut
            case .unreachable:
                return .rejected(
                    "Couldn't reach \(device.name). Check that it's on and on the same Wi-Fi as this iPhone."
                )
            case .tls:
                return .rejected("Couldn't open a secure connection to \(device.name).")
            case .closed, .notOpen:
                return .rejected("\(device.name) closed the connection.")
            case .malformed:
                return .rejected(error.errorDescription ?? "The TV sent something unexpected.")
            }
        }
        if let error = error as? AndroidTVConnectError {
            return .rejected(error.errorDescription ?? "The TV refused Clicker.")
        }
        if let error = error as? LocalizedError, let description = error.errorDescription {
            return .rejected(description)
        }
        return .rejected(error.localizedDescription)
    }

    private static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }
}

enum AndroidTVConnectError: LocalizedError, Equatable, Sendable {
    /// The remote port refused Clicker's certificate.
    case notPaired

    var errorDescription: String? {
        switch self {
        case .notPaired: "The TV doesn't know Clicker yet."
        }
    }
}
