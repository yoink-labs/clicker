import Foundation

/// The ADB side of a Fire TV. It performs the CNXN/AUTH handshake, keeps the
/// Keychain key, and runs one shell command per remote key.
actor ADBClient {
    private let transport: any ADBTransport
    private let key: ADBKey
    private var buffer = Data()
    private var nextLocalID: UInt32 = 1
    private var stateHandler: (@MainActor @Sendable (TVConnectionState) -> Void)?

    init(transport: any ADBTransport = TCPADBTransport(), key: ADBKey) {
        self.transport = transport
        self.key = key
    }

    func setStateHandler(_ handler: @escaping @MainActor @Sendable (TVConnectionState) -> Void) {
        stateHandler = handler
    }

    func connect(host: String, port: Int, timeout: Duration = .seconds(60)) async throws {
        try await transport.open(host: host, port: port)
        try await send(
            .cnxn,
            arg0: ADBMessage.version,
            arg1: ADBMessage.maxPayload,
            payload: Data("host::\0".utf8)
        )

        let deadline = ContinuousClock.now + timeout
        var authStage = 0

        while ContinuousClock.now < deadline {
            let message: ADBMessage
            do {
                message = try await readMessage()
            } catch ADBError.timedOut {
                if authStage == 0 {
                    throw ADBError.timedOut
                }
                continue
            }

            switch message.command {
            case .cnxn:
                await publish(.connected)
                return

            case .auth:
                switch message.arg0 {
                case ADBMessage.authToken:
                    if authStage == 0 {
                        let signature = try key.sign(message.payload)
                        try await send(
                            .auth,
                            arg0: ADBMessage.authSignature,
                            arg1: 0,
                            payload: signature
                        )
                        authStage = 1
                    } else if authStage == 1 {
                        try await send(
                            .auth,
                            arg0: ADBMessage.authPublicKey,
                            arg1: 0,
                            payload: key.publicKey.wire
                        )
                        await publish(.pairing)
                        authStage = 2
                    }

                default:
                    break
                }

            case .clse:
                throw ADBError.connectionFailed("The TV closed the connection.")

            default:
                break
            }
        }

        throw ADBError.pairingTimedOut
    }

    /// Runs a shell command and returns its output. Every key is one short
    /// stream, which is how `adb shell` behaves.
    func shell(_ command: String) async throws -> String {
        let localID = nextLocalID
        nextLocalID &+= 1
        try await send(
            .open,
            arg0: localID,
            arg1: 0,
            payload: Data(("shell:" + command + "\0").utf8)
        )

        var remoteID: UInt32 = 0
        var output = Data()

        while true {
            let message = try await readMessage()
            switch message.command {
            case .okay where message.arg1 == localID:
                remoteID = message.arg0

            case .wrte where message.arg1 == localID:
                output.append(message.payload)
                if remoteID != 0 {
                    try await send(.okay, arg0: localID, arg1: remoteID)
                }

            case .clse where message.arg1 == localID || message.arg0 == localID:
                return String(decoding: output, as: UTF8.self)

            default:
                continue
            }
        }
    }

    func close() async {
        await transport.close()
    }

    private func send(
        _ command: ADBMessage.Command,
        arg0: UInt32,
        arg1: UInt32,
        payload: Data = Data()
    ) async throws {
        let message = ADBMessage(command: command, arg0: arg0, arg1: arg1, payload: payload)
        try await transport.send(message.encoded)
    }

    private func readMessage() async throws -> ADBMessage {
        while buffer.count < ADBMessage.headerSize {
            let chunk = try await transport.receive(timeout: .seconds(10))
            guard !chunk.isEmpty else {
                throw ADBError.connectionFailed("The TV closed the connection.")
            }
            buffer.append(chunk)
        }

        guard let header = ADBMessage.decodeHeader(buffer) else {
            throw ADBError.protocolError("Bad packet header.")
        }

        let total = ADBMessage.headerSize + Int(header.length)
        while buffer.count < total {
            let chunk = try await transport.receive(timeout: .seconds(10))
            guard !chunk.isEmpty else {
                throw ADBError.connectionFailed("The TV closed the connection.")
            }
            buffer.append(chunk)
        }

        let messageData = Data(buffer.prefix(total))
        buffer.removeFirst(total)

        guard let message = ADBMessage.decode(messageData) else {
            throw ADBError.protocolError("Bad packet checksum.")
        }
        return message
    }

    private func publish(_ state: TVConnectionState) async {
        guard let stateHandler else { return }
        await stateHandler(state)
    }
}
